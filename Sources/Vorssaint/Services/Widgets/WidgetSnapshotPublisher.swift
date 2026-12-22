// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import CoreGraphics
import CoreWLAN
import Darwin
import Foundation
import IOKit
import IOKit.ps
import SystemConfiguration
import WidgetKit

/// Bridges live host telemetry (`SystemMonitor`, `AgentUsageService`, IOKit power
/// sources, CoreWLAN, Display Studio, Fan Control, Battery Charge Limiter, paired
/// iPhone/iPad via `libimobiledevice`, user Bluetooth preferences and `L10n`) into
/// the bounded `WidgetSnapshotExchange` preference domain read by
/// `VorssaintUtilsIntelWidgets.appex`.
final class WidgetSnapshotPublisher: ObservableObject {
    static let shared = WidgetSnapshotPublisher()

    @Published private(set) var installedWidgetKinds: Set<String> = []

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
    private var lastObservedChargeLimitEnabled = false
    private var lastObservedChargeLimitPercent = 80
    private var lastIOSSampleAt = Date.distantPast
    private var cachedIOSDevices: [BatteryHubDevice] = []
    private let iosSampleInterval: TimeInterval = 60
    private var lastSnapshotsSampleAt = Date.distantPast
    private var cachedLocalSnapshotsCount: Int?
    private let snapshotsSampleInterval: TimeInterval = 600

    private static let cachedMacModel: String? = {
        var size = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buf = [CChar](repeating: 0, count: size)
        guard sysctlbyname("hw.model", &buf, &size, nil, 0) == 0 else { return nil }
        let model = String(cString: buf).trimmingCharacters(in: .whitespacesAndNewlines)
        return model.isEmpty ? nil : model
    }()

    private struct DisplayCaptureInputs {
        let managedDisplays: [DisplayStudioService.ManagedDisplay]
        let brightnessDisplays: [BrightnessDisplay]
        let adjustmentsByFingerprint: [String: DisplayStudioSupport.DisplayImageAdjustment]
        let activeDisplayProfileName: String?
        let displayProfilesCount: Int
        let activeWorkspaceProfileName: String?
        let workspaceProfilesCount: Int
        let fallbackPrimaryName: String
        let fallbackWidth: Int
        let fallbackHeight: Int
        let fallbackRefreshHz: Int?
        let fallbackIsHiDPI: Bool
        let fallbackDisplayCount: Int
        let fallbackPrimaryID: CGDirectDisplayID
        let fallbackOnlineFingerprints: [String]
    }

    private init() {}

    func start() {
        guard !started else { return }
        started = true
        lastObservedTemperatureUnit = UserDefaults.standard.string(forKey: DefaultsKey.temperatureUnit)
            ?? TemperatureUnit.celsius.rawValue
        lastObservedTactileAudioEnabled = UserDefaults.standard.bool(forKey: DefaultsKey.tactileAudioEnabled)
        lastObservedChargeLimitEnabled = UserDefaults.standard.bool(forKey: DefaultsKey.batteryChargeLimitEnabled)
        lastObservedChargeLimitPercent = BatteryChargeLimiterService.shared.targetLimit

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
            let limitEnabled = UserDefaults.standard.bool(forKey: DefaultsKey.batteryChargeLimitEnabled)
            let limitPercent = BatteryChargeLimiterService.shared.targetLimit
            if limitEnabled != self.lastObservedChargeLimitEnabled
                || limitPercent != self.lastObservedChargeLimitPercent {
                self.lastObservedChargeLimitEnabled = limitEnabled
                self.lastObservedChargeLimitPercent = limitPercent
                self.refreshPowerAndBatteries()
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
                self?.refreshDisplayAndControls()
            }
            .store(in: &cancellables)

        DisplayStudioService.shared.$profiles
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshDisplayAndControls()
            }
            .store(in: &cancellables)

        DisplayStudioService.shared.$displays
            .dropFirst()
            .throttle(for: .seconds(5), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] _ in
                self?.publishCurrentState(forceDirectPowerRead: false, forceReloadAll: false)
            }
            .store(in: &cancellables)

        DisplayImageEngine.shared.$adjustmentsByFingerprint
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshDisplayAndControls()
            }
            .store(in: &cancellables)

        BrightnessService.shared.$displays
            .dropFirst()
            .throttle(for: .seconds(5), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] _ in
                self?.publishCurrentState(forceDirectPowerRead: false, forceReloadAll: false)
            }
            .store(in: &cancellables)

        BatteryChargeLimiterService.shared.$topUpActive
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshPowerAndBatteries()
            }
            .store(in: &cancellables)

        BatteryChargeLimiterService.shared.$status
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshPowerAndBatteries()
            }
            .store(in: &cancellables)

        FanControlService.shared.$snapshot
            .dropFirst()
            .throttle(for: .seconds(5), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] _ in
                self?.publishCurrentState(forceDirectPowerRead: false, forceReloadAll: false)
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
            self.installedWidgetKinds = []
            self.settingsPageOpen = false
            SystemMonitor.shared.setWidgetMonitoring(batteries: false, system: false, network: false)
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
            refreshDisplayAndControls()
            return
        case .refreshBatteries, .refreshAllWidgets:
            refreshNow()
            return
        case .cycleWorkspaceProfile:
            onCycleWorkspaceProfile?()
            refreshDisplayAndControls()
            return
        case .toggleDisplayBlackout:
            let displays = DisplayStudioService.shared.displays
            let target = displays.first(where: { !$0.info.isBuiltIn && !$0.info.isVirtual })
                ?? displays.first(where: \.info.isMain)
                ?? displays.first
            if let target {
                DisplayImageEngine.shared.toggleBlackout(displayID: target.id, fingerprint: target.info.fingerprint)
            } else {
                let mainID = CGMainDisplayID()
                DisplayImageEngine.shared.toggleBlackout(
                    displayID: mainID,
                    fingerprint: DisplayModeEngine.fingerprint(for: mainID)
                )
            }
            refreshDisplayAndControls()
            return
        case .toggleBatteryTopUp:
            let limiter = BatteryChargeLimiterService.shared
            if limiter.isEnabled {
                if limiter.topUpActive {
                    limiter.cancelTopUp()
                } else {
                    limiter.startTopUpToFull()
                }
            }
            refreshPowerAndBatteries()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                self?.refreshPowerAndBatteries()
            }
            return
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

    /// Fast display + controls publish: updates `display` and `quickControls`
    /// without running slow Bluetooth/iOS/process scans, reloading only `display`
    /// and `controls`.
    private func refreshDisplayAndControls() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.refreshDisplayAndControls() }
            return
        }
        let now = Date()
        let languageCode = L10n.shared.language.rawValue
        let preferences = WidgetCustomizationStore.shared.preferences
        let quickControls = captureQuickControlsState()
        let displayInputs = captureDisplayInputs()

        queue.async { [weak self] in
            guard let self else { return }
            let display = Self.buildDisplayMetrics(from: displayInputs)
            var updated: VorssaintWidgetSnapshot
            if var existing = self.lastPublishedSnapshot ?? WidgetSnapshotExchange.snapshot() {
                existing.language = languageCode
                existing.preferences = preferences
                existing.quickControls = quickControls
                existing.controlsUpdatedAt = now
                existing.display = display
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
                    controlsUpdatedAt: now,
                    display: display
                )
            }
            do {
                try WidgetSnapshotExchange.publish(updated)
            } catch {
                NSLog("Vorssaint display widget snapshot publish failed: %@", error.localizedDescription)
                return
            }
            self.lastPublishedSnapshot = updated
            self.policy.recordControlsReload(quickControls, now: now)
            self.policy.recordDisplayReload(display, now: now)
            guard Bundle.main.bundleIdentifier != nil else { return }
            WidgetCenter.shared.reloadTimelines(ofKind: VorssaintWidgetKind.display)
            WidgetCenter.shared.reloadTimelines(ofKind: VorssaintWidgetKind.controls)
        }
    }

    /// Fast power + batteries publish after a charge-limit or top-up toggle.
    private func refreshPowerAndBatteries() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.refreshPowerAndBatteries() }
            return
        }
        let now = Date()
        let languageCode = L10n.shared.language.rawValue
        let preferences = WidgetCustomizationStore.shared.preferences
        let monitorSnapshot = SystemMonitor.shared.snapshot
        let limiter = BatteryChargeLimiterService.shared
        let chargeLimitEnabled = limiter.isEnabled
        let chargeLimitPercent = limiter.targetLimit
        let topUpActive = limiter.topUpActive

        queue.async { [weak self] in
            guard let self else { return }
            let power = Self.buildPowerMetrics(
                monitor: monitorSnapshot,
                chargeLimitEnabled: chargeLimitEnabled,
                chargeLimitPercent: chargeLimitPercent,
                topUpActive: topUpActive,
                includeDirectFallback: true
            )
            var updated: VorssaintWidgetSnapshot
            if var existing = self.lastPublishedSnapshot ?? WidgetSnapshotExchange.snapshot() {
                existing.language = languageCode
                existing.preferences = preferences
                existing.power = power
                updated = existing
            } else {
                updated = VorssaintWidgetSnapshot(
                    generatedAt: now,
                    language: languageCode,
                    batteries: [],
                    system: nil,
                    ai: nil,
                    preferences: preferences,
                    power: power
                )
            }
            do {
                try WidgetSnapshotExchange.publish(updated)
            } catch {
                NSLog("Vorssaint power widget snapshot publish failed: %@", error.localizedDescription)
                return
            }
            self.lastPublishedSnapshot = updated
            self.policy.recordPowerReload(power, now: now)
            guard Bundle.main.bundleIdentifier != nil else { return }
            WidgetCenter.shared.reloadTimelines(ofKind: VorssaintWidgetKind.power)
            WidgetCenter.shared.reloadTimelines(ofKind: VorssaintWidgetKind.batteries)
        }
    }

    private func captureDisplayInputs() -> DisplayCaptureInputs {
        let wsInfo = activeWorkspaceProfileNameProvider()
        let managed = DisplayStudioService.shared.displays
        let brightness = BrightnessService.shared.displays
        let adjustments = DisplayImageEngine.shared.adjustmentsByFingerprint
        let activeProfile = DisplayStudioService.shared.lastAppliedProfileName
            ?? DisplayStudioService.shared.profiles.first?.name
        let profilesCount = DisplayStudioService.shared.profiles.count

        let mainID = CGMainDisplayID()
        let screens = NSScreen.screens
        let mainScreen = screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == mainID
        } ?? NSScreen.main ?? screens.first
        let mode = CGDisplayCopyDisplayMode(mainID)
        let bounds = CGDisplayBounds(mainID)
        let fallbackWidth = mode?.width ?? Int(bounds.width.rounded())
        let fallbackHeight = mode?.height ?? Int(bounds.height.rounded())
        let rawHz = mode?.refreshRate ?? 0
        let fallbackHz: Int? = rawHz > 0 ? Int(rawHz.rounded()) : nil
        let fallbackHiDPI = mode.map { $0.pixelWidth > $0.width && $0.pixelHeight > $0.height }
            ?? ((mainScreen?.backingScaleFactor ?? 1.0) > 1.5)
        let fallbackName = mainScreen?.localizedName
            ?? (CGDisplayIsBuiltin(mainID) != 0 ? "Built-in Display" : "Display")
        let onlineIDs = DisplayModeEngine.onlineDisplayIDs()
        let fingerprints = onlineIDs.map { DisplayModeEngine.fingerprint(for: $0) }

        return DisplayCaptureInputs(
            managedDisplays: managed,
            brightnessDisplays: brightness,
            adjustmentsByFingerprint: adjustments,
            activeDisplayProfileName: activeProfile,
            displayProfilesCount: profilesCount,
            activeWorkspaceProfileName: wsInfo.activeName,
            workspaceProfilesCount: wsInfo.count,
            fallbackPrimaryName: fallbackName,
            fallbackWidth: fallbackWidth,
            fallbackHeight: fallbackHeight,
            fallbackRefreshHz: fallbackHz,
            fallbackIsHiDPI: fallbackHiDPI,
            fallbackDisplayCount: max(1, max(screens.count, onlineIDs.count)),
            fallbackPrimaryID: mainID,
            fallbackOnlineFingerprints: fingerprints
        )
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
                if self.installedWidgetKinds != kinds {
                    self.installedWidgetKinds = kinds
                }
                self.syncMonitoringState()
                if !added.isEmpty {
                    self.publishCurrentState(forceDirectPowerRead: true, forceReloadAll: false)
                }
            }
        }
    }

    private func syncMonitoringState() {
        let wantBatteries = activeWidgetKinds.contains(VorssaintWidgetKind.batteries)
            || activeWidgetKinds.contains(VorssaintWidgetKind.power)
            || settingsPageOpen
        let wantSystem = activeWidgetKinds.contains(VorssaintWidgetKind.system)
            || activeWidgetKinds.contains(VorssaintWidgetKind.memory)
            || activeWidgetKinds.contains(VorssaintWidgetKind.storage)
            || activeWidgetKinds.contains(VorssaintWidgetKind.thermals)
            || activeWidgetKinds.contains(VorssaintWidgetKind.power)
        let wantNetwork = activeWidgetKinds.contains(VorssaintWidgetKind.network)
        let wantAI = activeWidgetKinds.contains(VorssaintWidgetKind.ai)
        let hasAnyWidget = !activeWidgetKinds.isEmpty || settingsPageOpen

        SystemMonitor.shared.setWidgetMonitoring(
            batteries: wantBatteries,
            system: wantSystem,
            network: wantNetwork
        )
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
        let needsThermalOrSMART = activeWidgetKinds.contains(VorssaintWidgetKind.system)
            || activeWidgetKinds.contains(VorssaintWidgetKind.storage)
            || activeWidgetKinds.contains(VorssaintWidgetKind.thermals)
            || settingsPageOpen
            || forceDirectPowerRead
        if needsThermalOrSMART {
            ThermalThrottleSampler.shared.refreshIfNeeded(force: forceDirectPowerRead)
        }
        let thermalSnapshot = ThermalThrottleSampler.shared.thermal
        let nvmeSnapshot = ThermalThrottleSampler.shared.primaryNVMeHealth
        let fanReadings = FanControlService.shared.snapshot.fans
        let displayInputs = captureDisplayInputs()
        let limiter = BatteryChargeLimiterService.shared
        let chargeLimitEnabled = limiter.isEnabled
        let chargeLimitPercent = limiter.targetLimit
        let topUpActive = limiter.topUpActive
        let wantsTopMemoryProcesses = activeWidgetKinds.contains(VorssaintWidgetKind.memory)
            || forceDirectPowerRead
        let wantsLocalSnapshots = activeWidgetKinds.contains(VorssaintWidgetKind.storage)
            || forceDirectPowerRead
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

            if wantsLocalSnapshots,
               (forceIOSScan || now.timeIntervalSince(self.lastSnapshotsSampleAt) >= self.snapshotsSampleInterval) {
                self.lastSnapshotsSampleAt = now
                self.cachedLocalSnapshotsCount = Self.sampleLocalSnapshotsCount()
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
            let memory = Self.buildMemoryMetrics(
                monitor: monitorSnapshot,
                includeTopProcesses: wantsTopMemoryProcesses
            )
            let network = Self.buildNetworkMetrics(monitor: monitorSnapshot)
            let storage = Self.buildStorageMetrics(
                monitor: monitorSnapshot,
                nvmeHealth: nvmeSnapshot,
                localSnapshotsCount: self.cachedLocalSnapshotsCount
            )
            let thermals = Self.buildThermalsMetrics(
                monitor: monitorSnapshot,
                thermal: thermalSnapshot,
                nvmeHealth: nvmeSnapshot,
                fans: fanReadings,
                temperatureUnit: tempUnit
            )
            let display = Self.buildDisplayMetrics(from: displayInputs)
            let power = Self.buildPowerMetrics(
                monitor: monitorSnapshot,
                chargeLimitEnabled: chargeLimitEnabled,
                chargeLimitPercent: chargeLimitPercent,
                topUpActive: topUpActive,
                includeDirectFallback: forceDirectPowerRead
            )
            let widgetSnapshot = VorssaintWidgetSnapshot(
                generatedAt: now,
                language: languageCode,
                batteries: visibleBatteries,
                system: system,
                ai: ai,
                preferences: preferences,
                quickControls: quickControls,
                controlsUpdatedAt: now,
                memory: memory,
                network: network,
                storage: storage,
                thermals: thermals,
                display: display,
                power: power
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

    private static func buildMemoryMetrics(monitor: SystemSnapshot,
                                           includeTopProcesses: Bool) -> WidgetMemoryMetrics? {
        let gib = 1_073_741_824.0
        let directUsage = (monitor.memoryTotal == nil || monitor.memoryUsed == nil)
            ? SystemInfo.memoryUsage() : nil
        guard let totalBytes = monitor.memoryTotal ?? directUsage?.total, totalBytes > 0,
              let usedBytes = monitor.memoryUsed ?? directUsage?.used else {
            return nil
        }

        let appBytes = monitor.memoryAppUsed ?? directUsage?.appUsed ?? 0
        let compressedBytes = monitor.memoryCompressed ?? directUsage?.compressed ?? 0
        let cachedBytes = monitor.memoryCached ?? directUsage?.cached ?? 0
        let swapBytes = monitor.memorySwapUsed ?? directUsage?.swapUsed

        let wiredBytes: UInt64
        if let vmStats = VMStatisticsDecoder.read() {
            wiredBytes = vmStats.wiredPages &* UInt64(vm_kernel_page_size)
        } else if usedBytes > appBytes &+ compressedBytes {
            wiredBytes = usedBytes - appBytes - compressedBytes
        } else {
            wiredBytes = 0
        }

        let pressureString: String
        switch monitor.memoryPressure {
        case .normal:
            pressureString = "normal"
        case .warning:
            pressureString = "warning"
        case .critical:
            pressureString = "critical"
        case .unknown:
            var level: Int32 = 0
            var size = MemoryLayout<Int32>.size
            if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 {
                switch level {
                case 2: pressureString = "warning"
                case 4: pressureString = "critical"
                default: pressureString = "normal"
                }
            } else {
                pressureString = "normal"
            }
        }

        let processRows: [ProcessUsage]
        if includeTopProcesses {
            processRows = ProcessUsageService.shared.topMemory(limit: 3)
        } else {
            processRows = ProcessUsageService.shared.cachedTop(.memory, limit: 3) ?? []
        }
        let topProcesses = processRows.prefix(3).map { row in
            WidgetProcessMemoryEntry(
                id: "\(row.pid):\(row.name)",
                name: row.name,
                megabytes: max(1, Int((row.value / 1_048_576.0).rounded()))
            )
        }

        let usedPercent = min(100, max(0, Int((Double(usedBytes) / Double(totalBytes) * 100.0).rounded())))
        return WidgetMemoryMetrics(
            usedPercent: usedPercent,
            usedGB: Double(usedBytes) / gib,
            totalGB: Double(totalBytes) / gib,
            appGB: Double(appBytes) / gib,
            wiredGB: Double(wiredBytes) / gib,
            compressedGB: Double(compressedBytes) / gib,
            cachedGB: Double(cachedBytes) / gib,
            swapUsedGB: swapBytes.map { Double($0) / gib },
            pressureLevel: pressureString,
            topProcesses: topProcesses
        )
    }

    private static func buildNetworkMetrics(monitor: SystemSnapshot) -> WidgetNetworkMetrics {
        let ipv4ByBSD = activeIPv4ByInterface()
        let displayNamesByBSD = networkInterfaceDisplayNames()

        let wifiInterface = CWWiFiClient.shared().interface()
        let wifiBSD = wifiInterface?.interfaceName
        let wifiPowerOn = wifiInterface?.powerOn() ?? false
        let channel = wifiInterface?.wlanChannel()
        let txRate = wifiInterface?.transmitRate() ?? 0
        let wifiConnected = wifiPowerOn && (channel != nil || txRate > 0)

        let wifiIP = wifiBSD.flatMap { ipv4ByBSD[$0] }
        let nonWiFiEntry = ipv4ByBSD
            .filter { $0.key != wifiBSD }
            .sorted { $0.key < $1.key }
            .first

        let isWiFiActive: Bool
        let isConnected: Bool
        let chosenBSD: String?
        let localIP: String?

        if wifiConnected && wifiIP != nil {
            isWiFiActive = true
            isConnected = true
            chosenBSD = wifiBSD
            localIP = wifiIP
        } else if let eth = nonWiFiEntry {
            isWiFiActive = false
            isConnected = true
            chosenBSD = eth.key
            localIP = eth.value
        } else if wifiConnected {
            isWiFiActive = true
            isConnected = true
            chosenBSD = wifiBSD
            localIP = nil
        } else {
            isWiFiActive = false
            isConnected = false
            chosenBSD = nil
            localIP = nil
        }

        let interfaceDisplayName = chosenBSD.map { displayNamesByBSD[$0] ?? $0 }
        let ssid: String?
        let band: String?
        let rssi: Int?
        let noise: Int?
        let txRateMbps: Double?

        if isWiFiActive, let wifiInterface {
            let rawSSID = wifiInterface.ssid()?.trimmingCharacters(in: .whitespacesAndNewlines)
            ssid = (rawSSID?.isEmpty == false) ? rawSSID : nil
            switch channel?.channelBand {
            case .band2GHz: band = "2.4 GHz"
            case .band5GHz: band = "5 GHz"
            case .band6GHz: band = "6 GHz"
            default: band = nil
            }
            let rawRSSI = wifiInterface.rssiValue()
            rssi = (rawRSSI < 0) ? rawRSSI : nil
            let rawNoise = wifiInterface.noiseMeasurement()
            noise = (rawNoise < 0) ? rawNoise : nil
            txRateMbps = (txRate > 0) ? txRate : nil
        } else {
            ssid = nil
            band = nil
            rssi = nil
            noise = nil
            txRateMbps = nil
        }

        return WidgetNetworkMetrics(
            isConnected: isConnected,
            isWiFi: isWiFiActive,
            interfaceName: interfaceDisplayName,
            ssid: ssid,
            band: band,
            rssi: rssi,
            noise: noise,
            txRateMbps: txRateMbps,
            downBytesPerSec: monitor.netDownBytesPerSec,
            upBytesPerSec: monitor.netUpBytesPerSec,
            localIP: localIP
        )
    }

    private static func activeIPv4ByInterface() -> [String: String] {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return [:] }
        defer { freeifaddrs(first) }
        var result: [String: String] = [:]
        var current = first
        while let entry = current?.pointee {
            defer { current = entry.ifa_next }
            guard let address = entry.ifa_addr else { continue }
            let name = String(cString: entry.ifa_name)
            guard NetworkAddressService.includesLocalAddress(
                name: name,
                flags: entry.ifa_flags,
                family: Int32(address.pointee.sa_family)
            ) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count),
                              nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let ip = String(cString: host)
            if !ip.isEmpty, result[name] == nil {
                result[name] = ip
            }
        }
        return result
    }

    private static func networkInterfaceDisplayNames() -> [String: String] {
        var names: [String: String] = [:]
        for iface in SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? [] {
            guard let bsd = SCNetworkInterfaceGetBSDName(iface) as String?,
                  let display = SCNetworkInterfaceGetLocalizedDisplayName(iface) as String?
            else { continue }
            names[bsd] = display
        }
        return names
    }

    private static func buildStorageMetrics(
        monitor: SystemSnapshot,
        nvmeHealth: ThermalAndDiskHealthSupport.NVMeSmartHealthSummary?,
        localSnapshotsCount: Int?
    ) -> WidgetStorageMetrics? {
        let gb = 1_000_000_000.0
        var volumes: [WidgetVolumeEntry] = []

        if let devices = monitor.disk?.devices, !devices.isEmpty {
            volumes = devices.prefix(4).map { dev in
                WidgetVolumeEntry(
                    id: dev.mountPath,
                    name: dev.name,
                    freeGB: Double(dev.freeBytes) / gb,
                    totalGB: Double(dev.totalBytes) / gb,
                    isInternal: dev.isInternal
                )
            }
        } else {
            let keys: [URLResourceKey] = [
                .volumeNameKey,
                .volumeAvailableCapacityForImportantUsageKey,
                .volumeAvailableCapacityKey,
                .volumeTotalCapacityKey,
                .volumeIsInternalKey,
                .volumeIsBrowsableKey,
            ]
            let mounted = FileManager.default.mountedVolumeURLs(
                includingResourceValuesForKeys: keys,
                options: [.skipHiddenVolumes]
            ) ?? [URL(fileURLWithPath: "/")]
            for url in mounted {
                guard let values = try? url.resourceValues(forKeys: Set(keys)),
                      values.volumeIsBrowsable != false,
                      let total = values.volumeTotalCapacity, total > 0 else { continue }
                let free = values.volumeAvailableCapacityForImportantUsage
                    ?? values.volumeAvailableCapacity.map(Int64.init)
                    ?? 0
                let name = values.volumeName ?? (url.path == "/" ? "Macintosh HD" : url.lastPathComponent)
                volumes.append(WidgetVolumeEntry(
                    id: url.path,
                    name: name,
                    freeGB: Double(max(0, free)) / gb,
                    totalGB: Double(total) / gb,
                    isInternal: values.volumeIsInternal ?? (url.path == "/")
                ))
            }
            volumes.sort { lhs, rhs in
                if lhs.isInternal != rhs.isInternal { return lhs.isInternal && !rhs.isInternal }
                if lhs.id == "/" { return true }
                if rhs.id == "/" { return false }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
            if volumes.count > 4 {
                volumes = Array(volumes.prefix(4))
            }
        }

        let primaryDisk = monitor.disk?.devices.first(where: \.isInternal) ?? monitor.disk?.devices.first
        var purgeableGB = primaryDisk?.purgeableBytes.map { Double($0) / gb }
        if purgeableGB == nil,
           let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [
               .volumeAvailableCapacityForImportantUsageKey,
               .volumeAvailableCapacityKey,
           ]),
           let important = values.volumeAvailableCapacityForImportantUsage,
           let rawFree = values.volumeAvailableCapacity {
            let diff = important - Int64(rawFree)
            if diff > 0 {
                purgeableGB = Double(diff) / gb
            }
        }

        let ssdHealth = primaryDisk?.smart?.healthPercent ?? nvmeHealth?.healthRemainingPercent
        let ssdTemp = primaryDisk?.smart?.temperatureCelsius ?? nvmeHealth?.temperatureCelsius
        let ssdCritical = nvmeHealth?.criticalWarning ?? false

        guard !volumes.isEmpty || ssdHealth != nil || ssdTemp != nil else { return nil }
        return WidgetStorageMetrics(
            volumes: volumes,
            purgeableGB: purgeableGB,
            localSnapshotsCount: localSnapshotsCount,
            ssdHealthPercent: ssdHealth,
            ssdTempC: ssdTemp,
            ssdCriticalWarning: ssdCritical
        )
    }

    private static func sampleLocalSnapshotsCount() -> Int? {
        let result = BoundedProcessRunner.run(
            "/usr/bin/tmutil", ["listlocalsnapshotdates", "/"],
            timeout: 2.0,
            maxOutputBytes: 64 * 1024
        )
        guard result.status == 0,
              let text = String(data: result.output, encoding: .utf8) else { return nil }
        let count = text
            .split(separator: "\n")
            .filter { line in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                return trimmed.first?.isNumber == true
            }
            .count
        return count
    }

    private static func buildThermalsMetrics(
        monitor: SystemSnapshot,
        thermal: ThermalAndDiskHealthSupport.ThermalThrottleReading?,
        nvmeHealth: ThermalAndDiskHealthSupport.NVMeSmartHealthSummary?,
        fans: [FanControlFanReading],
        temperatureUnit: String
    ) -> WidgetThermalsMetrics? {
        let ssdTemp = monitor.disk?.devices.first(where: \.isInternal)?.smart?.temperatureCelsius
            ?? nvmeHealth?.temperatureCelsius

        let fanRPMs: [Int]
        let fanMaxPercent: Int?
        if !fans.isEmpty {
            fanRPMs = fans.map { max(0, Int($0.actualRPM.rounded())) }
            let percents: [Int] = fans.compactMap { fan in
                if fan.maximumRPM > fan.minimumRPM {
                    let frac = (fan.actualRPM - fan.minimumRPM) / (fan.maximumRPM - fan.minimumRPM)
                    return min(100, max(0, Int((frac * 100.0).rounded())))
                }
                if fan.maximumRPM > 0 {
                    return min(100, max(0, Int((fan.actualRPM / fan.maximumRPM * 100.0).rounded())))
                }
                return nil
            }
            fanMaxPercent = percents.max()
        } else if !monitor.fanSpeeds.isEmpty {
            fanRPMs = monitor.fanSpeeds.map { max(0, Int($0.rounded())) }
            fanMaxPercent = nil
        } else {
            fanRPMs = []
            fanMaxPercent = nil
        }

        let hasAny = monitor.cpuTemperature != nil
            || monitor.gpuTemperature != nil
            || ssdTemp != nil
            || monitor.batteryTemperature != nil
            || !fanRPMs.isEmpty
            || monitor.power?.systemWatts != nil
            || thermal?.cpuSpeedLimitPercent != nil
        guard hasAny else { return nil }

        return WidgetThermalsMetrics(
            macModel: cachedMacModel,
            cpuTempC: monitor.cpuTemperature,
            gpuTempC: monitor.gpuTemperature,
            ssdTempC: ssdTemp,
            batteryTempC: monitor.batteryTemperature,
            fanRPMs: fanRPMs,
            fanMaxPercent: fanMaxPercent,
            systemWatts: monitor.power?.systemWatts,
            cpuSpeedLimitPercent: thermal?.cpuSpeedLimitPercent,
            temperatureUnit: temperatureUnit
        )
    }

    private static func buildDisplayMetrics(from inputs: DisplayCaptureInputs) -> WidgetDisplayMetrics {
        let primaryManaged = inputs.managedDisplays.first(where: \.info.isMain)
            ?? inputs.managedDisplays.first

        let primaryID = primaryManaged?.id ?? inputs.fallbackPrimaryID
        let primaryName = primaryManaged?.info.name ?? inputs.fallbackPrimaryName
        let logicalWidth = primaryManaged?.info.currentMode?.width ?? inputs.fallbackWidth
        let logicalHeight = primaryManaged?.info.currentMode?.height ?? inputs.fallbackHeight
        let refreshHz: Int?
        if let rate = primaryManaged?.info.currentMode?.refreshRate, rate > 0 {
            refreshHz = Int(rate.rounded())
        } else {
            refreshHz = inputs.fallbackRefreshHz
        }
        let isHiDPI = primaryManaged?.info.currentMode?.isHiDPI ?? inputs.fallbackIsHiDPI
        let displayCount = max(1, inputs.managedDisplays.isEmpty
            ? inputs.fallbackDisplayCount
            : inputs.managedDisplays.count)

        let matchedBrightness = inputs.brightnessDisplays.first(where: { $0.id == primaryID && $0.isActive })
            ?? inputs.brightnessDisplays.first(where: \.isActive)
        let brightnessPercent = matchedBrightness.map {
            min(100, max(0, Int(($0.brightness * 100.0).rounded())))
        }

        let activeFingerprints: [String] = inputs.managedDisplays.isEmpty
            ? inputs.fallbackOnlineFingerprints
            : inputs.managedDisplays.map(\.info.fingerprint)
        let blackoutActive = activeFingerprints.contains { fp in
            inputs.adjustmentsByFingerprint[fp]?.filterMode == .blackout
        }

        return WidgetDisplayMetrics(
            primaryDisplayName: primaryName,
            logicalWidth: logicalWidth,
            logicalHeight: logicalHeight,
            refreshHz: refreshHz,
            isHiDPI: isHiDPI,
            brightnessPercent: brightnessPercent,
            displayCount: displayCount,
            activeDisplayProfileName: inputs.activeDisplayProfileName,
            displayProfilesCount: inputs.displayProfilesCount,
            activeWorkspaceProfileName: inputs.activeWorkspaceProfileName,
            workspaceProfilesCount: inputs.workspaceProfilesCount,
            blackoutActive: blackoutActive
        )
    }

    private static func buildPowerMetrics(
        monitor: SystemSnapshot,
        chargeLimitEnabled: Bool,
        chargeLimitPercent: Int,
        topUpActive: Bool,
        includeDirectFallback: Bool
    ) -> WidgetPowerMetrics {
        if let power = monitor.power {
            let pct = power.chargePercent.map { min(100, max(0, $0)) }
            let remainingMinutes = (!power.externalConnected && !power.isCharging)
                ? power.timeRemainingSeconds.map { max(0, Int(($0 / 60.0).rounded())) }
                : nil
            let health = power.healthPercent.map { min(100, max(0, Int($0.rounded()))) }
            let adapterW = (power.adapterMaxWatts ?? power.adapterWatts).map { max(0, Int($0.rounded())) }
            return WidgetPowerMetrics(
                hasBattery: power.hasBattery,
                percent: pct,
                isCharging: power.isCharging,
                externalPower: power.externalConnected,
                timeRemainingMinutes: remainingMinutes,
                healthPercent: health,
                cycleCount: power.cycleCount,
                batteryWatts: power.batteryWatts,
                adapterWatts: adapterW,
                chargeLimitEnabled: power.hasBattery && chargeLimitEnabled,
                chargeLimitPercent: power.hasBattery ? chargeLimitPercent : nil,
                topUpActive: power.hasBattery && chargeLimitEnabled && topUpActive
            )
        }

        if includeDirectFallback, let direct = directPowerMetrics(
            chargeLimitEnabled: chargeLimitEnabled,
            chargeLimitPercent: chargeLimitPercent,
            topUpActive: topUpActive
        ) {
            return direct
        }

        let hasBattery = PowerSampler.hasInternalBattery
        return WidgetPowerMetrics(
            hasBattery: hasBattery,
            externalPower: !hasBattery,
            chargeLimitEnabled: hasBattery && chargeLimitEnabled,
            chargeLimitPercent: hasBattery ? chargeLimitPercent : nil,
            topUpActive: hasBattery && chargeLimitEnabled && topUpActive
        )
    }

    private static func directPowerMetrics(
        chargeLimitEnabled: Bool,
        chargeLimitPercent: Int,
        topUpActive: Bool
    ) -> WidgetPowerMetrics? {
        let hasBattery = PowerSampler.hasInternalBattery
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        var props: [String: Any]?
        if service != 0 {
            defer { IOObjectRelease(service) }
            var cfProps: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(service, &cfProps, kCFAllocatorDefault, 0) == kIOReturnSuccess {
                props = cfProps?.takeRetainedValue() as? [String: Any]
            }
        }

        let external = (props?["ExternalConnected"] as? Bool) ?? !hasBattery
        let adapterWatts: Int? = (props?["AdapterDetails"] as? [String: Any])
            .flatMap { $0["Watts"] as? Int }
            .flatMap { $0 > 0 ? $0 : nil }

        guard hasBattery else {
            return WidgetPowerMetrics(
                hasBattery: false,
                externalPower: external,
                adapterWatts: adapterWatts
            )
        }

        let isCharging = (props?["IsCharging"] as? Bool) ?? false
        var percent: Int?
        if let current = props?["CurrentCapacity"] as? Int,
           let maxCap = props?["MaxCapacity"] as? Int, maxCap > 0 {
            percent = min(100, max(0, Int((Double(current) / Double(maxCap) * 100.0).rounded())))
        }
        let cycleCount = props?["CycleCount"] as? Int
        var healthPercent: Int? = MaxCapacityProbe.shared.percent
        if healthPercent == nil,
           let design = props?["DesignCapacity"] as? Int, design > 0 {
            let full = (props?["NominalChargeCapacity"] as? Int)
                ?? (props?["FullChargeCapacity"] as? Int)
                ?? (props?["AppleRawMaxCapacity"] as? Int)
            if let full, full > 0 {
                healthPercent = min(100, max(0, Int((Double(full) / Double(design) * 100.0).rounded())))
            }
        }
        var batteryWatts: Double?
        let voltageMv = (props?["Voltage"] as? Int) ?? 0
        let amperageMa = (props?["Amperage"] as? Int) ?? (props?["InstantAmperage"] as? Int) ?? 0
        if voltageMv > 0, amperageMa != 0 {
            batteryWatts = (Double(voltageMv) / 1000.0) * (Double(amperageMa) / 1000.0)
        }

        var remainingMinutes: Int?
        if !external && !isCharging,
           let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] {
            for source in list {
                guard let desc = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                      (desc[kIOPSTypeKey] as? String) != kIOPSUPSType,
                      let tte = desc[kIOPSTimeToEmptyKey] as? Int,
                      tte > 0 && tte < 65_535 else { continue }
                remainingMinutes = tte
                if percent == nil,
                   let cur = desc[kIOPSCurrentCapacityKey] as? Int,
                   let maxCap = desc[kIOPSMaxCapacityKey] as? Int, maxCap > 0 {
                    percent = min(100, max(0, Int((Double(cur) / Double(maxCap) * 100.0).rounded())))
                }
                break
            }
        }

        return WidgetPowerMetrics(
            hasBattery: true,
            percent: percent,
            isCharging: isCharging,
            externalPower: external,
            timeRemainingMinutes: remainingMinutes,
            healthPercent: healthPercent,
            cycleCount: cycleCount,
            batteryWatts: batteryWatts,
            adapterWatts: adapterWatts,
            chargeLimitEnabled: chargeLimitEnabled,
            chargeLimitPercent: chargeLimitPercent,
            topUpActive: chargeLimitEnabled && topUpActive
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
