// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation
import IOKit.ps
import OSLog
import ServiceManagement

typealias BatteryChargeLimitStatus = BatteryChargeLimiterService.Status

/// App-side SMC Battery Charge Limiter backed by the existing signed privileged
/// `SMAppService` helper (`FanControlIdentifiers.helperID`). Uses event-driven
/// `IOPSNotificationCreateRunLoopSource` callbacks with zero polling.
final class BatteryChargeLimiterService: ObservableObject {
    static let shared = BatteryChargeLimiterService()

    enum Status: Equatable {
        case disabled
        case limited(Int)
        case topUp
        case needsApproval
        case unsupported
        case failed
    }

    @Published private(set) var status: Status = .disabled
    @Published private(set) var hardwareState: BatteryChargeLimitPolicy.HardwareState?
    @Published private(set) var topUpActive = false
    @Published private(set) var heatProtectionActive = false
    @Published private(set) var lastBatteryTempC: Double?

    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "dev.aleramos.vorssaint-utils-intel",
                                    category: "battery-charge-limiter")
    private static let topUpUnpluggedGraceSeconds: TimeInterval = 5.0

    private let connectionLock = NSLock()
    private var connection: NSXPCConnection?

    private var powerSourceRunLoopSource: CFRunLoopSource?
    private var observingWake = false
    private var currentlyInhibited = false
    private var didSeedHardwareStatus = false
    private var requestGeneration: UInt64 = 0
    private var lastAppliedWrite: (bclmTarget: Int, shouldInhibit: Bool)?
    private var topUpUnpluggedSince: Date?
    private var topUpUnpluggedTimer: DispatchWorkItem?
    private var helperUpgradeAttemptedVersion: String?
    private var isUpgradingHelper = false

    private init() {}

    deinit {
        stopObservers()
        invalidateConnection()
    }

    var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: DefaultsKey.batteryChargeLimitEnabled)
    }

    var targetLimit: Int {
        BatteryChargeLimitPolicy.sanitizedLimit(
            UserDefaults.standard.integer(forKey: DefaultsKey.batteryChargeLimitPercent)
        )
    }

    var currentMode: BatteryChargeLimitPolicy.Mode {
        if !isEnabled { return .disabled }
        return topUpActive ? .topUp : .limited
    }

    private static var helperVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "VorssaintIntelFanControlHelperVersion") as? String
            ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
            ?? AppInfo.version
    }

    private static var helperAwaitsRegistration: Bool {
        let installed = UserDefaults.standard.string(forKey: DefaultsKey.fanControlHelperVersion) ?? ""
        return !installed.isEmpty && installed != helperVersion
    }

    func syncWithPreferences() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.syncWithPreferences() }
            return
        }
        guard PowerSampler.hasInternalBattery else {
            status = .unsupported
            stopObservers()
            invalidateConnection()
            return
        }
        if isEnabled {
            startPowerSourceObserver()
            startWakeObserver()
            let daemon = SMAppService.daemon(plistName: FanControlIdentifiers.plistName)
            if daemon.status == .enabled,
               Self.helperAwaitsRegistration,
               helperUpgradeAttemptedVersion != Self.helperVersion,
               !isUpgradingHelper,
               !UserDefaults.standard.bool(forKey: DefaultsKey.fanControlRecoveryNeeded) {
                upgradeHelperRegistrationIfPossible { [weak self] in
                    guard let self, self.isEnabled else { return }
                    self.seedHardwareStatusOrEvaluate()
                }
            } else {
                seedHardwareStatusOrEvaluate()
            }
        } else {
            topUpActive = false
            clearTopUpUnpluggedTracking()
            stopObservers()
            lastAppliedWrite = nil
            didSeedHardwareStatus = false
            restoreHardwareDefault()
        }
    }

    func requestHelperAuthorization() {
        let daemon = SMAppService.daemon(plistName: FanControlIdentifiers.plistName)
        do {
            try daemon.register()
            if daemon.status == .enabled || daemon.status == .requiresApproval {
                UserDefaults.standard.set(Self.helperVersion, forKey: DefaultsKey.fanControlHelperVersion)
            }
        } catch {
            Self.log.log("SMAppService registration status: \(error.localizedDescription, privacy: .public)")
        }
        switch daemon.status {
        case .requiresApproval:
            SMAppService.openSystemSettingsLoginItems()
            status = .needsApproval
        case .enabled:
            didSeedHardwareStatus = false
            lastAppliedWrite = nil
            syncWithPreferences()
        case .notRegistered, .notFound:
            status = .needsApproval
        @unknown default:
            status = .failed
        }
    }

    func startTopUpToFull() {
        guard isEnabled else { return }
        topUpActive = true
        clearTopUpUnpluggedTracking()
        evaluateAndApply(forceWrite: true)
    }

    func cancelTopUp() {
        topUpActive = false
        clearTopUpUnpluggedTracking()
        evaluateAndApply(forceWrite: true)
    }

    /// Safe to call from a background thread (e.g. `SelfUninstall.detachFanControl`).
    /// Tears down UI/RunLoop state on the main thread, synchronously restores SMC
    /// battery defaults via XPC with a bounded timeout, and returns whether the
    /// hardware is cleanly restored (or had nothing to restore).
    @discardableResult
    func restoreForRemoval() -> Bool {
        var hadActiveState = false
        let teardown = {
            hadActiveState = self.isEnabled || self.currentlyInhibited || self.hardwareState != nil
            self.topUpActive = false
            self.clearTopUpUnpluggedTracking()
            self.stopObservers()
            self.requestGeneration &+= 1
            self.lastAppliedWrite = nil
            self.didSeedHardwareStatus = false
        }
        if Thread.isMainThread {
            teardown()
        } else {
            DispatchQueue.main.sync(execute: teardown)
        }
        invalidateConnection()

        guard PowerSampler.hasInternalBattery else { return true }
        let daemon = SMAppService.daemon(plistName: FanControlIdentifiers.plistName)
        switch daemon.status {
        case .notRegistered, .notFound:
            return true
        case .enabled:
            break
        case .requiresApproval:
            return !hadActiveState
        @unknown default:
            return !hadActiveState
        }

        // If Vorssaint's limiter was never active, do not overwrite third-party
        // charge limiters (e.g. AlDente or macOS Optimized Charging).
        guard hadActiveState else { return true }

        let conn = NSXPCConnection(machServiceName: FanControlIdentifiers.helperID, options: .privileged)
        conn.remoteObjectInterface = NSXPCInterface(with: FanControlXPCProtocol.self)
        conn.setCodeSigningRequirement(FanControlIdentifiers.helperCodeRequirement)
        conn.activate()

        let semaphore = DispatchSemaphore(value: 0)
        let resultLock = NSLock()
        var restored = false
        var signaled = false
        let finish: (Bool) -> Void = { ok in
            resultLock.lock()
            let shouldSignal = !signaled
            if shouldSignal {
                restored = ok
                signaled = true
            }
            resultLock.unlock()
            if shouldSignal { semaphore.signal() }
        }

        guard let proxy = conn.remoteObjectProxyWithErrorHandler({ _ in finish(false) })
            as? FanControlXPCProtocol else {
            conn.invalidate()
            return false
        }

        proxy.restoreBatteryChargeLimit { data in
            if let decoded = BatteryChargeLimitPolicy.decode(data) {
                finish(decoded.succeeded || !decoded.supported)
            } else {
                finish(false)
            }
        }
        _ = semaphore.wait(timeout: .now() + 5.0)
        conn.invalidate()

        let didRestore = resultLock.withLock { restored }
        if didRestore {
            let updateState = {
                self.currentlyInhibited = false
                self.status = .disabled
            }
            if Thread.isMainThread { updateState() }
            else { DispatchQueue.main.async(execute: updateState) }
        }
        return didRestore
    }

    /// Called from `AppDelegate.applicationWillTerminate`: if software-assisted
    /// charging inhibit (`CH0B`/`CH0C` without direct `BCLM`) is active, clear it
    /// synchronously with a bounded timeout so quitting the app never leaves
    /// battery charging permanently latched off.
    func restoreIfSoftwareInhibitedBeforeTermination() {
        let needsSoftwareRestore = currentlyInhibited && (hardwareState?.usesDirectBCLM != true)
        clearTopUpUnpluggedTracking()
        stopObservers()
        requestGeneration &+= 1
        lastAppliedWrite = nil

        guard needsSoftwareRestore else {
            invalidateConnection()
            return
        }
        let daemon = SMAppService.daemon(plistName: FanControlIdentifiers.plistName)
        guard daemon.status == .enabled else {
            invalidateConnection()
            return
        }

        let conn = activeConnection()
        let semaphore = DispatchSemaphore(value: 0)
        let lock = NSLock()
        var signaled = false
        let done = {
            lock.lock()
            let shouldSignal = !signaled
            signaled = true
            lock.unlock()
            if shouldSignal { semaphore.signal() }
        }

        if let proxy = conn.remoteObjectProxyWithErrorHandler({ _ in done() }) as? FanControlXPCProtocol {
            proxy.restoreBatteryChargeLimit { _ in done() }
            _ = semaphore.wait(timeout: .now() + 1.5)
        }
        currentlyInhibited = false
        invalidateConnection()
    }

    // MARK: - Event-Driven Battery Level & Wake Monitoring

    private func startPowerSourceObserver() {
        guard powerSourceRunLoopSource == nil else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            let service = Unmanaged<BatteryChargeLimiterService>.fromOpaque(ctx).takeUnretainedValue()
            DispatchQueue.main.async {
                service.evaluateAndApply()
            }
        }, context)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        powerSourceRunLoopSource = source
    }

    private func stopPowerSourceObserver() {
        guard let source = powerSourceRunLoopSource else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        powerSourceRunLoopSource = nil
    }

    private func startWakeObserver() {
        guard !observingWake else { return }
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(workspaceDidWake),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )
        observingWake = true
    }

    private func stopWakeObserver() {
        guard observingWake else { return }
        NSWorkspace.shared.notificationCenter.removeObserver(
            self,
            name: NSWorkspace.didWakeNotification,
            object: nil
        )
        observingWake = false
    }

    private func stopObservers() {
        stopPowerSourceObserver()
        stopWakeObserver()
    }

    @objc private func workspaceDidWake() {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isEnabled else { return }
            self.lastAppliedWrite = nil
            self.didSeedHardwareStatus = false
            self.seedHardwareStatusOrEvaluate()
        }
    }

    private func clearTopUpUnpluggedTracking() {
        topUpUnpluggedSince = nil
        topUpUnpluggedTimer?.cancel()
        topUpUnpluggedTimer = nil
    }

    // MARK: - Helper Version Upgrade

    private func upgradeHelperRegistrationIfPossible(completion: @escaping () -> Void) {
        let current = Self.helperVersion
        helperUpgradeAttemptedVersion = current
        isUpgradingHelper = true
        let daemon = SMAppService.daemon(plistName: FanControlIdentifiers.plistName)

        withHelperProxy { [weak self] proxy in
            guard let self else { return }
            guard let proxy else {
                DispatchQueue.main.async {
                    self.isUpgradingHelper = false
                    completion()
                }
                return
            }
            proxy.prepareForUnregister { data in
                let response = FanControlIPC.decode(data)
                let reserved = response?.succeeded == true && response?.snapshot.isCooling == false
                DispatchQueue.main.async {
                    guard reserved else {
                        self.isUpgradingHelper = false
                        completion()
                        return
                    }
                    let reservation = self.detachConnection()
                    daemon.unregister { error in
                        DispatchQueue.main.async {
                            reservation?.invalidate()
                            self.isUpgradingHelper = false
                            if error == nil {
                                UserDefaults.standard.removeObject(forKey: DefaultsKey.fanControlHelperVersion)
                                do {
                                    try daemon.register()
                                    if daemon.status == .enabled || daemon.status == .requiresApproval {
                                        UserDefaults.standard.set(current, forKey: DefaultsKey.fanControlHelperVersion)
                                    }
                                } catch {
                                    Self.log.error("Helper re-registration failed: \(error.localizedDescription, privacy: .public)")
                                }
                            }
                            self.didSeedHardwareStatus = false
                            self.lastAppliedWrite = nil
                            completion()
                        }
                    }
                }
            }
        }
    }

    // MARK: - Status Seeding & Evaluation

    private func seedHardwareStatusOrEvaluate() {
        if didSeedHardwareStatus {
            evaluateAndApply()
            return
        }
        guard PowerSampler.hasInternalBattery else {
            status = .unsupported
            return
        }
        let daemon = SMAppService.daemon(plistName: FanControlIdentifiers.plistName)
        switch daemon.status {
        case .enabled:
            break
        case .requiresApproval, .notRegistered, .notFound:
            status = .needsApproval
            return
        @unknown default:
            status = .failed
            return
        }

        requestGeneration &+= 1
        let generation = requestGeneration
        withHelperProxy { [weak self] proxy in
            guard let self else { return }
            guard let proxy else {
                DispatchQueue.main.async {
                    guard self.requestGeneration == generation else { return }
                    self.status = self.errorStatusForCurrentDaemon()
                }
                return
            }
            proxy.batteryChargeStatus { data in
                let decoded = BatteryChargeLimitPolicy.decode(data)
                DispatchQueue.main.async {
                    guard self.requestGeneration == generation else { return }
                    self.hardwareState = decoded
                    guard let decoded else {
                        self.status = .failed
                        return
                    }
                    guard decoded.supported else {
                        self.status = .unsupported
                        return
                    }
                    self.currentlyInhibited = decoded.chargingInhibited
                    self.didSeedHardwareStatus = true
                    self.evaluateAndApply(forceWrite: true)
                }
            }
        }
    }

    private func evaluateAndApply(forceWrite: Bool = false) {
        guard PowerSampler.hasInternalBattery else {
            status = .unsupported
            return
        }
        guard isEnabled else { return }

        guard let batteryInfo = Self.readCurrentBatteryLevel() else {
            return
        }

        // Automatically finish Top-Up once the battery actually reaches 100%,
        // or after a sustained AC unplug (ignoring transient PD renegotiation drops).
        if topUpActive {
            if batteryInfo.percent >= BatteryChargeLimitPolicy.maxLimit {
                topUpActive = false
                clearTopUpUnpluggedTracking()
            } else if !batteryInfo.onAC {
                let now = Date()
                if let unpluggedSince = topUpUnpluggedSince {
                    if now.timeIntervalSince(unpluggedSince) >= Self.topUpUnpluggedGraceSeconds {
                        topUpActive = false
                        clearTopUpUnpluggedTracking()
                    }
                } else {
                    topUpUnpluggedSince = now
                    topUpUnpluggedTimer?.cancel()
                    let timer = DispatchWorkItem { [weak self] in
                        self?.evaluateAndApply()
                    }
                    topUpUnpluggedTimer = timer
                    DispatchQueue.main.asyncAfter(deadline: .now() + Self.topUpUnpluggedGraceSeconds, execute: timer)
                }
            } else {
                clearTopUpUnpluggedTracking()
            }
        }

        let daemon = SMAppService.daemon(plistName: FanControlIdentifiers.plistName)
        switch daemon.status {
        case .enabled:
            break
        case .requiresApproval, .notRegistered, .notFound:
            status = .needsApproval
            return
        @unknown default:
            status = .failed
            return
        }

        let mode = currentMode
        let limit = targetLimit
        let defaults = UserDefaults.standard
        let sailingEnabled = defaults.bool(forKey: DefaultsKey.batterySailingEnabled)
        let hysteresis = sailingEnabled
            ? BatteryChargeLimitPolicy.sanitizedSailingDrop(defaults.integer(forKey: DefaultsKey.batterySailingDropPercent))
            : BatteryChargeLimitPolicy.hysteresisPercent
        let heatEnabled = defaults.bool(forKey: DefaultsKey.batteryHeatProtectionEnabled)
        let heatMaxC: Int? = heatEnabled
            ? BatteryChargeLimitPolicy.sanitizedHeatProtectionMaxC(defaults.integer(forKey: DefaultsKey.batteryHeatProtectionMaxC))
            : nil
        let batteryTempC = Self.readBatteryTemperatureCelsius()
        lastBatteryTempC = batteryTempC
        let inhibitedByHeat = heatEnabled
            && heatMaxC != nil
            && batteryTempC != nil
            && BatteryChargeLimitPolicy.shouldInhibitCharging(
                currentPercent: 0,
                limitPercent: 100,
                currentlyInhibited: heatProtectionActive,
                mode: mode,
                hysteresisPercent: hysteresis,
                batteryTempC: batteryTempC,
                heatProtectionMaxC: heatMaxC
            )
        heatProtectionActive = inhibitedByHeat

        let shouldInhibit = BatteryChargeLimitPolicy.shouldInhibitCharging(
            currentPercent: batteryInfo.percent,
            limitPercent: limit,
            currentlyInhibited: currentlyInhibited,
            mode: mode,
            hysteresisPercent: hysteresis,
            batteryTempC: batteryTempC,
            heatProtectionMaxC: heatMaxC
        )
        let effectiveBCLMLimit = inhibitedByHeat ? BatteryChargeLimitPolicy.minLimit : limit
        let bclmTarget = Int(BatteryChargeLimitPolicy.intelBCLMByte(mode: inhibitedByHeat ? .limited : mode, limitPercent: effectiveBCLMLimit))
        let expected = expectedStatus(mode: mode, limit: limit)

        if !forceWrite,
           let last = lastAppliedWrite,
           last.bclmTarget == bclmTarget,
           last.shouldInhibit == shouldInhibit,
           status == expected {
            return
        }

        requestGeneration &+= 1
        let generation = requestGeneration
        withHelperProxy { [weak self] proxy in
            guard let self else { return }
            guard let proxy else {
                DispatchQueue.main.async {
                    guard self.requestGeneration == generation else { return }
                    self.lastAppliedWrite = nil
                    self.status = self.errorStatusForCurrentDaemon()
                }
                return
            }
            proxy.applyBatteryChargeLimit(bclmTarget, inhibitCharging: shouldInhibit) { data in
                let decoded = BatteryChargeLimitPolicy.decode(data)
                DispatchQueue.main.async {
                    guard self.requestGeneration == generation else { return }
                    self.hardwareState = decoded
                    guard let decoded else {
                        self.lastAppliedWrite = nil
                        self.status = .failed
                        return
                    }
                    guard decoded.supported else {
                        self.lastAppliedWrite = nil
                        self.status = .unsupported
                        return
                    }
                    self.currentlyInhibited = decoded.chargingInhibited
                    guard decoded.succeeded else {
                        self.lastAppliedWrite = nil
                        self.status = .failed
                        return
                    }
                    self.lastAppliedWrite = (bclmTarget, shouldInhibit)
                    let registered = UserDefaults.standard.string(forKey: DefaultsKey.fanControlHelperVersion) ?? ""
                    if registered.isEmpty {
                        UserDefaults.standard.set(Self.helperVersion, forKey: DefaultsKey.fanControlHelperVersion)
                    }
                    self.status = expected
                }
            }
        }
    }

    private func restoreHardwareDefault() {
        requestGeneration &+= 1
        let generation = requestGeneration
        let daemon = SMAppService.daemon(plistName: FanControlIdentifiers.plistName)
        guard daemon.status == .enabled else {
            status = .disabled
            currentlyInhibited = false
            invalidateConnection()
            return
        }
        withHelperProxy { [weak self] proxy in
            guard let self else { return }
            guard let proxy else {
                DispatchQueue.main.async {
                    guard self.requestGeneration == generation else { return }
                    self.status = .failed
                    self.invalidateConnection()
                }
                return
            }
            proxy.restoreBatteryChargeLimit { data in
                let decoded = BatteryChargeLimitPolicy.decode(data)
                DispatchQueue.main.async {
                    guard self.requestGeneration == generation else { return }
                    self.hardwareState = decoded
                    if let decoded, !decoded.supported {
                        self.currentlyInhibited = false
                        self.status = .unsupported
                    } else if let decoded, decoded.succeeded {
                        self.currentlyInhibited = decoded.chargingInhibited
                        self.status = .disabled
                    } else {
                        self.currentlyInhibited = decoded?.chargingInhibited ?? self.currentlyInhibited
                        self.status = .failed
                    }
                    self.invalidateConnection()
                    if !AppFeature.fanControl.isAvailable {
                        FanControlService.shared.syncWithPreferences()
                    }
                }
            }
        }
    }

    private func expectedStatus(mode: BatteryChargeLimitPolicy.Mode, limit: Int) -> Status {
        switch mode {
        case .disabled: return .disabled
        case .topUp: return .topUp
        case .limited: return .limited(limit)
        }
    }

    private func errorStatusForCurrentDaemon() -> Status {
        let daemon = SMAppService.daemon(plistName: FanControlIdentifiers.plistName)
        switch daemon.status {
        case .enabled: return .failed
        case .requiresApproval, .notRegistered, .notFound: return .needsApproval
        @unknown default: return .failed
        }
    }

    // MARK: - XPC Connection

    private func activeConnection() -> NSXPCConnection {
        connectionLock.lock()
        defer { connectionLock.unlock() }
        if let existing = connection {
            return existing
        }
        let created = NSXPCConnection(machServiceName: FanControlIdentifiers.helperID, options: .privileged)
        created.remoteObjectInterface = NSXPCInterface(with: FanControlXPCProtocol.self)
        created.setCodeSigningRequirement(FanControlIdentifiers.helperCodeRequirement)
        created.interruptionHandler = { [weak self, weak created] in
            guard let self, let created else { return }
            self.dropConnectionIfCurrent(created)
            DispatchQueue.main.async {
                self.lastAppliedWrite = nil
                self.didSeedHardwareStatus = false
                if self.isEnabled {
                    self.seedHardwareStatusOrEvaluate()
                }
            }
        }
        created.invalidationHandler = { [weak self, weak created] in
            guard let self, let created else { return }
            self.dropConnectionIfCurrent(created)
            DispatchQueue.main.async {
                self.lastAppliedWrite = nil
            }
        }
        created.resume()
        connection = created
        return created
    }

    private func dropConnectionIfCurrent(_ target: NSXPCConnection) {
        connectionLock.lock()
        if connection === target {
            connection = nil
        }
        connectionLock.unlock()
    }

    private func detachConnection() -> NSXPCConnection? {
        connectionLock.lock()
        let existing = connection
        connection = nil
        connectionLock.unlock()
        return existing
    }

    private func invalidateConnection() {
        detachConnection()?.invalidate()
    }

    private func withHelperProxy(_ body: @escaping (FanControlXPCProtocol?) -> Void) {
        let conn = activeConnection()
        let errorLock = NSLock()
        var failed = false
        let proxy = conn.remoteObjectProxyWithErrorHandler { _ in
            errorLock.lock()
            let shouldInvoke = !failed
            failed = true
            errorLock.unlock()
            if shouldInvoke {
                body(nil)
            }
        } as? FanControlXPCProtocol
        body(proxy)
    }

    private static func readCurrentBatteryLevel() -> (percent: Int, onAC: Bool)? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else {
            return nil
        }
        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  (desc[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }
            let current = (desc[kIOPSCurrentCapacityKey] as? NSNumber)?.intValue ?? 0
            let maxCap = max(1, (desc[kIOPSMaxCapacityKey] as? NSNumber)?.intValue ?? 100)
            let pct = min(max(Int((Double(current) / Double(maxCap) * 100.0).rounded()), 0), 100)
            let onAC = (desc[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            return (pct, onAC)
        }
        return nil
    }

    static func readBatteryTemperatureCelsius() -> Double? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }
        guard let rawProp = IORegistryEntryCreateCFProperty(service, "Temperature" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? NSNumber else {
            return nil
        }
        let raw = rawProp.doubleValue
        // AppleSmartBattery reports temperature in deci-Kelvin on most Macs (e.g. 3050 -> 31.85 °C)
        // or centi-Celsius on some boards (e.g. 3200 -> 32.0 °C).
        let celsius: Double
        if raw > 2500 && raw < 3700 {
            let fromDeciK = raw / 10.0 - 273.15
            celsius = (fromDeciK >= 5 && fromDeciK <= 85) ? fromDeciK : (raw / 100.0)
        } else {
            celsius = raw / 100.0
        }
        return (celsius >= 5 && celsius <= 85) ? celsius : nil
    }
}
