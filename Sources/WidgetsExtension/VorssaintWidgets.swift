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
    var showSSDHealth: Bool { configuration.showSSDHealth }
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
