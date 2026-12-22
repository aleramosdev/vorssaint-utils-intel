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

/// Native Magic Mouse & Pro Pointer Engine:
/// - Discovers connected Magic Mouse, Trackpad and external mice via `IOHIDManager` (VID/PID)
/// - Gracefully loads `MultitouchSupport` via `dlopen`/`dlsym` exclusively for
///   external Magic Mouse devices (`MTDeviceIsBuiltIn == 0`), recognizing 3-Finger Tap,
///   TipTap Left/Right, 2-Finger Vertical Swipes, 3-Finger Horizontal Swipes and Edge Guard
/// - Runs a dedicated `.userInteractive` `CGEventTap` for:
///   - Edge/Palm Guard (blocks phantom horizontal scroll while resting on Magic Mouse edges)
///   - Custom Acceleration Curve & Sensitivity scaling on external mice
///   - Side-button Click-and-Drag Window & Spaces gestures (integrated with `WindowLayoutService`)
final class MagicMouseProService: ObservableObject {
    static let shared = MagicMouseProService()

    @Published private(set) var isRunning = false
    @Published private(set) var state: MagicMouseSupport.PersistedState
    @Published private(set) var detectedDevices: [MagicMouseSupport.DetectedPointerDevice] = []
    @Published private(set) var multitouchAvailable = false
    @Published private(set) var hasExternalMultitouchDevice = false

    private static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "dev.aleramos.vorssaint-utils-intel",
        category: "magic-mouse-pro"
    )

    private let stateLock = NSLock()
    private let lifecycleLock = NSLock()

    // Tap & Multitouch state (guarded by stateLock)
    private var tapStateSnapshot: MagicMouseSupport.PersistedState
    private var recognizer = MagicMouseSupport.GestureRecognizer()
    private var edgeGuardActive = false
    private var edgeGuardUpdatedAt: TimeInterval = 0
    private var dragTracker = MagicMouseSupport.DragGestureTracker()

    // Dedicated CGEventTap thread (guarded by lifecycleLock)
    private var tap: CFMachPort?
    private var tapRunLoop: CFRunLoop?
    private var tapThread: Thread?
    private var shouldStopTapThread = false
    private var pendingTapRestart = false

    // External Multitouch devices & HID hotplug
    private var attachedMTDevices: [UnsafeMutableRawPointer] = []
    private var hidManager: IOHIDManager?

    private init() {
        let loaded = MagicMouseSupport.decodeState(
            from: UserDefaults.standard.data(forKey: DefaultsKey.magicMouseProState)
        )
        self.state = loaded
        self.tapStateSnapshot = loaded
        self.multitouchAvailable = MagicMouseMTBridge.available
        self.recognizer.edgeGuardMargin = loaded.edgeGuardEnabled ? Float(loaded.edgeGuardMarginPercent) / 100.0 : 0
        SessionActivity.shared.onChange { [weak self] _ in
            self?.syncWithPreferences()
        }
    }

    // MARK: - Lifecycle

    func syncWithPreferences() {
        refreshDetectedDevices()

        let current = state
        let wantsAny = (current.magicMouseEnabled
            || current.customCurveEnabled
            || current.dragGestures.enabled)
            && SessionActivity.shared.isActive

        stateLock.withLock {
            tapStateSnapshot = current
            recognizer.edgeGuardMargin = current.edgeGuardEnabled
                ? Float(min(max(current.edgeGuardMarginPercent, 0), 22)) / 100.0
                : 0
            if !current.magicMouseEnabled {
                recognizer.resetAll()
                edgeGuardActive = false
            }
            if !current.dragGestures.enabled {
                _ = dragTracker.finish()
            }
        }

        guard wantsAny else {
            stop()
            return
        }

        installHIDHotplugIfNeeded()

        if current.magicMouseEnabled && MagicMouseMTBridge.available {
            startExternalMultitouch()
        } else {
            stopExternalMultitouch()
        }

        let needsTap = (current.magicMouseEnabled && current.edgeGuardEnabled)
            || current.customCurveEnabled
            || current.dragGestures.enabled

        if needsTap && AXIsProcessTrusted() {
            startEventTapIfNeeded()
        } else {
            stopEventTap()
        }
        isRunning = true
    }

    func suspend() {
        stop()
    }

    private func stop() {
        stopEventTap()
        stopExternalMultitouch()
        removeHIDHotplug()
        stateLock.withLock {
            recognizer.resetAll()
            edgeGuardActive = false
            _ = dragTracker.finish()
        }
        if Thread.isMainThread {
            isRunning = false
        } else {
            DispatchQueue.main.async { [weak self] in self?.isRunning = false }
        }
    }

    // MARK: - State Mutations

    func updateState(_ mutate: (inout MagicMouseSupport.PersistedState) -> Void) {
        var next = state
        mutate(&next)
        state = next
        if let encoded = MagicMouseSupport.encodeState(next) {
            UserDefaults.standard.set(encoded, forKey: DefaultsKey.magicMouseProState)
        }
        syncWithPreferences()
    }

    func setAction(_ action: MagicMouseSupport.GestureAction, for gesture: MagicMouseSupport.GestureKind) {
        updateState { $0.gestureActions[gesture] = action }
    }

    func upsertDeviceProfile(for device: MagicMouseSupport.DetectedPointerDevice,
                             preset: MagicMouseSupport.MouseCurvePreset,
                             sensitivity: Double,
                             enabled: Bool) {
        updateState { st in
            let profile = MagicMouseSupport.MouseDeviceProfile(
                id: device.id,
                deviceName: device.productName,
                curvePreset: preset,
                sensitivity: sensitivity,
                customCurveEnabled: enabled
            )
            st.deviceProfiles.removeAll { $0.id == device.id }
            st.deviceProfiles.append(profile)
            st.activeCurvePreset = preset
            st.sensitivity = sensitivity
            st.customCurveEnabled = enabled
        }
    }

    func refreshDetectedDevices() {
        let list = Self.enumerateConnectedPointers()
        if Thread.isMainThread {
            detectedDevices = list
        } else {
            DispatchQueue.main.async { [weak self] in self?.detectedDevices = list }
        }
    }

    // MARK: - HID Pointer Device Discovery (VID/PID)

    static func enumerateConnectedPointers() -> [MagicMouseSupport.DetectedPointerDevice] {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matches: [[String: Any]] = [
            [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_Mouse],
            [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_Pointer],
        ]
        IOHIDManagerSetDeviceMatchingMultiple(manager, matches as CFArray)
        guard IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            return []
        }
        defer { IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone)) }

        guard let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else { return [] }
        var seen = Set<String>()
        var result: [MagicMouseSupport.DetectedPointerDevice] = []
        for device in devices {
            let vid = (IOHIDDeviceGetProperty(device, kIOHIDVendorIDKey as CFString) as? NSNumber)?.intValue ?? 0
            let pid = (IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? NSNumber)?.intValue ?? 0
            guard vid > 0 || pid > 0 else { continue }
            let rawName = (IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? "Mouse"
            let builtInNum = IOHIDDeviceGetProperty(device, kIOHIDBuiltInKey as CFString) as? NSNumber
            let isBuiltIn = builtInNum?.boolValue ?? false
            let kind = MagicMouseSupport.DetectedPointerDevice.classify(
                vendorID: vid,
                productID: pid,
                productName: rawName,
                isBuiltIn: isBuiltIn
            )
            let key = "\(vid):\(pid)"
            if seen.insert(key).inserted {
                result.append(MagicMouseSupport.DetectedPointerDevice(
                    vendorID: vid,
                    productID: pid,
                    productName: rawName.isEmpty ? "Mouse" : rawName,
                    kind: kind,
                    isBuiltIn: isBuiltIn
                ))
            }
        }
        return result.sorted { lhs, rhs in
            if (lhs.kind == .magicMouse) != (rhs.kind == .magicMouse) { return lhs.kind == .magicMouse }
            if lhs.isBuiltIn != rhs.isBuiltIn { return !lhs.isBuiltIn }
            return lhs.productName.localizedCaseInsensitiveCompare(rhs.productName) == .orderedAscending
        }
    }

    private func installHIDHotplugIfNeeded() {
        guard hidManager == nil else { return }
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matches: [[String: Any]] = [
            [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_Mouse],
            [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_Pointer],
        ]
        IOHIDManagerSetDeviceMatchingMultiple(manager, matches as CFArray)
        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOHIDDeviceCallback = { ctx, _, _, _ in
            guard let ctx else { return }
            let svc = Unmanaged<MagicMouseProService>.fromOpaque(ctx).takeUnretainedValue()
            DispatchQueue.main.async {
                svc.refreshDetectedDevices()
                if svc.state.magicMouseEnabled && MagicMouseMTBridge.available {
                    svc.stopExternalMultitouch()
                    svc.startExternalMultitouch()
                }
            }
        }
        IOHIDManagerRegisterDeviceMatchingCallback(manager, callback, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, callback, context)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        _ = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        hidManager = manager
    }

    private func removeHIDHotplug() {
        guard let manager = hidManager else { return }
        IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        hidManager = nil
    }

    // MARK: - External Magic Mouse Multitouch Bridge

    private func startExternalMultitouch() {
        guard attachedMTDevices.isEmpty else { return }
        let externals = MagicMouseMTBridge.externalDevices()
        hasExternalMultitouchDevice = !externals.isEmpty
        for dev in externals {
            MagicMouseMTBridge.register(dev, magicMouseContactCallback)
            MagicMouseMTBridge.start(dev)
            attachedMTDevices.append(dev)
        }
    }

    private func stopExternalMultitouch() {
        for dev in attachedMTDevices {
            MagicMouseMTBridge.register(dev, nil)
            MagicMouseMTBridge.stop(dev)
        }
        attachedMTDevices.removeAll()
        hasExternalMultitouchDevice = false
    }

    fileprivate func handleContactFrame(touches: UnsafeMutableRawPointer?, count: Int) {
        let points = MagicMouseMTBridge.extractTouchPoints(touches: touches, count: count)
        let now = ProcessInfo.processInfo.systemUptime

        let actionToFire: MagicMouseSupport.GestureAction? = stateLock.withLock {
            let st = tapStateSnapshot
            guard st.magicMouseEnabled else {
                edgeGuardActive = false
                return nil
            }
            edgeGuardActive = st.edgeGuardEnabled && recognizer.isTouchInEdgeGuardOnly(points: points)
            edgeGuardUpdatedAt = now
            guard let gesture = recognizer.processFrame(points: points, now: now) else {
                return nil
            }
            let action = st.action(for: gesture)
            return action == .none ? nil : action
        }

        if let actionToFire {
            DispatchQueue.main.async {
                Self.executeGestureAction(actionToFire)
            }
        }
    }

    // MARK: - Dedicated CGEventTap (Edge Guard, Curve Scaling & Drag Gestures)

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
            t.name = "Vorssaint Magic Mouse Pro"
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
        if let port = snapshot.1 { CGEvent.tapEnable(tap: port, enable: false) }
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
                if clearTapThread() { DispatchQueue.main.async { [weak self] in self?.syncWithPreferences() } }
                return
            }

            let mask = (CGEventMask(1) << CGEventType.mouseMoved.rawValue)
                | (CGEventMask(1) << CGEventType.scrollWheel.rawValue)
                | (CGEventMask(1) << CGEventType.otherMouseDown.rawValue)
                | (CGEventMask(1) << CGEventType.otherMouseDragged.rawValue)
                | (CGEventMask(1) << CGEventType.otherMouseUp.rawValue)

            guard let createdTap = CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: mask,
                callback: { _, type, event, userInfo in
                    guard let userInfo else { return Unmanaged.passUnretained(event) }
                    let svc = Unmanaged<MagicMouseProService>.fromOpaque(userInfo).takeUnretainedValue()
                    return svc.handleEvent(type: type, event: event)
                },
                userInfo: Unmanaged.passUnretained(self).toOpaque()
            ) else {
                _ = clearTapThread()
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
            if clearTapThread() {
                DispatchQueue.main.async { [weak self] in self?.syncWithPreferences() }
            }
        }
    }

    private func clearTapThread() -> Bool {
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
            let port = lifecycleLock.withLock { shouldStopTapThread ? nil : tap }
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            return Unmanaged.passUnretained(event)
        }

        let now = ProcessInfo.processInfo.systemUptime
        let (st, edgeBlocked) = stateLock.withLock {
            (tapStateSnapshot, edgeGuardActive && (now - edgeGuardUpdatedAt) < 0.25)
        }

        // 1. Magic Mouse Edge/Palm Guard: block phantom horizontal scrolls from edge resting
        if type == .scrollWheel && st.magicMouseEnabled && st.edgeGuardEnabled && edgeBlocked {
            let horizontal = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2)
            let vertical = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
            if abs(horizontal) > 0 && abs(horizontal) >= abs(vertical) {
                event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: 0)
                event.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: 0)
                event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: 0)
                if abs(vertical) < 0.001 {
                    return nil
                }
            }
            return Unmanaged.passUnretained(event)
        }

        // 2. Custom Acceleration Curve & Sensitivity Scaling (external mouse motion)
        if type == .mouseMoved && st.customCurveEnabled {
            let dx = event.getDoubleValueField(.mouseEventDeltaX)
            let dy = event.getDoubleValueField(.mouseEventDeltaY)
            if dx != 0 || dy != 0 {
                let scaled = MagicMouseSupport.transformDelta(
                    dx: dx,
                    dy: dy,
                    preset: st.activeCurvePreset,
                    sensitivity: st.sensitivity
                )
                event.setDoubleValueField(.mouseEventDeltaX, value: scaled.dx)
                event.setDoubleValueField(.mouseEventDeltaY, value: scaled.dy)
            }
            return Unmanaged.passUnretained(event)
        }

        // 3. Side-Button Click-and-Drag Window Gestures
        if st.dragGestures.enabled {
            let button = event.getIntegerValueField(.mouseEventButtonNumber)
            if button == st.dragGestures.buttonNumber {
                let loc = event.location
                switch type {
                case .otherMouseDown:
                    stateLock.withLock { dragTracker.begin(x: loc.x, y: loc.y) }
                    return Unmanaged.passUnretained(event)
                case .otherMouseDragged:
                    let dir = stateLock.withLock {
                        dragTracker.update(x: loc.x, y: loc.y, threshold: st.dragGestures.thresholdPoints)
                    }
                    if let dir {
                        let action = st.dragGestures.action(for: dir)
                        if action != .none {
                            DispatchQueue.main.async {
                                Self.executeDragWindowAction(action)
                            }
                        }
                        return nil
                    }
                    return Unmanaged.passUnretained(event)
                case .otherMouseUp:
                    let triggered = stateLock.withLock { dragTracker.finish() }
                    return triggered != nil ? nil : Unmanaged.passUnretained(event)
                default:
                    break
                }
            }
        }

        return Unmanaged.passUnretained(event)
    }

    // MARK: - Action Execution

    private static func executeGestureAction(_ action: MagicMouseSupport.GestureAction) {
        switch action {
        case .none:
            return
        case .middleClick:
            let pos = CGEvent(source: nil)?.location ?? .zero
            let src = CGEventSource(stateID: .hidSystemState)
            let down = CGEvent(mouseEventSource: src, mouseType: .otherMouseDown, mouseCursorPosition: pos, mouseButton: .center)
            let up = CGEvent(mouseEventSource: src, mouseType: .otherMouseUp, mouseCursorPosition: pos, mouseButton: .center)
            down?.post(tap: .cghidEventTap)
            up?.post(tap: .cghidEventTap)
        case .previousTab:
            postKey(CGKeyCode(kVK_Tab), flags: [.maskControl, .maskShift])
        case .nextTab:
            postKey(CGKeyCode(kVK_Tab), flags: [.maskControl])
        case .navigateBack:
            postKey(CGKeyCode(kVK_ANSI_LeftBracket), flags: [.maskCommand])
        case .navigateForward:
            postKey(CGKeyCode(kVK_ANSI_RightBracket), flags: [.maskCommand])
        case .missionControl:
            postKey(CGKeyCode(kVK_UpArrow), flags: [.maskControl])
        case .appExpose:
            postKey(CGKeyCode(kVK_DownArrow), flags: [.maskControl])
        case .spaceLeft:
            postKey(CGKeyCode(kVK_LeftArrow), flags: [.maskControl])
        case .spaceRight:
            postKey(CGKeyCode(kVK_RightArrow), flags: [.maskControl])
        case .mediaPlayPause:
            postMediaKey(16)
        case .volumeUp:
            postMediaKey(0)
        case .volumeDown:
            postMediaKey(1)
        }
    }

    private static func executeDragWindowAction(_ action: MagicMouseSupport.DragWindowAction) {
        switch action {
        case .none: return
        case .maximizeWindow: _ = WindowLayoutService.shared.apply(.maximize)
        case .centerWindow: _ = WindowLayoutService.shared.apply(.center)
        case .leftHalfWindow: _ = WindowLayoutService.shared.apply(.leftHalf)
        case .rightHalfWindow: _ = WindowLayoutService.shared.apply(.rightHalf)
        case .missionControl: postKey(CGKeyCode(kVK_UpArrow), flags: [.maskControl])
        case .spaceLeft: postKey(CGKeyCode(kVK_LeftArrow), flags: [.maskControl])
        case .spaceRight: postKey(CGKeyCode(kVK_RightArrow), flags: [.maskControl])
        }
    }

    private static func postKey(_ keyCode: CGKeyCode, flags: CGEventFlags) {
        let src = CGEventSource(stateID: .hidSystemState)
        guard let down = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: false) else { return }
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
}

// MARK: - Private MultitouchSupport Dynamic Bridge (Graceful Fallback)

private func magicMouseContactCallback(_ device: UnsafeMutableRawPointer?,
                                       _ touches: UnsafeMutableRawPointer?,
                                       _ count: Int32,
                                       _ timestamp: Double,
                                       _ frame: Int32) -> Int32 {
    MagicMouseProService.shared.handleContactFrame(touches: touches, count: Int(count))
    return 0
}

private enum MagicMouseMTBridge {
    typealias ContactCallback = @convention(c) (
        UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int32, Double, Int32
    ) -> Int32
    private typealias CreateListFn = @convention(c) () -> Unmanaged<CFArray>?
    private typealias IsBuiltInFn = @convention(c) (UnsafeMutableRawPointer) -> Bool
    private typealias RegisterFn = @convention(c) (UnsafeMutableRawPointer, ContactCallback?) -> Void
    private typealias StartFn = @convention(c) (UnsafeMutableRawPointer, Int32) -> Void
    private typealias StopFn = @convention(c) (UnsafeMutableRawPointer) -> Void

    private static let handle: UnsafeMutableRawPointer? = dlopen(
        "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport",
        RTLD_NOW
    )
    private static let createListFn: CreateListFn? = symbol("MTDeviceCreateList")
    private static let isBuiltInFn: IsBuiltInFn? = symbol("MTDeviceIsBuiltIn")
    private static let registerFn: RegisterFn? = symbol("MTRegisterContactFrameCallback")
    private static let startFn: StartFn? = symbol("MTDeviceStart")
    private static let stopFn: StopFn? = symbol("MTDeviceStop")

    static var available: Bool {
        createListFn != nil && registerFn != nil && startFn != nil && stopFn != nil
    }

    static func externalDevices() -> [UnsafeMutableRawPointer] {
        guard let createListFn, let list = createListFn()?.takeRetainedValue() else { return [] }
        let count = CFArrayGetCount(list)
        var out: [UnsafeMutableRawPointer] = []
        for idx in 0..<count {
            guard let raw = CFArrayGetValueAtIndex(list, idx) else { continue }
            let dev = UnsafeMutableRawPointer(mutating: raw)
            // Only bind external multitouch devices (Magic Mouse / external Magic Trackpad)
            if let isBuiltInFn, isBuiltInFn(dev) { continue }
            out.append(dev)
        }
        return out
    }

    static func register(_ device: UnsafeMutableRawPointer, _ callback: ContactCallback?) {
        registerFn?(device, callback)
    }

    static func start(_ device: UnsafeMutableRawPointer) {
        startFn?(device, 0)
    }

    static func stop(_ device: UnsafeMutableRawPointer) {
        stopFn?(device)
    }

    private static let touchStride = 96
    private static let touchXOffset = 32
    private static let touchYOffset = 36

    static func extractTouchPoints(touches: UnsafeMutableRawPointer?, count: Int) -> [MagicMouseSupport.TouchPoint] {
        guard let touches, count > 0 else { return [] }
        let safeCount = min(count, 10)
        var pts: [MagicMouseSupport.TouchPoint] = []
        pts.reserveCapacity(safeCount)
        for idx in 0..<safeCount {
            let base = touches.advanced(by: idx * touchStride)
            let x = base.loadUnaligned(fromByteOffset: touchXOffset, as: Float.self)
            let y = base.loadUnaligned(fromByteOffset: touchYOffset, as: Float.self)
            guard x.isFinite, y.isFinite, x >= -0.2, x <= 1.2, y >= -0.2, y <= 1.2 else { continue }
            pts.append(MagicMouseSupport.TouchPoint(x: x, y: y))
        }
        return pts
    }

    private static func symbol<T>(_ name: String) -> T? {
        guard let handle, let raw = dlsym(handle, name) else { return nil }
        return unsafeBitCast(raw, to: T.self)
    }
}
