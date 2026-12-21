// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import Foundation
import IOKit.ps
import SystemConfiguration
import WidgetKit

/// Bridges live host telemetry (`SystemMonitor`, `AgentUsageService`, IOKit power
/// sources, paired iPhone/iPad via `libimobiledevice`, user Bluetooth preferences
/// and `L10n`) into the bounded `WidgetSnapshotExchange` preference domain
/// read by `VorssaintWidgets.appex`.
final class WidgetSnapshotPublisher {
    static let shared = WidgetSnapshotPublisher()

    private let queue = DispatchQueue(label: "com.vorssaint.utils.widget-publisher", qos: .utility)
    private var cancellables = Set<AnyCancellable>()
    private var wakeObserver: NSObjectProtocol?
    private var activationObserver: NSObjectProtocol?
    private var prefObserver: NSObjectProtocol?
    private var defaultsObserver: NSObjectProtocol?
    private var actionObserver: NSObjectProtocol?
    private var periodicTimer: Timer?
    private var configPollTimer: Timer?
    var onCycleWorkspaceProfile: (() -> Void)?
    var activeWorkspaceProfileNameProvider: () -> (activeName: String?, count: Int) = { (nil, 0) }
    private var policy = WidgetReloadPolicy()
    private var lastPublishedSnapshot: VorssaintWidgetSnapshot?
    private var activeWidgetKinds: Set<String> = []
    private var settingsPageOpen = false
    private var started = false
    private var lastPublishAttempt = Date.distantPast
    private var lastObservedTemperatureUnit = ""
    private var lastObservedTactileAudioEnabled = false
    private var lastIOSSampleAt = Date.distantPast
    private var cachedIOSDevices: [BatteryHubDevice] = []
    private let iosSampleInterval: TimeInterval = 60

    private init() {}

    func start() {
        guard !started else { return }
        started = true
        lastObservedTemperatureUnit = UserDefaults.standard.string(forKey: DefaultsKey.temperatureUnit)
            ?? TemperatureUnit.celsius.rawValue
        lastObservedTactileAudioEnabled = UserDefaults.standard.bool(forKey: DefaultsKey.tactileAudioEnabled)

        SystemMonitor.shared.$snapshot
            .throttle(for: .seconds(5), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] _ in
                self?.publishCurrentState(forceDirectPowerRead: false, forceReloadAll: false)
            }
            .store(in: &cancellables)

        AgentUsageService.shared.$snapshot
            .throttle(for: .seconds(5), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] _ in
                self?.publishCurrentState(forceDirectPowerRead: false, forceReloadAll: false)
            }
            .store(in: &cancellables)

        ThermalThrottleSampler.shared.$thermal
            .dropFirst()
            .throttle(for: .seconds(5), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] _ in
                self?.publishCurrentState(forceDirectPowerRead: false, forceReloadAll: false)
            }
            .store(in: &cancellables)

        ThermalThrottleSampler.shared.$nvmeHealth
            .dropFirst()
            .throttle(for: .seconds(10), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] _ in
                self?.publishCurrentState(forceDirectPowerRead: false, forceReloadAll: false)
            }
            .store(in: &cancellables)

        L10n.shared.$language
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.publishCurrentState(forceDirectPowerRead: true, forceReloadAll: true)
            }
            .store(in: &cancellables)

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshActiveWidgetConfigurations()
            self?.publishCurrentState(forceDirectPowerRead: true, forceReloadAll: false)
        }

        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshActiveWidgetConfigurations()
        }

        prefObserver = NotificationCenter.default.addObserver(
            forName: .vorssaintWidgetPreferencesChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.publishCurrentState(forceDirectPowerRead: true, forceReloadAll: true)
        }

        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            let unit = UserDefaults.standard.string(forKey: DefaultsKey.temperatureUnit)
                ?? TemperatureUnit.celsius.rawValue
            if unit != self.lastObservedTemperatureUnit {
                self.lastObservedTemperatureUnit = unit
                self.publishCurrentState(forceDirectPowerRead: false, forceReloadAll: false)
            }
            let tactileEnabled = UserDefaults.standard.bool(forKey: DefaultsKey.tactileAudioEnabled)
            if tactileEnabled != self.lastObservedTactileAudioEnabled {
                self.lastObservedTactileAudioEnabled = tactileEnabled
                self.refreshQuickControls()
            }
        }

        KeepAwakeManager.shared.$isActive
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshQuickControls()
            }
            .store(in: &cancellables)

        TactileAudioService.shared.$isRunning
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshQuickControls()
            }
            .store(in: &cancellables)

        DisplayStudioService.shared.$lastAppliedProfileName
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshQuickControls()
            }
            .store(in: &cancellables)

        DisplayStudioService.shared.$profiles
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshQuickControls()
            }
            .store(in: &cancellables)

        actionObserver = DistributedNotificationCenter.default().addObserver(
            forName: WidgetSnapshotExchange.actionNotificationName,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let raw = notification.object as? String,
                  let cmd = WidgetActionCommand(rawValue: raw) else { return }
            self?.handleWidgetAction(cmd)
        }

        let pollTimer = Timer(timeInterval: 300, repeats: true) { [weak self] _ in
            self?.refreshActiveWidgetConfigurations()
        }
        pollTimer.tolerance = 60
        RunLoop.main.add(pollTimer, forMode: .common)
        configPollTimer = pollTimer

        refreshExtensionRegistrationIfBundleVersionChanged()
        refreshActiveWidgetConfigurations()
        publishCurrentState(forceDirectPowerRead: true, forceReloadAll: false)
    }

    /// Ensures macOS LaunchServices and `chronod` drop any stale resident
    /// `VorssaintUtilsIntelWidgets` XPC process after an app upgrade (including
    /// manual DMG drag-and-drop), preventing `WidgetArchiver` from rejecting
    /// timelines with `Bundle version did not match`.
    private func refreshExtensionRegistrationIfBundleVersionChanged() {
        let bundleURL = Bundle.main.bundleURL
        let appexURL = bundleURL
            .appendingPathComponent("Contents/PlugIns/VorssaintUtilsIntelWidgets.appex", isDirectory: true)
        guard FileManager.default.fileExists(atPath: appexURL.path) else { return }
        let shortVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let buildVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        let fingerprint = "\(bundleURL.path)|\(shortVersion)|\(buildVersion)"
        let key = "widgetExtensionRegisteredFingerprint"
        guard UserDefaults.standard.string(forKey: key) != fingerprint else { return }
        UserDefaults.standard.set(fingerprint, forKey: key)

        let bundlePath = bundleURL.path
        let appexPath = appexURL.path
        queue.async {
            _ = BoundedProcessRunner.run(
                "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister",
                ["-f", "-R", bundlePath],
                timeout: 6,
                maxOutputBytes: 16 * 1024
            )
            _ = BoundedProcessRunner.run(
                "/usr/bin/pluginkit",
                ["-a", appexPath],
                timeout: 4,
                maxOutputBytes: 8 * 1024
            )
            _ = BoundedProcessRunner.run(
                "/usr/bin/pkill",
                ["-9", "-f", "/Contents/MacOS/VorssaintUtilsIntelWidgets"],
                timeout: 2,
                maxOutputBytes: 4 * 1024
            )
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                WidgetCenter.shared.reloadAllTimelines()
            }
        }
    }

    func stop() {
        let teardown = { [weak self] in
            guard let self, self.started else { return }
            self.started = false
            self.cancellables.removeAll()
            if let obs = self.wakeObserver {
                NSWorkspace.shared.notificationCenter.removeObserver(obs)
                self.wakeObserver = nil
            }
            if let obs = self.activationObserver {
                NotificationCenter.default.removeObserver(obs)
                self.activationObserver = nil
            }
            if let obs = self.prefObserver {
                NotificationCenter.default.removeObserver(obs)
                self.prefObserver = nil
            }
            if let obs = self.defaultsObserver {
                NotificationCenter.default.removeObserver(obs)
                self.defaultsObserver = nil
            }
            if let obs = self.actionObserver {
                DistributedNotificationCenter.default().removeObserver(obs)
                self.actionObserver = nil
            }
            self.periodicTimer?.invalidate()
            self.periodicTimer = nil
            self.configPollTimer?.invalidate()
            self.configPollTimer = nil
            self.activeWidgetKinds = []
            self.settingsPageOpen = false
            SystemMonitor.shared.setWidgetMonitoring(batteries: false, system: false)
            AgentUsageService.shared.setWidgetMonitoring(false, preserveArchive: true)
        }
        if Thread.isMainThread {
            teardown()
        } else {
            DispatchQueue.main.async(execute: teardown)
        }
    }

    func handleWidgetAction(_ command: WidgetActionCommand) {
        refreshActiveWidgetConfigurations()
        switch command {
        case .toggleKeepAwake:
            if AppFeature.keepAwake.isAvailable {
                KeepAwakeManager.shared.toggle()
            }
        case .toggleTactileAudio:
            if AppFeature.tactileAudio.isAvailable {
                TactileAudioService.shared.toggleEnabled()
            }
        case .cycleDisplayProfile:
            if AppFeature.displayStudio.isAvailable {
                DisplayStudioService.shared.cycleNextProfile()
            }
        case .refreshBatteries:
            refreshNow()
            return
        case .cycleWorkspaceProfile:
            onCycleWorkspaceProfile?()
        }
        // Fast controls-only publish immediately, plus a brief follow-up for
        // async toggles (e.g. Tactile Audio event tap startup).
        refreshQuickControls()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            self?.refreshQuickControls()
        }
    }

    func setSettingsPageVisible(_ visible: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.settingsPageOpen = visible
            self.syncMonitoringState()
            if visible {
                self.refreshNow()
            }
        }
    }

    func refreshNow() {
        refreshActiveWidgetConfigurations()
        publishCurrentState(forceDirectPowerRead: true, forceReloadAll: true, forceIOSScan: true)
    }

    /// Fast controls-only publish: updates `quickControls` in the latest snapshot
    /// without running slow Bluetooth `system_profiler` or `IOSDeviceBatterySampler`,
    /// and reloads ONLY `VorssaintWidgetKind.controls`.
    func refreshQuickControls() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.refreshQuickControls() }
            return
        }
        let now = Date()
        let languageCode = L10n.shared.language.rawValue
        let preferences = WidgetCustomizationStore.shared.preferences
        let quickControls = captureQuickControlsState()

        queue.async { [weak self] in
            guard let self else { return }
            var updated: VorssaintWidgetSnapshot
            if var existing = self.lastPublishedSnapshot ?? WidgetSnapshotExchange.snapshot() {
                existing.language = languageCode
                existing.preferences = preferences
                existing.quickControls = quickControls
                existing.controlsUpdatedAt = now
                updated = existing
            } else {
                updated = VorssaintWidgetSnapshot(
                    generatedAt: now,
                    language: languageCode,
                    batteries: [],
                    system: nil,
                    ai: nil,
                    preferences: preferences,
                    quickControls: quickControls,
                    controlsUpdatedAt: now
                )
            }
            do {
                try WidgetSnapshotExchange.publish(updated)
            } catch {
                NSLog("Vorssaint quick controls widget snapshot publish failed: %@", error.localizedDescription)
                return
            }
            self.lastPublishedSnapshot = updated
            self.policy.recordControlsReload(quickControls, now: now)
            guard Bundle.main.bundleIdentifier != nil else { return }
            WidgetCenter.shared.reloadTimelines(ofKind: VorssaintWidgetKind.controls)
        }
    }

    private func captureQuickControlsState() -> WidgetQuickControlsState {
        let wsInfo = activeWorkspaceProfileNameProvider()
        let tactileEnabled = UserDefaults.standard.bool(forKey: DefaultsKey.tactileAudioEnabled)
        let tactileRunning = TactileAudioService.shared.isRunning && tactileEnabled
        return WidgetQuickControlsState(
            keepAwakeActive: KeepAwakeManager.shared.isActive,
            tactileAudioActive: tactileRunning,
            activeDisplayProfileName: DisplayStudioService.shared.lastAppliedProfileName
                ?? DisplayStudioService.shared.profiles.first?.name,
            activeWorkspaceProfileName: wsInfo.activeName,
            displayProfilesCount: DisplayStudioService.shared.profiles.count,
            workspaceProfilesCount: wsInfo.count
        )
    }

    private func refreshActiveWidgetConfigurations() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        WidgetCenter.shared.getCurrentConfigurations { [weak self] result in
            guard case .success(let infos) = result else { return }
            let kinds = Set(infos.map(\.kind))
            DispatchQueue.main.async {
                guard let self, self.started else { return }
                let added = kinds.subtracting(self.activeWidgetKinds)
                self.activeWidgetKinds = kinds
                self.syncMonitoringState()
                if !added.isEmpty {
                    self.publishCurrentState(forceDirectPowerRead: true, forceReloadAll: false)
                }
            }
        }
    }

    private func syncMonitoringState() {
        let wantBatteries = activeWidgetKinds.contains(VorssaintWidgetKind.batteries) || settingsPageOpen
        let wantSystem = activeWidgetKinds.contains(VorssaintWidgetKind.system)
        let wantAI = activeWidgetKinds.contains(VorssaintWidgetKind.ai)
        let hasAnyWidget = !activeWidgetKinds.isEmpty || settingsPageOpen

        SystemMonitor.shared.setWidgetMonitoring(batteries: wantBatteries, system: wantSystem)
        AgentUsageService.shared.setWidgetMonitoring(wantAI)

        if hasAnyWidget {
            guard periodicTimer == nil else { return }
            let timer = Timer(timeInterval: 180, repeats: true) { [weak self] _ in
                self?.publishCurrentState(forceDirectPowerRead: true, forceReloadAll: false)
            }
            timer.tolerance = 30
            RunLoop.main.add(timer, forMode: .common)
            periodicTimer = timer
        } else {
            periodicTimer?.invalidate()
            periodicTimer = nil
        }
    }

    private func publishCurrentState(forceDirectPowerRead: Bool,
                                     forceReloadAll: Bool,
                                     forceIOSScan: Bool = false) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in
                self?.publishCurrentState(
                    forceDirectPowerRead: forceDirectPowerRead,
                    forceReloadAll: forceReloadAll,
                    forceIOSScan: forceIOSScan
                )
            }
            return
        }

        let now = Date()
        if !forceDirectPowerRead && !forceReloadAll, now.timeIntervalSince(lastPublishAttempt) < 2 {
            return
        }
        lastPublishAttempt = now

        let monitorSnapshot = SystemMonitor.shared.snapshot
        let agentSnapshot = AgentUsageService.shared.snapshot
        if activeWidgetKinds.contains(VorssaintWidgetKind.system) || settingsPageOpen || forceDirectPowerRead {
            ThermalThrottleSampler.shared.refreshIfNeeded(force: forceDirectPowerRead)
        }
        let thermalSnapshot = ThermalThrottleSampler.shared.thermal
        let nvmeSnapshot = ThermalThrottleSampler.shared.primaryNVMeHealth
        let languageCode = L10n.shared.language.rawValue
        let tempUnitRaw = UserDefaults.standard.string(forKey: DefaultsKey.temperatureUnit)
            ?? TemperatureUnit.celsius.rawValue
        let tempUnit = (tempUnitRaw == TemperatureUnit.fahrenheit.rawValue) ? "F" : "C"
        let preferences = WidgetCustomizationStore.shared.preferences
        let deviceConfig = WidgetCustomizationStore.shared.config
        let quickControls = captureQuickControlsState()

        queue.async { [weak self] in
            guard let self else { return }
            if IOSDeviceBatterySampler.isLibimobiledeviceAvailable,
               (forceIOSScan || now.timeIntervalSince(self.lastIOSSampleAt) >= self.iosSampleInterval) {
                self.lastIOSSampleAt = now
                self.cachedIOSDevices = IOSDeviceBatterySampler.sampleAll(now: now)
            }

            let liveBatteries = Self.buildLiveBatteries(
                monitor: monitorSnapshot,
                iosDevices: self.cachedIOSDevices,
                includeDirectFallback: forceDirectPowerRead,
                now: now
            )
            let visibleBatteries = WidgetCustomizationStore.shared.mergeAndRecordLiveDevices(
                liveBatteries,
                baseConfig: deviceConfig,
                includeOfflineRecent: preferences.showOfflineRecentDevices,
                now: now
            )

            let system = Self.buildSystemMetrics(
                monitor: monitorSnapshot,
                temperatureUnit: tempUnit,
                includeDirectDiskFallback: forceDirectPowerRead,
                thermal: thermalSnapshot,
                nvmeHealth: nvmeSnapshot
            )
            let ai = Self.buildAISummary(agent: agentSnapshot)
            let widgetSnapshot = VorssaintWidgetSnapshot(
                generatedAt: now,
                language: languageCode,
                batteries: visibleBatteries,
                system: system,
                ai: ai,
                preferences: preferences,
                quickControls: quickControls,
                controlsUpdatedAt: now
            )
            do {
                try WidgetSnapshotExchange.publish(widgetSnapshot)
            } catch {
                NSLog("Vorssaint widget snapshot publish failed: %@", error.localizedDescription)
                return
            }
            self.lastPublishedSnapshot = widgetSnapshot
            guard Bundle.main.bundleIdentifier != nil else { return }
            if forceReloadAll {
                self.policy.recordFullReload(for: widgetSnapshot, now: now)
                WidgetCenter.shared.reloadAllTimelines()
            } else {
                let kinds = self.policy.kindsToReload(for: widgetSnapshot, now: now)
                for kind in kinds {
                    WidgetCenter.shared.reloadTimelines(ofKind: kind)
                }
            }
        }
    }

    private static func buildLiveBatteries(monitor: SystemSnapshot,
                                           iosDevices: [BatteryHubDevice],
                                           includeDirectFallback: Bool,
                                           now: Date) -> [BatteryHubDevice] {
        var result: [BatteryHubDevice] = []
        let macName = (SCDynamicStoreCopyComputerName(nil, nil) as String?)
            .flatMap { $0.isEmpty ? nil : $0 } ?? "Mac"

        if let power = monitor.power, power.hasBattery, let pct = power.chargePercent {
            let remainingMinutes = power.timeRemainingSeconds.map { max(0, Int(($0 / 60.0).rounded())) }
            result.append(BatteryHubDevice(
                id: "Mac:internal",
                name: macName,
                category: .mac,
                symbolName: "laptopcomputer",
                percent: min(100, max(0, pct)),
                isCharging: power.isCharging,
                externalPower: power.externalConnected,
                timeRemainingMinutes: (!power.externalConnected && !power.isCharging) ? remainingMinutes : nil,
                components: [],
                lastUpdated: now,
                isConnected: true,
                transport: nil
            ))
        } else if includeDirectFallback, PowerSampler.hasInternalBattery,
                  let macFallback = directMacBattery(macName: macName, now: now) {
            result.append(macFallback)
        }

        // Add paired iPhones and iPads over USB / Wi-Fi.
        result.append(contentsOf: iosDevices)

        var peripherals: [PeripheralBatteryDevice]
        if !monitor.peripheralBatteries.isEmpty {
            peripherals = monitor.peripheralBatteries
        } else if includeDirectFallback {
            peripherals = PeripheralBatterySampler.readFastDevices()
            let btCancel = BoundedProcessCancellation()
            let btRes = BoundedProcessRunner.run(
                "/usr/sbin/system_profiler", ["SPBluetoothDataType", "-json"],
                timeout: 2.0, maxOutputBytes: 4 * 1024 * 1024, cancellation: btCancel
            )
            if btRes.status == 0 {
                let btDevices = PeripheralBatterySupport.bluetoothDevices(fromSystemProfilerJSON: btRes.output)
                let seenIDs = Set(peripherals.map(\.id))
                let seenNames = Set(peripherals.map { $0.name.lowercased() })
                for bt in btDevices where !seenIDs.contains(bt.id) && !seenNames.contains(bt.name.lowercased()) {
                    peripherals.append(bt)
                }
            }
        } else {
            peripherals = []
        }

        for device in PeripheralBatterySupport.sorted(peripherals) {
            let category = category(for: device.kind)
            let symbol = NotchAccessorySupport.symbol(for: device.kind, name: device.name)
            let transport = device.id.hasPrefix("Bluetooth") ? "Bluetooth"
                : (device.id.hasPrefix("UPS:") ? "USB" : "HID")
            result.append(BatteryHubDevice(
                id: device.id,
                name: device.name,
                category: category,
                symbolName: symbol,
                percent: device.percent,
                isCharging: device.isCharging,
                externalPower: device.isCharging,
                timeRemainingMinutes: nil,
                components: device.components,
                lastUpdated: now,
                isConnected: true,
                transport: transport
            ))
        }

        return result
    }

    private static func directMacBattery(macName: String, now: Date) -> BatteryHubDevice? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() else {
            return nil
        }
        for source in (list as [CFTypeRef]) {
            guard let desc = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  (desc[kIOPSTypeKey] as? String) != kIOPSUPSType,
                  let current = desc[kIOPSCurrentCapacityKey] as? Int,
                  let maxCap = desc[kIOPSMaxCapacityKey] as? Int, maxCap > 0 else {
                continue
            }
            let pct = min(100, max(0, Int((Double(current) / Double(maxCap) * 100.0).rounded())))
            let isCharging = (desc[kIOPSIsChargingKey] as? Bool) ?? false
            let state = desc[kIOPSPowerSourceStateKey] as? String ?? ""
            let external = (state == kIOPSACPowerValue)
            let timeToEmpty = desc[kIOPSTimeToEmptyKey] as? Int
            let remaining = (!external && !isCharging && (timeToEmpty ?? -1) > 0) ? timeToEmpty : nil
            return BatteryHubDevice(
                id: "Mac:internal",
                name: macName,
                category: .mac,
                symbolName: "laptopcomputer",
                percent: pct,
                isCharging: isCharging,
                externalPower: external,
                timeRemainingMinutes: remaining,
                components: [],
                lastUpdated: now,
                isConnected: true,
                transport: nil
            )
        }
        return nil
    }

    private static func buildSystemMetrics(monitor: SystemSnapshot,
                                           temperatureUnit: String,
                                           includeDirectDiskFallback: Bool,
                                           thermal: ThermalAndDiskHealthSupport.ThermalThrottleReading? = nil,
                                           nvmeHealth: ThermalAndDiskHealthSupport.NVMeSmartHealthSummary? = nil) -> WidgetSystemMetrics? {
        let cpuPct = monitor.cpuUsage.map { min(100, max(0, Int(($0 * 100.0).rounded()))) }
        let memValue = MonitorMemoryMetric.current.value(in: monitor) ?? monitor.memoryUsed
        let ramTotalGB = monitor.memoryTotal.map { Double($0) / 1_073_741_824.0 }
        let ramUsedGB = memValue.map { Double($0) / 1_073_741_824.0 }
        let ramPct: Int?
        if let used = memValue, let total = monitor.memoryTotal, total > 0 {
            ramPct = min(100, max(0, Int((Double(used) / Double(total) * 100.0).rounded())))
        } else {
            ramPct = nil
        }

        let primaryDisk = monitor.disk?.devices.first(where: \.isInternal) ?? monitor.disk?.devices.first
        var diskFreeGB = primaryDisk.map { Double($0.freeBytes) / 1_000_000_000.0 }
        var diskTotalGB = primaryDisk.map { Double($0.totalBytes) / 1_000_000_000.0 }

        if diskFreeGB == nil && includeDirectDiskFallback {
            if let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [
                .volumeAvailableCapacityForImportantUsageKey,
                .volumeAvailableCapacityKey,
                .volumeTotalCapacityKey,
            ]) {
                if let free = values.volumeAvailableCapacityForImportantUsage ?? values.volumeAvailableCapacity.map(Int64.init), free >= 0 {
                    diskFreeGB = Double(free) / 1_000_000_000.0
                }
                if let total = values.volumeTotalCapacity, total > 0 {
                    diskTotalGB = Double(total) / 1_000_000_000.0
                }
            }
        }

        let hasAny = cpuPct != nil || ramPct != nil || monitor.cpuTemperature != nil || diskFreeGB != nil
        guard hasAny else { return nil }

        let ssdHealth = primaryDisk?.smart?.healthPercent ?? nvmeHealth?.healthRemainingPercent
        let ssdTemp = primaryDisk?.smart?.temperatureCelsius ?? nvmeHealth?.temperatureCelsius

        return WidgetSystemMetrics(
            cpuPercent: cpuPct,
            ramPercent: ramPct,
            ramUsedGB: ramUsedGB,
            ramTotalGB: ramTotalGB,
            cpuTempC: monitor.cpuTemperature,
            gpuTempC: monitor.gpuTemperature,
            diskFreeGB: diskFreeGB,
            diskTotalGB: diskTotalGB,
            temperatureUnit: temperatureUnit,
            cpuSpeedLimitPercent: thermal?.cpuSpeedLimitPercent,
            ssdHealthPercent: ssdHealth,
            ssdTempC: ssdTemp
        )
    }

    private static func buildAISummary(agent: AgentUsageSnapshot) -> WidgetAIUsageSummary {
        func providersList(from usage: AgentPeriodUsage) -> [WidgetAIProviderEntry] {
            Array(
                usage.byProvider
                    .filter { $0.value.tokens.total > 0 || $0.value.requests > 0 }
                    .sorted { (lhs: (key: AgentProvider, value: AgentTotals), rhs: (key: AgentProvider, value: AgentTotals)) in
                        if lhs.value.tokens.total != rhs.value.tokens.total {
                            return lhs.value.tokens.total > rhs.value.tokens.total
                        }
                        return lhs.key.displayName < rhs.key.displayName
                    }
                    .prefix(4)
                    .map { provider, totals in
                        WidgetAIProviderEntry(
                            id: provider.rawValue,
                            name: provider.displayName,
                            todayTokens: totals.tokens.total,
                            todayCostUSD: totals.cost
                        )
                    }
            )
        }

        let today = agent.usage(.today)
        let week = agent.usage(.week)
        let month = agent.usage(.month)
        let activeSession = agent.live.sorted { $0.lastActivity > $1.lastActivity }.first

        return WidgetAIUsageSummary(
            todayTokens: today.total.tokens.total,
            todayCostUSD: today.total.cost,
            todayRequests: today.total.requests,
            activeProviderName: activeSession?.provider.displayName,
            activeModel: activeSession.flatMap { $0.model.isEmpty ? nil : AgentPricing.displayName($0.model) },
            topProviders: providersList(from: today),
            weekTokens: week.total.tokens.total,
            weekCostUSD: week.total.cost,
            weekRequests: week.total.requests,
            weekTopProviders: providersList(from: week),
            monthTokens: month.total.tokens.total,
            monthCostUSD: month.total.cost,
            monthRequests: month.total.requests,
            monthTopProviders: providersList(from: month)
        )
    }

    private static func category(for kind: PeripheralBatteryKind) -> BatteryDeviceCategory {
        switch kind {
        case .keyboard: return .keyboard
        case .mouse: return .mouse
        case .trackpad: return .trackpad
        case .audio: return .audio
        case .gamepad: return .gamepad
        case .ups: return .ups
        case .device: return .device
        }
    }
}
