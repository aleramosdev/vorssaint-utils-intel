// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreGraphics
import Darwin
import Foundation
import OSLog

/// Shared per-display gamma transfer-table coordinator bridging
/// `BrightnessService` (software / extended dimming) and `DisplayImageEngine`
/// (color temperature, gamma, contrast, black level, visual filters & `.cube`
/// LUTs). Captures ONE untouched baseline per display using the display's full
/// native gamma capacity (up to 4096 entries for 10-bit/12-bit panels),
/// composes both layers cleanly without either latching the other's modified
/// curve as baseline, and re-captures + re-composes whenever ColorSync
/// settings are restored.
final class DisplayGammaCoordinator {
    static let shared = DisplayGammaCoordinator()

    private struct BaselineTable {
        let red: [CGGammaValue]
        let green: [CGGammaValue]
        let blue: [CGGammaValue]
        let fingerprint: String
    }

    private struct SoftwareDimLayer {
        let factor: Float
        let fingerprint: String
    }

    private struct ImageAdjustmentLayer {
        let adjustment: DisplayStudioSupport.DisplayImageAdjustment
        let lut: DisplayImageSupport.CubeLUT.DiagonalCurve?
        let fingerprint: String
    }

    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "dev.aleramos.vorssaint-utils-intel",
                                    category: "display-gamma")

    private let lock = NSLock()
    private var baselinesByDisplayID: [CGDirectDisplayID: BaselineTable] = [:]
    private var modifiedDisplayIDs = Set<CGDirectDisplayID>()
    private var softwareDimByDisplayID: [CGDirectDisplayID: SoftwareDimLayer] = [:]
    private var imageAdjustmentByDisplayID: [CGDirectDisplayID: ImageAdjustmentLayer] = [:]

    private init() {}

    /// Captures an untouched baseline transfer table for `id` if none is cached
    /// for `fingerprint` or if neither layer is currently modifying the display.
    @discardableResult
    func captureBaselineIfNeeded(for id: CGDirectDisplayID, fingerprint: String) -> Bool {
        lock.withLock {
            captureBaselineLocked(for: id, fingerprint: fingerprint)
        }
    }

    func hasBaseline(for id: CGDirectDisplayID, fingerprint: String) -> Bool {
        lock.withLock {
            baselinesByDisplayID[id]?.fingerprint == fingerprint
        }
    }

    func isSoftwareDimmed(_ id: CGDirectDisplayID, fingerprint: String? = nil) -> Bool {
        lock.withLock {
            guard let dim = softwareDimByDisplayID[id] else { return false }
            if let fingerprint {
                return dim.fingerprint == fingerprint
            }
            return true
        }
    }

    func softwareDimmedDisplayIDs() -> [CGDirectDisplayID] {
        lock.withLock { Array(softwareDimByDisplayID.keys) }
    }

    /// Sets or clears `BrightnessService`'s software dim layer (`value >= 0.999` clears)
    /// and re-composes with any active `DisplayImageEngine` adjustments.
    @discardableResult
    func setSoftwareDim(for id: CGDirectDisplayID, fingerprint: String, value: Double) -> Bool {
        lock.withLock {
            if value >= 0.999 {
                softwareDimByDisplayID.removeValue(forKey: id)
            } else {
                guard captureBaselineLocked(for: id, fingerprint: fingerprint) else { return false }
                let factor = BrightnessSupport.softwareDimFactor(for: value)
                softwareDimByDisplayID[id] = SoftwareDimLayer(factor: factor, fingerprint: fingerprint)
            }
            return composeAndApplyLocked(for: id, fingerprint: fingerprint)
        }
    }

    /// Restores the untouched hardware curve before disabling a display without
    /// clearing the remembered layer state.
    func restoreHardwareBaselineBeforeDisable(for id: CGDirectDisplayID, fingerprint: String) {
        lock.withLock {
            guard let baseline = baselinesByDisplayID[id],
                  baseline.fingerprint == fingerprint else { return }
            _ = CGSetDisplayTransferByTable(
                id,
                UInt32(baseline.red.count),
                baseline.red,
                baseline.green,
                baseline.blue
            )
            modifiedDisplayIDs.remove(id)
        }
    }

    /// Clears all `BrightnessService` dim layers and re-composes every affected
    /// display so `DisplayImageEngine` adjustments remain intact (or the
    /// untouched baseline is restored if none are active).
    func restoreAllSoftwareDim() {
        lock.withLock {
            let entries = softwareDimByDisplayID
            softwareDimByDisplayID.removeAll()
            for (id, layer) in entries {
                let liveFingerprint = DisplayModeEngine.fingerprint(for: id)
                guard liveFingerprint == layer.fingerprint else { continue }
                _ = composeAndApplyLocked(for: id, fingerprint: liveFingerprint)
            }
        }
    }

    /// Sets or clears `DisplayImageEngine`'s adjustment + LUT layer and
    /// re-composes with any active `BrightnessService` software dim factor.
    @discardableResult
    func setImageAdjustment(for id: CGDirectDisplayID,
                            fingerprint: String,
                            adjustment: DisplayStudioSupport.DisplayImageAdjustment,
                            lut: DisplayImageSupport.CubeLUT.DiagonalCurve?) -> Bool {
        lock.withLock {
            let sanitized = adjustment.sanitized()
            let needsTable = Self.adjustmentNeedsTransferTable(sanitized) || lut != nil
            if !needsTable {
                imageAdjustmentByDisplayID.removeValue(forKey: id)
            } else {
                guard captureBaselineLocked(for: id, fingerprint: fingerprint) else { return false }
                imageAdjustmentByDisplayID[id] = ImageAdjustmentLayer(
                    adjustment: sanitized,
                    lut: lut,
                    fingerprint: fingerprint
                )
            }
            return composeAndApplyLocked(for: id, fingerprint: fingerprint)
        }
    }

    /// Clears all `DisplayImageEngine` layers and re-composes every affected
    /// display so `BrightnessService` software dimming remains intact (or the
    /// untouched baseline is restored if none is active).
    func clearAllImageAdjustments() {
        lock.withLock {
            let entries = imageAdjustmentByDisplayID
            imageAdjustmentByDisplayID.removeAll()
            for (id, layer) in entries {
                let liveFingerprint = DisplayModeEngine.fingerprint(for: id)
                guard liveFingerprint == layer.fingerprint else { continue }
                _ = composeAndApplyLocked(for: id, fingerprint: liveFingerprint)
            }
        }
    }

    /// Called immediately after `CGDisplayRestoreColorSyncSettings()` (e.g.
    /// when `DisplayColorProfileEngine` changes or resets an ICC profile).
    /// Invalidates cached baselines, captures fresh untouched curves from the
    /// newly activated ICC profiles, and re-composes all active layers.
    func handleColorSyncSettingsRestored() {
        let onlineIDs = DisplayModeEngine.onlineDisplayIDs()
        lock.withLock {
            baselinesByDisplayID.removeAll()
            modifiedDisplayIDs.removeAll()
            for id in onlineIDs {
                let hasDim = softwareDimByDisplayID[id] != nil
                let hasImg = imageAdjustmentByDisplayID[id] != nil
                guard hasDim || hasImg else { continue }
                let fp = DisplayModeEngine.fingerprint(for: id)
                if captureBaselineLocked(for: id, fingerprint: fp) {
                    _ = composeAndApplyLocked(for: id, fingerprint: fp)
                }
            }
        }
    }

    /// Prunes disconnected display IDs from `modifiedDisplayIDs` and cached baselines.
    func pruneDisconnectedDisplays(onlineIDs: Set<CGDirectDisplayID>) {
        lock.withLock {
            modifiedDisplayIDs = modifiedDisplayIDs.intersection(onlineIDs)
            baselinesByDisplayID = baselinesByDisplayID.filter { onlineIDs.contains($0.key) }
            imageAdjustmentByDisplayID = imageAdjustmentByDisplayID.filter { onlineIDs.contains($0.key) }
        }
    }

    // MARK: - Locked Internals

    /// Returns true if the adjustment affects the 1D RGB transfer table.
    /// A `.grayscale`-only adjustment (with all other fields neutral) is
    /// handled purely via `CGDisplayForceToGray` and does not need a modified
    /// transfer table.
    private static func adjustmentNeedsTransferTable(_ adj: DisplayStudioSupport.DisplayImageAdjustment) -> Bool {
        var copy = adj
        if copy.filterMode == .grayscale {
            copy.filterMode = .none
        }
        return !copy.isNeutral
    }

    private func captureBaselineLocked(for id: CGDirectDisplayID, fingerprint: String) -> Bool {
        if baselinesByDisplayID[id]?.fingerprint == fingerprint, modifiedDisplayIDs.contains(id) {
            return true
        }
        let rawCap = Int(CGDisplayGammaTableCapacity(id))
        let capacity = max(256, min(4096, rawCap > 0 ? rawCap : 256))
        var red = [CGGammaValue](repeating: 0, count: capacity)
        var green = [CGGammaValue](repeating: 0, count: capacity)
        var blue = [CGGammaValue](repeating: 0, count: capacity)
        var sampleCount: UInt32 = 0
        guard CGGetDisplayTransferByTable(id, UInt32(capacity), &red, &green, &blue, &sampleCount) == .success,
              sampleCount > 0 else {
            return baselinesByDisplayID[id]?.fingerprint == fingerprint
        }
        let count = Int(min(sampleCount, UInt32(capacity)))
        baselinesByDisplayID[id] = BaselineTable(
            red: Array(red.prefix(count)),
            green: Array(green.prefix(count)),
            blue: Array(blue.prefix(count)),
            fingerprint: fingerprint
        )
        return true
    }

    private func composeAndApplyLocked(for id: CGDirectDisplayID, fingerprint: String) -> Bool {
        let dimLayer = softwareDimByDisplayID[id].flatMap { $0.fingerprint == fingerprint ? $0 : nil }
        let imgLayer = imageAdjustmentByDisplayID[id].flatMap { $0.fingerprint == fingerprint ? $0 : nil }

        let hasDim = dimLayer != nil
        let hasImg = imgLayer != nil

        if !hasDim && !hasImg {
            guard modifiedDisplayIDs.contains(id) else { return true }
            guard let baseline = baselinesByDisplayID[id], baseline.fingerprint == fingerprint else {
                modifiedDisplayIDs.remove(id)
                return true
            }
            let ok = CGSetDisplayTransferByTable(
                id,
                UInt32(baseline.red.count),
                baseline.red,
                baseline.green,
                baseline.blue
            ) == .success
            if ok {
                modifiedDisplayIDs.remove(id)
            }
            return ok
        }

        guard let baseline = baselinesByDisplayID[id], baseline.fingerprint == fingerprint else {
            return false
        }

        var red = baseline.red
        var green = baseline.green
        var blue = baseline.blue

        if let imgLayer {
            let tables = DisplayImageSupport.computeTransferTables(
                baselineRed: red,
                baselineGreen: green,
                baselineBlue: blue,
                adjustment: imgLayer.adjustment,
                lutDiagonal: imgLayer.lut
            )
            if !tables.red.isEmpty {
                red = tables.red
                green = tables.green
                blue = tables.blue
            }
        }

        if let dimLayer {
            red = BrightnessSupport.scaledGammaTable(red, factor: dimLayer.factor)
            green = BrightnessSupport.scaledGammaTable(green, factor: dimLayer.factor)
            blue = BrightnessSupport.scaledGammaTable(blue, factor: dimLayer.factor)
        }

        guard !red.isEmpty else { return false }
        let status = CGSetDisplayTransferByTable(id, UInt32(red.count), red, green, blue)
        if status == .success {
            modifiedDisplayIDs.insert(id)
            return true
        }
        Self.log.error("Failed to apply composed transfer table to display \(id): \(status.rawValue)")
        return false
    }
}

/// Runtime bridge for CoreGraphics' `CGDisplayForceToGray` / `CGDisplayUsesForceToGray`
/// symbols so `.grayscale` genuinely desaturates displays (1D RGB gamma transfer
/// tables cannot cross-mix RGB channels).
private enum GrayscaleBridge {
    private typealias ForceToGrayFn = @convention(c) (Bool) -> Void
    private typealias UsesForceToGrayFn = @convention(c) () -> Bool

    private static let handle = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY)

    private static let forceToGrayFn: ForceToGrayFn? = {
        guard let handle, let sym = dlsym(handle, "CGDisplayForceToGray") else { return nil }
        return unsafeBitCast(sym, to: ForceToGrayFn.self)
    }()

    private static let usesForceToGrayFn: UsesForceToGrayFn? = {
        guard let handle, let sym = dlsym(handle, "CGDisplayUsesForceToGray") else { return nil }
        return unsafeBitCast(sym, to: UsesForceToGrayFn.self)
    }()

    static var isAvailable: Bool { forceToGrayFn != nil }

    static func usesForceToGray() -> Bool {
        usesForceToGrayFn?() ?? false
    }

    static func setForceToGray(_ enabled: Bool) {
        forceToGrayFn?(enabled)
    }
}

/// Per-display color, temperature, gamma, contrast, black point, visual filter
/// (Grayscale, Night Red, Invert, OLED Blackout) and `.cube` 3D/1D LUT engine.
/// Coordinates transfer tables with `BrightnessService` via
/// `DisplayGammaCoordinator` and restores every modified panel cleanly on reset
/// or app termination.
final class DisplayImageEngine: ObservableObject {
    static let shared = DisplayImageEngine()

    /// Hard cap for `.cube` LUT files (16 MB) before loading into memory.
    static let maxCubeLUTFileBytes: Int64 = 16 * 1024 * 1024

    struct LoadedLUTInfo: Equatable {
        let title: String
        let fileName: String
        let curve: DisplayImageSupport.CubeLUT.DiagonalCurve
    }

    @Published private(set) var adjustmentsByFingerprint: [String: DisplayStudioSupport.DisplayImageAdjustment] = [:]
    @Published private(set) var loadedLUTByFingerprint: [String: LoadedLUTInfo] = [:]

    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "dev.aleramos.vorssaint-utils-intel",
                                    category: "display-image")

    private var scheduleTimer: Timer?
    private var screenObserver: NSObjectProtocol?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var persistWorkItem: DispatchWorkItem?
    private var lutLoadGenerationByFingerprint: [String: UInt64] = [:]
    private var vorssaintEnabledForceToGray = false
    private var started = false

    private init() {
        adjustmentsByFingerprint = DisplayImageSupport.decodeImageAdjustments(
            from: UserDefaults.standard.data(forKey: DefaultsKey.displayStudioImageAdjustments)
        )
    }

    func start() {
        guard !started else { return }
        started = true
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.reapplyAllDisplays()
        }
        let wsCenter = NSWorkspace.shared.notificationCenter
        workspaceObservers = [
            wsCenter.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
                self?.reapplyAllDisplays()
            },
            wsCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                self?.reapplyAllDisplays()
            },
            wsCenter.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                self?.reapplyAllDisplays()
            },
        ]
        syncEveningScheduleTimer()
        reapplyAllDisplays()
    }

    func stop() {
        flushPendingPersistence()
        if let observer = screenObserver {
            NotificationCenter.default.removeObserver(observer)
            screenObserver = nil
        }
        let wsCenter = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            wsCenter.removeObserver(observer)
        }
        workspaceObservers.removeAll()
        scheduleTimer?.invalidate()
        scheduleTimer = nil
        restoreAllDisplays()
        started = false
    }

    func adjustment(for fingerprint: String) -> DisplayStudioSupport.DisplayImageAdjustment {
        adjustmentsByFingerprint[fingerprint] ?? .neutral
    }

    func updateAdjustment(for displayID: CGDirectDisplayID,
                          fingerprint: String,
                          mutate: (inout DisplayStudioSupport.DisplayImageAdjustment) -> Void) {
        var current = adjustment(for: fingerprint)
        mutate(&current)
        let sanitized = current.sanitized()
        if sanitized.isNeutral {
            adjustmentsByFingerprint.removeValue(forKey: fingerprint)
        } else {
            adjustmentsByFingerprint[fingerprint] = sanitized
        }
        schedulePersistAdjustments()
        applyToDisplay(displayID: displayID, fingerprint: fingerprint)
        syncGrayscaleState()
    }

    func resetDisplay(displayID: CGDirectDisplayID, fingerprint: String) {
        lutLoadGenerationByFingerprint[fingerprint, default: 0] &+= 1
        adjustmentsByFingerprint.removeValue(forKey: fingerprint)
        loadedLUTByFingerprint.removeValue(forKey: fingerprint)
        schedulePersistAdjustments()
        applyToDisplay(displayID: displayID, fingerprint: fingerprint)
        syncGrayscaleState()
    }

    func toggleBlackout(displayID: CGDirectDisplayID, fingerprint: String) {
        updateAdjustment(for: displayID, fingerprint: fingerprint) { adj in
            adj.filterMode = (adj.filterMode == .blackout) ? .none : .blackout
        }
    }

    /// Validates `.cube` file size (<= 16 MB) and parses off the main thread
    /// before applying the resulting diagonal curve on `@MainActor`.
    @discardableResult
    func loadCubeLUT(from url: URL,
                     for displayID: CGDirectDisplayID,
                     fingerprint: String,
                     completion: ((Bool) -> Void)? = nil) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
              values.isRegularFile != false,
              let size = values.fileSize,
              size > 0,
              Int64(size) <= Self.maxCubeLUTFileBytes else {
            Self.log.error("Rejected .cube LUT file exceeding 16 MB or unreadable: \(url.lastPathComponent, privacy: .public)")
            completion?(false)
            return false
        }

        let generation = (lutLoadGenerationByFingerprint[fingerprint] ?? 0) &+ 1
        lutLoadGenerationByFingerprint[fingerprint] = generation
        let fallbackTitle = url.deletingPathExtension().lastPathComponent
        let fileName = url.lastPathComponent

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let data = try? Data(contentsOf: url, options: [.mappedIfSafe]),
                  Int64(data.count) <= Self.maxCubeLUTFileBytes,
                  let text = String(data: data, encoding: .utf8),
                  let parsed = DisplayImageSupport.CubeLUT.parse(text: text, fallbackTitle: fallbackTitle) else {
                DispatchQueue.main.async { completion?(false) }
                return
            }
            let info = LoadedLUTInfo(
                title: parsed.title,
                fileName: fileName,
                curve: parsed.diagonalCurve
            )
            DispatchQueue.main.async {
                guard let self, self.lutLoadGenerationByFingerprint[fingerprint] == generation else {
                    completion?(false)
                    return
                }
                self.loadedLUTByFingerprint[fingerprint] = info
                self.applyToDisplay(displayID: displayID, fingerprint: fingerprint)
                completion?(true)
            }
        }
        return true
    }

    func clearLUT(for displayID: CGDirectDisplayID, fingerprint: String) {
        lutLoadGenerationByFingerprint[fingerprint, default: 0] &+= 1
        loadedLUTByFingerprint.removeValue(forKey: fingerprint)
        applyToDisplay(displayID: displayID, fingerprint: fingerprint)
    }

    func syncEveningScheduleTimer() {
        let enabled = UserDefaults.standard.bool(forKey: DefaultsKey.displayStudioNightScheduleEnabled)
        if enabled {
            if scheduleTimer == nil {
                let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
                    self?.reapplyAllDisplays()
                }
                timer.tolerance = 10
                RunLoop.main.add(timer, forMode: .common)
                scheduleTimer = timer
            }
            reapplyAllDisplays()
        } else {
            scheduleTimer?.invalidate()
            scheduleTimer = nil
            reapplyAllDisplays()
        }
    }

    func reapplyAllDisplays() {
        let onlineIDs = DisplayModeEngine.onlineDisplayIDs()
        DisplayGammaCoordinator.shared.pruneDisconnectedDisplays(onlineIDs: Set(onlineIDs))
        for id in onlineIDs {
            let fp = DisplayModeEngine.fingerprint(for: id)
            applyToDisplay(displayID: id, fingerprint: fp)
        }
        syncGrayscaleState(onlineIDs: onlineIDs)
    }

    func restoreAllDisplays() {
        DisplayGammaCoordinator.shared.clearAllImageAdjustments()
        if vorssaintEnabledForceToGray {
            GrayscaleBridge.setForceToGray(false)
            vorssaintEnabledForceToGray = false
        }
    }

    /// Completely clears ALL persisted color/gamma/contrast/warmth/blackout/LUT
    /// adjustments, turns off Night Shift & Solar Schedule, clears software dimming,
    /// disables grayscale, and restores native macOS ColorSync hardware tables.
    func resetAllToDefaults() {
        persistWorkItem?.cancel()
        persistWorkItem = nil
        for key in lutLoadGenerationByFingerprint.keys {
            lutLoadGenerationByFingerprint[key, default: 0] &+= 1
        }
        adjustmentsByFingerprint.removeAll()
        loadedLUTByFingerprint.removeAll()
        persistAdjustmentsNow()

        UserDefaults.standard.set(false, forKey: DefaultsKey.displayStudioNightScheduleEnabled)
        UserDefaults.standard.set(false, forKey: DefaultsKey.displayStudioNightUseSolarSchedule)
        scheduleTimer?.invalidate()
        scheduleTimer = nil

        DisplayGammaCoordinator.shared.clearAllImageAdjustments()
        DisplayGammaCoordinator.shared.restoreAllSoftwareDim()
        if GrayscaleBridge.isAvailable && (vorssaintEnabledForceToGray || GrayscaleBridge.usesForceToGray()) {
            GrayscaleBridge.setForceToGray(false)
        }
        vorssaintEnabledForceToGray = false
        CGDisplayRestoreColorSyncSettings()
        DisplayGammaCoordinator.shared.handleColorSyncSettingsRestored()
    }

    // MARK: - CoreGraphics Transfer Table & Grayscale Coordination

    private func effectiveAdjustment(for fingerprint: String) -> DisplayStudioSupport.DisplayImageAdjustment {
        var effective = adjustment(for: fingerprint)
        if UserDefaults.standard.bool(forKey: DefaultsKey.displayStudioNightScheduleEnabled) {
            let useSolar = UserDefaults.standard.bool(forKey: DefaultsKey.displayStudioNightUseSolarSchedule)
            let nightKelvin = UserDefaults.standard.double(forKey: DefaultsKey.displayStudioNightKelvin)
            let clampedNight = nightKelvin >= 2700 ? nightKelvin : 3800
            let isNightActive: Bool
            if useSolar {
                isNightActive = DisplayImageSupport.isSolarNightActive()
            } else {
                let hour = Calendar.current.component(.hour, from: Date())
                let startHour = UserDefaults.standard.integer(forKey: DefaultsKey.displayStudioNightStartHour)
                let endHour = UserDefaults.standard.integer(forKey: DefaultsKey.displayStudioNightEndHour)
                isNightActive = DisplayImageSupport.isEveningScheduleActive(hour: hour, startHour: startHour, endHour: endHour)
            }
            if isNightActive {
                effective.colorTemperatureKelvin = min(effective.colorTemperatureKelvin, clampedNight)
            }
        }
        return effective.sanitized()
    }

    private func applyToDisplay(displayID id: CGDirectDisplayID, fingerprint: String) {
        let effective = effectiveAdjustment(for: fingerprint)
        let lut = loadedLUTByFingerprint[fingerprint]?.curve
        _ = DisplayGammaCoordinator.shared.setImageAdjustment(
            for: id,
            fingerprint: fingerprint,
            adjustment: effective,
            lut: lut
        )
    }

    private func syncGrayscaleState(onlineIDs: [CGDirectDisplayID]? = nil) {
        let ids = onlineIDs ?? DisplayModeEngine.onlineDisplayIDs()
        let wantsGrayscale = ids.contains { id in
            let fp = DisplayModeEngine.fingerprint(for: id)
            return effectiveAdjustment(for: fp).filterMode == .grayscale
        }
        if wantsGrayscale {
            if !vorssaintEnabledForceToGray, GrayscaleBridge.isAvailable, !GrayscaleBridge.usesForceToGray() {
                GrayscaleBridge.setForceToGray(true)
                vorssaintEnabledForceToGray = true
            }
        } else if vorssaintEnabledForceToGray {
            GrayscaleBridge.setForceToGray(false)
            vorssaintEnabledForceToGray = false
        }
    }

    // MARK: - Debounced Persistence (250ms, flushed in stop())

    private func schedulePersistAdjustments() {
        persistWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.persistAdjustmentsNow()
        }
        persistWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    private func flushPendingPersistence() {
        if let work = persistWorkItem {
            work.cancel()
            persistWorkItem = nil
            persistAdjustmentsNow()
        }
    }

    private func persistAdjustmentsNow() {
        persistWorkItem = nil
        if let encoded = DisplayImageSupport.encodeImageAdjustments(adjustmentsByFingerprint) {
            UserDefaults.standard.set(encoded, forKey: DefaultsKey.displayStudioImageAdjustments)
        }
    }
}
