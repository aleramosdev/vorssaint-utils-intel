// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppIntents
import AppKit
import Foundation
import IOKit.ps
import SwiftUI
import WidgetKit

// MARK: - Bundle Entry Point

@main
struct VorssaintWidgetsBundle: WidgetBundle {
    var body: some Widget {
        VorssaintBatteryWidget()
        VorssaintSystemWidget()
        VorssaintAIWidget()
        VorssaintQuickControlsWidget()
        VorssaintMemoryWidget()
        VorssaintNetworkWidget()
        VorssaintStorageWidget()
        VorssaintThermalsWidget()
        VorssaintDisplayWidget()
        VorssaintPowerWidget()
    }
}

// MARK: - AppIntents for Native Right-Click "Edit Widget"

enum BatteryWidgetLayoutChoice: String, AppEnum {
    case appDefault
    case rings
    case bars

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Layout")
    static let caseDisplayRepresentations: [BatteryWidgetLayoutChoice: DisplayRepresentation] = [
        .appDefault: "App Default",
        .rings: "Rings",
        .bars: "Bars",
    ]
}

enum WidgetColorThemeChoice: String, AppEnum {
    case appDefault
    case automatic
    case accent
    case monochrome

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Color Style")
    static let caseDisplayRepresentations: [WidgetColorThemeChoice: DisplayRepresentation] = [
        .appDefault: "App Default",
        .automatic: "Automatic",
        .accent: "System Accent",
        .monochrome: "Monochrome",
    ]
}

enum AIWidgetPeriodChoice: String, AppEnum {
    case appDefault
    case today
    case week
    case month

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Period")
    static let caseDisplayRepresentations: [AIWidgetPeriodChoice: DisplayRepresentation] = [
        .appDefault: "App Default",
        .today: "Today",
        .week: "7 Days",
        .month: "30 Days",
    ]
}

struct BatteryWidgetConfigIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Batteries Widget"
    static let description = IntentDescription("Customize layout, color style and visible device groups.")

    @Parameter(title: "Layout", default: .appDefault)
    var layout: BatteryWidgetLayoutChoice

    @Parameter(title: "Color Style", default: .appDefault)
    var colorTheme: WidgetColorThemeChoice

    @Parameter(title: "Show Mac", default: true)
    var showMac: Bool

    @Parameter(title: "Show iPhone & iPad", default: true)
    var showIOSDevices: Bool

    @Parameter(title: "Show Bluetooth & USB", default: true)
    var showPeripherals: Bool

    @Parameter(title: "Show Device Names", default: true)
    var showNames: Bool

    @Parameter(title: "Show AirPods L/R/Case", default: true)
    var showComponents: Bool

    @Parameter(title: "Show Offline Recent Devices", default: true)
    var showOfflineRecent: Bool
}

struct SystemWidgetConfigIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "System Monitor Widget"
    static let description = IntentDescription("Customize color style and visible telemetry rows.")

    @Parameter(title: "Color Style", default: .appDefault)
    var colorTheme: WidgetColorThemeChoice

    @Parameter(title: "Show GPU Temperature", default: true)
    var showGPUTemperature: Bool

    @Parameter(title: "Show Free Disk Space", default: true)
    var showDiskFree: Bool

    @Parameter(title: "Show SSD Health", default: true)
    var showSSDHealth: Bool
}

struct AIWidgetConfigIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "AI Usage Widget"
    static let description = IntentDescription("Choose usage period, cost display and color style.")

    @Parameter(title: "Period", default: .appDefault)
    var period: AIWidgetPeriodChoice

    @Parameter(title: "Show Estimated Cost (USD)", default: true)
    var showCost: Bool

    @Parameter(title: "Color Style", default: .appDefault)
    var colorTheme: WidgetColorThemeChoice
}

struct QuickControlsWidgetConfigIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Quick Controls Widget"
    static let description = IntentDescription("Customize the color style for interactive desktop controls.")

    @Parameter(title: "Color Style", default: .appDefault)
    var colorTheme: WidgetColorThemeChoice
}

struct MemoryWidgetConfigIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Memory & Swap Widget"
    static let description = IntentDescription("Customize color style and top process visibility.")

    @Parameter(title: "Color Style", default: .appDefault)
    var colorTheme: WidgetColorThemeChoice

    @Parameter(title: "Show Swap Usage", default: true)
    var showSwap: Bool

    @Parameter(title: "Show Top Processes", default: true)
    var showTopProcesses: Bool
}

struct NetworkWidgetConfigIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Wi-Fi & Network Widget"
    static let description = IntentDescription("Customize color style and network telemetry details.")

    @Parameter(title: "Color Style", default: .appDefault)
    var colorTheme: WidgetColorThemeChoice

    @Parameter(title: "Show Local IP", default: true)
    var showLocalIP: Bool
}

struct StorageWidgetConfigIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Storage & SSD Widget"
    static let description = IntentDescription("Customize color style and storage health details.")

    @Parameter(title: "Color Style", default: .appDefault)
    var colorTheme: WidgetColorThemeChoice

    @Parameter(title: "Show Purgeable Space", default: true)
    var showPurgeable: Bool
}

struct ThermalsWidgetConfigIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Thermals & Fans Widget"
    static let description = IntentDescription("Customize color style and thermal telemetry.")

    @Parameter(title: "Color Style", default: .appDefault)
    var colorTheme: WidgetColorThemeChoice
}

struct DisplayWidgetConfigIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Display & Workspaces Widget"
    static let description = IntentDescription("Customize color style for display and workspace controls.")

    @Parameter(title: "Color Style", default: .appDefault)
    var colorTheme: WidgetColorThemeChoice
}

struct PowerWidgetConfigIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Power & Charger Widget"
    static let description = IntentDescription("Customize color style for battery health and charge limit controls.")

    @Parameter(title: "Color Style", default: .appDefault)
    var colorTheme: WidgetColorThemeChoice
}

// MARK: - Interactive Desktop Widget Actions

private enum WidgetActionDispatcher {
    static func send(_ command: WidgetActionCommand) async {
        DistributedNotificationCenter.default().postNotificationName(
            WidgetSnapshotExchange.actionNotificationName,
            object: command.rawValue,
            userInfo: nil,
            deliverImmediately: true
        )
        // Allow the running host app time to apply the action and write the
        // updated snapshot before WidgetKit performs its post-intent reload.
        try? await Task.sleep(for: .milliseconds(250))
    }
}

struct WidgetToggleKeepAwakeIntent: AppIntent {
    static let title: LocalizedStringResource = "Toggle Keep Awake"
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        await WidgetActionDispatcher.send(.toggleKeepAwake)
        return .result()
    }
}

struct WidgetToggleTactileAudioIntent: AppIntent {
    static let title: LocalizedStringResource = "Toggle Tactile Audio"
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        await WidgetActionDispatcher.send(.toggleTactileAudio)
        return .result()
    }
}

struct WidgetCycleDisplayProfileIntent: AppIntent {
    static let title: LocalizedStringResource = "Cycle Display Profile"
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        await WidgetActionDispatcher.send(.cycleDisplayProfile)
        return .result()
    }
}

struct WidgetCycleWorkspaceProfileIntent: AppIntent {
    static let title: LocalizedStringResource = "Cycle Workspace Profile"
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        await WidgetActionDispatcher.send(.cycleWorkspaceProfile)
        return .result()
    }
}

struct WidgetRefreshBatteriesIntent: AppIntent {
    static let title: LocalizedStringResource = "Refresh Batteries"
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        await WidgetActionDispatcher.send(.refreshBatteries)
        return .result()
    }
}

struct WidgetToggleDisplayBlackoutIntent: AppIntent {
    static let title: LocalizedStringResource = "Toggle OLED Blackout"
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        await WidgetActionDispatcher.send(.toggleDisplayBlackout)
        return .result()
    }
}

struct WidgetToggleBatteryTopUpIntent: AppIntent {
    static let title: LocalizedStringResource = "Toggle Battery Top-Up"
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        await WidgetActionDispatcher.send(.toggleBatteryTopUp)
        return .result()
    }
}

struct WidgetRefreshAllIntent: AppIntent {
    static let title: LocalizedStringResource = "Refresh All Widgets"
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        await WidgetActionDispatcher.send(.refreshAllWidgets)
        return .result()
    }
}

// MARK: - Shared Timeline Entries & Fallback Helpers

private struct BatteryWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: VorssaintWidgetSnapshot?
    let fallbackBatteries: [BatteryHubDevice]
    let configuration: BatteryWidgetConfigIntent

    var strings: WidgetStrings {
        if let code = snapshot?.language, !code.isEmpty {
            return WidgetStrings.localized(code)
        }
        return WidgetStrings.systemDefault
    }

    var prefs: WidgetPreferencesSnapshot {
        snapshot?.effectivePreferences ?? WidgetPreferencesSnapshot()
    }

    var resolvedStyle: WidgetBatteryStyle {
        switch configuration.layout {
        case .appDefault: return prefs.batteryStyle
        case .rings: return .rings
        case .bars: return .bars
        }
    }

    var resolvedTheme: WidgetColorTheme {
        switch configuration.colorTheme {
        case .appDefault: return prefs.colorTheme
        case .automatic: return .automatic
        case .accent: return .accent
        case .monochrome: return .monochrome
        }
    }

    var showNames: Bool { configuration.showNames && prefs.showDeviceNames }
    var showComponents: Bool { configuration.showComponents && prefs.showAirPodsComponents }
    var showTimeRemaining: Bool { prefs.showTimeRemaining }

    var isSnapshotFresh: Bool {
        guard let snapshot else { return false }
        return abs(date.timeIntervalSince(snapshot.generatedAt)) < 7200
    }

    var effectiveBatteries: [BatteryHubDevice] {
        let raw: [BatteryHubDevice]
        if let snapshot, isSnapshotFresh {
            // A fresh host snapshot is authoritative even when empty (e.g. user hid all devices).
            raw = snapshot.batteries
        } else {
            raw = fallbackBatteries
        }
        return raw.filter { device in
            if !device.isConnected && !(configuration.showOfflineRecent && prefs.showOfflineRecentDevices) {
                return false
            }
            switch device.category {
            case .mac:
                return configuration.showMac
            case .iphone, .ipad, .watch:
                return configuration.showIOSDevices
            case .ups, .audio, .keyboard, .mouse, .trackpad, .gamepad, .stylus, .device:
                return configuration.showPeripherals
            }
        }
    }
}

private struct SystemWidgetEntry: TimelineEntry {
    static let maxFreshness: TimeInterval = 1800

    let date: Date
    let snapshot: VorssaintWidgetSnapshot?
    let configuration: SystemWidgetConfigIntent

    var strings: WidgetStrings {
        if let code = snapshot?.language, !code.isEmpty {
            return WidgetStrings.localized(code)
        }
        return WidgetStrings.systemDefault
    }

    var prefs: WidgetPreferencesSnapshot {
        snapshot?.effectivePreferences ?? WidgetPreferencesSnapshot()
    }

    var resolvedTheme: WidgetColorTheme {
        switch configuration.colorTheme {
        case .appDefault: return prefs.colorTheme
        case .automatic: return .automatic
        case .accent: return .accent
        case .monochrome: return .monochrome
        }
    }

    var freshMetrics: WidgetSystemMetrics? {
        guard let snapshot,
              abs(date.timeIntervalSince(snapshot.generatedAt)) < Self.maxFreshness else {
            return nil
        }
        return snapshot.system
    }

    var showGPUTemp: Bool { configuration.showGPUTemperature && prefs.showSystemGPUTemp }
    var showDiskFree: Bool { configuration.showDiskFree && prefs.showSystemDiskFree }
    var showSSDHealth: Bool { configuration.showSSDHealth && prefs.showSystemSSDHealth }
}

private struct MemoryWidgetEntry: TimelineEntry {
    static let maxFreshness: TimeInterval = 1800

    let date: Date
    let snapshot: VorssaintWidgetSnapshot?
    let configuration: MemoryWidgetConfigIntent

    var strings: WidgetStrings {
        if let code = snapshot?.language, !code.isEmpty { return WidgetStrings.localized(code) }
        return WidgetStrings.systemDefault
    }
    var prefs: WidgetPreferencesSnapshot { snapshot?.effectivePreferences ?? WidgetPreferencesSnapshot() }
    var resolvedTheme: WidgetColorTheme { WidgetStyle.resolveTheme(configuration.colorTheme, fallback: prefs.colorTheme) }
    var freshMemory: WidgetMemoryMetrics? {
        guard let snapshot, abs(date.timeIntervalSince(snapshot.generatedAt)) < Self.maxFreshness else { return nil }
        return snapshot.memory
    }
}

private struct NetworkWidgetEntry: TimelineEntry {
    static let maxFreshness: TimeInterval = 1800

    let date: Date
    let snapshot: VorssaintWidgetSnapshot?
    let configuration: NetworkWidgetConfigIntent

    var strings: WidgetStrings {
        if let code = snapshot?.language, !code.isEmpty { return WidgetStrings.localized(code) }
        return WidgetStrings.systemDefault
    }
    var prefs: WidgetPreferencesSnapshot { snapshot?.effectivePreferences ?? WidgetPreferencesSnapshot() }
    var resolvedTheme: WidgetColorTheme { WidgetStyle.resolveTheme(configuration.colorTheme, fallback: prefs.colorTheme) }
    var freshNetwork: WidgetNetworkMetrics? {
        guard let snapshot, abs(date.timeIntervalSince(snapshot.generatedAt)) < Self.maxFreshness else { return nil }
        return snapshot.network
    }
}

private struct StorageWidgetEntry: TimelineEntry {
    static let maxFreshness: TimeInterval = 1800

    let date: Date
    let snapshot: VorssaintWidgetSnapshot?
    let configuration: StorageWidgetConfigIntent

    var strings: WidgetStrings {
        if let code = snapshot?.language, !code.isEmpty { return WidgetStrings.localized(code) }
        return WidgetStrings.systemDefault
    }
    var prefs: WidgetPreferencesSnapshot { snapshot?.effectivePreferences ?? WidgetPreferencesSnapshot() }
    var resolvedTheme: WidgetColorTheme { WidgetStyle.resolveTheme(configuration.colorTheme, fallback: prefs.colorTheme) }
    var freshStorage: WidgetStorageMetrics? {
        guard let snapshot, abs(date.timeIntervalSince(snapshot.generatedAt)) < Self.maxFreshness else { return nil }
        return snapshot.storage
    }
}

private struct ThermalsWidgetEntry: TimelineEntry {
    static let maxFreshness: TimeInterval = 1800

    let date: Date
    let snapshot: VorssaintWidgetSnapshot?
    let configuration: ThermalsWidgetConfigIntent

    var strings: WidgetStrings {
        if let code = snapshot?.language, !code.isEmpty { return WidgetStrings.localized(code) }
        return WidgetStrings.systemDefault
    }
    var prefs: WidgetPreferencesSnapshot { snapshot?.effectivePreferences ?? WidgetPreferencesSnapshot() }
    var resolvedTheme: WidgetColorTheme { WidgetStyle.resolveTheme(configuration.colorTheme, fallback: prefs.colorTheme) }
    var freshThermals: WidgetThermalsMetrics? {
        guard let snapshot, abs(date.timeIntervalSince(snapshot.generatedAt)) < Self.maxFreshness else { return nil }
        return snapshot.thermals
    }
}

private struct DisplayWidgetEntry: TimelineEntry {
    static let maxFreshness: TimeInterval = 1800

    let date: Date
    let snapshot: VorssaintWidgetSnapshot?
    let configuration: DisplayWidgetConfigIntent

    var strings: WidgetStrings {
        if let code = snapshot?.language, !code.isEmpty { return WidgetStrings.localized(code) }
        return WidgetStrings.systemDefault
    }
    var prefs: WidgetPreferencesSnapshot { snapshot?.effectivePreferences ?? WidgetPreferencesSnapshot() }
    var resolvedTheme: WidgetColorTheme { WidgetStyle.resolveTheme(configuration.colorTheme, fallback: prefs.colorTheme) }
    var freshDisplay: WidgetDisplayMetrics? {
        guard let snapshot, abs(date.timeIntervalSince(snapshot.generatedAt)) < Self.maxFreshness else { return nil }
        return snapshot.display
    }
}

private struct PowerWidgetEntry: TimelineEntry {
    static let maxFreshness: TimeInterval = 1800

    let date: Date
    let snapshot: VorssaintWidgetSnapshot?
    let configuration: PowerWidgetConfigIntent

    var strings: WidgetStrings {
        if let code = snapshot?.language, !code.isEmpty { return WidgetStrings.localized(code) }
        return WidgetStrings.systemDefault
    }
    var prefs: WidgetPreferencesSnapshot { snapshot?.effectivePreferences ?? WidgetPreferencesSnapshot() }
    var resolvedTheme: WidgetColorTheme { WidgetStyle.resolveTheme(configuration.colorTheme, fallback: prefs.colorTheme) }
    var freshPower: WidgetPowerMetrics? {
        guard let snapshot, abs(date.timeIntervalSince(snapshot.generatedAt)) < Self.maxFreshness else { return nil }
        return snapshot.power
    }
}

private struct QuickControlsWidgetEntry: TimelineEntry {
    static let maxFreshness: TimeInterval = 1800

    let date: Date
    let snapshot: VorssaintWidgetSnapshot?
    let configuration: QuickControlsWidgetConfigIntent

    var strings: WidgetStrings {
        if let code = snapshot?.language, !code.isEmpty {
            return WidgetStrings.localized(code)
        }
        return WidgetStrings.systemDefault
    }

    var prefs: WidgetPreferencesSnapshot {
        snapshot?.effectivePreferences ?? WidgetPreferencesSnapshot()
    }

    var resolvedTheme: WidgetColorTheme {
        switch configuration.colorTheme {
        case .appDefault: return prefs.colorTheme
        case .automatic: return .automatic
        case .accent: return .accent
        case .monochrome: return .monochrome
        }
    }

    var freshControls: WidgetQuickControlsState? {
        guard let snapshot else { return nil }
        let updatedAt = snapshot.controlsUpdatedAt ?? snapshot.generatedAt
        guard abs(date.timeIntervalSince(updatedAt)) < Self.maxFreshness else {
            return nil
        }
        return snapshot.quickControls
    }
}

private struct AIWidgetEntry: TimelineEntry {
    static let activeSessionMaxAge: TimeInterval = 900
    static let maxSnapshotAge: TimeInterval = 86_400

    let date: Date
    let snapshot: VorssaintWidgetSnapshot?
    let configuration: AIWidgetConfigIntent

    var strings: WidgetStrings {
        if let code = snapshot?.language, !code.isEmpty {
            return WidgetStrings.localized(code)
        }
        return WidgetStrings.systemDefault
    }

    var prefs: WidgetPreferencesSnapshot {
        snapshot?.effectivePreferences ?? WidgetPreferencesSnapshot()
    }

    var resolvedPeriod: WidgetAIPeriod {
        switch configuration.period {
        case .appDefault: return prefs.aiPeriod
        case .today: return .today
        case .week: return .week
        case .month: return .month
        }
    }

    var resolvedTheme: WidgetColorTheme {
        switch configuration.colorTheme {
        case .appDefault: return prefs.colorTheme
        case .automatic: return .automatic
        case .accent: return .accent
        case .monochrome: return .monochrome
        }
    }

    var showCost: Bool { configuration.showCost && prefs.aiShowCost }

    var effectiveAI: WidgetAIUsageSummary? {
        guard let snapshot, var ai = snapshot.ai else { return nil }
        let age = abs(date.timeIntervalSince(snapshot.generatedAt))
        guard age < Self.maxSnapshotAge else { return nil }
        if age >= Self.activeSessionMaxAge {
            ai.activeProviderName = nil
            ai.activeModel = nil
        }
        if !Calendar.current.isDate(snapshot.generatedAt, inSameDayAs: date) {
            ai.todayTokens = 0
            ai.todayCostUSD = 0
            ai.todayRequests = 0
            ai.topProviders = []
        }
        return ai
    }

    var periodLabel: String {
        switch resolvedPeriod {
        case .today: return strings.today
        case .week: return strings.week
        case .month: return strings.month
        }
    }
}

private enum WidgetLocalPowerFallback {
    static func readPowerSources(now: Date = Date()) -> [BatteryHubDevice] {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() else {
            return []
        }
        let sources = list as [CFTypeRef]
        var devices: [BatteryHubDevice] = []
        for (index, source) in sources.enumerated() {
            guard let desc = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue()
                    as? [String: Any],
                  let current = desc[kIOPSCurrentCapacityKey] as? Int,
                  let maxCap = desc[kIOPSMaxCapacityKey] as? Int,
                  maxCap > 0 else {
                continue
            }
            let percent = min(100, max(0, Int((Double(current) / Double(maxCap) * 100.0).rounded())))
            let type = desc[kIOPSTypeKey] as? String ?? ""
            let isUPS = (type == kIOPSUPSType)
            let name = (desc[kIOPSNameKey] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let displayName = (name?.isEmpty == false) ? name! : (isUPS ? "UPS" : "Mac")
            let isCharging = (desc[kIOPSIsChargingKey] as? Bool) ?? false
            let state = desc[kIOPSPowerSourceStateKey] as? String ?? ""
            let external = (state == kIOPSACPowerValue)
            let timeToEmpty = desc[kIOPSTimeToEmptyKey] as? Int
            let validRemaining = (!external && !isCharging && (timeToEmpty ?? -1) > 0) ? timeToEmpty : nil
            let category: BatteryDeviceCategory = isUPS ? .ups : .mac
            let id = isUPS ? "UPS:\(displayName.lowercased()):\(index)" : "Mac:internal"
            let hostName = ProcessInfo.processInfo.hostName
                .replacingOccurrences(of: ".local", with: "")
            let macLabel = hostName.isEmpty ? "Mac" : hostName
            devices.append(BatteryHubDevice(
                id: id,
                name: isUPS ? displayName : macLabel,
                category: category,
                symbolName: category.defaultSymbolName,
                percent: percent,
                isCharging: isCharging,
                externalPower: external,
                timeRemainingMinutes: validRemaining,
                components: [],
                lastUpdated: now,
                isConnected: true
            ))
        }
        return devices
    }

    static var previewSnapshot: VorssaintWidgetSnapshot {
        let now = Date()
        return VorssaintWidgetSnapshot(
            generatedAt: now,
            language: Locale.preferredLanguages.first ?? "en-US",
            batteries: [
                BatteryHubDevice(
                    id: "preview-mac",
                    name: "MacBook Pro",
                    category: .mac,
                    symbolName: "laptopcomputer",
                    percent: 84,
                    isCharging: true,
                    externalPower: true,
                    lastUpdated: now
                ),
                BatteryHubDevice(
                    id: "preview-iphone",
                    name: "iPhone",
                    category: .iphone,
                    symbolName: "iphone",
                    percent: 78,
                    isCharging: false,
                    externalPower: false,
                    lastUpdated: now,
                    transport: "Wi-Fi"
                ),
                BatteryHubDevice(
                    id: "preview-airpods",
                    name: "AirPods Pro",
                    category: .audio,
                    symbolName: "airpodspro",
                    percent: 72,
                    components: [
                        BatteryComponentReading(label: "L", percent: 76),
                        BatteryComponentReading(label: "R", percent: 72),
                        BatteryComponentReading(label: "Case", percent: 91),
                    ],
                    lastUpdated: now
                ),
                BatteryHubDevice(
                    id: "preview-mouse",
                    name: "Magic Mouse",
                    category: .mouse,
                    symbolName: "computermouse",
                    percent: 48,
                    lastUpdated: now
                ),
            ],
            system: WidgetSystemMetrics(
                cpuPercent: 24,
                ramPercent: 58,
                ramUsedGB: 9.3,
                ramTotalGB: 16.0,
                cpuTempC: 52.0,
                gpuTempC: 46.0,
                diskFreeGB: 182.4,
                diskTotalGB: 500.0,
                temperatureUnit: "C",
                cpuSpeedLimitPercent: 100,
                ssdHealthPercent: 98,
                ssdTempC: 39.0
            ),
            ai: WidgetAIUsageSummary(
                todayTokens: 348_200,
                todayCostUSD: 1.42,
                todayRequests: 37,
                activeProviderName: "Antigravity",
                activeModel: "Gemini 2.5 Pro",
                topProviders: [
                    WidgetAIProviderEntry(id: "antigravity", name: "Antigravity", todayTokens: 210_400, todayCostUSD: 0.84),
                    WidgetAIProviderEntry(id: "claude", name: "Claude Code", todayTokens: 98_600, todayCostUSD: 0.48),
                    WidgetAIProviderEntry(id: "gemini-cli", name: "Gemini CLI", todayTokens: 39_200, todayCostUSD: 0.10),
                ]
            ),
            quickControls: WidgetQuickControlsState(
                keepAwakeActive: true,
                tactileAudioActive: true,
                activeDisplayProfileName: "Studio 4K",
                activeWorkspaceProfileName: "Dev",
                displayProfilesCount: 2,
                workspaceProfilesCount: 2
            ),
            memory: WidgetMemoryMetrics(
                usedPercent: 62,
                usedGB: 9.9,
                totalGB: 16.0,
                appGB: 5.4,
                wiredGB: 2.3,
                compressedGB: 2.2,
                cachedGB: 4.1,
                swapUsedGB: 0.4,
                pressureLevel: "normal",
                topProcesses: [
                    WidgetProcessMemoryEntry(id: "xcode", name: "Xcode", megabytes: 2480),
                    WidgetProcessMemoryEntry(id: "safari", name: "Safari", megabytes: 1320),
                    WidgetProcessMemoryEntry(id: "windowserver", name: "WindowServer", megabytes: 640),
                ]
            ),
            network: WidgetNetworkMetrics(
                isConnected: true,
                isWiFi: true,
                interfaceName: "en0",
                ssid: "Studio-5G",
                band: "5 GHz",
                rssi: -52,
                noise: -91,
                txRateMbps: 866,
                downBytesPerSec: 4_850_000,
                upBytesPerSec: 920_000,
                localIP: "192.168.1.42"
            ),
            storage: WidgetStorageMetrics(
                volumes: [
                    WidgetVolumeEntry(id: "/", name: "Macintosh HD", freeGB: 412, totalGB: 1000, isInternal: true),
                    WidgetVolumeEntry(id: "/Volumes/StudioSSD", name: "Studio SSD", freeGB: 820, totalGB: 2000, isInternal: false),
                ],
                purgeableGB: 24.5,
                localSnapshotsCount: 3,
                ssdHealthPercent: 98,
                ssdTempC: 39.0,
                ssdCriticalWarning: false
            ),
            thermals: WidgetThermalsMetrics(
                macModel: "MacBook Pro",
                cpuTempC: 54.0,
                gpuTempC: 48.0,
                ssdTempC: 39.0,
                batteryTempC: 31.0,
                fanRPMs: [2160, 2000],
                fanMaxPercent: 38,
                systemWatts: 18.4,
                cpuSpeedLimitPercent: 100,
                temperatureUnit: "C"
            ),
            display: WidgetDisplayMetrics(
                primaryDisplayName: "Studio Display",
                logicalWidth: 2560,
                logicalHeight: 1440,
                refreshHz: 120,
                isHiDPI: true,
                brightnessPercent: 78,
                displayCount: 2,
                activeDisplayProfileName: "Studio 4K",
                displayProfilesCount: 2,
                activeWorkspaceProfileName: "Dev",
                workspaceProfilesCount: 2,
                blackoutActive: false
            ),
            power: WidgetPowerMetrics(
                hasBattery: true,
                percent: 80,
                isCharging: false,
                externalPower: true,
                timeRemainingMinutes: nil,
                healthPercent: 94,
                cycleCount: 142,
                batteryWatts: 0.0,
                adapterWatts: 96,
                chargeLimitEnabled: true,
                chargeLimitPercent: 80,
                topUpActive: false
            )
        )
    }
}

// MARK: - AppIntent Timeline Providers

private struct BatteryTimelineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> BatteryWidgetEntry {
        let preview = WidgetLocalPowerFallback.previewSnapshot
        return BatteryWidgetEntry(date: preview.generatedAt, snapshot: preview, fallbackBatteries: preview.batteries, configuration: BatteryWidgetConfigIntent())
    }

    func snapshot(for configuration: BatteryWidgetConfigIntent, in context: Context) async -> BatteryWidgetEntry {
        if context.isPreview {
            let preview = WidgetLocalPowerFallback.previewSnapshot
            return BatteryWidgetEntry(date: preview.generatedAt, snapshot: preview, fallbackBatteries: preview.batteries, configuration: configuration)
        }
        return currentEntry(for: configuration)
    }

    func timeline(for configuration: BatteryWidgetConfigIntent, in context: Context) async -> Timeline<BatteryWidgetEntry> {
        let entry = currentEntry(for: configuration)
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 15, to: entry.date)
            ?? entry.date.addingTimeInterval(900)
        return Timeline(entries: [entry], policy: .after(nextRefresh))
    }

    private func currentEntry(for configuration: BatteryWidgetConfigIntent) -> BatteryWidgetEntry {
        let now = Date()
        let snapshot = WidgetSnapshotExchange.snapshot()
        let fallback = WidgetLocalPowerFallback.readPowerSources(now: now)
        return BatteryWidgetEntry(date: now, snapshot: snapshot, fallbackBatteries: fallback, configuration: configuration)
    }
}

private struct SystemTimelineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> SystemWidgetEntry {
        let preview = WidgetLocalPowerFallback.previewSnapshot
        return SystemWidgetEntry(date: preview.generatedAt, snapshot: preview, configuration: SystemWidgetConfigIntent())
    }

    func snapshot(for configuration: SystemWidgetConfigIntent, in context: Context) async -> SystemWidgetEntry {
        if context.isPreview {
            let preview = WidgetLocalPowerFallback.previewSnapshot
            return SystemWidgetEntry(date: preview.generatedAt, snapshot: preview, configuration: configuration)
        }
        return SystemWidgetEntry(date: Date(), snapshot: WidgetSnapshotExchange.snapshot(), configuration: configuration)
    }

    func timeline(for configuration: SystemWidgetConfigIntent, in context: Context) async -> Timeline<SystemWidgetEntry> {
        let now = Date()
        let entry = SystemWidgetEntry(date: now, snapshot: WidgetSnapshotExchange.snapshot(), configuration: configuration)
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 15, to: now) ?? now.addingTimeInterval(900)
        return Timeline(entries: [entry], policy: .after(nextRefresh))
    }
}

private struct AITimelineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> AIWidgetEntry {
        let preview = WidgetLocalPowerFallback.previewSnapshot
        return AIWidgetEntry(date: preview.generatedAt, snapshot: preview, configuration: AIWidgetConfigIntent())
    }

    func snapshot(for configuration: AIWidgetConfigIntent, in context: Context) async -> AIWidgetEntry {
        if context.isPreview {
            let preview = WidgetLocalPowerFallback.previewSnapshot
            return AIWidgetEntry(date: preview.generatedAt, snapshot: preview, configuration: configuration)
        }
        return AIWidgetEntry(date: Date(), snapshot: WidgetSnapshotExchange.snapshot(), configuration: configuration)
    }

    func timeline(for configuration: AIWidgetConfigIntent, in context: Context) async -> Timeline<AIWidgetEntry> {
        let now = Date()
        let entry = AIWidgetEntry(date: now, snapshot: WidgetSnapshotExchange.snapshot(), configuration: configuration)
        let fifteenMinutes = Calendar.current.date(byAdding: .minute, value: 15, to: now) ?? now.addingTimeInterval(900)
        let tomorrow = Calendar.current.nextDate(
            after: now,
            matching: DateComponents(hour: 0, minute: 0, second: 1),
            matchingPolicy: .nextTime
        )
        let nextRefresh = tomorrow.map { min($0, fifteenMinutes) } ?? fifteenMinutes
        return Timeline(entries: [entry], policy: .after(nextRefresh))
    }
}

private struct QuickControlsTimelineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> QuickControlsWidgetEntry {
        let preview = WidgetLocalPowerFallback.previewSnapshot
        return QuickControlsWidgetEntry(date: preview.generatedAt, snapshot: preview, configuration: QuickControlsWidgetConfigIntent())
    }

    func snapshot(for configuration: QuickControlsWidgetConfigIntent, in context: Context) async -> QuickControlsWidgetEntry {
        if context.isPreview {
            let preview = WidgetLocalPowerFallback.previewSnapshot
            return QuickControlsWidgetEntry(date: preview.generatedAt, snapshot: preview, configuration: configuration)
        }
        return QuickControlsWidgetEntry(date: Date(), snapshot: WidgetSnapshotExchange.snapshot(), configuration: configuration)
    }

    func timeline(for configuration: QuickControlsWidgetConfigIntent, in context: Context) async -> Timeline<QuickControlsWidgetEntry> {
        let now = Date()
        let entry = QuickControlsWidgetEntry(date: now, snapshot: WidgetSnapshotExchange.snapshot(), configuration: configuration)
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 15, to: now) ?? now.addingTimeInterval(900)
        return Timeline(entries: [entry], policy: .after(nextRefresh))
    }
}

private struct MemoryTimelineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> MemoryWidgetEntry {
        let preview = WidgetLocalPowerFallback.previewSnapshot
        return MemoryWidgetEntry(date: preview.generatedAt, snapshot: preview, configuration: MemoryWidgetConfigIntent())
    }
    func snapshot(for configuration: MemoryWidgetConfigIntent, in context: Context) async -> MemoryWidgetEntry {
        if context.isPreview {
            let preview = WidgetLocalPowerFallback.previewSnapshot
            return MemoryWidgetEntry(date: preview.generatedAt, snapshot: preview, configuration: configuration)
        }
        return MemoryWidgetEntry(date: Date(), snapshot: WidgetSnapshotExchange.snapshot(), configuration: configuration)
    }
    func timeline(for configuration: MemoryWidgetConfigIntent, in context: Context) async -> Timeline<MemoryWidgetEntry> {
        let now = Date()
        let entry = MemoryWidgetEntry(date: now, snapshot: WidgetSnapshotExchange.snapshot(), configuration: configuration)
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 15, to: now) ?? now.addingTimeInterval(900)
        return Timeline(entries: [entry], policy: .after(nextRefresh))
    }
}

private struct NetworkTimelineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> NetworkWidgetEntry {
        let preview = WidgetLocalPowerFallback.previewSnapshot
        return NetworkWidgetEntry(date: preview.generatedAt, snapshot: preview, configuration: NetworkWidgetConfigIntent())
    }
    func snapshot(for configuration: NetworkWidgetConfigIntent, in context: Context) async -> NetworkWidgetEntry {
        if context.isPreview {
            let preview = WidgetLocalPowerFallback.previewSnapshot
            return NetworkWidgetEntry(date: preview.generatedAt, snapshot: preview, configuration: configuration)
        }
        return NetworkWidgetEntry(date: Date(), snapshot: WidgetSnapshotExchange.snapshot(), configuration: configuration)
    }
    func timeline(for configuration: NetworkWidgetConfigIntent, in context: Context) async -> Timeline<NetworkWidgetEntry> {
        let now = Date()
        let entry = NetworkWidgetEntry(date: now, snapshot: WidgetSnapshotExchange.snapshot(), configuration: configuration)
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 15, to: now) ?? now.addingTimeInterval(900)
        return Timeline(entries: [entry], policy: .after(nextRefresh))
    }
}

private struct StorageTimelineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> StorageWidgetEntry {
        let preview = WidgetLocalPowerFallback.previewSnapshot
        return StorageWidgetEntry(date: preview.generatedAt, snapshot: preview, configuration: StorageWidgetConfigIntent())
    }
    func snapshot(for configuration: StorageWidgetConfigIntent, in context: Context) async -> StorageWidgetEntry {
        if context.isPreview {
            let preview = WidgetLocalPowerFallback.previewSnapshot
            return StorageWidgetEntry(date: preview.generatedAt, snapshot: preview, configuration: configuration)
        }
        return StorageWidgetEntry(date: Date(), snapshot: WidgetSnapshotExchange.snapshot(), configuration: configuration)
    }
    func timeline(for configuration: StorageWidgetConfigIntent, in context: Context) async -> Timeline<StorageWidgetEntry> {
        let now = Date()
        let entry = StorageWidgetEntry(date: now, snapshot: WidgetSnapshotExchange.snapshot(), configuration: configuration)
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 30, to: now) ?? now.addingTimeInterval(1800)
        return Timeline(entries: [entry], policy: .after(nextRefresh))
    }
}

private struct ThermalsTimelineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ThermalsWidgetEntry {
        let preview = WidgetLocalPowerFallback.previewSnapshot
        return ThermalsWidgetEntry(date: preview.generatedAt, snapshot: preview, configuration: ThermalsWidgetConfigIntent())
    }
    func snapshot(for configuration: ThermalsWidgetConfigIntent, in context: Context) async -> ThermalsWidgetEntry {
        if context.isPreview {
            let preview = WidgetLocalPowerFallback.previewSnapshot
            return ThermalsWidgetEntry(date: preview.generatedAt, snapshot: preview, configuration: configuration)
        }
        return ThermalsWidgetEntry(date: Date(), snapshot: WidgetSnapshotExchange.snapshot(), configuration: configuration)
    }
    func timeline(for configuration: ThermalsWidgetConfigIntent, in context: Context) async -> Timeline<ThermalsWidgetEntry> {
        let now = Date()
        let entry = ThermalsWidgetEntry(date: now, snapshot: WidgetSnapshotExchange.snapshot(), configuration: configuration)
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 15, to: now) ?? now.addingTimeInterval(900)
        return Timeline(entries: [entry], policy: .after(nextRefresh))
    }
}

private struct DisplayTimelineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> DisplayWidgetEntry {
        let preview = WidgetLocalPowerFallback.previewSnapshot
        return DisplayWidgetEntry(date: preview.generatedAt, snapshot: preview, configuration: DisplayWidgetConfigIntent())
    }
    func snapshot(for configuration: DisplayWidgetConfigIntent, in context: Context) async -> DisplayWidgetEntry {
        if context.isPreview {
            let preview = WidgetLocalPowerFallback.previewSnapshot
            return DisplayWidgetEntry(date: preview.generatedAt, snapshot: preview, configuration: configuration)
        }
        return DisplayWidgetEntry(date: Date(), snapshot: WidgetSnapshotExchange.snapshot(), configuration: configuration)
    }
    func timeline(for configuration: DisplayWidgetConfigIntent, in context: Context) async -> Timeline<DisplayWidgetEntry> {
        let now = Date()
        let entry = DisplayWidgetEntry(date: now, snapshot: WidgetSnapshotExchange.snapshot(), configuration: configuration)
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 15, to: now) ?? now.addingTimeInterval(900)
        return Timeline(entries: [entry], policy: .after(nextRefresh))
    }
}

private struct PowerTimelineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> PowerWidgetEntry {
        let preview = WidgetLocalPowerFallback.previewSnapshot
        return PowerWidgetEntry(date: preview.generatedAt, snapshot: preview, configuration: PowerWidgetConfigIntent())
    }
    func snapshot(for configuration: PowerWidgetConfigIntent, in context: Context) async -> PowerWidgetEntry {
        if context.isPreview {
            let preview = WidgetLocalPowerFallback.previewSnapshot
            return PowerWidgetEntry(date: preview.generatedAt, snapshot: preview, configuration: configuration)
        }
        return PowerWidgetEntry(date: Date(), snapshot: WidgetSnapshotExchange.snapshot(), configuration: configuration)
    }
    func timeline(for configuration: PowerWidgetConfigIntent, in context: Context) async -> Timeline<PowerWidgetEntry> {
        let now = Date()
        let entry = PowerWidgetEntry(date: now, snapshot: WidgetSnapshotExchange.snapshot(), configuration: configuration)
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 15, to: now) ?? now.addingTimeInterval(900)
        return Timeline(entries: [entry], policy: .after(nextRefresh))
    }
}

// MARK: - Formatting & Styling Helpers

private enum WidgetStyle {
    static func batteryColor(percent: Int,
                             hasKnownPercent: Bool = true,
                             isCharging: Bool,
                             isConnected: Bool,
                             theme: WidgetColorTheme,
                             renderingMode: WidgetRenderingMode) -> Color {
        if !hasKnownPercent { return .secondary }
        if renderingMode != .fullColor || theme == .monochrome {
            return isConnected ? .primary : .secondary
        }
        if !isConnected { return .secondary }
        if theme == .accent { return .accentColor }
        if isCharging { return .green }
        if percent < 20 { return .red }
        if percent <= 30 { return .orange }
        return .green
    }

    static func usageColor(percent: Int,
                           theme: WidgetColorTheme,
                           renderingMode: WidgetRenderingMode) -> Color {
        if renderingMode != .fullColor || theme == .monochrome {
            return .primary
        }
        if theme == .accent { return .accentColor }
        if percent >= 85 { return .red }
        if percent >= 65 { return .orange }
        return .accentColor
    }

    static func aiAccent(theme: WidgetColorTheme, renderingMode: WidgetRenderingMode) -> Color {
        if renderingMode != .fullColor || theme == .monochrome { return .primary }
        return .accentColor
    }

    static func activeDotColor(theme: WidgetColorTheme, renderingMode: WidgetRenderingMode) -> Color {
        if renderingMode != .fullColor || theme == .monochrome { return .primary }
        return theme == .accent ? .accentColor : .green
    }

    static func formatTokens(_ count: Int) -> String {
        if count >= 1_000_000 {
            return String(format: "%.1fM", locale: Locale.autoupdatingCurrent, Double(count) / 1_000_000.0)
        }
        if count >= 1_000 {
            return String(format: "%.1fK", locale: Locale.autoupdatingCurrent, Double(count) / 1_000.0)
        }
        return "\(count)"
    }

    static func formatCost(_ usd: Double) -> String {
        if usd <= 0 { return "$0.00" }
        if usd < 0.01 { return "<$0.01" }
        return String(format: "$%.2f", locale: Locale.autoupdatingCurrent, usd)
    }

    static func formatTemp(_ celsius: Double?, unit: String) -> String {
        guard let celsius else { return "--" }
        if unit.uppercased() == "F" {
            let f = celsius * 9.0 / 5.0 + 32.0
            return "\(Int(f.rounded()))°F"
        }
        return "\(Int(celsius.rounded()))°C"
    }

    static func resolveTheme(_ choice: WidgetColorThemeChoice, fallback: WidgetColorTheme) -> WidgetColorTheme {
        switch choice {
        case .appDefault: return fallback
        case .automatic: return .automatic
        case .accent: return .accent
        case .monochrome: return .monochrome
        }
    }

    static func themedColor(_ color: Color,
                            theme: WidgetColorTheme,
                            renderingMode: WidgetRenderingMode) -> Color {
        if renderingMode != .fullColor || theme == .monochrome { return .primary }
        if theme == .accent { return .accentColor }
        return color
    }

    static func thermalColor(celsius: Double?,
                             theme: WidgetColorTheme,
                             renderingMode: WidgetRenderingMode) -> Color {
        guard let celsius else { return .secondary }
        if renderingMode != .fullColor || theme == .monochrome { return .primary }
        if theme == .accent { return .accentColor }
        if celsius >= 88 { return .red }
        if celsius >= 72 { return .orange }
        return .green
    }

    static func pressureColor(_ level: String,
                              theme: WidgetColorTheme,
                              renderingMode: WidgetRenderingMode) -> Color {
        if renderingMode != .fullColor || theme == .monochrome { return .primary }
        if theme == .accent { return .accentColor }
        switch level.lowercased() {
        case "critical": return .red
        case "warning": return .orange
        default: return .green
        }
    }

    static func formatGB(_ gb: Double, decimals: Int = 1) -> String {
        if gb >= 1000 {
            return String(format: "%.2f TB", locale: Locale.autoupdatingCurrent, gb / 1000.0)
        }
        if decimals == 0 || gb >= 100 {
            return String(format: "%.0f GB", locale: Locale.autoupdatingCurrent, gb)
        }
        return String(format: "%.1f GB", locale: Locale.autoupdatingCurrent, gb)
    }

    static func formatMegabytes(_ mb: Int) -> String {
        if mb >= 1024 {
            return String(format: "%.1f GB", locale: Locale.autoupdatingCurrent, Double(mb) / 1024.0)
        }
        return "\(mb) MB"
    }

    static func formatSpeed(_ bytesPerSec: Double?) -> String {
        guard let bytesPerSec, bytesPerSec.isFinite, bytesPerSec >= 0 else { return "--" }
        if bytesPerSec >= 1_000_000_000 {
            return String(format: "%.1f GB/s", locale: Locale.autoupdatingCurrent, bytesPerSec / 1_000_000_000.0)
        }
        if bytesPerSec >= 1_000_000 {
            return String(format: "%.1f MB/s", locale: Locale.autoupdatingCurrent, bytesPerSec / 1_000_000.0)
        }
        if bytesPerSec >= 1_000 {
            return String(format: "%.0f KB/s", locale: Locale.autoupdatingCurrent, bytesPerSec / 1_000.0)
        }
        return "\(Int(bytesPerSec.rounded())) B/s"
    }

    static func formatRemaining(_ minutes: Int?) -> String? {
        guard let minutes, minutes > 0 else { return nil }
        let hours = minutes / 60
        let mins = minutes % 60
        if hours > 0 {
            return "\(hours)h \(mins)m"
        }
        return "\(mins)m"
    }
}

// MARK: - 1. Batteries Widget

struct VorssaintBatteryWidget: Widget {
    let kind = VorssaintWidgetKind.batteries

    var body: some WidgetConfiguration {
        let strings = WidgetStrings.systemDefault
        return AppIntentConfiguration(kind: kind, intent: BatteryWidgetConfigIntent.self, provider: BatteryTimelineProvider()) { entry in
            BatteryWidgetView(entry: entry)
                .widgetURL(WidgetSnapshotExchange.settingsURL)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName(strings.batteriesTitle)
        .description(strings.batteriesDescription)
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

private struct BatteryWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: BatteryWidgetEntry

    var body: some View {
        let devices = entry.effectiveBatteries
        if devices.isEmpty {
            EmptyWidgetPlaceholder(
                symbol: "battery.100",
                title: entry.strings.batteriesTitle,
                subtitle: entry.strings.noDevices
            )
        } else {
            switch family {
            case .systemSmall:
                if entry.resolvedStyle == .bars {
                    compactBarsLayout(devices, maxCount: 4)
                } else {
                    smallRingsLayout(devices)
                }
            case .systemMedium:
                if entry.resolvedStyle == .bars {
                    compactBarsLayout(devices, maxCount: 4)
                } else {
                    mediumRingsLayout(devices)
                }
            default:
                largeListLayout(devices)
            }
        }
    }

    @ViewBuilder
    private func smallRingsLayout(_ devices: [BatteryHubDevice]) -> some View {
        if devices.count == 1, let single = devices.first {
            VStack(spacing: 7) {
                BatteryRing(device: single, diameter: 72, lineWidth: 7, iconSize: 23,
                            theme: entry.resolvedTheme, renderingMode: renderingMode)
                VStack(spacing: 2) {
                    Text(single.displayPercentText)
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    if entry.showNames {
                        Text(single.name)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let shown = Array(devices.prefix(4))
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(shown) { device in
                    VStack(spacing: 2) {
                        BatteryRing(device: device, diameter: 42, lineWidth: 4.5, iconSize: 14,
                                    theme: entry.resolvedTheme, renderingMode: renderingMode)
                        Text(device.displayPercentText)
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .opacity(device.isConnected ? 1.0 : 0.65)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func mediumRingsLayout(_ devices: [BatteryHubDevice]) -> some View {
        let shown = Array(devices.prefix(4))
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(entry.strings.batteriesTitle, systemImage: "battery.100.bolt")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if devices.count > 4 {
                    Text("+\(devices.count - 4)")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                Button(intent: WidgetRefreshBatteriesIntent()) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 10) {
                ForEach(shown) { device in
                    VStack(spacing: 4) {
                        BatteryRing(device: device, diameter: 52, lineWidth: 5, iconSize: 17,
                                    theme: entry.resolvedTheme, renderingMode: renderingMode)
                        Text(device.displayPercentText)
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .opacity(device.isConnected ? 1.0 : 0.65)
                        if entry.showNames {
                            Text(device.name)
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        if entry.showComponents && !device.components.isEmpty {
                            Text(device.components.prefix(3).map { "\($0.label) \($0.percent)%" }.joined(separator: " · "))
                                .font(.system(size: 8.5, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func compactBarsLayout(_ devices: [BatteryHubDevice], maxCount: Int) -> some View {
        let shown = Array(devices.prefix(maxCount))
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Label(entry.strings.batteriesTitle, systemImage: "battery.100.bolt")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if devices.count > maxCount {
                    Text("+\(devices.count - maxCount)")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                if family != .systemSmall {
                    Button(intent: WidgetRefreshBatteriesIntent()) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            ForEach(shown) { device in
                BatteryDetailRow(
                    device: device,
                    strings: entry.strings,
                    theme: entry.resolvedTheme,
                    showComponents: false,
                    showTimeRemaining: family != .systemSmall && entry.showTimeRemaining,
                    compact: true,
                    renderingMode: renderingMode
                )
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func largeListLayout(_ devices: [BatteryHubDevice]) -> some View {
        let shown = Array(devices.prefix(7))
        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label(entry.strings.batteriesTitle, systemImage: "battery.100.bolt")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(devices.count)")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                Button(intent: WidgetRefreshBatteriesIntent()) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            ForEach(shown) { device in
                BatteryDetailRow(
                    device: device,
                    strings: entry.strings,
                    theme: entry.resolvedTheme,
                    showComponents: entry.showComponents,
                    showTimeRemaining: entry.showTimeRemaining,
                    compact: false,
                    renderingMode: renderingMode
                )
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct BatteryRing: View {
    let device: BatteryHubDevice
    let diameter: CGFloat
    let lineWidth: CGFloat
    let iconSize: CGFloat
    let theme: WidgetColorTheme
    let renderingMode: WidgetRenderingMode

    var body: some View {
        let fraction = device.hasKnownPercent ? min(1.0, max(0.0, Double(device.percent) / 100.0)) : 0.0
        let tint = WidgetStyle.batteryColor(
            percent: device.percent,
            hasKnownPercent: device.hasKnownPercent,
            isCharging: device.isCharging,
            isConnected: device.isConnected,
            theme: theme,
            renderingMode: renderingMode
        )
        let showBolt = device.isConnected && (device.isCharging || device.externalPower)
        let boltSize = max(8, iconSize * 0.52)
        ZStack {
            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.14), lineWidth: lineWidth)
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .widgetAccentable()
                Image(systemName: device.symbolName)
                    .font(.system(size: iconSize, weight: .medium))
                    .foregroundStyle(device.isConnected ? .primary : .secondary)
                if showBolt {
                    Circle()
                        .fill(Color.black)
                        .frame(width: boltSize + 5, height: boltSize + 5)
                        .blendMode(.destinationOut)
                        .offset(x: diameter * 0.34, y: -diameter * 0.34)
                }
            }
            .compositingGroup()

            if showBolt {
                Image(systemName: "bolt.fill")
                    .font(.system(size: boltSize, weight: .bold))
                    .foregroundStyle(tint)
                    .widgetAccentable()
                    .offset(x: diameter * 0.34, y: -diameter * 0.34)
            }
        }
        .frame(width: diameter, height: diameter)
    }
}

private struct BatteryDetailRow: View {
    let device: BatteryHubDevice
    let strings: WidgetStrings
    let theme: WidgetColorTheme
    let showComponents: Bool
    let showTimeRemaining: Bool
    let compact: Bool
    let renderingMode: WidgetRenderingMode

    var body: some View {
        let tint = WidgetStyle.batteryColor(
            percent: device.percent,
            hasKnownPercent: device.hasKnownPercent,
            isCharging: device.isCharging,
            isConnected: device.isConnected,
            theme: theme,
            renderingMode: renderingMode
        )
        VStack(alignment: .leading, spacing: compact ? 2 : 3) {
            HStack(spacing: 6) {
                Image(systemName: device.symbolName)
                    .font(.system(size: compact ? 10.5 : 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: compact ? 14 : 16)
                Text(device.name)
                    .font(.system(size: compact ? 10.5 : 12, weight: .medium))
                    .foregroundStyle(device.isConnected ? .primary : .secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if device.isConnected && device.isCharging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(tint)
                        .widgetAccentable()
                } else if device.isConnected && device.externalPower {
                    Image(systemName: "powerplug.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                } else if !device.isConnected && !compact {
                    Text(strings.offlineBadge)
                        .font(.system(size: 8.5, weight: .medium))
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 4)
                if showTimeRemaining, let remaining = WidgetStyle.formatRemaining(device.timeRemainingMinutes) {
                    Text(remaining)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Text(device.displayPercentText)
                    .font(.system(size: compact ? 11 : 12.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .opacity(device.isConnected ? 1.0 : 0.65)
                    .frame(minWidth: 32, alignment: .trailing)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.12))
                    if device.hasKnownPercent {
                        Capsule()
                            .fill(tint)
                            .widgetAccentable()
                            .frame(width: max(4, geo.size.width * CGFloat(min(100, max(0, device.percent))) / 100.0))
                    }
                }
            }
            .frame(height: compact ? 4 : 5)
            if showComponents && !device.components.isEmpty {
                HStack(spacing: 8) {
                    ForEach(device.components, id: \.label) { part in
                        HStack(spacing: 3) {
                            Text(part.label)
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Text("\(part.percent)%")
                                .font(.system(size: 9.5, weight: .medium))
                                .monospacedDigit()
                            if part.isCharging {
                                Image(systemName: "bolt.fill")
                                    .font(.system(size: 7.5))
                                    .foregroundStyle(tint)
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - 2. System Monitor Widget

struct VorssaintSystemWidget: Widget {
    let kind = VorssaintWidgetKind.system

    var body: some WidgetConfiguration {
        let strings = WidgetStrings.systemDefault
        return AppIntentConfiguration(kind: kind, intent: SystemWidgetConfigIntent.self, provider: SystemTimelineProvider()) { entry in
            SystemWidgetView(entry: entry)
                .widgetURL(WidgetSnapshotExchange.settingsURL)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName(strings.systemTitle)
        .description(strings.systemDescription)
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct SystemWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: SystemWidgetEntry

    var body: some View {
        guard let metrics = entry.freshMetrics else {
            return AnyView(EmptyWidgetPlaceholder(
                symbol: "cpu",
                title: entry.strings.systemTitle,
                subtitle: entry.strings.openAppHint
            ))
        }
        return AnyView(
            Group {
                if family == .systemSmall {
                    smallSystemLayout(metrics)
                } else {
                    mediumSystemLayout(metrics)
                }
            }
        )
    }

    private func smallSystemLayout(_ metrics: WidgetSystemMetrics) -> some View {
        let isThrottling = (metrics.cpuSpeedLimitPercent ?? 100) < 100
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                Label(entry.strings.systemTitle, systemImage: "cpu")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 2)
                if isThrottling, let speedLimit = metrics.cpuSpeedLimitPercent {
                    HStack(spacing: 2) {
                        Image(systemName: "flame.fill")
                            .font(.system(size: 8.5, weight: .bold))
                        Text("\(speedLimit)%")
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .monospacedDigit()
                    }
                    .foregroundStyle(renderingMode == .fullColor ? (speedLimit <= 75 ? Color.red : Color.orange) : Color.primary)
                    .widgetAccentable()
                }
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                metricTile(label: entry.strings.cpu,
                           value: metrics.cpuPercent.map { "\($0)%" } ?? "--",
                           color: metrics.cpuPercent.map { WidgetStyle.usageColor(percent: $0, theme: entry.resolvedTheme, renderingMode: renderingMode) } ?? .secondary)
                metricTile(label: entry.strings.memory,
                           value: metrics.ramPercent.map { "\($0)%" } ?? "--",
                           color: metrics.ramPercent.map { WidgetStyle.usageColor(percent: $0, theme: entry.resolvedTheme, renderingMode: renderingMode) } ?? .secondary)
                metricTile(label: entry.strings.temperature,
                           value: WidgetStyle.formatTemp(metrics.cpuTempC, unit: metrics.temperatureUnit),
                           color: .primary)
                if entry.showDiskFree {
                    metricTile(label: entry.strings.diskFree,
                               value: metrics.diskFreeGB.map { String(format: "%.0fG", locale: Locale.autoupdatingCurrent, $0) } ?? "--",
                               color: .primary)
                } else if entry.showSSDHealth, let ssdHealth = metrics.ssdHealthPercent {
                    metricTile(label: entry.strings.ssdHealthLabel,
                               value: "\(ssdHealth)%",
                               color: ssdHealth < 60 && renderingMode == .fullColor ? .orange : .primary)
                } else if entry.showGPUTemp {
                    metricTile(label: "GPU",
                               value: WidgetStyle.formatTemp(metrics.gpuTempC, unit: metrics.temperatureUnit),
                               color: .primary)
                } else if entry.showSSDHealth {
                    metricTile(label: entry.strings.ssdHealthLabel,
                               value: "--",
                               color: .secondary)
                } else {
                    metricTile(label: entry.strings.memory,
                               value: metrics.ramUsedGB.map { String(format: "%.1fG", locale: Locale.autoupdatingCurrent, $0) } ?? "--",
                               color: .primary)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func mediumSystemLayout(_ metrics: WidgetSystemMetrics) -> some View {
        let isThrottling = (metrics.cpuSpeedLimitPercent ?? 100) < 100
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Label(entry.strings.systemTitle, systemImage: "cpu")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                if isThrottling, let speedLimit = metrics.cpuSpeedLimitPercent {
                    HStack(spacing: 3) {
                        Image(systemName: "flame.fill")
                            .font(.system(size: 9, weight: .bold))
                        Text("\(entry.strings.throttlingLabel) \(speedLimit)%")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill((speedLimit <= 75 ? Color.red : Color.orange).opacity(renderingMode == .fullColor ? 0.18 : 0.1)))
                    .foregroundStyle(renderingMode == .fullColor ? (speedLimit <= 75 ? Color.red : Color.orange) : Color.primary)
                    .widgetAccentable()
                }
            }
            HStack(spacing: 14) {
                HStack(spacing: 12) {
                    SystemGaugeRing(
                        title: entry.strings.cpu,
                        percent: metrics.cpuPercent,
                        subtitle: nil,
                        theme: entry.resolvedTheme,
                        renderingMode: renderingMode
                    )
                    SystemGaugeRing(
                        title: entry.strings.memory,
                        percent: metrics.ramPercent,
                        subtitle: metrics.ramUsedGB.map { String(format: "%.1fG", locale: Locale.autoupdatingCurrent, $0) },
                        theme: entry.resolvedTheme,
                        renderingMode: renderingMode
                    )
                }
                VStack(alignment: .leading, spacing: 5) {
                    statRow(icon: "thermometer.medium",
                            label: "\(entry.strings.cpu) \(entry.strings.temperature)",
                            value: WidgetStyle.formatTemp(metrics.cpuTempC, unit: metrics.temperatureUnit))
                    if entry.showGPUTemp, let gpuTemp = metrics.gpuTempC {
                        statRow(icon: "thermometer.low",
                                label: "GPU \(entry.strings.temperature)",
                                value: WidgetStyle.formatTemp(gpuTemp, unit: metrics.temperatureUnit))
                    }
                    if entry.showDiskFree {
                        statRow(icon: "internaldrive",
                                label: entry.strings.diskFree,
                                value: metrics.diskFreeGB.map { String(format: "%.0f GB", locale: Locale.autoupdatingCurrent, $0) } ?? "--")
                    }
                    if entry.showSSDHealth, let ssdHealth = metrics.ssdHealthPercent {
                        let ssdValue = metrics.ssdTempC.map {
                            "\(ssdHealth)% · \(WidgetStyle.formatTemp($0, unit: metrics.temperatureUnit))"
                        } ?? "\(ssdHealth)%"
                        statRow(icon: "internaldrive.fill",
                                label: entry.strings.ssdHealthLabel,
                                value: ssdValue)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func metricTile(label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)))
    }

    private func statRow(icon: String, label: String, value: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 13)
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(value)
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }
}

private struct SystemGaugeRing: View {
    let title: String
    let percent: Int?
    let subtitle: String?
    let theme: WidgetColorTheme
    let renderingMode: WidgetRenderingMode

    var body: some View {
        let fraction = percent.map { min(1.0, max(0.0, Double($0) / 100.0)) } ?? 0.0
        let tint = percent.map {
            WidgetStyle.usageColor(percent: $0, theme: theme, renderingMode: renderingMode)
        } ?? .secondary
        VStack(spacing: 4) {
            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.14), lineWidth: 5.5)
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(tint, style: StrokeStyle(lineWidth: 5.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .widgetAccentable()
                VStack(spacing: 0) {
                    Text(percent.map { "\($0)%" } ?? "--")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(percent == nil ? .secondary : .primary)
                        .monospacedDigit()
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 8.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
            }
            .frame(width: 58, height: 58)
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - 3. AI Usage Widget

struct VorssaintAIWidget: Widget {
    let kind = VorssaintWidgetKind.ai

    var body: some WidgetConfiguration {
        let strings = WidgetStrings.systemDefault
        return AppIntentConfiguration(kind: kind, intent: AIWidgetConfigIntent.self, provider: AITimelineProvider()) { entry in
            AIUsageWidgetView(entry: entry)
                .widgetURL(WidgetSnapshotExchange.settingsURL)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName(strings.aiTitle)
        .description(strings.aiDescription)
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct AIUsageWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: AIWidgetEntry

    var body: some View {
        guard let ai = entry.effectiveAI else {
            return AnyView(EmptyWidgetPlaceholder(
                symbol: "sparkles",
                title: entry.strings.aiTitle,
                subtitle: entry.strings.openAppHint
            ))
        }
        return AnyView(
            Group {
                if family == .systemSmall {
                    smallAILayout(ai)
                } else {
                    mediumAILayout(ai)
                }
            }
        )
    }

    private func smallAILayout(_ ai: WidgetAIUsageSummary) -> some View {
        let m = ai.metrics(for: entry.resolvedPeriod)
        let dotColor = WidgetStyle.activeDotColor(theme: entry.resolvedTheme, renderingMode: renderingMode)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: "sparkles")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text(entry.strings.aiTitle)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if ai.activeProviderName != nil {
                    Circle()
                        .fill(dotColor)
                        .widgetAccentable()
                        .frame(width: 6, height: 6)
                }
            }
            Spacer(minLength: 2)
            if m.tokens == 0 && ai.activeProviderName == nil {
                Text(entry.strings.noAIUsage)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            } else {
                Text(WidgetStyle.formatTokens(m.tokens))
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                if entry.showCost {
                    Text("\(entry.periodLabel) · \(WidgetStyle.formatCost(m.cost))")
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                } else {
                    Text("\(entry.periodLabel) · \(m.requests) \(entry.strings.requests)")
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 2)
            if let active = ai.activeProviderName {
                HStack(spacing: 4) {
                    Text(entry.strings.activeNow)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(dotColor)
                        .widgetAccentable()
                    Text(active)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } else if let top = m.providers.first {
                Text("\(top.name) · \(WidgetStyle.formatTokens(top.todayTokens))")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func mediumAILayout(_ ai: WidgetAIUsageSummary) -> some View {
        let m = ai.metrics(for: entry.resolvedPeriod)
        let dotColor = WidgetStyle.activeDotColor(theme: entry.resolvedTheme, renderingMode: renderingMode)
        let barColor = WidgetStyle.aiAccent(theme: entry.resolvedTheme, renderingMode: renderingMode)
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(entry.strings.aiTitle)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 2)
                Text(WidgetStyle.formatTokens(m.tokens))
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                if entry.showCost {
                    Text("\(WidgetStyle.formatCost(m.cost)) · \(m.requests) \(entry.strings.requests)")
                        .font(.system(size: 10.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text("\(m.requests) \(entry.strings.requests) · \(entry.periodLabel)")
                        .font(.system(size: 10.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 2)
                if let active = ai.activeProviderName {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(dotColor)
                            .widgetAccentable()
                            .frame(width: 6, height: 6)
                        Text(active)
                            .font(.system(size: 10, weight: .semibold))
                            .lineLimit(1)
                    }
                } else {
                    Text(entry.periodLabel)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.tertiary)
                }
            }
            .frame(width: 118, alignment: .leading)

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                if m.providers.isEmpty {
                    Text(entry.strings.noAIUsage)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                } else {
                    let maxTokens = max(1, m.providers.map(\.todayTokens).max() ?? 1)
                    ForEach(Array(m.providers.prefix(4))) { provider in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text(provider.name)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Text(WidgetStyle.formatTokens(provider.todayTokens))
                                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.primary.opacity(0.12))
                                    Capsule()
                                        .fill(barColor)
                                        .widgetAccentable()
                                        .frame(width: max(4, geo.size.width * CGFloat(provider.todayTokens) / CGFloat(maxTokens)))
                                }
                            }
                            .frame(height: 4)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - 4. Interactive Quick Controls Widget

struct VorssaintQuickControlsWidget: Widget {
    let kind = VorssaintWidgetKind.controls

    var body: some WidgetConfiguration {
        let strings = WidgetStrings.systemDefault
        return AppIntentConfiguration(kind: kind, intent: QuickControlsWidgetConfigIntent.self, provider: QuickControlsTimelineProvider()) { entry in
            QuickControlsWidgetView(entry: entry)
                .widgetURL(WidgetSnapshotExchange.settingsURL)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName(strings.controlsTitle)
        .description(strings.controlsDescription)
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct QuickControlsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: QuickControlsWidgetEntry

    var body: some View {
        guard let state = entry.freshControls else {
            return AnyView(EmptyWidgetPlaceholder(
                symbol: "slider.horizontal.3",
                title: entry.strings.controlsTitle,
                subtitle: entry.strings.openAppHint
            ))
        }
        let accent = WidgetStyle.activeDotColor(theme: entry.resolvedTheme, renderingMode: renderingMode)
        let profileAccent = WidgetStyle.aiAccent(theme: entry.resolvedTheme, renderingMode: renderingMode)
        let displaySubtitle = state.activeDisplayProfileName
            ?? (state.displayProfilesCount > 0 ? "\(state.displayProfilesCount)" : "--")
        let workspaceSubtitle = state.activeWorkspaceProfileName
            ?? (state.workspaceProfilesCount > 0 ? "\(state.workspaceProfilesCount)" : "--")

        return AnyView(VStack(alignment: .leading, spacing: family == .systemSmall ? 6 : 8) {
            HStack(spacing: 5) {
                Label(entry.strings.controlsTitle, systemImage: "slider.horizontal.3")
                    .font(.system(size: family == .systemSmall ? 10.5 : 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 2)
                Button(intent: WidgetRefreshBatteriesIntent()) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            if family == .systemSmall {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    controlTile(
                        intent: WidgetToggleKeepAwakeIntent(),
                        symbol: state.keepAwakeActive ? "cup.and.saucer.fill" : "cup.and.saucer",
                        title: entry.strings.keepAwakeLabel,
                        subtitle: state.keepAwakeActive ? entry.strings.activeState : entry.strings.offState,
                        active: state.keepAwakeActive,
                        accent: accent,
                        compact: true
                    )
                    controlTile(
                        intent: WidgetToggleTactileAudioIntent(),
                        symbol: state.tactileAudioActive ? "keyboard.fill" : "keyboard",
                        title: entry.strings.tactileAudioLabel,
                        subtitle: state.tactileAudioActive ? entry.strings.activeState : entry.strings.offState,
                        active: state.tactileAudioActive,
                        accent: accent,
                        compact: true
                    )
                    controlTile(
                        intent: WidgetCycleDisplayProfileIntent(),
                        symbol: "display.2",
                        title: entry.strings.displayProfileLabel,
                        subtitle: displaySubtitle,
                        active: state.activeDisplayProfileName != nil,
                        accent: profileAccent,
                        compact: true
                    )
                    if state.workspaceProfilesCount > 0 {
                        controlTile(
                            intent: WidgetCycleWorkspaceProfileIntent(),
                            symbol: "square.stack.3d.up.fill",
                            title: entry.strings.workspaceLabel,
                            subtitle: workspaceSubtitle,
                            active: state.activeWorkspaceProfileName != nil,
                            accent: profileAccent,
                            compact: true
                        )
                    } else {
                        controlTile(
                            intent: WidgetRefreshBatteriesIntent(),
                            symbol: "battery.100.bolt",
                            title: entry.strings.batteriesTitle,
                            subtitle: entry.strings.refreshAction,
                            active: false,
                            accent: accent,
                            compact: true
                        )
                    }
                }
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    controlTile(
                        intent: WidgetToggleKeepAwakeIntent(),
                        symbol: state.keepAwakeActive ? "cup.and.saucer.fill" : "cup.and.saucer",
                        title: entry.strings.keepAwakeLabel,
                        subtitle: state.keepAwakeActive ? entry.strings.activeState : entry.strings.offState,
                        active: state.keepAwakeActive,
                        accent: accent,
                        compact: false
                    )
                    controlTile(
                        intent: WidgetToggleTactileAudioIntent(),
                        symbol: state.tactileAudioActive ? "keyboard.fill" : "keyboard",
                        title: entry.strings.tactileAudioLabel,
                        subtitle: state.tactileAudioActive ? entry.strings.activeState : entry.strings.offState,
                        active: state.tactileAudioActive,
                        accent: accent,
                        compact: false
                    )
                    controlTile(
                        intent: WidgetCycleDisplayProfileIntent(),
                        symbol: "display.2",
                        title: entry.strings.displayProfileLabel,
                        subtitle: displaySubtitle,
                        active: state.activeDisplayProfileName != nil,
                        accent: profileAccent,
                        compact: false
                    )
                    controlTile(
                        intent: WidgetCycleWorkspaceProfileIntent(),
                        symbol: "square.stack.3d.up.fill",
                        title: entry.strings.workspaceLabel,
                        subtitle: workspaceSubtitle,
                        active: state.activeWorkspaceProfileName != nil,
                        accent: profileAccent,
                        compact: false
                    )
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading))
    }

    private func controlTile<I: AppIntent>(intent: I,
                                           symbol: String,
                                           title: String,
                                           subtitle: String,
                                           active: Bool,
                                           accent: Color,
                                           compact: Bool) -> some View {
        Button(intent: intent) {
            Group {
                if compact {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Image(systemName: symbol)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(active ? accent : .secondary)
                                .widgetAccentable(active)
                            Spacer(minLength: 0)
                            if active {
                                Circle()
                                    .fill(accent)
                                    .widgetAccentable()
                                    .frame(width: 5, height: 5)
                            }
                        }
                        Text(title)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        Text(subtitle)
                            .font(.system(size: 8.5, weight: .medium))
                            .foregroundStyle(active ? accent : .secondary)
                            .widgetAccentable(active)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 5)
                } else {
                    HStack(spacing: 8) {
                        Image(systemName: symbol)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(active ? accent : .secondary)
                            .widgetAccentable(active)
                            .frame(width: 24, height: 24)
                            .background(
                                RoundedRectangle(cornerRadius: 7)
                                    .fill(active ? accent.opacity(renderingMode == .fullColor ? 0.18 : 0.12) : Color.primary.opacity(0.06))
                                    .widgetAccentable(active)
                            )
                        VStack(alignment: .leading, spacing: 1.5) {
                            Text(title)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(subtitle)
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(active ? accent : .secondary)
                                .widgetAccentable(active)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 7)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 9)
                    .fill(active ? accent.opacity(renderingMode == .fullColor ? 0.12 : 0.08) : Color.primary.opacity(0.06))
                    .widgetAccentable(active)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 5. Memory & Swap Studio Widget

struct VorssaintMemoryWidget: Widget {
    let kind = VorssaintWidgetKind.memory

    var body: some WidgetConfiguration {
        let strings = WidgetStrings.systemDefault
        return AppIntentConfiguration(kind: kind, intent: MemoryWidgetConfigIntent.self, provider: MemoryTimelineProvider()) { entry in
            MemoryWidgetView(entry: entry)
                .widgetURL(WidgetSnapshotExchange.settingsURL)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName(strings.memoryTitle)
        .description(strings.memoryDescription)
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

private struct MemoryWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: MemoryWidgetEntry

    var body: some View {
        guard let mem = entry.freshMemory else {
            return AnyView(EmptyWidgetPlaceholder(
                symbol: "memorychip",
                title: entry.strings.memoryTitle,
                subtitle: entry.strings.openAppHint
            ))
        }
        let pressureTint = WidgetStyle.pressureColor(mem.pressureLevel, theme: entry.resolvedTheme, renderingMode: renderingMode)
        let pressureText: String = {
            switch mem.pressureLevel.lowercased() {
            case "critical": return entry.strings.pressureCritical
            case "warning": return entry.strings.pressureWarning
            default: return entry.strings.pressureNormal
            }
        }()
        let total = max(0.1, mem.totalGB)
        let segments: [(Double, Color)] = [
            (mem.appGB / total, WidgetStyle.themedColor(.blue, theme: entry.resolvedTheme, renderingMode: renderingMode)),
            (mem.wiredGB / total, WidgetStyle.themedColor(.orange, theme: entry.resolvedTheme, renderingMode: renderingMode)),
            (mem.compressedGB / total, WidgetStyle.themedColor(.purple, theme: entry.resolvedTheme, renderingMode: renderingMode)),
            (mem.cachedGB / total, WidgetStyle.themedColor(.teal, theme: entry.resolvedTheme, renderingMode: renderingMode).opacity(0.65)),
        ]

        return AnyView(VStack(alignment: .leading, spacing: family == .systemSmall ? 7 : 8) {
            NativeWidgetHeader(
                symbol: "memorychip",
                title: entry.strings.memoryTitle,
                tint: WidgetStyle.themedColor(.indigo, theme: entry.resolvedTheme, renderingMode: renderingMode)
            ) {
                HStack(spacing: 5) {
                    Text(pressureText)
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(pressureTint.opacity(renderingMode == .fullColor ? 0.16 : 0.1)))
                        .foregroundStyle(pressureTint)
                        .widgetAccentable()
                    if family != .systemSmall {
                        Button(intent: WidgetRefreshAllIntent()) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text("\(mem.usedPercent)%")
                    .font(.system(size: family == .systemSmall ? 24 : 22, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("\(WidgetStyle.formatGB(mem.usedGB)) / \(WidgetStyle.formatGB(mem.totalGB, decimals: 0))")
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                if family != .systemSmall, entry.configuration.showSwap, let swap = mem.swapUsedGB {
                    Text("\(entry.strings.swapLabel) \(WidgetStyle.formatGB(swap))")
                        .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(swap > 1.0 && renderingMode == .fullColor ? .orange : .secondary)
                }
            }

            NativeSegmentedBar(segments: segments, height: family == .systemSmall ? 7 : 8)

            if family == .systemSmall {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 5) {
                    legendChip(label: entry.strings.appMemoryLabel, value: WidgetStyle.formatGB(mem.appGB),
                               dot: WidgetStyle.themedColor(.blue, theme: entry.resolvedTheme, renderingMode: renderingMode))
                    legendChip(label: entry.strings.wiredLabel, value: WidgetStyle.formatGB(mem.wiredGB),
                               dot: WidgetStyle.themedColor(.orange, theme: entry.resolvedTheme, renderingMode: renderingMode))
                    legendChip(label: entry.strings.compressedLabel, value: WidgetStyle.formatGB(mem.compressedGB),
                               dot: WidgetStyle.themedColor(.purple, theme: entry.resolvedTheme, renderingMode: renderingMode))
                    if entry.configuration.showSwap, let swap = mem.swapUsedGB {
                        legendChip(label: entry.strings.swapLabel, value: WidgetStyle.formatGB(swap),
                                   dot: WidgetStyle.themedColor(.red, theme: entry.resolvedTheme, renderingMode: renderingMode))
                    } else {
                        legendChip(label: entry.strings.cachedLabel, value: WidgetStyle.formatGB(mem.cachedGB),
                                   dot: WidgetStyle.themedColor(.teal, theme: entry.resolvedTheme, renderingMode: renderingMode))
                    }
                }
            } else {
                HStack(spacing: 10) {
                    legendChip(label: entry.strings.appMemoryLabel, value: WidgetStyle.formatGB(mem.appGB),
                               dot: WidgetStyle.themedColor(.blue, theme: entry.resolvedTheme, renderingMode: renderingMode))
                    legendChip(label: entry.strings.wiredLabel, value: WidgetStyle.formatGB(mem.wiredGB),
                               dot: WidgetStyle.themedColor(.orange, theme: entry.resolvedTheme, renderingMode: renderingMode))
                    legendChip(label: entry.strings.compressedLabel, value: WidgetStyle.formatGB(mem.compressedGB),
                               dot: WidgetStyle.themedColor(.purple, theme: entry.resolvedTheme, renderingMode: renderingMode))
                    legendChip(label: entry.strings.cachedLabel, value: WidgetStyle.formatGB(mem.cachedGB),
                               dot: WidgetStyle.themedColor(.teal, theme: entry.resolvedTheme, renderingMode: renderingMode))
                }
                if entry.configuration.showTopProcesses && !mem.topProcesses.isEmpty {
                    Divider()
                    let maxCount = family == .systemLarge ? 5 : 3
                    VStack(spacing: family == .systemLarge ? 6 : 4) {
                        ForEach(Array(mem.topProcesses.prefix(maxCount))) { proc in
                            HStack(spacing: 6) {
                                Text(proc.name)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                Spacer(minLength: 4)
                                Text(WidgetStyle.formatMegabytes(proc.megabytes))
                                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading))
    }

    private func legendChip(label: String, value: String, dot: Color) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(dot)
                .widgetAccentable()
                .frame(width: 5.5, height: 5.5)
            VStack(alignment: .leading, spacing: 0) {
                Text(label)
                    .font(.system(size: 8.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(value)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - 6. Wi-Fi & Network Live Widget

struct VorssaintNetworkWidget: Widget {
    let kind = VorssaintWidgetKind.network

    var body: some WidgetConfiguration {
        let strings = WidgetStrings.systemDefault
        return AppIntentConfiguration(kind: kind, intent: NetworkWidgetConfigIntent.self, provider: NetworkTimelineProvider()) { entry in
            NetworkWidgetView(entry: entry)
                .widgetURL(WidgetSnapshotExchange.settingsURL)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName(strings.networkTitle)
        .description(strings.networkDescription)
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct NetworkWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: NetworkWidgetEntry

    var body: some View {
        guard let net = entry.freshNetwork else {
            return AnyView(EmptyWidgetPlaceholder(
                symbol: "wifi",
                title: entry.strings.networkTitle,
                subtitle: entry.strings.openAppHint
            ))
        }
        let headerSymbol = !net.isConnected ? "wifi.slash" : (net.isWiFi ? "wifi" : "cable.connector")
        let tint = WidgetStyle.themedColor(net.isConnected ? .cyan : .secondary, theme: entry.resolvedTheme, renderingMode: renderingMode)
        let titleText: String = {
            if !net.isConnected { return entry.strings.disconnectedLabel }
            if net.isWiFi { return net.ssid ?? entry.strings.wifiLabel }
            return entry.strings.ethernetLabel
        }()
        let downTint = WidgetStyle.themedColor(.cyan, theme: entry.resolvedTheme, renderingMode: renderingMode)
        let upTint = WidgetStyle.themedColor(.green, theme: entry.resolvedTheme, renderingMode: renderingMode)

        return AnyView(VStack(alignment: .leading, spacing: 7) {
            NativeWidgetHeader(symbol: headerSymbol, title: entry.strings.networkTitle, tint: tint) {
                if let band = net.band, net.isConnected {
                    Text(band)
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(tint.opacity(renderingMode == .fullColor ? 0.16 : 0.1)))
                        .foregroundStyle(tint)
                        .widgetAccentable()
                }
            }

            HStack(spacing: 6) {
                Text(titleText)
                    .font(.system(size: family == .systemSmall ? 14 : 15, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                if family != .systemSmall, let tx = net.txRateMbps, tx > 0 {
                    Text("\(Int(tx.rounded())) Mbps")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

            if family == .systemSmall {
                VStack(spacing: 5) {
                    speedPill(symbol: "arrow.down", label: entry.strings.downloadLabel,
                              value: WidgetStyle.formatSpeed(net.downBytesPerSec), color: downTint)
                    speedPill(symbol: "arrow.up", label: entry.strings.uploadLabel,
                              value: WidgetStyle.formatSpeed(net.upBytesPerSec), color: upTint)
                }
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    if let rssi = net.rssi {
                        Text("\(rssi) dBm")
                            .font(.system(size: 9, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 2)
                    if entry.configuration.showLocalIP, let ip = net.localIP {
                        Text(ip)
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
            } else {
                HStack(spacing: 8) {
                    speedCard(symbol: "arrow.down.circle.fill", label: entry.strings.downloadLabel,
                              value: WidgetStyle.formatSpeed(net.downBytesPerSec), color: downTint)
                    speedCard(symbol: "arrow.up.circle.fill", label: entry.strings.uploadLabel,
                              value: WidgetStyle.formatSpeed(net.upBytesPerSec), color: upTint)
                }
                Spacer(minLength: 0)
                HStack(spacing: 10) {
                    if let rssi = net.rssi {
                        let snrText = net.noise.map { " · SNR \(rssi - $0) dB" } ?? ""
                        Label("\(rssi) dBm\(snrText)", systemImage: "wave.3.right")
                            .font(.system(size: 9.5, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if entry.configuration.showLocalIP, let ip = net.localIP {
                        Text(ip)
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading))
    }

    private func speedPill(symbol: String, label: String, value: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(color)
                .widgetAccentable()
            Text(label)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 2)
            Text(value)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.06)))
    }

    private func speedCard(symbol: String, label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(color)
                    .widgetAccentable()
                Text(label)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(value)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.06)))
    }
}

// MARK: - 7. Storage & SSD Health Widget

struct VorssaintStorageWidget: Widget {
    let kind = VorssaintWidgetKind.storage

    var body: some WidgetConfiguration {
        let strings = WidgetStrings.systemDefault
        return AppIntentConfiguration(kind: kind, intent: StorageWidgetConfigIntent.self, provider: StorageTimelineProvider()) { entry in
            StorageWidgetView(entry: entry)
                .widgetURL(WidgetSnapshotExchange.settingsURL)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName(strings.storageTitle)
        .description(strings.storageDescription)
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

private struct StorageWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: StorageWidgetEntry

    var body: some View {
        guard let storage = entry.freshStorage, let root = storage.volumes.first else {
            return AnyView(EmptyWidgetPlaceholder(
                symbol: "internaldrive",
                title: entry.strings.storageTitle,
                subtitle: entry.strings.openAppHint
            ))
        }
        let accent = WidgetStyle.themedColor(.orange, theme: entry.resolvedTheme, renderingMode: renderingMode)
        let purgeColor = WidgetStyle.themedColor(.cyan, theme: entry.resolvedTheme, renderingMode: renderingMode).opacity(0.75)
        let tempUnit = entry.snapshot?.system?.temperatureUnit ?? entry.snapshot?.thermals?.temperatureUnit ?? "C"

        return AnyView(VStack(alignment: .leading, spacing: 7) {
            NativeWidgetHeader(symbol: "internaldrive", title: entry.strings.storageTitle, tint: accent) {
                if let health = storage.ssdHealthPercent {
                    HStack(spacing: 3) {
                        if storage.ssdCriticalWarning {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(renderingMode == .fullColor ? .red : .primary)
                        }
                        Text("\(entry.strings.ssdHealthLabel) \(health)%")
                            .font(.system(size: 9, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(storage.ssdCriticalWarning && renderingMode == .fullColor ? .red : .secondary)
                    }
                }
            }

            if family == .systemSmall {
                Text(WidgetStyle.formatGB(root.freeGB, decimals: 0))
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text("\(entry.strings.diskFree) · \(root.name)")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                let total = max(1, root.totalGB)
                let purgeFrac = entry.configuration.showPurgeable ? min((storage.purgeableGB ?? 0) / total, 0.4) : 0
                let usedFrac = max(0, (root.usedGB / total) - purgeFrac)
                NativeSegmentedBar(segments: [(usedFrac, accent), (purgeFrac, purgeColor)], height: 7)
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    if let temp = storage.ssdTempC {
                        Text(WidgetStyle.formatTemp(temp, unit: tempUnit))
                            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 2)
                    if let snaps = storage.localSnapshotsCount, snaps > 0 {
                        Text("\(snaps) \(entry.strings.snapshotsLabel)")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
            } else {
                let maxVolumes = family == .systemLarge ? 4 : 2
                VStack(spacing: family == .systemLarge ? 10 : 7) {
                    ForEach(Array(storage.volumes.prefix(maxVolumes))) { vol in
                        let total = max(1, vol.totalGB)
                        let purgeFrac = (vol.id == root.id && entry.configuration.showPurgeable)
                            ? min((storage.purgeableGB ?? 0) / total, 0.4) : 0
                        let usedFrac = max(0, (vol.usedGB / total) - purgeFrac)
                        let barColor = WidgetStyle.usageColor(percent: vol.usedPercent, theme: entry.resolvedTheme, renderingMode: renderingMode)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 5) {
                                Image(systemName: vol.isInternal ? "internaldrive.fill" : "externaldrive.fill")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                Text(vol.name)
                                    .font(.system(size: 11, weight: .semibold))
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Text("\(WidgetStyle.formatGB(vol.freeGB, decimals: 0)) \(entry.strings.diskFree)")
                                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            NativeSegmentedBar(segments: [(usedFrac, barColor), (purgeFrac, purgeColor)], height: 6)
                        }
                    }
                }
                Spacer(minLength: 0)
                HStack(spacing: 10) {
                    if entry.configuration.showPurgeable, let purge = storage.purgeableGB, purge > 0.1 {
                        Text("\(entry.strings.purgeableLabel) \(WidgetStyle.formatGB(purge))")
                            .font(.system(size: 9.5, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    if let snaps = storage.localSnapshotsCount, snaps > 0 {
                        Text("\(snaps) \(entry.strings.snapshotsLabel)")
                            .font(.system(size: 9.5, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 2)
                    if let temp = storage.ssdTempC {
                        Text("SSD \(WidgetStyle.formatTemp(temp, unit: tempUnit))")
                            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading))
    }
}

// MARK: - 8. Thermals & Fans Widget

struct VorssaintThermalsWidget: Widget {
    let kind = VorssaintWidgetKind.thermals

    var body: some WidgetConfiguration {
        let strings = WidgetStrings.systemDefault
        return AppIntentConfiguration(kind: kind, intent: ThermalsWidgetConfigIntent.self, provider: ThermalsTimelineProvider()) { entry in
            ThermalsWidgetView(entry: entry)
                .widgetURL(WidgetSnapshotExchange.settingsURL)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName(strings.thermalsTitle)
        .description(strings.thermalsDescription)
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct ThermalsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: ThermalsWidgetEntry

    var body: some View {
        guard let therm = entry.freshThermals else {
            return AnyView(EmptyWidgetPlaceholder(
                symbol: "thermometer.medium",
                title: entry.strings.thermalsTitle,
                subtitle: entry.strings.openAppHint
            ))
        }
        let isThrottling = (therm.cpuSpeedLimitPercent ?? 100) < 100
        let statusTint = WidgetStyle.themedColor(isThrottling ? .orange : .green, theme: entry.resolvedTheme, renderingMode: renderingMode)
        let fanText: String = {
            guard !therm.fanRPMs.isEmpty else { return "--" }
            if let maxRPM = therm.fanRPMs.max() {
                return "\(maxRPM) RPM"
            }
            return "--"
        }()

        return AnyView(VStack(alignment: .leading, spacing: 7) {
            NativeWidgetHeader(
                symbol: "thermometer.medium",
                title: entry.strings.thermalsTitle,
                tint: WidgetStyle.thermalColor(celsius: therm.cpuTempC, theme: entry.resolvedTheme, renderingMode: renderingMode)
            ) {
                Text(isThrottling ? "\(entry.strings.throttlingLabel) \(therm.cpuSpeedLimitPercent ?? 100)%" : entry.strings.nominalLabel)
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .padding(.horizontal, 5.5)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(statusTint.opacity(renderingMode == .fullColor ? 0.16 : 0.1)))
                    .foregroundStyle(statusTint)
                    .widgetAccentable()
            }

            if family == .systemSmall {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    sensorBox(label: entry.strings.cpu,
                              value: WidgetStyle.formatTemp(therm.cpuTempC, unit: therm.temperatureUnit),
                              color: WidgetStyle.thermalColor(celsius: therm.cpuTempC, theme: entry.resolvedTheme, renderingMode: renderingMode))
                    sensorBox(label: "GPU",
                              value: WidgetStyle.formatTemp(therm.gpuTempC, unit: therm.temperatureUnit),
                              color: WidgetStyle.thermalColor(celsius: therm.gpuTempC, theme: entry.resolvedTheme, renderingMode: renderingMode))
                    sensorBox(label: entry.strings.ssdHealthLabel,
                              value: WidgetStyle.formatTemp(therm.ssdTempC, unit: therm.temperatureUnit),
                              color: WidgetStyle.thermalColor(celsius: therm.ssdTempC, theme: entry.resolvedTheme, renderingMode: renderingMode))
                    sensorBox(label: entry.strings.fansLabel,
                              value: therm.fanRPMs.max().map { "\($0)" } ?? "--",
                              color: .primary)
                }
            } else {
                HStack(spacing: 8) {
                    sensorBox(label: entry.strings.cpu,
                              value: WidgetStyle.formatTemp(therm.cpuTempC, unit: therm.temperatureUnit),
                              color: WidgetStyle.thermalColor(celsius: therm.cpuTempC, theme: entry.resolvedTheme, renderingMode: renderingMode))
                    sensorBox(label: "GPU",
                              value: WidgetStyle.formatTemp(therm.gpuTempC, unit: therm.temperatureUnit),
                              color: WidgetStyle.thermalColor(celsius: therm.gpuTempC, theme: entry.resolvedTheme, renderingMode: renderingMode))
                    sensorBox(label: entry.strings.ssdHealthLabel,
                              value: WidgetStyle.formatTemp(therm.ssdTempC, unit: therm.temperatureUnit),
                              color: WidgetStyle.thermalColor(celsius: therm.ssdTempC, theme: entry.resolvedTheme, renderingMode: renderingMode))
                    sensorBox(label: entry.strings.batteriesTitle,
                              value: WidgetStyle.formatTemp(therm.batteryTempC, unit: therm.temperatureUnit),
                              color: WidgetStyle.thermalColor(celsius: therm.batteryTempC, theme: entry.resolvedTheme, renderingMode: renderingMode))
                }
                Spacer(minLength: 0)
                HStack(spacing: 12) {
                    Label(fanText, systemImage: "fan.fill")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                    if let pct = therm.fanMaxPercent {
                        Text("\(pct)%")
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    if let watts = therm.systemWatts {
                        Label(String(format: "%.1f W", locale: Locale.autoupdatingCurrent, watts), systemImage: "bolt.fill")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading))
    }

    private func sensorBox(label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(7)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)))
    }
}

// MARK: - 9. Display & Workspaces Widget

struct VorssaintDisplayWidget: Widget {
    let kind = VorssaintWidgetKind.display

    var body: some WidgetConfiguration {
        let strings = WidgetStrings.systemDefault
        return AppIntentConfiguration(kind: kind, intent: DisplayWidgetConfigIntent.self, provider: DisplayTimelineProvider()) { entry in
            DisplayWidgetView(entry: entry)
                .widgetURL(WidgetSnapshotExchange.settingsURL)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName(strings.displayTitle)
        .description(strings.displayDescription)
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct DisplayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: DisplayWidgetEntry

    var body: some View {
        guard let display = entry.freshDisplay else {
            return AnyView(EmptyWidgetPlaceholder(
                symbol: "display.2",
                title: entry.strings.displayTitle,
                subtitle: entry.strings.openAppHint
            ))
        }
        let cyan = WidgetStyle.themedColor(.cyan, theme: entry.resolvedTheme, renderingMode: renderingMode)
        let indigo = WidgetStyle.themedColor(.indigo, theme: entry.resolvedTheme, renderingMode: renderingMode)
        let resText = "\(display.logicalWidth) × \(display.logicalHeight)"

        return AnyView(VStack(alignment: .leading, spacing: 7) {
            NativeWidgetHeader(symbol: "display.2", title: display.primaryDisplayName, tint: cyan) {
                HStack(spacing: 4) {
                    if display.isHiDPI {
                        Text(entry.strings.hidpiBadge)
                            .font(.system(size: 8.5, weight: .bold, design: .rounded))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(cyan.opacity(renderingMode == .fullColor ? 0.18 : 0.1)))
                            .foregroundStyle(cyan)
                            .widgetAccentable()
                    }
                    if let hz = display.refreshHz, hz > 0 {
                        Text("\(hz)Hz")
                            .font(.system(size: 9, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(resText)
                    .font(.system(size: family == .systemSmall ? 16 : 18, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 2)
                if let brightness = display.brightnessPercent {
                    Label("\(brightness)%", systemImage: "sun.max.fill")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 0)

            if family == .systemSmall {
                HStack(spacing: 6) {
                    compactActionButton(
                        intent: WidgetCycleDisplayProfileIntent(),
                        symbol: "display",
                        title: display.activeDisplayProfileName ?? entry.strings.displayProfileLabel,
                        active: display.activeDisplayProfileName != nil,
                        accent: cyan
                    )
                    compactActionButton(
                        intent: WidgetToggleDisplayBlackoutIntent(),
                        symbol: display.blackoutActive ? "sun.max.fill" : "moon.fill",
                        title: entry.strings.blackoutLabel,
                        active: display.blackoutActive,
                        accent: indigo
                    )
                }
            } else {
                HStack(spacing: 8) {
                    compactActionButton(
                        intent: WidgetCycleDisplayProfileIntent(),
                        symbol: "display.2",
                        title: display.activeDisplayProfileName ?? entry.strings.displayProfileLabel,
                        active: display.activeDisplayProfileName != nil,
                        accent: cyan
                    )
                    compactActionButton(
                        intent: WidgetCycleWorkspaceProfileIntent(),
                        symbol: "square.stack.3d.up.fill",
                        title: display.activeWorkspaceProfileName ?? entry.strings.workspaceLabel,
                        active: display.activeWorkspaceProfileName != nil,
                        accent: indigo
                    )
                    compactActionButton(
                        intent: WidgetToggleDisplayBlackoutIntent(),
                        symbol: display.blackoutActive ? "sun.max.fill" : "moon.fill",
                        title: entry.strings.blackoutLabel,
                        active: display.blackoutActive,
                        accent: indigo
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading))
    }

    private func compactActionButton<I: AppIntent>(intent: I,
                                                   symbol: String,
                                                   title: String,
                                                   active: Bool,
                                                   accent: Color) -> some View {
        Button(intent: intent) {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(active ? accent : .secondary)
                    .widgetAccentable(active)
                Text(title)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .padding(.horizontal, 4)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(active ? accent.opacity(renderingMode == .fullColor ? 0.14 : 0.08) : Color.primary.opacity(0.06))
                    .widgetAccentable(active)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 10. Power & Charger Widget

struct VorssaintPowerWidget: Widget {
    let kind = VorssaintWidgetKind.power

    var body: some WidgetConfiguration {
        let strings = WidgetStrings.systemDefault
        return AppIntentConfiguration(kind: kind, intent: PowerWidgetConfigIntent.self, provider: PowerTimelineProvider()) { entry in
            PowerWidgetView(entry: entry)
                .widgetURL(WidgetSnapshotExchange.settingsURL)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName(strings.powerTitle)
        .description(strings.powerDescription)
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct PowerWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: PowerWidgetEntry

    var body: some View {
        guard let power = entry.freshPower else {
            return AnyView(EmptyWidgetPlaceholder(
                symbol: "bolt.batteryblock.fill",
                title: entry.strings.powerTitle,
                subtitle: entry.strings.openAppHint
            ))
        }
        let pct = power.percent ?? 100
        let tint = WidgetStyle.batteryColor(
            percent: pct,
            hasKnownPercent: power.percent != nil,
            isCharging: power.isCharging,
            isConnected: true,
            theme: entry.resolvedTheme,
            renderingMode: renderingMode
        )

        return AnyView(VStack(alignment: .leading, spacing: 7) {
            NativeWidgetHeader(symbol: "bolt.batteryblock.fill", title: entry.strings.powerTitle, tint: tint) {
                if power.chargeLimitEnabled, let limit = power.chargeLimitPercent {
                    Text(power.topUpActive ? "100%" : "\(limit)%")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(tint.opacity(renderingMode == .fullColor ? 0.16 : 0.1)))
                        .foregroundStyle(tint)
                        .widgetAccentable()
                }
            }

            if family == .systemSmall {
                HStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .stroke(Color.primary.opacity(0.14), lineWidth: 5.5)
                        Circle()
                            .trim(from: 0, to: min(1.0, max(0.0, Double(pct) / 100.0)))
                            .stroke(tint, style: StrokeStyle(lineWidth: 5.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .widgetAccentable()
                        Image(systemName: power.isCharging ? "bolt.fill" : (power.externalPower ? "powerplug.fill" : "battery.100"))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(tint)
                            .widgetAccentable()
                    }
                    .frame(width: 48, height: 48)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(power.percent.map { "\($0)%" } ?? "--")
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        if let adapter = power.adapterWatts {
                            Text("\(adapter) W")
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        } else if let watts = power.batteryWatts {
                            Text(String(format: "%.1f W", locale: Locale.autoupdatingCurrent, abs(watts)))
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    if let health = power.healthPercent {
                        Text("\(entry.strings.healthLabel) \(health)%")
                            .font(.system(size: 9.5, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 2)
                    if let cycles = power.cycleCount {
                        Text("\(cycles) \(entry.strings.cyclesLabel)")
                            .font(.system(size: 9.5, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.tertiary)
                    }
                }
            } else {
                HStack(spacing: 12) {
                    VStack(spacing: 4) {
                        ZStack {
                            Circle()
                                .stroke(Color.primary.opacity(0.14), lineWidth: 6)
                            Circle()
                                .trim(from: 0, to: min(1.0, max(0.0, Double(pct) / 100.0)))
                                .stroke(tint, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                                .widgetAccentable()
                            VStack(spacing: 0) {
                                Text(power.percent.map { "\($0)%" } ?? "--")
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                if power.isCharging || power.externalPower {
                                    Image(systemName: power.isCharging ? "bolt.fill" : "powerplug.fill")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(tint)
                                        .widgetAccentable()
                                }
                            }
                        }
                        .frame(width: 62, height: 62)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        powerStatRow(label: entry.strings.healthLabel,
                                     value: power.healthPercent.map { "\($0)%" } ?? "--")
                        powerStatRow(label: entry.strings.cyclesLabel,
                                     value: power.cycleCount.map { "\($0)" } ?? "--")
                        if let adapter = power.adapterWatts {
                            powerStatRow(label: entry.strings.adapterLabel, value: "\(adapter) W")
                        } else if let watts = power.batteryWatts {
                            powerStatRow(label: entry.strings.powerDrawLabel,
                                         value: String(format: "%.1f W", locale: Locale.autoupdatingCurrent, abs(watts)))
                        }
                        if power.chargeLimitEnabled {
                            Button(intent: WidgetToggleBatteryTopUpIntent()) {
                                HStack(spacing: 4) {
                                    Image(systemName: power.topUpActive ? "checkmark.circle.fill" : "bolt.circle.fill")
                                        .font(.system(size: 10.5, weight: .semibold))
                                    Text(entry.strings.topUpLabel)
                                        .font(.system(size: 9.5, weight: .semibold))
                                }
                                .foregroundStyle(power.topUpActive ? tint : .primary)
                                .widgetAccentable(power.topUpActive)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(
                                    Capsule()
                                        .fill(power.topUpActive ? tint.opacity(renderingMode == .fullColor ? 0.16 : 0.1) : Color.primary.opacity(0.08))
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading))
    }

    private func powerStatRow(label: String, value: String) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(value)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
        }
    }
}

// MARK: - Shared Native macOS Widget Primitives

private struct NativeWidgetHeader<Trailing: View>: View {
    let symbol: String
    let title: String
    let tint: Color
    let trailing: Trailing

    init(symbol: String, title: String, tint: Color, @ViewBuilder trailing: () -> Trailing) {
        self.symbol = symbol
        self.title = title
        self.tint = tint
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(tint)
                .symbolRenderingMode(.hierarchical)
                .widgetAccentable()
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 2)
            trailing
        }
    }
}

private struct NativeSegmentedBar: View {
    let segments: [(Double, Color)]
    var height: CGFloat = 7

    var body: some View {
        GeometryReader { geo in
            let clamped = segments.map { (min(1.0, max(0.0, $0.0)), $0.1) }
            let sum = clamped.reduce(0.0) { $0 + $1.0 }
            let scale = sum > 1.0 ? (1.0 / sum) : 1.0
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.11))
                HStack(spacing: 1.5) {
                    ForEach(Array(clamped.enumerated()), id: \.offset) { _, segment in
                        let width = geo.size.width * CGFloat(segment.0 * scale)
                        if width > 0.5 {
                            Rectangle()
                                .fill(segment.1)
                                .widgetAccentable()
                                .frame(width: width)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .clipShape(Capsule())
            }
        }
        .frame(height: height)
    }
}

// MARK: - Empty State

private struct EmptyWidgetPlaceholder: View {
    let symbol: String
    let title: String
    let subtitle: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.system(size: 12, weight: .semibold))
            Text(subtitle)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
