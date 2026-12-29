// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreGraphics
import Foundation
import OSLog

/// Central coordinator for Display Studio: unified Intel IOI2C + Apple Silicon
/// IOAVService VCP controls, HiDPI resolution switching with 15-second safety
/// revert, refresh-rate/rotation/primary/mirror management, native EDID/HiDPI
/// override installation and automatic display profiles.
final class DisplayStudioService: ObservableObject {
    static let shared = DisplayStudioService()

    struct DDCState: Equatable {
        var isSupported: Bool = false
        var isIntelI2C: Bool = false
        var contrast: Double?
        var contrastMaximum: UInt16 = 100
        var colorPreset: UInt16?
        var redGain: Double?
        var redMaximum: UInt16 = 100
        var greenGain: Double?
        var greenMaximum: UInt16 = 100
        var blueGain: Double?
        var blueMaximum: UInt16 = 100
        var inputSource: UInt16?
    }

    struct ManagedDisplay: Identifiable, Equatable {
        let info: DisplayModeEngine.LiveDisplayInfo
        var ddc: DDCState

        var id: CGDirectDisplayID { info.id }
    }

    struct PendingModeConfirmation: Equatable {
        let displayID: CGDirectDisplayID
        let displayName: String
        let previousMode: DisplayStudioSupport.ModeDescriptor
        let appliedMode: DisplayStudioSupport.ModeDescriptor
        var secondsRemaining: Int
    }

    struct DisconnectedDisplayRecord: Identifiable, Equatable, Codable {
        let id: CGDirectDisplayID
        let fingerprint: String
        let name: String
        let isBuiltIn: Bool
    }

    enum ArrangementPreset {
        case sideBySideLeftToRight
        case stackedTopToBottom
        case mirrorAllToMain
        case extendAll
    }

    private struct DeferredProfileDDC {
        var contrast: Double?
        var inputSource: UInt16?
    }

    private static let softDisconnectedDefaultsKey = "displayStudioSoftDisconnectedDisplays"

    @Published private(set) var displays: [ManagedDisplay] = []
    @Published private(set) var disconnectedDisplays: [DisconnectedDisplayRecord] = []
    @Published private(set) var installedICCProfiles: [DisplayColorProfileEngine.ICCProfileInfo] = []
    @Published private(set) var profiles: [DisplayStudioSupport.DisplayProfile] = []
    @Published private(set) var inputAliases: [String: String] = [:]
    @Published private(set) var pendingModeConfirmation: PendingModeConfirmation?
    @Published private(set) var isProbingDDC = false
    @Published private(set) var overrideOperationInProgress: CGDirectDisplayID?
    @Published private(set) var overrideStatusByDisplayID: [CGDirectDisplayID: String] = [:]
    @Published private(set) var lastStatusMessage: String?
    @Published private(set) var lastAppliedProfileName: String?

    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "dev.aleramos.vorssaint-utils-intel",
                                    category: "display-studio")

    private let ddcQueue = DispatchQueue(label: "dev.aleramos.vorssaint-utils-intel.display-studio-ddc",
                                         qos: .userInitiated)
    private let endpointLock = NSLock()
    private var endpointsByDisplayID: [CGDirectDisplayID: DDCTransport.Endpoint] = [:]
    private var cachedDDCByDisplayID: [CGDirectDisplayID: DDCState] = [:]
    private var ddcEditGenerationByKey: [String: UInt64] = [:]
    private var ddcProbeGeneration: UInt64 = 0
    private var pendingProfileDDCApplies: [CGDirectDisplayID: DeferredProfileDDC] = [:]
    private var debouncedSliderWork: [String: DispatchWorkItem] = [:]
    private var isLoadingICCProfiles = false
    private var screenObserver: NSObjectProtocol?
    private var revertTimer: Timer?
    private var lastAutoAppliedTopology: String?
    private var initialBaselineModeByFingerprint: [String: DisplayStudioSupport.ModeDescriptor] = [:]
    private var started = false

    /// Hook populated by Phase 2 (`VirtualDisplayManager`) so virtual displays
    /// are tagged cleanly in snapshots without tight coupling.
    var virtualDisplayIDsProvider: () -> Set<CGDirectDisplayID> = { [] }

    private init() {
        loadPersistedState()
    }

    // MARK: - Lifecycle

    func start() {
        guard !started else { return }
        started = true
        recoverCrashDisconnectedDisplays()
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleScreenParametersChanged()
        }
        VirtualDisplayManager.shared.connectStartupDisplays()
        DisplayImageEngine.shared.start()
        refresh(probeDDC: false)
    }

    func stop() {
        if let observer = screenObserver {
            NotificationCenter.default.removeObserver(observer)
            screenObserver = nil
        }
        revertTimer?.invalidate()
        revertTimer = nil
        pendingModeConfirmation = nil
        DisplayModeConfirmHUD.dismiss()
        for work in debouncedSliderWork.values { work.cancel() }
        debouncedSliderWork.removeAll()
        pendingProfileDDCApplies.removeAll()
        endpointLock.withLock {
            ddcProbeGeneration &+= 1
            endpointsByDisplayID.removeAll()
            cachedDDCByDisplayID.removeAll()
            ddcEditGenerationByKey.removeAll()
        }
        DisplayPiPService.shared.stopAll()
        DisplayImageEngine.shared.stop()
        VirtualDisplayManager.shared.disconnectAll()
        // Never strand a soft-disconnected display when the app quits.
        for record in disconnectedDisplays {
            _ = DisplayModeEngine.setDisplayEnabled(true, displayID: record.id)
        }
        disconnectedDisplays.removeAll()
        persistDisconnectedDisplays()
        started = false
    }

    func syncWithPreferences() {
        if AppFeature.displayStudio.isAvailable {
            start()
        } else {
            stop()
        }
    }

    // MARK: - Refresh & DDC Probing

    func refresh(probeDDC: Bool = true) {
        let virtualIDs = virtualDisplayIDsProvider()
        let liveInfos = DisplayModeEngine.snapshotAllDisplays(virtualDisplayIDs: virtualIDs)
        let currentDDC = endpointLock.withLock { cachedDDCByDisplayID }
        displays = liveInfos.map { info in
            if !info.isVirtual, !info.isMirrored, let mode = info.currentMode,
               initialBaselineModeByFingerprint[info.fingerprint] == nil {
                initialBaselineModeByFingerprint[info.fingerprint] = mode
            }
            return ManagedDisplay(info: info, ddc: currentDDC[info.id] ?? DDCState())
        }
        let onlineIDs = Set(liveInfos.map(\.id))
        let prevCount = disconnectedDisplays.count
        disconnectedDisplays.removeAll { onlineIDs.contains($0.id) }
        if disconnectedDisplays.count != prevCount {
            persistDisconnectedDisplays()
        }
        if installedICCProfiles.isEmpty && !isLoadingICCProfiles {
            isLoadingICCProfiles = true
            DisplayColorProfileEngine.loadInstalledDisplayProfiles { [weak self] profiles in
                guard let self else { return }
                self.isLoadingICCProfiles = false
                self.installedICCProfiles = profiles
            }
        }
        if probeDDC {
            probeExternalDDC(for: liveInfos)
        }
    }

    private func handleScreenParametersChanged() {
        refresh(probeDDC: true)
        let signature = currentTopologySignature()
        guard !signature.isEmpty, signature != lastAutoAppliedTopology else { return }
        // Update on EVERY topology change (even when no profile matches) so
        // undocking and re-docking into a matching topology re-triggers auto-apply.
        lastAutoAppliedTopology = signature
        guard UserDefaults.standard.bool(forKey: DefaultsKey.displayStudioAutoProfileEnabled) else { return }
        if let match = DisplayStudioSupport.matchingAutoProfile(in: profiles, forTopology: signature) {
            Self.log.log("Auto-applying display profile \(match.name, privacy: .public) for topology \(signature, privacy: .public)")
            applyProfile(match)
        }
    }

    private func probeExternalDDC(for infos: [DisplayModeEngine.LiveDisplayInfo]) {
        let externals = infos.filter { !$0.isBuiltIn && !$0.isVirtual }
        guard !externals.isEmpty else {
            endpointLock.withLock {
                ddcProbeGeneration &+= 1
                endpointsByDisplayID.removeAll()
                cachedDDCByDisplayID.removeAll()
            }
            isProbingDDC = false
            return
        }

        let (generation, editSnapshot): (UInt64, [String: UInt64]) = endpointLock.withLock {
            ddcProbeGeneration &+= 1
            return (ddcProbeGeneration, ddcEditGenerationByKey)
        }
        isProbingDDC = true
        let identityRows: [(index: Int, id: CGDirectDisplayID, identity: BrightnessSupport.DisplayIdentity)] =
            externals.enumerated().map { idx, info in
                (idx, info.id, Self.displayIdentity(for: info))
            }

        ddcQueue.async { [weak self] in
            guard let self else { return }
            let endpoints = DDCTransport.discoverAllExternalEndpoints()
            let displayArgs = identityRows.map { (index: $0.index, identity: $0.identity) }
            let candidates = Set(identityRows.map(\.index))
            let assignment = BrightnessSupport.brightnessServices(
                displays: displayArgs,
                candidates: candidates,
                services: endpoints.map(\.identity)
            )

            var resolvedEndpoints: [CGDirectDisplayID: DDCTransport.Endpoint] = [:]
            var resolvedStates: [CGDirectDisplayID: DDCState] = [:]

            for row in identityRows {
                guard self.endpointLock.withLock({ self.ddcProbeGeneration == generation }) else { return }
                guard let ordinal = assignment[row.index],
                      let endpoint = endpoints.first(where: { $0.identity.ordinal == ordinal }) else {
                    continue
                }
                var state = DDCState(isSupported: false, isIntelI2C: endpoint.isIntelI2C)
                var anySucceeded = false
                if let contrast = DDCTransport.readVCP(.contrast, displayID: row.id, endpoint: endpoint, attempts: 2) {
                    state.contrast = contrast.normalized
                    state.contrastMaximum = BrightnessSupport.sanitizedMaximum(contrast.maximum)
                    anySucceeded = true
                }
                if let input = DDCTransport.readVCP(.inputSource, displayID: row.id, endpoint: endpoint, attempts: 2) {
                    state.inputSource = input.current & 0xFF
                    anySucceeded = true
                }
                if let preset = DDCTransport.readVCP(.colorPreset, displayID: row.id, endpoint: endpoint, attempts: 1) {
                    state.colorPreset = preset.current & 0xFF
                    anySucceeded = true
                }
                if let r = DDCTransport.readVCP(.redGain, displayID: row.id, endpoint: endpoint, attempts: 1) {
                    state.redGain = r.normalized
                    state.redMaximum = BrightnessSupport.sanitizedMaximum(r.maximum)
                    anySucceeded = true
                }
                if let g = DDCTransport.readVCP(.greenGain, displayID: row.id, endpoint: endpoint, attempts: 1) {
                    state.greenGain = g.normalized
                    state.greenMaximum = BrightnessSupport.sanitizedMaximum(g.maximum)
                    anySucceeded = true
                }
                if let b = DDCTransport.readVCP(.blueGain, displayID: row.id, endpoint: endpoint, attempts: 1) {
                    state.blueGain = b.normalized
                    state.blueMaximum = BrightnessSupport.sanitizedMaximum(b.maximum)
                    anySucceeded = true
                }
                if anySucceeded {
                    state.isSupported = true
                    resolvedEndpoints[row.id] = endpoint
                }
                resolvedStates[row.id] = state
            }

            let mergedStates: [CGDirectDisplayID: DDCState]? = self.endpointLock.withLock {
                guard self.ddcProbeGeneration == generation else { return nil }
                self.endpointsByDisplayID = resolvedEndpoints
                var finalStates: [CGDirectDisplayID: DDCState] = [:]
                for (id, probed) in resolvedStates {
                    var merged = probed
                    let current = self.cachedDDCByDisplayID[id]
                    if let current {
                        // Preserve any user edit that happened while this probe was in flight.
                        if self.ddcEditGenerationByKey["contrast-\(id)"] != editSnapshot["contrast-\(id)"] {
                            merged.contrast = current.contrast
                        }
                        if self.ddcEditGenerationByKey["input-\(id)"] != editSnapshot["input-\(id)"] {
                            merged.inputSource = current.inputSource
                        }
                        if self.ddcEditGenerationByKey["preset-\(id)"] != editSnapshot["preset-\(id)"] {
                            merged.colorPreset = current.colorPreset
                        }
                        if self.ddcEditGenerationByKey["r-\(id)"] != editSnapshot["r-\(id)"] {
                            merged.redGain = current.redGain
                        }
                        if self.ddcEditGenerationByKey["g-\(id)"] != editSnapshot["g-\(id)"] {
                            merged.greenGain = current.greenGain
                        }
                        if self.ddcEditGenerationByKey["b-\(id)"] != editSnapshot["b-\(id)"] {
                            merged.blueGain = current.blueGain
                        }
                    }
                    finalStates[id] = merged
                }
                self.cachedDDCByDisplayID = finalStates
                return finalStates
            }

            guard let mergedStates else { return }

            DispatchQueue.main.async {
                guard self.endpointLock.withLock({ self.ddcProbeGeneration == generation }) else { return }
                self.isProbingDDC = false
                for idx in self.displays.indices {
                    let id = self.displays[idx].id
                    if let ddc = mergedStates[id] {
                        self.displays[idx].ddc = ddc
                    } else {
                        self.displays[idx].ddc = DDCState()
                    }
                }
                self.flushDeferredProfileDDCApplies()
            }
        }
    }

    private func flushDeferredProfileDDCApplies() {
        guard !pendingProfileDDCApplies.isEmpty else { return }
        let queued = pendingProfileDDCApplies
        pendingProfileDDCApplies.removeAll()
        for (displayID, deferred) in queued {
            guard let live = displays.first(where: { $0.id == displayID }), live.ddc.isSupported else {
                continue
            }
            if let contrast = deferred.contrast {
                setContrast(contrast, for: displayID)
            }
            if let input = deferred.inputSource {
                setInputSource(input, for: displayID)
            }
        }
    }

    private static func displayIdentity(for info: DisplayModeEngine.LiveDisplayInfo) -> BrightnessSupport.DisplayIdentity {
        var identity = BrightnessSupport.DisplayIdentity()
        if let create = BrightnessBridge.createInfoDictionary,
           let dict = create(info.id)?.takeRetainedValue() as NSDictionary? {
            identity.vendorID = (dict[kDisplayVendorID] as? NSNumber)?.int64Value
            identity.productID = (dict[kDisplayProductID] as? NSNumber)?.int64Value
            identity.weekOfManufacture = (dict[kDisplayWeekOfManufacture] as? NSNumber)?.int64Value
            identity.yearOfManufacture = (dict[kDisplayYearOfManufacture] as? NSNumber)?.int64Value
            identity.horizontalImageSize = (dict[kDisplayHorizontalImageSize] as? NSNumber)?.int64Value
            identity.verticalImageSize = (dict[kDisplayVerticalImageSize] as? NSNumber)?.int64Value
            identity.ioDisplayLocation = dict[kIODisplayLocationKey] as? String
            identity.serialNumber = (dict[kDisplaySerialNumber] as? NSNumber)?.int64Value
            if let names = dict["DisplayProductName"] as? [String: String] {
                identity.productName = names["en_US"] ?? names.first?.value
            }
        } else {
            identity.vendorID = Int64(info.vendorID)
            identity.productID = Int64(info.productID)
            identity.productName = info.name
        }
        return identity
    }

    // MARK: - DDC VCP Controls

    func setContrast(_ normalized: Double, for displayID: CGDirectDisplayID) {
        let clamped = min(max(normalized, 0), 1)
        updateLocalDDC(for: displayID, editKey: "contrast-\(displayID)") { $0.contrast = clamped }
        scheduleDebouncedVCP(key: "contrast-\(displayID)", displayID: displayID, code: .contrast) { state in
            BrightnessSupport.deviceValue(for: clamped, maximum: state.contrastMaximum)
        }
    }

    func setRGBGain(red: Double? = nil, green: Double? = nil, blue: Double? = nil,
                    for displayID: CGDirectDisplayID) {
        if let red {
            let clamped = min(max(red, 0), 1)
            updateLocalDDC(for: displayID, editKey: "r-\(displayID)") { $0.redGain = clamped }
            scheduleDebouncedVCP(key: "r-\(displayID)", displayID: displayID, code: .redGain) { state in
                BrightnessSupport.deviceValue(for: clamped, maximum: state.redMaximum)
            }
        }
        if let green {
            let clamped = min(max(green, 0), 1)
            updateLocalDDC(for: displayID, editKey: "g-\(displayID)") { $0.greenGain = clamped }
            scheduleDebouncedVCP(key: "g-\(displayID)", displayID: displayID, code: .greenGain) { state in
                BrightnessSupport.deviceValue(for: clamped, maximum: state.greenMaximum)
            }
        }
        if let blue {
            let clamped = min(max(blue, 0), 1)
            updateLocalDDC(for: displayID, editKey: "b-\(displayID)") { $0.blueGain = clamped }
            scheduleDebouncedVCP(key: "b-\(displayID)", displayID: displayID, code: .blueGain) { state in
                BrightnessSupport.deviceValue(for: clamped, maximum: state.blueMaximum)
            }
        }
    }

    func setColorPreset(_ preset: DisplayStudioSupport.ColorPreset, for displayID: CGDirectDisplayID) {
        updateLocalDDC(for: displayID, editKey: "preset-\(displayID)") { $0.colorPreset = preset.rawValue }
        writeImmediateVCP(.colorPreset, value: preset.rawValue, for: displayID)
    }

    func setInputSource(_ input: UInt16, for displayID: CGDirectDisplayID) {
        updateLocalDDC(for: displayID, editKey: "input-\(displayID)") { $0.inputSource = input }
        writeImmediateVCP(.inputSource, value: input, for: displayID)
    }

    func setPowerMode(_ mode: DisplayStudioSupport.PowerMode, for displayID: CGDirectDisplayID) {
        writeImmediateVCP(.powerMode, value: mode.rawValue, for: displayID)
    }

    private func updateLocalDDC(for displayID: CGDirectDisplayID,
                                editKey: String? = nil,
                                mutate: (inout DDCState) -> Void) {
        if let index = displays.firstIndex(where: { $0.id == displayID }) {
            mutate(&displays[index].ddc)
        }
        endpointLock.withLock {
            if let editKey {
                ddcEditGenerationByKey[editKey, default: 0] &+= 1
            }
            var state = cachedDDCByDisplayID[displayID] ?? DDCState()
            mutate(&state)
            cachedDDCByDisplayID[displayID] = state
        }
    }

    private func scheduleDebouncedVCP(key: String,
                                      displayID: CGDirectDisplayID,
                                      code: DisplayStudioSupport.VCPCode,
                                      valueProvider: @escaping (DDCState) -> UInt16) {
        debouncedSliderWork[key]?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let pair: (DDCTransport.Endpoint, DDCState)? = self.endpointLock.withLock {
                guard let endpoint = self.endpointsByDisplayID[displayID] else { return nil }
                return (endpoint, self.cachedDDCByDisplayID[displayID] ?? DDCState())
            }
            guard let (endpoint, state) = pair else { return }
            let raw = valueProvider(state)
            _ = DDCTransport.writeVCP(code, value: raw, displayID: displayID, endpoint: endpoint)
        }
        debouncedSliderWork[key] = work
        ddcQueue.asyncAfter(deadline: .now() + 0.08, execute: work)
    }

    private func writeImmediateVCP(_ code: DisplayStudioSupport.VCPCode,
                                   value: UInt16,
                                   for displayID: CGDirectDisplayID) {
        ddcQueue.async { [weak self] in
            guard let self else { return }
            let endpoint = self.endpointLock.withLock { self.endpointsByDisplayID[displayID] }
            guard let endpoint else { return }
            _ = DDCTransport.writeVCP(code, value: value, displayID: displayID, endpoint: endpoint)
        }
    }

    // MARK: - Mode Switching with 15-Second Safety Revert

    func applyMode(_ mode: DisplayStudioSupport.ModeDescriptor,
                   to displayID: CGDirectDisplayID,
                   requireConfirmation: Bool = true) {
        let displayName = displays.first(where: { $0.id == displayID })?.info.name ?? "Display"
        // Preserve the original confirmed mode if the user changes modes again
        // while a 15-second revert countdown is already pending for this display.
        let existingOriginalPrevious: DisplayStudioSupport.ModeDescriptor? =
            (pendingModeConfirmation?.displayID == displayID) ? pendingModeConfirmation?.previousMode : nil

        guard let immediatePrevious = DisplayModeEngine.applyMode(mode, to: displayID) else { return }
        refresh(probeDDC: false)
        guard requireConfirmation else { return }

        let baselinePrevious = existingOriginalPrevious ?? immediatePrevious
        if baselinePrevious == mode {
            confirmPendingMode()
            return
        }

        revertTimer?.invalidate()
        let initialPending = PendingModeConfirmation(
            displayID: displayID,
            displayName: displayName,
            previousMode: baselinePrevious,
            appliedMode: mode,
            secondsRemaining: 15
        )
        pendingModeConfirmation = initialPending
        DisplayModeConfirmHUD.show(
            initialPending,
            onKeep: { [weak self] in self?.confirmPendingMode() },
            onRevert: { [weak self] in self?.revertPendingMode() }
        )
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            guard var pending = self.pendingModeConfirmation else {
                timer.invalidate()
                DisplayModeConfirmHUD.dismiss()
                return
            }
            if pending.secondsRemaining <= 1 {
                timer.invalidate()
                self.revertPendingMode()
            } else {
                pending.secondsRemaining -= 1
                self.pendingModeConfirmation = pending
                DisplayModeConfirmHUD.show(
                    pending,
                    onKeep: { [weak self] in self?.confirmPendingMode() },
                    onRevert: { [weak self] in self?.revertPendingMode() }
                )
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        revertTimer = timer
    }

    func confirmPendingMode() {
        revertTimer?.invalidate()
        revertTimer = nil
        pendingModeConfirmation = nil
        DisplayModeConfirmHUD.dismiss()
    }

    func revertPendingMode() {
        revertTimer?.invalidate()
        revertTimer = nil
        DisplayModeConfirmHUD.dismiss()
        guard let pending = pendingModeConfirmation else { return }
        pendingModeConfirmation = nil
        _ = DisplayModeEngine.applyMode(pending.previousMode, to: pending.displayID)
        refresh(probeDDC: false)
    }

    // MARK: - Primary, Mirroring, Rotation & Native EDID Overrides

    func setPrimaryDisplay(_ displayID: CGDirectDisplayID) {
        if DisplayModeEngine.setPrimaryDisplay(displayID) {
            refresh(probeDDC: false)
        }
    }

    func setMirroring(displayID: CGDirectDisplayID, mirrorOf sourceID: CGDirectDisplayID?) {
        if DisplayModeEngine.setMirroring(displayID: displayID, mirrorOf: sourceID) {
            refresh(probeDDC: false)
        }
    }

    func setRotation(_ rotation: DisplayStudioSupport.Rotation, for displayID: CGDirectDisplayID) {
        if DisplayModeEngine.setRotation(rotation, for: displayID) {
            refresh(probeDDC: false)
        }
    }

    // MARK: - Soft Disconnect / Reconnect & Visual Arrangement

    func softDisconnectDisplay(_ displayID: CGDirectDisplayID) {
        guard displays.count > 1,
              let display = displays.first(where: { $0.id == displayID }),
              !display.info.isVirtual else { return }
        if DisplayModeEngine.setDisplayEnabled(false, displayID: displayID) {
            let record = DisconnectedDisplayRecord(
                id: display.id,
                fingerprint: display.info.fingerprint,
                name: display.info.name,
                isBuiltIn: display.info.isBuiltIn
            )
            if !disconnectedDisplays.contains(where: { $0.id == displayID }) {
                disconnectedDisplays.append(record)
                persistDisconnectedDisplays()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.refresh(probeDDC: false)
            }
        }
    }

    func reconnectDisplay(_ displayID: CGDirectDisplayID) {
        if DisplayModeEngine.setDisplayEnabled(true, displayID: displayID) {
            disconnectedDisplays.removeAll { $0.id == displayID }
            persistDisconnectedDisplays()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.refresh(probeDDC: true)
            }
        }
    }

    func setDisplayOrigin(displayID: CGDirectDisplayID, x: Int32, y: Int32) {
        if DisplayModeEngine.applyOrigins([(displayID, x, y)]) {
            refresh(probeDDC: false)
        }
    }

    func applyArrangement(_ preset: ArrangementPreset) {
        guard displays.count >= 2 else { return }
        let ordered = displays.sorted { lhs, rhs in
            if lhs.info.isMain != rhs.info.isMain { return lhs.info.isMain }
            return lhs.info.originX < rhs.info.originX
        }
        switch preset {
        case .sideBySideLeftToRight:
            // Un-mirror first, then re-read each display's live bounds so widths
            // reflect their restored extended resolutions instead of stale mirror bounds.
            for d in ordered where d.info.isMirrored {
                _ = DisplayModeEngine.setMirroring(displayID: d.id, mirrorOf: nil)
            }
            var cursorX: Int32 = 0
            var origins: [(CGDirectDisplayID, Int32, Int32)] = []
            for d in ordered {
                let liveBounds = CGDisplayBounds(d.id)
                let width = Int32(liveBounds.width > 0 ? liveBounds.width.rounded() : Double(d.info.currentMode?.width ?? 1920))
                origins.append((d.id, cursorX, 0))
                cursorX += width
            }
            _ = DisplayModeEngine.applyOrigins(origins)
        case .stackedTopToBottom:
            for d in ordered where d.info.isMirrored {
                _ = DisplayModeEngine.setMirroring(displayID: d.id, mirrorOf: nil)
            }
            var cursorY: Int32 = 0
            var origins: [(CGDirectDisplayID, Int32, Int32)] = []
            for d in ordered {
                let liveBounds = CGDisplayBounds(d.id)
                let height = Int32(liveBounds.height > 0 ? liveBounds.height.rounded() : Double(d.info.currentMode?.height ?? 1080))
                origins.append((d.id, 0, cursorY))
                cursorY += height
            }
            _ = DisplayModeEngine.applyOrigins(origins)
        case .mirrorAllToMain:
            guard let main = ordered.first else { return }
            for d in ordered.dropFirst() {
                _ = DisplayModeEngine.setMirroring(displayID: d.id, mirrorOf: main.id)
            }
        case .extendAll:
            for d in ordered where d.info.isMirrored {
                _ = DisplayModeEngine.setMirroring(displayID: d.id, mirrorOf: nil)
            }
        }
        refresh(probeDDC: false)
    }

    // MARK: - Complete Revert & Panic Restore to Native macOS Defaults

    /// Reverts a single monitor back to native macOS defaults: tears down any
    /// Instant HiDPI virtual mirror, unmirrors, restores 0° rotation, restores
    /// macOS factory default resolution, resets ICC profile and clears all
    /// color/gamma/LUT/blackout adjustments.
    func resetDisplayToMacOSDefaults(_ displayID: CGDirectDisplayID) {
        if pendingModeConfirmation?.displayID == displayID {
            confirmPendingMode()
        }

        if let activeVirtual = VirtualDisplayManager.shared.activeDisplays.first(where: { $0.displayID == displayID }) {
            VirtualDisplayManager.shared.disconnect(id: activeVirtual.id, removeSavedSpec: true)
            return
        }

        let liveInfo = displays.first(where: { $0.id == displayID })?.info
        let fp = liveInfo?.fingerprint ?? DisplayModeEngine.fingerprint(for: displayID)

        if let info = liveInfo,
           VirtualDisplayManager.shared.activeVirtualMirroring(physicalDisplayID: displayID) != nil
           || VirtualDisplayManager.shared.hasPersistentInstantHiDPI(fingerprint: fp) {
            VirtualDisplayManager.shared.toggleInstantHiDPI(for: info)
        }

        // Unmirror this display and anything mirroring it.
        _ = DisplayModeEngine.setMirroring(displayID: displayID, mirrorOf: nil)
        for other in DisplayModeEngine.onlineDisplayIDs() where CGDisplayMirrorsDisplay(other) == displayID {
            _ = DisplayModeEngine.setMirroring(displayID: other, mirrorOf: nil)
        }

        // Reset color, LUT, blackout, software dimming and ICC profile.
        DisplayImageEngine.shared.resetDisplay(displayID: displayID, fingerprint: fp)
        _ = DisplayGammaCoordinator.shared.setSoftwareDim(for: displayID, fingerprint: fp, value: 1.0)
        _ = DisplayColorProfileEngine.resetToDefaultProfile(for: displayID)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, CGDisplayIsOnline(displayID) != 0 else { return }
            _ = DisplayModeEngine.setRotation(.deg0, for: displayID)
            if let defaultMode = DisplayModeEngine.nativeDefaultMode(for: displayID)
                ?? self.initialBaselineModeByFingerprint[fp] {
                _ = DisplayModeEngine.applyMode(defaultMode, to: displayID)
            }
            CGDisplayRestoreColorSyncSettings()
            self.lastStatusMessage = "reset-display-done"
            self.refresh(probeDDC: false)
        }
    }

    /// Master 1-click panic restore: destroys ALL virtual displays & Instant HiDPI
    /// auto-reconnect rules, stops PiP, reconnects any soft-disconnected displays,
    /// unmirrors EVERY monitor, resets rotation to 0°, restores macOS factory
    /// default resolutions & clean side-by-side arrangement, resets all Color/Gamma/
    /// LUT/Blackout/Night Shift/Solar/ICC settings, and turns off brightness sync.
    func resetAllDisplaysToMacOSDefaults() {
        confirmPendingMode()
        DisplayPiPService.shared.stopAll()
        VirtualDisplayManager.shared.disconnectAll(clearSavedSpecs: true)

        for record in disconnectedDisplays {
            _ = DisplayModeEngine.setDisplayEnabled(true, displayID: record.id)
        }
        disconnectedDisplays.removeAll()
        persistDisconnectedDisplays()

        _ = DisplayModeEngine.unmirrorAllDisplays()
        DisplayImageEngine.shared.resetAllToDefaults()

        UserDefaults.standard.set(false, forKey: DefaultsKey.brightnessSyncAcrossDisplays)
        UserDefaults.standard.set(false, forKey: DefaultsKey.extraBrightnessExternalEnabled)
        lastAppliedProfileName = nil

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self else { return }
            _ = DisplayModeEngine.unmirrorAllDisplays()
            let physicalIDs = DisplayModeEngine.onlineDisplayIDs()
            for id in physicalIDs {
                _ = DisplayModeEngine.setRotation(.deg0, for: id)
                if let defaultMode = DisplayModeEngine.nativeDefaultMode(for: id) {
                    _ = DisplayModeEngine.applyMode(defaultMode, to: id)
                }
                _ = DisplayColorProfileEngine.resetToDefaultProfile(for: id)
            }

            // Make built-in display primary if present, then arrange side-by-side cleanly.
            if let builtIn = physicalIDs.first(where: { CGDisplayIsBuiltin($0) != 0 }) {
                _ = DisplayModeEngine.setPrimaryDisplay(builtIn)
            }
            if physicalIDs.count >= 2 {
                let ordered = physicalIDs.sorted { lhs, rhs in
                    let lMain = CGDisplayIsMain(lhs) != 0
                    let rMain = CGDisplayIsMain(rhs) != 0
                    if lMain != rMain { return lMain }
                    return lhs < rhs
                }
                var cursorX: Int32 = 0
                var origins: [(CGDirectDisplayID, Int32, Int32)] = []
                for id in ordered {
                    let bounds = CGDisplayBounds(id)
                    let width = Int32(max(800, bounds.width.rounded()))
                    origins.append((id, cursorX, 0))
                    cursorX += width
                }
                _ = DisplayModeEngine.applyOrigins(origins)
            }

            CGDisplayRestoreColorSyncSettings()
            DisplayGammaCoordinator.shared.handleColorSyncSettingsRestored()
            self.lastStatusMessage = "reset-all-done"
            self.refresh(probeDDC: false)
        }
    }

    // MARK: - ColorSync ICC Profiles

    func setICCProfile(_ url: URL, for displayID: CGDirectDisplayID) {
        if DisplayColorProfileEngine.setProfile(url, for: displayID) {
            refresh(probeDDC: false)
        }
    }

    func resetICCProfile(for displayID: CGDirectDisplayID) {
        if DisplayColorProfileEngine.resetToDefaultProfile(for: displayID) {
            refresh(probeDDC: false)
        }
    }

    // MARK: - Raw DDC/CI Power Tools (Arbitrary Hex VCP & Factory/Color Reset)

    func readRawVCP(code: UInt8, for displayID: CGDirectDisplayID, completion: @escaping (DDCTransport.VCPValue?) -> Void) {
        guard let endpoint = endpointLock.withLock({ endpointsByDisplayID[displayID] }) else {
            DispatchQueue.main.async { completion(nil) }
            return
        }
        ddcQueue.async {
            let value = DDCTransport.readRawVCP(code: code, displayID: displayID, endpoint: endpoint)
            DispatchQueue.main.async { completion(value) }
        }
    }

    func writeRawVCP(code: UInt8, value: UInt16, for displayID: CGDirectDisplayID, completion: @escaping (Bool) -> Void) {
        guard let endpoint = endpointLock.withLock({ endpointsByDisplayID[displayID] }) else {
            DispatchQueue.main.async { completion(false) }
            return
        }
        ddcQueue.async {
            let ok = DDCTransport.writeRawVCP(code: code, value: value, displayID: displayID, endpoint: endpoint)
            DispatchQueue.main.async { completion(ok) }
        }
    }

    func resetMonitorFactoryDefaults(for displayID: CGDirectDisplayID) {
        writeRawVCP(code: DisplayStudioSupport.VCPCode.restoreFactoryDefaults.rawValue, value: 1, for: displayID) { _ in }
    }

    func resetMonitorColorDefaults(for displayID: CGDirectDisplayID) {
        writeRawVCP(code: DisplayStudioSupport.VCPCode.restoreColorDefaults.rawValue, value: 1, for: displayID) { _ in }
    }

    // MARK: - Native EDID / Custom HiDPI & Force RGB Overrides (Internal + External!)

    func installNativeHiDPIOverride(for displayID: CGDirectDisplayID,
                                    customResolutions: [DisplayEDIDSupport.CustomOverrideResolution]? = nil,
                                    forceRGB: Bool = false,
                                    prompt: String) {
        guard let display = displays.first(where: { $0.id == displayID }),
              !display.info.isVirtual else { return }
        // Only fall back to suggested resolutions when `customResolutions == nil`
        // so passing an explicit empty array with `forceRGB == true` creates a
        // clean Force-RGB-only override.
        let chosen: [DisplayEDIDSupport.CustomOverrideResolution]
        if let customResolutions {
            chosen = customResolutions
        } else {
            chosen = DisplayEDIDSupport.suggestedOverrideResolutions(
                nativeWidth: display.info.nativePixelWidth,
                nativeHeight: display.info.nativePixelHeight,
                isBuiltIn: display.info.isBuiltIn
            )
        }
        guard !chosen.isEmpty || forceRGB else { return }
        let spec = DisplayStudioSupport.EDIDOverrideSpec(
            vendorID: display.info.vendorID,
            productID: display.info.productID,
            productName: display.info.name,
            logicalResolutions: chosen.map { ($0.width, $0.height) },
            customResolutions: chosen,
            forceRGB: forceRGB,
            rawEDIDData: display.info.edid?.rawBytes
        )
        overrideOperationInProgress = displayID
        DisplayModeEngine.installEDIDOverride(spec: spec, prompt: prompt) { [weak self] ok in
            DispatchQueue.main.async {
                guard let self else { return }
                self.overrideOperationInProgress = nil
                let status = ok ? "override-installed" : "override-failed"
                self.overrideStatusByDisplayID[displayID] = status
                self.lastStatusMessage = status
                self.refresh(probeDDC: false)
            }
        }
    }

    func exportRawEDID(for displayID: CGDirectDisplayID) {
        guard let display = displays.first(where: { $0.id == displayID }),
              let raw = display.info.edid?.rawBytes else { return }
        let panel = NSSavePanel()
        let safeName = display.info.name.replacingOccurrences(of: "/", with: "-")
        panel.nameFieldStringValue = "\(safeName).edid.bin"
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            try? raw.write(to: url, options: .atomic)
        }
    }

    func restoreNativeHiDPIOverride(for displayID: CGDirectDisplayID, prompt: String) {
        guard let display = displays.first(where: { $0.id == displayID }) else { return }
        overrideOperationInProgress = displayID
        DisplayModeEngine.restoreEDIDOverride(
            vendorID: display.info.vendorID,
            productID: display.info.productID,
            prompt: prompt
        ) { [weak self] ok in
            DispatchQueue.main.async {
                guard let self else { return }
                self.overrideOperationInProgress = nil
                let status = ok ? "override-restored" : "override-failed"
                self.overrideStatusByDisplayID[displayID] = status
                self.lastStatusMessage = status
                self.refresh(probeDDC: false)
            }
        }
    }

    // MARK: - Custom Input Aliases

    func labelForInput(_ rawCode: UInt16, on fingerprint: String) -> String {
        DisplayStudioSupport.InputSource.label(
            for: rawCode,
            aliases: inputAliases,
            displayFingerprint: fingerprint
        )
    }

    func setInputAlias(_ alias: String, for fingerprint: String, code: UInt16) {
        let key = DisplayStudioSupport.InputSource.aliasKey(displayFingerprint: fingerprint, code: code)
        let trimmed = alias.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            inputAliases.removeValue(forKey: key)
        } else {
            inputAliases[key] = trimmed
        }
        if let encoded = DisplayStudioSupport.encodeInputAliases(inputAliases) {
            UserDefaults.standard.set(encoded, forKey: DefaultsKey.displayStudioInputAliases)
        }
    }

    // MARK: - Display Profiles

    func currentTopologySignature() -> String {
        DisplayStudioSupport.topologySignature(fingerprints: displays.map(\.info.fingerprint))
    }

    @discardableResult
    func saveCurrentProfile(name: String, autoApply: Bool = false) -> DisplayStudioSupport.DisplayProfile? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !displays.isEmpty else { return nil }
        let brightnessMap = Dictionary(
            uniqueKeysWithValues: BrightnessService.shared.displays.map { ($0.id, $0.brightness) }
        )
        let entries: [DisplayStudioSupport.DisplayProfileEntry] = displays.compactMap { display in
            guard let mode = display.info.currentMode else { return nil }
            return DisplayStudioSupport.DisplayProfileEntry(
                fingerprint: display.info.fingerprint,
                displayName: display.info.name,
                width: mode.width,
                height: mode.height,
                isHiDPI: mode.isHiDPI,
                refreshRate: mode.refreshRate,
                rotation: display.info.rotation,
                originX: display.info.originX,
                originY: display.info.originY,
                isMain: display.info.isMain,
                brightness: brightnessMap[display.id],
                contrast: display.ddc.contrast,
                inputSource: display.ddc.inputSource,
                imageAdjustment: DisplayImageEngine.shared.adjustment(for: display.info.fingerprint)
            )
        }
        let profile = DisplayStudioSupport.DisplayProfile(
            name: trimmed,
            topologySignature: currentTopologySignature(),
            autoApply: autoApply,
            entries: entries
        )
        profiles.insert(profile, at: 0)
        lastAppliedProfileName = profile.name
        persistProfiles()
        WidgetSnapshotPublisher.shared.refreshQuickControls()
        return profile
    }

    func toggleAutoApply(for profileID: UUID) {
        guard let index = profiles.firstIndex(where: { $0.id == profileID }) else { return }
        profiles[index].autoApply.toggle()
        profiles[index].updatedAt = Date()
        persistProfiles()
        WidgetSnapshotPublisher.shared.refreshQuickControls()
    }

    func deleteProfile(_ profileID: UUID) {
        let removedName = profiles.first(where: { $0.id == profileID })?.name
        profiles.removeAll { $0.id == profileID }
        if let removedName, lastAppliedProfileName == removedName {
            lastAppliedProfileName = nil
        }
        persistProfiles()
        WidgetSnapshotPublisher.shared.refreshQuickControls()
    }

    func cycleNextProfile() {
        guard !profiles.isEmpty else { return }
        if let currentName = lastAppliedProfileName,
           let idx = profiles.firstIndex(where: { $0.name == currentName }) {
            let next = profiles[(idx + 1) % profiles.count]
            applyProfile(next)
        } else {
            applyProfile(profiles[0])
        }
    }

    func applyProfile(_ profile: DisplayStudioSupport.DisplayProfile) {
        lastAppliedProfileName = profile.name
        WidgetSnapshotPublisher.shared.refreshQuickControls()

        // Match duplicate-fingerprint monitors 1-to-1 using a consumed-ID pool.
        var availableDisplays = displays
        var originsToApply: [(id: CGDirectDisplayID, x: Int32, y: Int32)] = []
        var mainDisplayTarget: CGDirectDisplayID?
        var needsDeferredDDCProbe = false

        for entry in profile.entries {
            guard let matchIdx = availableDisplays.firstIndex(where: { $0.info.fingerprint == entry.fingerprint }) else {
                continue
            }
            let live = availableDisplays.remove(at: matchIdx)
            // 1. Resolution, HiDPI and refresh rate
            if let matchingMode = live.info.modes.first(where: {
                $0.width == entry.width && $0.height == entry.height
                    && $0.isHiDPI == entry.isHiDPI
                    && abs($0.refreshRate - entry.refreshRate) < 0.5
            }) ?? live.info.modes.first(where: {
                $0.width == entry.width && $0.height == entry.height && $0.isHiDPI == entry.isHiDPI
            }) {
                _ = DisplayModeEngine.applyMode(matchingMode, to: live.id)
            }
            // 2. Rotation
            if entry.rotation != live.info.rotation {
                _ = DisplayModeEngine.setRotation(entry.rotation, for: live.id)
            }
            // 3. Origin & Primary
            originsToApply.append((live.id, Int32(entry.originX), Int32(entry.originY)))
            if entry.isMain {
                mainDisplayTarget = live.id
            }
            // 4. Brightness & DDC (defer DDC until probe completes if not ready yet)
            if let brightness = entry.brightness {
                BrightnessService.shared.setBrightness(brightness, for: live.id, showOSD: false)
            }
            let hasDDCChanges = entry.contrast != nil || entry.inputSource != nil
            if hasDDCChanges && !live.info.isBuiltIn && !live.info.isVirtual {
                let hasEndpoint = endpointLock.withLock { endpointsByDisplayID[live.id] != nil }
                if live.ddc.isSupported && hasEndpoint {
                    if let contrast = entry.contrast {
                        setContrast(contrast, for: live.id)
                    }
                    if let input = entry.inputSource {
                        setInputSource(input, for: live.id)
                    }
                } else {
                    pendingProfileDDCApplies[live.id] = DeferredProfileDDC(
                        contrast: entry.contrast,
                        inputSource: entry.inputSource
                    )
                    needsDeferredDDCProbe = true
                }
            }
            if let imageAdj = entry.imageAdjustment {
                DisplayImageEngine.shared.updateAdjustment(for: live.id, fingerprint: live.info.fingerprint) { adj in
                    adj = imageAdj
                }
            }
        }

        if !originsToApply.isEmpty {
            _ = DisplayModeEngine.applyOrigins(originsToApply)
        }
        if let mainDisplayTarget {
            _ = DisplayModeEngine.setPrimaryDisplay(mainDisplayTarget)
        }
        refresh(probeDDC: needsDeferredDDCProbe && !isProbingDDC)
    }

    // MARK: - Persistence & Crash Recovery

    private func loadPersistedState() {
        profiles = DisplayStudioSupport.decodeProfiles(
            from: UserDefaults.standard.data(forKey: DefaultsKey.displayStudioProfiles)
        )
        inputAliases = DisplayStudioSupport.decodeInputAliases(
            from: UserDefaults.standard.data(forKey: DefaultsKey.displayStudioInputAliases)
        )
        if let raw = UserDefaults.standard.data(forKey: Self.softDisconnectedDefaultsKey),
           let decoded = try? JSONDecoder().decode([DisconnectedDisplayRecord].self, from: raw) {
            disconnectedDisplays = decoded
        }
    }

    private func recoverCrashDisconnectedDisplays() {
        guard !disconnectedDisplays.isEmpty else { return }
        let onlineIDs = Set(DisplayModeEngine.onlineDisplayIDs())
        var remaining: [DisconnectedDisplayRecord] = []
        for record in disconnectedDisplays {
            if onlineIDs.contains(record.id) { continue }
            if DisplayModeEngine.setDisplayEnabled(true, displayID: record.id) {
                Self.log.log("Recovered soft-disconnected display \(record.name, privacy: .public) after unexpected exit")
            } else {
                remaining.append(record)
            }
        }
        disconnectedDisplays = remaining
        persistDisconnectedDisplays()
    }

    private func persistDisconnectedDisplays() {
        if disconnectedDisplays.isEmpty {
            UserDefaults.standard.removeObject(forKey: Self.softDisconnectedDefaultsKey)
        } else if let encoded = try? JSONEncoder().encode(disconnectedDisplays) {
            UserDefaults.standard.set(encoded, forKey: Self.softDisconnectedDefaultsKey)
        }
    }

    private func persistProfiles() {
        if let encoded = DisplayStudioSupport.encodeProfiles(profiles) {
            UserDefaults.standard.set(encoded, forKey: DefaultsKey.displayStudioProfiles)
        }
    }
}
