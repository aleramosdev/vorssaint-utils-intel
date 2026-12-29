// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreGraphics
import Foundation
import ObjectiveC.runtime
import OSLog

/// Runtime-resolved manager for macOS virtual displays (`CGVirtualDisplay`).
/// Resolves all classes and typed ObjC IMPs dynamically so there are zero
/// private compile-time links, full Universal 2 (`arm64` + `x86_64`) support
/// and graceful degradation if a future macOS changes any selector.
final class VirtualDisplayManager: ObservableObject {
    static let shared = VirtualDisplayManager()

    struct ActiveVirtualDisplay: Identifiable, Equatable {
        let spec: DisplayImageSupport.VirtualDisplaySpec
        let displayID: CGDirectDisplayID
        let mirroredPhysicalID: CGDirectDisplayID?

        var id: UUID { spec.id }
    }

    @Published private(set) var activeDisplays: [ActiveVirtualDisplay] = []
    @Published private(set) var savedSpecs: [DisplayImageSupport.VirtualDisplaySpec] = []
    @Published private(set) var instantHiDPIFingerprints: Set<String> = []
    @Published private(set) var isSupported: Bool = false

    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "dev.aleramos.vorssaint-utils-intel",
                                    category: "virtual-display")

    /// Safe maximum backing pixel dimensions per architecture. Intel GPUs
    /// commonly fail or black-screen virtual framebuffers above 6144×3456.
    static var maxBackingPixelsWide: Int {
        #if arch(x86_64)
        return 6144
        #else
        return 7680
        #endif
    }

    static var maxBackingPixelsHigh: Int {
        #if arch(x86_64)
        return 3456
        #else
        return 4320
        #endif
    }

    private let virtualQueue = DispatchQueue(label: "dev.aleramos.vorssaint-utils-intel.virtual-display")
    private let mirrorMapLock = NSLock()
    private var virtualToPhysicalMirrorMap: [CGDirectDisplayID: CGDirectDisplayID] = [:]
    private var retainedHandles: [UUID: AnyObject] = [:]
    private var serialCounter: UInt32 = 1
    private var reconnectObservers: [NSObjectProtocol] = []
    private var pendingReconnectWork: DispatchWorkItem?

    private init() {
        isSupported = RuntimeBridge.isAvailable
        savedSpecs = DisplayImageSupport.decodeVirtualSpecs(
            from: UserDefaults.standard.data(forKey: DefaultsKey.displayStudioVirtualSpecs)
        )
        let savedFingerprints = UserDefaults.standard.stringArray(forKey: DefaultsKey.displayStudioInstantHiDPIFingerprints) ?? []
        instantHiDPIFingerprints = Set(savedFingerprints)
        DisplayStudioService.shared.virtualDisplayIDsProvider = { [weak self] in
            Set(self?.activeDisplays.map(\.displayID) ?? [])
        }
    }

    /// Thread-safe lookup returning the physical monitor ID mirrored onto a
    /// virtual HiDPI display so brightness/DDC writes target the real hardware.
    func mirroredPhysicalDisplayID(for virtualDisplayID: CGDirectDisplayID) -> CGDirectDisplayID? {
        mirrorMapLock.withLock { virtualToPhysicalMirrorMap[virtualDisplayID] }
    }

    private func rebuildMirrorLookupLocked() {
        var map: [CGDirectDisplayID: CGDirectDisplayID] = [:]
        for item in activeDisplays {
            if let physical = item.mirroredPhysicalID {
                map[item.displayID] = physical
            }
        }
        mirrorMapLock.withLock { virtualToPhysicalMirrorMap = map }
    }

    var activeDisplayIDs: Set<CGDirectDisplayID> {
        Set(activeDisplays.map(\.displayID))
    }

    func connectStartupDisplays() {
        guard isSupported else { return }
        installAutoReconnectObserversIfNeeded()
        for spec in savedSpecs where spec.connectOnLaunch {
            if !activeDisplays.contains(where: { $0.spec.id == spec.id }) {
                _ = createDisplay(from: spec, persist: false)
            }
        }
        scheduleInstantHiDPIReconnect(delay: 0.8)
    }

    private func installAutoReconnectObserversIfNeeded() {
        guard reconnectObservers.isEmpty else { return }
        let ws = NSWorkspace.shared.notificationCenter
        let wake1 = ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.scheduleInstantHiDPIReconnect(delay: 1.4)
        }
        let wake2 = ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.scheduleInstantHiDPIReconnect(delay: 1.2)
        }
        let params = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.scheduleInstantHiDPIReconnect(delay: 1.0)
        }
        reconnectObservers = [wake1, wake2, params]
    }

    private func scheduleInstantHiDPIReconnect(delay: TimeInterval) {
        guard isSupported, !instantHiDPIFingerprints.isEmpty else { return }
        pendingReconnectWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.reconnectInstantHiDPIDisplays()
        }
        pendingReconnectWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Re-attaches persistent Instant HiDPI mirrors for any remembered physical
    /// monitor currently online after login, sleep/wake or cable re-plug.
    func reconnectInstantHiDPIDisplays() {
        guard isSupported, !instantHiDPIFingerprints.isEmpty else { return }
        let virtualIDs = activeDisplayIDs
        let onlinePhysicals = DisplayModeEngine.snapshotAllDisplays(virtualDisplayIDs: virtualIDs)
            .filter { !$0.isVirtual }

        for physical in onlinePhysicals where instantHiDPIFingerprints.contains(physical.fingerprint) {
            if let existing = activeVirtualMirroring(physicalDisplayID: physical.id) {
                // Verify macOS did not break the mirror link during sleep/wake.
                let currentMaster = CGDisplayMirrorsDisplay(physical.id)
                if currentMaster != existing.displayID {
                    _ = DisplayModeEngine.setMirroring(displayID: physical.id, mirrorOf: existing.displayID)
                }
                continue
            }
            spawnInstantHiDPIMirror(for: physical)
        }
    }

    /// Creates a new virtual display, optionally persisting it and mirroring a
    /// physical monitor onto it for instant reboot-free HiDPI scaling.
    @discardableResult
    func createDisplay(from spec: DisplayImageSupport.VirtualDisplaySpec,
                       mirrorPhysicalID: CGDirectDisplayID? = nil,
                       persist: Bool = true) -> ActiveVirtualDisplay? {
        guard isSupported else { return nil }
        // Guard duplicate spec.id so we never leak or double-register a handle.
        if let existing = activeDisplays.first(where: { $0.spec.id == spec.id }) {
            return existing
        }

        let serial = serialCounter
        serialCounter &+= 1
        let specID = spec.id

        guard let created = RuntimeBridge.createVirtualDisplay(
            name: spec.name.isEmpty ? "Vorssaint Virtual" : spec.name,
            logicalWidth: spec.width,
            logicalHeight: spec.height,
            hiDPI: spec.hiDPI,
            refreshRate: spec.refreshRate,
            modeLadder: spec.modeLadder,
            serialNumber: serial,
            queue: virtualQueue,
            terminationHandler: { [weak self] in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.handleExternalTermination(specID: specID)
                }
            }
        ) else {
            Self.log.error("Failed to instantiate virtual display \(spec.name, privacy: .public)")
            return nil
        }

        retainedHandles[spec.id] = created.handle

        var resolvedMirrorTarget = mirrorPhysicalID
        if resolvedMirrorTarget == nil, let fp = spec.mirrorPhysicalFingerprint {
            resolvedMirrorTarget = DisplayModeEngine.onlineDisplayIDs().first {
                DisplayModeEngine.fingerprint(for: $0) == fp
            }
        }

        // Start with mirroredPhysicalID = nil; only record it once
        // DisplayModeEngine.setMirroring actually succeeds.
        let active = ActiveVirtualDisplay(
            spec: spec,
            displayID: created.displayID,
            mirroredPhysicalID: nil
        )
        activeDisplays.append(active)

        if let physicalID = resolvedMirrorTarget, physicalID != created.displayID {
            // Delay briefly so WindowServer finishes registering the new display ID.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                guard let self, self.retainedHandles[spec.id] != nil else { return }
                if DisplayModeEngine.setMirroring(displayID: physicalID, mirrorOf: created.displayID) {
                    if let idx = self.activeDisplays.firstIndex(where: { $0.id == spec.id }) {
                        let existing = self.activeDisplays[idx]
                        self.activeDisplays[idx] = ActiveVirtualDisplay(
                            spec: existing.spec,
                            displayID: existing.displayID,
                            mirroredPhysicalID: physicalID
                        )
                        self.rebuildMirrorLookupLocked()
                    }
                    DisplayStudioService.shared.refresh(probeDDC: false)
                } else {
                    Self.log.error("Failed to mirror physical display \(physicalID) onto virtual \(created.displayID)")
                }
            }
        }

        if persist {
            var updated = savedSpecs.filter { $0.id != spec.id }
            updated.append(spec)
            savedSpecs = updated
            persistSpecs()
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            DisplayStudioService.shared.refresh(probeDDC: false)
        }
        return active
    }

    private func handleExternalTermination(specID: UUID) {
        guard retainedHandles[specID] != nil || activeDisplays.contains(where: { $0.id == specID }) else { return }
        if let active = activeDisplays.first(where: { $0.id == specID }) {
            if let physicalID = active.mirroredPhysicalID {
                _ = DisplayModeEngine.setMirroring(displayID: physicalID, mirrorOf: nil)
            }
            DisplayPiPService.shared.closeStreams(for: active.displayID)
        }
        retainedHandles.removeValue(forKey: specID)
        activeDisplays.removeAll { $0.id == specID }
        rebuildMirrorLookupLocked()
        DisplayStudioService.shared.refresh(probeDDC: false)
    }

    func isConnected(specID: UUID) -> Bool {
        activeDisplays.contains(where: { $0.spec.id == specID })
    }

    func activeVirtualMirroring(physicalDisplayID: CGDirectDisplayID) -> ActiveVirtualDisplay? {
        activeDisplays.first(where: { $0.mirroredPhysicalID == physicalDisplayID })
    }

    func hasPersistentInstantHiDPI(fingerprint: String) -> Bool {
        instantHiDPIFingerprints.contains(fingerprint)
    }

    /// 1-click Instant Reboot-Free Flexible HiDPI for ANY internal or external
    /// physical monitor: spawns a matched 2x HiDPI virtual screen with a smooth
    /// scaling ladder, mirrors the physical panel onto it, and remembers the
    /// monitor fingerprint so HiDPI survives sleep/wake, re-plug and login.
    func toggleInstantHiDPI(for physical: DisplayModeEngine.LiveDisplayInfo) {
        let matchingActive = activeDisplays.filter {
            $0.mirroredPhysicalID == physical.id
                || $0.spec.mirrorPhysicalFingerprint == physical.fingerprint
                || CGDisplayMirrorsDisplay(physical.id) == $0.displayID
        }
        if !matchingActive.isEmpty || instantHiDPIFingerprints.contains(physical.fingerprint) {
            pendingReconnectWork?.cancel()
            pendingReconnectWork = nil
            instantHiDPIFingerprints.remove(physical.fingerprint)
            persistInstantHiDPIFingerprints()
            for item in matchingActive {
                disconnect(id: item.id, removeSavedSpec: false)
            }
            _ = DisplayModeEngine.setMirroring(displayID: physical.id, mirrorOf: nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                if let defaultMode = DisplayModeEngine.nativeDefaultMode(for: physical.id) {
                    _ = DisplayModeEngine.applyMode(defaultMode, to: physical.id)
                }
                DisplayStudioService.shared.refresh(probeDDC: false)
            }
            return
        }
        instantHiDPIFingerprints.insert(physical.fingerprint)
        persistInstantHiDPIFingerprints()
        installAutoReconnectObserversIfNeeded()
        spawnInstantHiDPIMirror(for: physical)
    }

    private func spawnInstantHiDPIMirror(for physical: DisplayModeEngine.LiveDisplayInfo) {
        // Cap logical HiDPI dimensions so 2x backing pixels fit reliably within
        // GPU limits (e.g. <= 6144x3456 on Intel) while preserving exact aspect ratio.
        let maxLogicalW = Self.maxBackingPixelsWide / 2
        let maxLogicalH = Self.maxBackingPixelsHigh / 2
        let nativeW = Double(max(1280, physical.nativePixelWidth))
        let nativeH = Double(max(720, physical.nativePixelHeight))
        let fitScale = min(1.0, min(Double(maxLogicalW) / nativeW, Double(maxLogicalH) / nativeH))
        let targetW = max(1280, Int((nativeW * fitScale).rounded()) & ~1)
        let targetH = max(720, Int((nativeH * fitScale).rounded()) & ~1)
        let hz = max(60.0, physical.currentMode?.refreshRate ?? 60.0)
        let spec = DisplayImageSupport.VirtualDisplaySpec(
            name: "\(physical.name) HiDPI",
            preset: .custom,
            customWidth: targetW,
            customHeight: targetH,
            hiDPI: true,
            refreshRate: hz,
            connectOnLaunch: false,
            mirrorPhysicalFingerprint: physical.fingerprint
        )
        _ = createDisplay(from: spec, mirrorPhysicalID: physical.id, persist: false)
    }

    private func persistInstantHiDPIFingerprints() {
        UserDefaults.standard.set(Array(instantHiDPIFingerprints).sorted(),
                                  forKey: DefaultsKey.displayStudioInstantHiDPIFingerprints)
    }

    func connectSavedSpec(_ spec: DisplayImageSupport.VirtualDisplaySpec) {
        guard !isConnected(specID: spec.id) else { return }
        _ = createDisplay(from: spec, persist: false)
    }

    func toggleConnectOnLaunch(for id: UUID) {
        if let idx = savedSpecs.firstIndex(where: { $0.id == id }) {
            savedSpecs[idx].connectOnLaunch.toggle()
            persistSpecs()
        }
        if let activeIdx = activeDisplays.firstIndex(where: { $0.id == id }) {
            var spec = activeDisplays[activeIdx].spec
            spec.connectOnLaunch.toggle()
            activeDisplays[activeIdx] = ActiveVirtualDisplay(
                spec: spec,
                displayID: activeDisplays[activeIdx].displayID,
                mirroredPhysicalID: activeDisplays[activeIdx].mirroredPhysicalID
            )
            if !savedSpecs.contains(where: { $0.id == id }) {
                savedSpecs.append(spec)
                persistSpecs()
            }
        }
    }

    func disconnect(id: UUID, removeSavedSpec: Bool = true) {
        pendingReconnectWork?.cancel()
        pendingReconnectWork = nil
        var physicalToRestore: CGDirectDisplayID?

        if let active = activeDisplays.first(where: { $0.id == id }) {
            // Always forget Instant HiDPI auto-reconnect for this monitor so
            // disconnecting from Tab 2 never causes an infinite auto-respawn loop.
            if let fp = active.spec.mirrorPhysicalFingerprint {
                instantHiDPIFingerprints.remove(fp)
                persistInstantHiDPIFingerprints()
            }
            if let physicalID = active.mirroredPhysicalID {
                physicalToRestore = physicalID
                instantHiDPIFingerprints.remove(DisplayModeEngine.fingerprint(for: physicalID))
                persistInstantHiDPIFingerprints()
                _ = DisplayModeEngine.setMirroring(displayID: physicalID, mirrorOf: nil)
            }
            // Unmirror ANY online display currently mirroring this virtual display
            // (and unmirror the virtual display itself if mirrored in reverse).
            for onlineID in DisplayModeEngine.onlineDisplayIDs() {
                let master = CGDisplayMirrorsDisplay(onlineID)
                if master == active.displayID || onlineID == active.displayID {
                    if onlineID != active.displayID {
                        physicalToRestore = physicalToRestore ?? onlineID
                        instantHiDPIFingerprints.remove(DisplayModeEngine.fingerprint(for: onlineID))
                        persistInstantHiDPIFingerprints()
                    }
                    _ = DisplayModeEngine.setMirroring(displayID: onlineID, mirrorOf: nil)
                }
            }
            DisplayPiPService.shared.closeStreams(for: active.displayID)
        }
        if let saved = savedSpecs.first(where: { $0.id == id }),
           let fp = saved.mirrorPhysicalFingerprint {
            instantHiDPIFingerprints.remove(fp)
            persistInstantHiDPIFingerprints()
        }
        retainedHandles.removeValue(forKey: id)
        activeDisplays.removeAll { $0.id == id }
        rebuildMirrorLookupLocked()
        if removeSavedSpec {
            savedSpecs.removeAll { $0.id == id }
            persistSpecs()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            if let physicalID = physicalToRestore, CGDisplayIsOnline(physicalID) != 0 {
                _ = DisplayModeEngine.setMirroring(displayID: physicalID, mirrorOf: nil)
            }
            DisplayStudioService.shared.refresh(probeDDC: false)
        }
    }

    /// Cleanly disconnects all active virtual displays before app termination
    /// or full Display Studio reset so no orphan displays remain registered in WindowServer.
    func disconnectAll(clearSavedSpecs: Bool = false) {
        pendingReconnectWork?.cancel()
        pendingReconnectWork = nil
        if clearSavedSpecs {
            instantHiDPIFingerprints.removeAll()
            persistInstantHiDPIFingerprints()
            savedSpecs.removeAll()
            persistSpecs()
        }
        for observer in reconnectObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            NotificationCenter.default.removeObserver(observer)
        }
        reconnectObservers.removeAll()
        let virtualIDs = Set(activeDisplays.map(\.displayID))
        for onlineID in DisplayModeEngine.onlineDisplayIDs() {
            let master = CGDisplayMirrorsDisplay(onlineID)
            if virtualIDs.contains(master) || virtualIDs.contains(onlineID) {
                _ = DisplayModeEngine.setMirroring(displayID: onlineID, mirrorOf: nil)
            }
        }
        for active in activeDisplays {
            if let physicalID = active.mirroredPhysicalID {
                _ = DisplayModeEngine.setMirroring(displayID: physicalID, mirrorOf: nil)
            }
            DisplayPiPService.shared.closeStreams(for: active.displayID)
        }
        retainedHandles.removeAll()
        activeDisplays.removeAll()
        rebuildMirrorLookupLocked()
    }

    private func persistSpecs() {
        if let encoded = DisplayImageSupport.encodeVirtualSpecs(savedSpecs) {
            UserDefaults.standard.set(encoded, forKey: DefaultsKey.displayStudioVirtualSpecs)
        }
    }

    // MARK: - Dynamic ObjC Runtime Bridge (Zero Private Link Symbols)

    private enum RuntimeBridge {
        private typealias AllocFn = @convention(c) (AnyClass, Selector) -> UnsafeMutableRawPointer?
        private typealias InitFn = @convention(c) (UnsafeMutableRawPointer, Selector) -> Unmanaged<AnyObject>?
        // CGVirtualDisplayMode: -initWithWidth:(unsigned int)height:(unsigned int)refreshRate:(double)
        private typealias InitModeFn = @convention(c) (UnsafeMutableRawPointer, Selector, UInt32, UInt32, Double) -> Unmanaged<AnyObject>?
        private typealias InitDisplayFn = @convention(c) (UnsafeMutableRawPointer, Selector, AnyObject) -> Unmanaged<AnyObject>?
        // CGVirtualDisplay: -(BOOL)applySettings:(CGVirtualDisplaySettings *)
        private typealias ApplySettingsFn = @convention(c) (AnyObject, Selector, AnyObject) -> ObjCBool
        private typealias DisplayIDFn = @convention(c) (AnyObject, Selector) -> UInt32
        private typealias SetNameFn = @convention(c) (AnyObject, Selector, NSString) -> Void
        private typealias SetUInt32Fn = @convention(c) (AnyObject, Selector, UInt32) -> Void
        private typealias SetSizeFn = @convention(c) (AnyObject, Selector, CGSize) -> Void
        private typealias SetPointFn = @convention(c) (AnyObject, Selector, CGPoint) -> Void
        private typealias SetQueueFn = @convention(c) (AnyObject, Selector, DispatchQueue) -> Void
        private typealias SetArrayFn = @convention(c) (AnyObject, Selector, NSArray) -> Void
        private typealias TerminationBlock = @convention(block) (AnyObject, AnyObject?) -> Void
        private typealias SetTerminationHandlerFn = @convention(c) (AnyObject, Selector, TerminationBlock) -> Void

        static var isAvailable: Bool {
            NSClassFromString("CGVirtualDisplayDescriptor") != nil
                && NSClassFromString("CGVirtualDisplaySettings") != nil
                && NSClassFromString("CGVirtualDisplayMode") != nil
                && NSClassFromString("CGVirtualDisplay") != nil
        }

        static func createVirtualDisplay(
            name: String,
            logicalWidth: Int,
            logicalHeight: Int,
            hiDPI: Bool,
            refreshRate: Double,
            modeLadder: [(width: Int, height: Int)],
            serialNumber: UInt32,
            queue: DispatchQueue,
            terminationHandler: @escaping () -> Void
        ) -> (handle: AnyObject, displayID: CGDirectDisplayID)? {
            guard let descriptorClass = NSClassFromString("CGVirtualDisplayDescriptor"),
                  let settingsClass = NSClassFromString("CGVirtualDisplaySettings"),
                  let modeClass = NSClassFromString("CGVirtualDisplayMode"),
                  let displayClass = NSClassFromString("CGVirtualDisplay") else {
                return nil
            }

            let scale = hiDPI ? 2 : 1
            let maxBackingW = VirtualDisplayManager.maxBackingPixelsWide
            let maxBackingH = VirtualDisplayManager.maxBackingPixelsHigh
            let clampedLogicalW = max(640, min(logicalWidth, maxBackingW / scale)) & ~1
            let clampedLogicalH = max(480, min(logicalHeight, maxBackingH / scale)) & ~1
            let maxPixelsWide = UInt32(max(640, min(maxBackingW, clampedLogicalW * scale)))
            let maxPixelsHigh = UInt32(max(480, min(maxBackingH, clampedLogicalH * scale)))

            // Compute proportional physical size in millimeters (~27" reference diagonal)
            // so macOS DPI/cursor scaling matches the virtual display's actual aspect ratio.
            let aspect = Double(clampedLogicalW) / Double(max(1, clampedLogicalH))
            let diagonalMM = 685.8
            let heightMM = diagonalMM / hypot(aspect, 1.0)
            let widthMM = heightMM * aspect
            let sizeMM = CGSize(width: max(120, widthMM.rounded()), height: max(120, heightMM.rounded()))

            guard let descriptor = allocAndInit(descriptorClass) else { return nil }
            callSetName(descriptor, "setName:", name as NSString)
            callSetUInt32(descriptor, "setMaxPixelsWide:", maxPixelsWide)
            callSetUInt32(descriptor, "setMaxPixelsHigh:", maxPixelsHigh)
            callSetSize(descriptor, "setSizeInMillimeters:", sizeMM)
            callSetUInt32(descriptor, "setVendorID:", 0x564F) // "VO"
            callSetUInt32(descriptor, "setProductID:", 0x5000 | (serialNumber & 0x0FFF))
            callSetUInt32(descriptor, "setSerialNum:", serialNumber)
            callSetQueue(descriptor, "setDispatchQueue:", queue)
            callSetPoint(descriptor, "setRedPrimary:", CGPoint(x: 0.64, y: 0.33))
            callSetPoint(descriptor, "setGreenPrimary:", CGPoint(x: 0.30, y: 0.60))
            callSetPoint(descriptor, "setBluePrimary:", CGPoint(x: 0.15, y: 0.06))
            callSetPoint(descriptor, "setWhitePoint:", CGPoint(x: 0.3127, y: 0.3290))
            callSetTerminationHandler(descriptor, "setTerminationHandler:") { _, _ in
                terminationHandler()
            }

            var rawModes: [AnyObject] = []
            let sizes = modeLadder.isEmpty ? [(clampedLogicalW, clampedLogicalH)] : modeLadder
            for size in sizes {
                let w = min(clampedLogicalW, max(640, size.width))
                let h = min(clampedLogicalH, max(480, size.height))
                if let modeObj = createMode(modeClass, width: UInt32(w), height: UInt32(h), refreshRate: max(30, refreshRate)) {
                    rawModes.append(modeObj)
                }
            }
            if rawModes.isEmpty,
               let fallbackMode = createMode(modeClass, width: UInt32(clampedLogicalW), height: UInt32(clampedLogicalH), refreshRate: max(30, refreshRate)) {
                rawModes.append(fallbackMode)
            }
            guard !rawModes.isEmpty else { return nil }

            guard let settings = allocAndInit(settingsClass) else { return nil }
            callSetUInt32(settings, "setHiDPI:", hiDPI ? 1 : 0)
            callSetArray(settings, "setModes:", rawModes as NSArray)

            guard let display = createDisplayObject(displayClass, descriptor: descriptor) else { return nil }
            let applySel = NSSelectorFromString("applySettings:")
            guard let applyFn: ApplySettingsFn = instanceIMP(display, selector: applySel),
                  applyFn(display, applySel, settings).boolValue else {
                return nil
            }

            let idSel = NSSelectorFromString("displayID")
            guard let idFn: DisplayIDFn = instanceIMP(display, selector: idSel) else { return nil }
            let displayID = idFn(display, idSel)
            guard displayID != kCGNullDirectDisplay else { return nil }
            return (display, displayID)
        }

        private static func allocAndInit(_ cls: AnyClass) -> AnyObject? {
            let allocSel = NSSelectorFromString("alloc")
            let initSel = NSSelectorFromString("init")
            guard let allocFn: AllocFn = classIMP(cls, selector: allocSel),
                  let initFn: InitFn = instanceIMP(forClass: cls, selector: initSel),
                  let raw = allocFn(cls, allocSel) else {
                return nil
            }
            return initFn(raw, initSel)?.takeRetainedValue()
        }

        private static func createMode(_ cls: AnyClass, width: UInt32, height: UInt32, refreshRate: Double) -> AnyObject? {
            let allocSel = NSSelectorFromString("alloc")
            let initSel = NSSelectorFromString("initWithWidth:height:refreshRate:")
            guard let allocFn: AllocFn = classIMP(cls, selector: allocSel),
                  let initFn: InitModeFn = instanceIMP(forClass: cls, selector: initSel),
                  let raw = allocFn(cls, allocSel) else {
                return nil
            }
            return initFn(raw, initSel, width, height, refreshRate)?.takeRetainedValue()
        }

        private static func createDisplayObject(_ cls: AnyClass, descriptor: AnyObject) -> AnyObject? {
            let allocSel = NSSelectorFromString("alloc")
            let initSel = NSSelectorFromString("initWithDescriptor:")
            guard let allocFn: AllocFn = classIMP(cls, selector: allocSel),
                  let initFn: InitDisplayFn = instanceIMP(forClass: cls, selector: initSel),
                  let raw = allocFn(cls, allocSel) else {
                return nil
            }
            return initFn(raw, initSel, descriptor)?.takeRetainedValue()
        }

        private static func callSetName(_ obj: AnyObject, _ name: String, _ value: NSString) {
            let sel = NSSelectorFromString(name)
            if let fn: SetNameFn = instanceIMP(obj, selector: sel) { fn(obj, sel, value) }
        }

        private static func callSetUInt32(_ obj: AnyObject, _ name: String, _ value: UInt32) {
            let sel = NSSelectorFromString(name)
            if let fn: SetUInt32Fn = instanceIMP(obj, selector: sel) { fn(obj, sel, value) }
        }

        private static func callSetSize(_ obj: AnyObject, _ name: String, _ value: CGSize) {
            let sel = NSSelectorFromString(name)
            if let fn: SetSizeFn = instanceIMP(obj, selector: sel) { fn(obj, sel, value) }
        }

        private static func callSetPoint(_ obj: AnyObject, _ name: String, _ value: CGPoint) {
            let sel = NSSelectorFromString(name)
            if let fn: SetPointFn = instanceIMP(obj, selector: sel) { fn(obj, sel, value) }
        }

        private static func callSetQueue(_ obj: AnyObject, _ name: String, _ value: DispatchQueue) {
            let sel = NSSelectorFromString(name)
            if let fn: SetQueueFn = instanceIMP(obj, selector: sel) { fn(obj, sel, value) }
        }

        private static func callSetArray(_ obj: AnyObject, _ name: String, _ value: NSArray) {
            let sel = NSSelectorFromString(name)
            if let fn: SetArrayFn = instanceIMP(obj, selector: sel) { fn(obj, sel, value) }
        }

        private static func callSetTerminationHandler(_ obj: AnyObject, _ name: String, _ block: @escaping TerminationBlock) {
            let sel = NSSelectorFromString(name)
            if let fn: SetTerminationHandlerFn = instanceIMP(obj, selector: sel) { fn(obj, sel, block) }
        }

        private static func classIMP<Fn>(_ cls: AnyClass, selector: Selector) -> Fn? {
            guard let method = class_getClassMethod(cls, selector) else { return nil }
            return unsafeBitCast(method_getImplementation(method), to: Fn.self)
        }

        private static func instanceIMP<Fn>(forClass cls: AnyClass, selector: Selector) -> Fn? {
            guard let method = class_getInstanceMethod(cls, selector) else { return nil }
            return unsafeBitCast(method_getImplementation(method), to: Fn.self)
        }

        private static func instanceIMP<Fn>(_ obj: AnyObject, selector: Selector) -> Fn? {
            guard let cls = object_getClass(obj),
                  let method = class_getInstanceMethod(cls, selector) else { return nil }
            return unsafeBitCast(method_getImplementation(method), to: Fn.self)
        }
    }
}
