// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import Carbon.HIToolbox
import CoreGraphics
import Foundation
import IOKit
import IOKit.hid
import OSLog

/// Two-layer native macOS keyboard remapper:
/// - **Layer 1 (Kernel HID / `hidutil`):** zero-latency 1-to-1 key swaps per
///   physical keyboard scope (`All`, `Built-In`, `External`, or specific VID/PID),
///   working even inside Secure Input / password fields, with crash recovery.
/// - **Layer 2 (`CGEventTap`):** Windows Keyboard Mode (`Home`/`End` line
///   navigation, optional `Ctrl→Cmd` outside terminals), Dual-Role Tap/Hold
///   modifier keys, per-app shortcut & quick-action rules, and instant
///   `⌃⌥⌘Esc` emergency Panic Reset.
final class KeyRemapperService: ObservableObject {
    static let shared = KeyRemapperService()

    @Published private(set) var isRunning = false
    @Published private(set) var state: KeyRemapperSupport.PersistedState
    @Published private(set) var detectedKeyboards: [KeyRemapperSupport.DetectedKeyboard] = []
    @Published private(set) var lastPanicResetAt: Date?
    @Published private(set) var lastHIDError: String?

    private static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "dev.aleramos.vorssaint-utils-intel",
        category: "key-remapper"
    )

    private let hidQueue = DispatchQueue(label: "dev.aleramos.vorssaint-utils-intel.key-remapper-hid")
    private let stateLock = NSLock()
    private let lifecycleLock = NSLock()

    // Cached snapshot read inside the real-time CGEventTap callback (protected by stateLock)
    private var tapStateSnapshot: KeyRemapperSupport.PersistedState
    private var tapEnabledSnapshot = false
    private var cachedFrontmostBundleID: String?
    private var dualRoleMachine = KeyRemapperSupport.DualRoleStateMachine()

    // EventTap thread & lifecycle (protected by lifecycleLock)
    private var tap: CFMachPort?
    private var tapRunLoop: CFRunLoop?
    private var tapThread: Thread?
    private var shouldStopTapThread = false
    private var pendingTapRestart = false

    // Observers & HID hotplug discovery
    private var workspaceObservers: [NSObjectProtocol] = []
    private var hidManager: IOHIDManager?
    private var hidReapplyDebounce: DispatchWorkItem?
    private var appliedHIDMatchingScopes: Set<String> = []

    private init() {
        let loaded = KeyRemapperSupport.decodeState(
            from: UserDefaults.standard.data(forKey: DefaultsKey.keyRemapperState)
        )
        self.state = loaded
        self.tapStateSnapshot = loaded
        self.cachedFrontmostBundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let dirty = UserDefaults.standard.stringArray(forKey: DefaultsKey.keyRemapperDirtyHIDScopes) ?? []
        self.appliedHIDMatchingScopes = Set(dirty)
        SessionActivity.shared.onChange { [weak self] _ in
            self?.syncWithPreferences()
        }
    }

    // MARK: - Public Lifecycle

    func syncWithPreferences() {
        let enabled = AppFeature.superKey.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.keyRemapperEnabled)
            && SessionActivity.shared.isActive

        refreshDetectedKeyboards()

        let currentState = state
        stateLock.withLock {
            tapStateSnapshot = currentState
            tapEnabledSnapshot = enabled
            if !enabled { dualRoleMachine.reset() }
        }

        if !enabled {
            stop(synchronously: false)
            return
        }

        installWorkspaceAndHIDObserversIfNeeded()
        applyHIDMappingsAsync()

        if needsEventTap(for: currentState) && AXIsProcessTrusted() {
            startEventTapIfNeeded()
        } else {
            stopEventTap()
        }
        isRunning = true
    }

    func suspend() {
        stop(synchronously: true)
    }

    /// Emergency Panic Reset (`⌃⌥⌘Esc` or UI button): immediately disables
    /// Key Remapper, stops the event tap and restores original HID tables.
    func triggerPanicReset() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            Self.log.notice("Emergency Panic Reset triggered — disabling Key Remapper and restoring HID maps")
            UserDefaults.standard.set(false, forKey: DefaultsKey.keyRemapperEnabled)
            self.lastPanicResetAt = Date()
            self.stop(synchronously: false)
        }
    }

    // MARK: - State Mutations (Persisted + Live Applied)

    func updateState(_ mutate: (inout KeyRemapperSupport.PersistedState) -> Void) {
        var next = state
        mutate(&next)
        state = next
        if let encoded = KeyRemapperSupport.encodeState(next) {
            UserDefaults.standard.set(encoded, forKey: DefaultsKey.keyRemapperState)
        }
        syncWithPreferences()
    }

    func addOrReplaceHIDRule(source: KeyRemapperSupport.HIDKey,
                             destination: KeyRemapperSupport.HIDKey,
                             scope: KeyRemapperSupport.DeviceScope) {
        guard source != destination else { return }
        updateState { st in
            st.hidRules.removeAll { $0.source == source && $0.scope == scope }
            st.hidRules.append(KeyRemapperSupport.HIDRemapRule(
                source: source,
                destination: destination,
                scope: scope,
                enabled: true
            ))
        }
    }

    func removeHIDRule(id: UUID) {
        updateState { $0.hidRules.removeAll { $0.id == id } }
    }

    func toggleHIDRule(id: UUID) {
        updateState { st in
            if let idx = st.hidRules.firstIndex(where: { $0.id == id }) {
                st.hidRules[idx].enabled.toggle()
            }
        }
    }

    func toggleDualRolePreset(_ preset: KeyRemapperSupport.DualRolePreset) {
        updateState { st in
            if let idx = st.dualRoleRules.firstIndex(where: { $0.preset == preset }) {
                st.dualRoleRules[idx].enabled.toggle()
            } else {
                st.dualRoleRules.append(KeyRemapperSupport.DualRoleRule(preset: preset, enabled: true))
            }
        }
    }

    func isDualRolePresetEnabled(_ preset: KeyRemapperSupport.DualRolePreset) -> Bool {
        state.dualRoleRules.contains { $0.preset == preset && $0.enabled }
    }

    func addActionRule(_ rule: KeyRemapperSupport.KeyActionRule) {
        updateState { $0.actionRules.append(rule) }
    }

    func removeActionRule(id: UUID) {
        updateState { $0.actionRules.removeAll { $0.id == id } }
    }

    func toggleActionRule(id: UUID) {
        updateState { st in
            if let idx = st.actionRules.firstIndex(where: { $0.id == id }) {
                st.actionRules[idx].enabled.toggle()
            }
        }
    }

    func setPreferredLayout(_ layout: KeyRemapperSupport.KeyboardLayoutKind) {
        updateState { $0.preferredLayout = layout }
    }

    func refreshDetectedKeyboards() {
        let list = Self.enumerateConnectedKeyboards()
        if Thread.isMainThread {
            detectedKeyboards = list
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.detectedKeyboards = list
            }
        }
    }

    // MARK: - Internal Stop / Recovery

    private func stop(synchronously: Bool) {
        hidReapplyDebounce?.cancel()
        hidReapplyDebounce = nil
        stateLock.withLock {
            tapEnabledSnapshot = false
            dualRoleMachine.reset()
        }
        stopEventTap()
        removeWorkspaceAndHIDObservers()
        clearOwnedHIDMappings(synchronously: synchronously)
        if Thread.isMainThread {
            isRunning = false
        } else {
            DispatchQueue.main.async { [weak self] in self?.isRunning = false }
        }
    }

    private func needsEventTap(for st: KeyRemapperSupport.PersistedState) -> Bool {
        if st.windowsMode.enabled && (st.windowsMode.homeEndLineNavigation || st.windowsMode.ctrlCopyPasteOutsideTerminals) {
            return true
        }
        if st.dualRoleRules.contains(where: \.enabled) { return true }
        if st.actionRules.contains(where: \.enabled) { return true }
        // Keep the tap active while Key Remapper is running so Panic Reset (⌃⌥⌘Esc) always responds.
        return !st.hidRules.filter(\.enabled).isEmpty || st.windowsMode.enabled
    }

    // MARK: - Layer 1: Kernel HID (`hidutil`) Engine with Crash Recovery

    private func protectedSuperKeyUsage() -> UInt64? {
        guard UserDefaults.standard.bool(forKey: DefaultsKey.superKeyEnabled) else { return nil }
        let src = SuperKeySource.sanitized(UserDefaults.standard.string(forKey: DefaultsKey.superKeySource))
        return src.usage
    }

    private func applyHIDMappingsAsync() {
        let currentState = state
        let protectedUsage = protectedSuperKeyUsage()
        let desiredGroups = KeyRemapperSupport.effectiveHIDPairsByScope(
            rules: currentState.hidRules,
            windowsMode: currentState.windowsMode,
            protectedSuperKeyUsage: protectedUsage
        )
        let desiredMatchingArgs = Set(desiredGroups.map { $0.scope.hidutilMatchingArgument })

        hidQueue.async { [weak self] in
            guard let self else { return }
            let staleScopes = self.appliedHIDMatchingScopes.subtracting(desiredMatchingArgs)
            for matchArg in staleScopes {
                _ = Self.runHidutil(matching: matchArg, argument: KeyRemapperSupport.hidutilSetArgument(pairs: []))
                self.appliedHIDMatchingScopes.remove(matchArg)
            }

            var anyFailure: String?
            for group in desiredGroups {
                let matchArg = group.scope.hidutilMatchingArgument
                var pairs = group.pairs
                // Preserve SuperKey's own mapping if applying to `.allKeyboards` while SuperKey is active.
                if group.scope == .allKeyboards, let protectedUsage {
                    pairs.append((src: protectedUsage, dst: SuperKeySupport.triggerUsage))
                }
                let ok = Self.runHidutil(
                    matching: matchArg,
                    argument: KeyRemapperSupport.hidutilSetArgument(pairs: pairs)
                )
                if ok {
                    self.appliedHIDMatchingScopes.insert(matchArg)
                } else {
                    anyFailure = "hidutil failed for \(group.scope.matchingKey)"
                }
            }
            self.persistDirtyHIDScopes()
            DispatchQueue.main.async { [weak self] in
                self?.lastHIDError = anyFailure
            }
        }
    }

    private func clearOwnedHIDMappings(synchronously: Bool) {
        let work = { [weak self] in
            guard let self else { return }
            let scopesToClear = self.appliedHIDMatchingScopes
            guard !scopesToClear.isEmpty else { return }
            let protectedUsage = self.protectedSuperKeyUsage()
            for matchArg in scopesToClear {
                var remaining: [(src: UInt64, dst: UInt64)] = []
                if matchArg == "keyboard", let protectedUsage {
                    remaining.append((src: protectedUsage, dst: SuperKeySupport.triggerUsage))
                }
                _ = Self.runHidutil(
                    matching: matchArg,
                    argument: KeyRemapperSupport.hidutilSetArgument(pairs: remaining)
                )
            }
            self.appliedHIDMatchingScopes.removeAll()
            self.persistDirtyHIDScopes()
        }
        if synchronously {
            hidQueue.sync(execute: work)
        } else {
            hidQueue.async(execute: work)
        }
    }

    private func persistDirtyHIDScopes() {
        let list = Array(appliedHIDMatchingScopes).sorted()
        if list.isEmpty {
            UserDefaults.standard.removeObject(forKey: DefaultsKey.keyRemapperDirtyHIDScopes)
        } else {
            UserDefaults.standard.set(list, forKey: DefaultsKey.keyRemapperDirtyHIDScopes)
        }
    }

    private static func runHidutil(matching: String, argument: String) -> Bool {
        let result = BoundedProcessRunner.run(
            "/usr/bin/hidutil",
            ["property", "--matching", matching, "--set", argument],
            timeout: 4,
            maxOutputBytes: 256 * 1024
        )
        return result.status == 0
    }

    // MARK: - Physical Keyboard Discovery & Hotplug Observers

    static func enumerateConnectedKeyboards() -> [KeyRemapperSupport.DetectedKeyboard] {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matching: [String: Any] = [
            kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop,
            kIOHIDDeviceUsageKey: kHIDUsage_GD_Keyboard,
        ]
        IOHIDManagerSetDeviceMatching(manager, matching as CFDictionary)
        guard IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            return []
        }
        defer { IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone)) }

        guard let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else { return [] }
        var seen = Set<String>()
        var result: [KeyRemapperSupport.DetectedKeyboard] = []
        for device in devices {
            let vid = (IOHIDDeviceGetProperty(device, kIOHIDVendorIDKey as CFString) as? NSNumber)?.intValue ?? 0
            let pid = (IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? NSNumber)?.intValue ?? 0
            guard vid > 0 || pid > 0 else { continue }
            let name = (IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? "Keyboard"
            let builtInNum = IOHIDDeviceGetProperty(device, kIOHIDBuiltInKey as CFString) as? NSNumber
            let isBuiltIn = (builtInNum?.boolValue ?? false) || name.localizedCaseInsensitiveContains("Internal Keyboard")
            let key = "\(vid):\(pid)"
            if seen.insert(key).inserted {
                result.append(KeyRemapperSupport.DetectedKeyboard(
                    vendorID: vid,
                    productID: pid,
                    productName: name.isEmpty ? "Keyboard" : name,
                    isBuiltIn: isBuiltIn
                ))
            }
        }
        return result.sorted { lhs, rhs in
            if lhs.isBuiltIn != rhs.isBuiltIn { return lhs.isBuiltIn }
            return lhs.productName.localizedCaseInsensitiveCompare(rhs.productName) == .orderedAscending
        }
    }

    private func installWorkspaceAndHIDObserversIfNeeded() {
        if workspaceObservers.isEmpty {
            let ws = NSWorkspace.shared.notificationCenter
            let appObs = ws.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                let bundleID = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
                self?.stateLock.withLock { self?.cachedFrontmostBundleID = bundleID }
            }
            let wakeObs = ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                self?.scheduleHIDReapply(delay: 1.0)
            }
            workspaceObservers = [appObs, wakeObs]
        }

        if hidManager == nil {
            let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
            let matching: [String: Any] = [
                kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop,
                kIOHIDDeviceUsageKey: kHIDUsage_GD_Keyboard,
            ]
            IOHIDManagerSetDeviceMatching(manager, matching as CFDictionary)
            let context = Unmanaged.passUnretained(self).toOpaque()
            let callback: IOHIDDeviceCallback = { ctx, _, _, _ in
                guard let ctx else { return }
                let service = Unmanaged<KeyRemapperService>.fromOpaque(ctx).takeUnretainedValue()
                DispatchQueue.main.async {
                    service.refreshDetectedKeyboards()
                    service.scheduleHIDReapply(delay: 0.6)
                }
            }
            IOHIDManagerRegisterDeviceMatchingCallback(manager, callback, context)
            IOHIDManagerRegisterDeviceRemovalCallback(manager, callback, context)
            IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            _ = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
            hidManager = manager
        }
    }

    private func removeWorkspaceAndHIDObservers() {
        let ws = NSWorkspace.shared.notificationCenter
        for obs in workspaceObservers { ws.removeObserver(obs) }
        workspaceObservers.removeAll()
        if let manager = hidManager {
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
            hidManager = nil
        }
    }

    private func scheduleHIDReapply(delay: TimeInterval) {
        hidReapplyDebounce?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.stateLock.withLock({ self.tapEnabledSnapshot }) else { return }
            self.applyHIDMappingsAsync()
        }
        hidReapplyDebounce = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    // MARK: - Layer 2: Real-Time CGEventTap Engine

    private func startEventTapIfNeeded() {
        let thread = lifecycleLock.withLock { () -> Thread? in
            if let existing = tap, CGEvent.tapIsEnabled(tap: existing), !shouldStopTapThread {
                return nil
            }
            if tapThread != nil {
                if shouldStopTapThread { pendingTapRestart = true }
                return nil
            }
            shouldStopTapThread = false
            pendingTapRestart = false
            let t = Thread { [weak self] in self?.runEventTap() }
            t.name = "Vorssaint Key Remapper"
            t.qualityOfService = .userInteractive
            tapThread = t
            return t
        }
        thread?.start()
    }

    private func stopEventTap() {
        let snapshot = lifecycleLock.withLock { () -> (CFRunLoop?, CFMachPort?, Bool) in
            shouldStopTapThread = true
            pendingTapRestart = false
            return (tapRunLoop, tap, tapThread != nil)
        }
        if let tap = snapshot.1 { CGEvent.tapEnable(tap: tap, enable: false) }
        if let rl = snapshot.0 {
            CFRunLoopPerformBlock(rl, CFRunLoopMode.commonModes.rawValue) {
                CFRunLoopStop(rl)
            }
            CFRunLoopWakeUp(rl)
        } else if !snapshot.2 {
            lifecycleLock.withLock {
                shouldStopTapThread = false
                tapThread = nil
            }
        }
    }

    private func runEventTap() {
        autoreleasepool {
            let runLoop = CFRunLoopGetCurrent()
            lifecycleLock.withLock { tapRunLoop = runLoop }
            guard !lifecycleLock.withLock({ shouldStopTapThread }) else {
                if clearEventTapThread() { DispatchQueue.main.async { [weak self] in self?.syncWithPreferences() } }
                return
            }

            let mask = (CGEventMask(1) << CGEventType.keyDown.rawValue)
                | (CGEventMask(1) << CGEventType.keyUp.rawValue)
                | (CGEventMask(1) << CGEventType.flagsChanged.rawValue)

            guard let createdTap = CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: mask,
                callback: { _, type, event, userInfo in
                    guard let userInfo else { return Unmanaged.passUnretained(event) }
                    let service = Unmanaged<KeyRemapperService>.fromOpaque(userInfo).takeUnretainedValue()
                    return service.handleEvent(type: type, event: event)
                },
                userInfo: Unmanaged.passUnretained(self).toOpaque()
            ) else {
                _ = clearEventTapThread()
                return
            }

            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, createdTap, 0)
            lifecycleLock.withLock { tap = createdTap }
            CFRunLoopAddSource(runLoop, source, .commonModes)
            CGEvent.tapEnable(tap: createdTap, enable: true)
            if lifecycleLock.withLock({ shouldStopTapThread }) {
                CGEvent.tapEnable(tap: createdTap, enable: false)
            } else {
                CFRunLoopRun()
            }
            CGEvent.tapEnable(tap: createdTap, enable: false)
            CFRunLoopRemoveSource(runLoop, source, .commonModes)
            CFMachPortInvalidate(createdTap)
            if clearEventTapThread() {
                DispatchQueue.main.async { [weak self] in self?.syncWithPreferences() }
            }
        }
    }

    private func clearEventTapThread() -> Bool {
        lifecycleLock.withLock {
            let restart = pendingTapRestart
            tap = nil
            tapRunLoop = nil
            tapThread = nil
            shouldStopTapThread = false
            pendingTapRestart = false
            return restart
        }
    }

    private func handleEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            let currentTap = lifecycleLock.withLock { shouldStopTapThread ? nil : tap }
            if let currentTap { CGEvent.tapEnable(tap: currentTap, enable: true) }
            return Unmanaged.passUnretained(event)
        }

        if OwnKeyEvent.isPosted(event) {
            return Unmanaged.passUnretained(event)
        }

        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        let mods = Self.modifierMask(from: event.flags)

        let (enabled, snapshot, frontBundle) = stateLock.withLock {
            (tapEnabledSnapshot, tapStateSnapshot, cachedFrontmostBundleID)
        }
        guard enabled else { return Unmanaged.passUnretained(event) }

        // 1. Emergency Panic Reset: ⌃⌥⌘Esc
        if type == .keyDown && KeyRemapperSupport.isPanicResetChord(keyCode: keyCode, modifiers: mods) {
            triggerPanicReset()
            return nil
        }

        // 2. Dual-Role Tap vs Hold modifier state machine
        if type == .flagsChanged {
            let isDown = Self.isModifierKeyDown(keyCode: keyCode, flags: event.flags)
            let firedPreset = stateLock.withLock {
                dualRoleMachine.handleModifierChange(
                    keyCode: keyCode,
                    isDown: isDown,
                    now: ProcessInfo.processInfo.systemUptime,
                    rules: snapshot.dualRoleRules
                )
            }
            if let preset = firedPreset {
                let output = preset.tapOutput
                DispatchQueue.main.async {
                    Self.postSyntheticKey(
                        keyCode: output.keyCode,
                        modifiers: output.needsShift ? [.shift] : []
                    )
                }
            }
            return Unmanaged.passUnretained(event)
        }

        // Any non-modifier key cancels a pending solo modifier tap.
        stateLock.withLock { dualRoleMachine.handleNonModifierKeyEvent() }

        guard type == .keyDown else {
            return Unmanaged.passUnretained(event)
        }

        // 3. Per-App & Global Shortcut / Quick Action Rules
        if let rule = KeyRemapperSupport.matchingActionRule(
            keyCode: keyCode,
            modifiers: mods,
            frontmostBundleID: frontBundle,
            in: snapshot.actionRules
        ) {
            DispatchQueue.main.async {
                Self.executeAction(rule.action)
            }
            return nil
        }

        // 4. Windows Keyboard Mode (Home/End line nav + optional Ctrl→Cmd)
        if let replacement = KeyRemapperSupport.windowsModeReplacement(
            keyCode: keyCode,
            modifiers: mods,
            frontmostBundleID: frontBundle,
            config: snapshot.windowsMode
        ) {
            event.setIntegerValueField(.keyboardEventKeycode, value: replacement.keyCode)
            event.flags = Self.cgEventFlags(from: replacement.modifiers)
            return Unmanaged.passUnretained(event)
        }

        return Unmanaged.passUnretained(event)
    }

    // MARK: - Synthetic Key & Action Execution

    private static func modifierMask(from flags: CGEventFlags) -> KeyRemapperSupport.ModifierMask {
        var mask: KeyRemapperSupport.ModifierMask = []
        if flags.contains(.maskControl)   { mask.insert(.control) }
        if flags.contains(.maskAlternate) { mask.insert(.option) }
        if flags.contains(.maskShift)     { mask.insert(.shift) }
        if flags.contains(.maskCommand)   { mask.insert(.command) }
        return mask
    }

    private static func cgEventFlags(from mask: KeyRemapperSupport.ModifierMask) -> CGEventFlags {
        var flags: CGEventFlags = []
        if mask.contains(.control) { flags.insert(.maskControl) }
        if mask.contains(.option)  { flags.insert(.maskAlternate) }
        if mask.contains(.shift)   { flags.insert(.maskShift) }
        if mask.contains(.command) { flags.insert(.maskCommand) }
        return flags
    }

    private static func isModifierKeyDown(keyCode: Int64, flags: CGEventFlags) -> Bool {
        switch keyCode {
        case Int64(kVK_Control), Int64(kVK_RightControl): return flags.contains(.maskControl)
        case Int64(kVK_Shift), Int64(kVK_RightShift):     return flags.contains(.maskShift)
        case Int64(kVK_Option), Int64(kVK_RightOption):   return flags.contains(.maskAlternate)
        case Int64(kVK_Command), Int64(kVK_RightCommand): return flags.contains(.maskCommand)
        default: return false
        }
    }

    private static func postSyntheticKey(keyCode: Int64, modifiers: KeyRemapperSupport.ModifierMask) {
        let source = CGEventSource(stateID: .hidSystemState)
        let flags = cgEventFlags(from: modifiers)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(keyCode), keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(keyCode), keyDown: false) else {
            return
        }
        down.flags = flags
        up.flags = flags
        down.setIntegerValueField(.eventSourceUserData, value: OwnKeyEvent.keyRemapperMarker)
        up.setIntegerValueField(.eventSourceUserData, value: OwnKeyEvent.keyRemapperMarker)
        down.post(tap: .cgSessionEventTap)
        up.post(tap: .cgSessionEventTap)
    }

    private static func postMediaKey(_ nxKeyType: Int) {
        func send(down: Bool) {
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0xA00 : 0xB00)
            let data1 = (nxKeyType << 16) | ((down ? 0xA : 0xB) << 8)
            guard let ev = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: flags,
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: data1,
                data2: -1
            ) else { return }
            ev.cgEvent?.post(tap: .cgSessionEventTap)
        }
        send(down: true)
        send(down: false)
    }

    private static func executeAction(_ action: KeyRemapperSupport.RuleAction) {
        switch action {
        case .sendKey(let keyCode, let modifiers):
            postSyntheticKey(keyCode: keyCode, modifiers: modifiers)
        case .toggleKeepAwake:
            if AppFeature.keepAwake.isAvailable { KeepAwakeManager.shared.toggle() }
        case .cycleDisplayProfile:
            if AppFeature.displayStudio.isAvailable { DisplayStudioService.shared.cycleNextProfile() }
        case .cycleWorkspaceProfile:
            WidgetSnapshotPublisher.shared.onCycleWorkspaceProfile?()
        case .openCommandBar:
            if AppFeature.commandBar.isAvailable { CommandBarService.shared.toggle() }
        case .mediaPlayPause:
            postMediaKey(16) // NX_KEYTYPE_PLAY
        case .mediaNext:
            postMediaKey(17) // NX_KEYTYPE_NEXT
        case .mediaPrevious:
            postMediaKey(18) // NX_KEYTYPE_PREVIOUS
        case .toggleMute:
            postMediaKey(7)  // NX_KEYTYPE_MUTE
        }
    }
}
