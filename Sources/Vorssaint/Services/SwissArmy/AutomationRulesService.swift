// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreWLAN
import Foundation
import IOKit.ps
import OSLog

/// Evaluates and runs Phase 8 Smart Automation rules ("When X -> Do Y")
/// across external displays, AC/Battery power transitions, Wi-Fi SSIDs,
/// and app launches/terminations.
@MainActor
final class AutomationRulesService: ObservableObject {
    static let shared = AutomationRulesService()

    private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "VorssaintUtilsIntel",
                             category: "AutomationRules")

    @Published private(set) var rules: [SwissArmySupport.AutomationRule] = []
    @Published private(set) var lastExecutedSummary: String?

    private var started = false
    private var lastExternalDisplayCount: Int = 0
    private var lastIsOnACPower: Bool?
    private var lastSSID: String?
    private var pollTimer: Timer?
    private var lastFiredByRule: [UUID: Date] = [:]

    private init() {
        load()
    }

    var isMasterEnabled: Bool {
        UserDefaults.standard.bool(forKey: DefaultsKey.automationRulesEnabled)
    }

    func start() {
        guard !started else { return }
        started = true
        lastExternalDisplayCount = Self.countExternalDisplays()
        lastIsOnACPower = Self.currentIsOnACPower()
        lastSSID = CWWiFiClient.shared().interface()?.ssid()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleScreensChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        let wsCenter = NSWorkspace.shared.notificationCenter
        wsCenter.addObserver(
            self,
            selector: #selector(handleAppLaunched(_:)),
            name: NSWorkspace.didLaunchApplicationNotification,
            object: nil
        )
        wsCenter.addObserver(
            self,
            selector: #selector(handleAppTerminated(_:)),
            name: NSWorkspace.didTerminateApplicationNotification,
            object: nil
        )

        // Lightweight 10s check for AC/Battery and Wi-Fi SSID transitions (only when relevant rules exist).
        pollTimer = Timer.scheduledTimer(withTimeInterval: 10.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pollEnvironmentTransitions()
            }
        }
    }

    // MARK: - Rule CRUD

    func addRule(_ rule: SwissArmySupport.AutomationRule) {
        rules.append(rule)
        persist()
    }

    func toggleRule(_ id: UUID) {
        guard let idx = rules.firstIndex(where: { $0.id == id }) else { return }
        rules[idx].isEnabled.toggle()
        persist()
    }

    func deleteRule(_ id: UUID) {
        rules.removeAll { $0.id == id }
        lastFiredByRule.removeValue(forKey: id)
        persist()
    }

    func testRunRule(_ rule: SwissArmySupport.AutomationRule) {
        execute(action: rule.action, ruleID: rule.id, ruleName: rule.name, bypassDebounce: true)
    }

    // MARK: - Event Observers

    @objc private func handleScreensChanged() {
        let count = Self.countExternalDisplays()
        defer { lastExternalDisplayCount = count }
        guard count != lastExternalDisplayCount else { return }
        if count > lastExternalDisplayCount {
            dispatch(.externalDisplayConnected)
        } else if count == 0 {
            dispatch(.externalDisplayDisconnected)
        }
    }

    @objc private func handleAppLaunched(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              let bundleID = app.bundleIdentifier else { return }
        dispatch(.appLaunched(bundleID: bundleID))
    }

    @objc private func handleAppTerminated(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              let bundleID = app.bundleIdentifier else { return }
        dispatch(.appTerminated(bundleID: bundleID))
    }

    private func pollEnvironmentTransitions() {
        guard isMasterEnabled else { return }
        let hasPowerRule = rules.contains {
            $0.isEnabled && ($0.trigger == .powerSourceAC || $0.trigger == .powerSourceBattery)
        }
        if hasPowerRule, let onAC = Self.currentIsOnACPower() {
            if let prev = lastIsOnACPower, prev != onAC {
                dispatch(onAC ? .powerSourceAC : .powerSourceBattery)
            }
            lastIsOnACPower = onAC
        }

        let hasWiFiRule = rules.contains {
            if !$0.isEnabled { return false }
            if case .wifiConnected = $0.trigger { return true }
            return false
        }
        if hasWiFiRule {
            let ssid = CWWiFiClient.shared().interface()?.ssid()
            if let ssid, !ssid.isEmpty, ssid != lastSSID {
                dispatch(.wifiConnected(ssid: ssid))
            }
            lastSSID = ssid
        }
    }

    private func dispatch(_ event: SwissArmySupport.AutomationEvent) {
        guard isMasterEnabled else { return }
        let matched = SwissArmySupport.matchingRules(rules, for: event)
        for rule in matched {
            execute(action: rule.action, ruleID: rule.id, ruleName: rule.name, bypassDebounce: false)
        }
    }

    private func execute(action: SwissArmySupport.AutomationAction,
                         ruleID: UUID,
                         ruleName: String,
                         bypassDebounce: Bool) {
        let now = Date()
        if !bypassDebounce, let prev = lastFiredByRule[ruleID], now.timeIntervalSince(prev) < 3.0 {
            return
        }
        lastFiredByRule[ruleID] = now

        switch action {
        case let .applyWorkspaceProfile(profileID, _):
            if let profile = WorkspaceProfileService.shared.profiles.first(where: { $0.id == profileID }) {
                WorkspaceProfileService.shared.apply(profile)
            }
        case let .setKeepAwake(enabled):
            if AppFeature.keepAwake.isAvailable, KeepAwakeManager.shared.isActive != enabled {
                KeepAwakeManager.shared.toggle()
            }
        case let .setTactileAudio(enabled):
            if AppFeature.tactileAudio.isAvailable {
                UserDefaults.standard.set(enabled, forKey: DefaultsKey.tactileAudioEnabled)
                TactileAudioService.shared.syncWithPreferences()
            }
        case let .setThermalPreset(presetRaw):
            if let preset = ThermalTuningSupport.ThermalPreset(rawValue: presetRaw) {
                ThermalTuningService.shared.applyPreset(preset)
            }
        case let .applyDNSPreset(presetRaw):
            if let preset = SystemInspectorSupport.DNSPreset(rawValue: presetRaw) {
                let prompt = FeatureStrings.systemInspector(L10n.shared.language).adminPromptDNS
                SystemInspectorService.shared.applyDNSPreset(preset, prompt: prompt)
            }
        case let .setDarkMode(enabled):
            let currentlyDark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            if currentlyDark != enabled {
                QuickTogglesService.shared.toggleDarkMode()
            }
        }

        if let idx = rules.firstIndex(where: { $0.id == ruleID }) {
            rules[idx].lastTriggeredAt = now
            persist()
        }
        lastExecutedSummary = ruleName
        log.info("Automation rule executed: \(ruleName, privacy: .public)")
    }

    // MARK: - Persistence & Environment Helpers

    private func load() {
        let data = UserDefaults.standard.data(forKey: DefaultsKey.automationRulesData)
        rules = SwissArmySupport.decodeRules(from: data)
    }

    private func persist() {
        if let data = SwissArmySupport.encodeRules(rules) {
            UserDefaults.standard.set(data, forKey: DefaultsKey.automationRulesData)
        }
    }

    private static func countExternalDisplays() -> Int {
        NSScreen.screens.filter { screen in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else {
                return false
            }
            return CGDisplayIsBuiltin(id) == 0
        }.count
    }

    private static func currentIsOnACPower() -> Bool? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeRetainedValue() as String? else {
            return nil
        }
        return type == kIOPSACPowerValue
    }
}
