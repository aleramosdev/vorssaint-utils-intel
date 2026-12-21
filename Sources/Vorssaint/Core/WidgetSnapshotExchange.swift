// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreFoundation
import Foundation

/// WidgetKit kind identifiers shared between the host publisher and
/// `VorssaintUtilsIntelWidgets.appex`.
enum VorssaintWidgetKind {
    static let batteries = "dev.aleramos.vorssaint-utils-intel.widget.batteries"
    static let system = "dev.aleramos.vorssaint-utils-intel.widget.system"
    static let ai = "dev.aleramos.vorssaint-utils-intel.widget.ai"
    static let controls = "dev.aleramos.vorssaint-utils-intel.widget.controls"
}

/// Interactive Desktop Widget commands sent from the sandboxed WidgetKit
/// extension to the running Vorssaint Utils Intel host via sandbox-safe
/// `DistributedNotificationCenter` (object string, nil userInfo).
enum WidgetActionCommand: String, Sendable {
    case toggleKeepAwake
    case toggleTactileAudio
    case cycleDisplayProfile
    case refreshBatteries
    case cycleWorkspaceProfile
}

/// Zero-TCC, zero-App-Group IPC bridge between the unsandboxed Vorssaint Utils Intel host
/// and the sandboxed `VorssaintUtilsIntelWidgets.appex` extension, matching
/// `FinderNewFileExchange`. The extension receives a read-only shared-preference
/// temporary entitlement for `domain`, so macOS never prompts for container or
/// home-directory access.
enum WidgetSnapshotExchange {
    static var domain: CFString {
        #if VORSSAINT_DEVELOPMENT
        return "dev.aleramos.vorssaint-utils-intel.dev.widget-data" as CFString
        #else
        return "dev.aleramos.vorssaint-utils-intel.widget-data" as CFString
        #endif
    }

    static var settingsURL: URL {
        #if VORSSAINT_DEVELOPMENT
        return URL(string: "vorssaint-intel-dev-widgets://open")!
        #else
        return URL(string: "vorssaint-intel-widgets://open")!
        #endif
    }

    static var urlScheme: String {
        #if VORSSAINT_DEVELOPMENT
        return "vorssaint-intel-dev-widgets"
        #else
        return "vorssaint-intel-widgets"
        #endif
    }

    static var actionNotificationName: Notification.Name {
        #if VORSSAINT_DEVELOPMENT
        return Notification.Name("dev.aleramos.vorssaint-utils-intel.dev.widget-action")
        #else
        return Notification.Name("dev.aleramos.vorssaint-utils-intel.widget-action")
        #endif
    }

    static let snapshotKey = "snapshot" as CFString
    static let maximumPayloadBytes = 48 * 1024

    static func encodeBounded(_ snapshot: VorssaintWidgetSnapshot) throws -> Data {
        let encoder = JSONEncoder()
        let encoded = try encoder.encode(snapshot)
        if encoded.count <= maximumPayloadBytes {
            return encoded
        }
        var trimmed = snapshot
        if trimmed.batteries.count > 12 {
            trimmed.batteries = Array(trimmed.batteries.prefix(12))
        }
        if var ai = trimmed.ai {
            if ai.topProviders.count > 4 {
                ai.topProviders = Array(ai.topProviders.prefix(4))
            }
            if let weekProviders = ai.weekTopProviders, weekProviders.count > 4 {
                ai.weekTopProviders = Array(weekProviders.prefix(4))
            }
            if let monthProviders = ai.monthTopProviders, monthProviders.count > 4 {
                ai.monthTopProviders = Array(monthProviders.prefix(4))
            }
            trimmed.ai = ai
        }
        let compact = try encoder.encode(trimmed)
        guard compact.count <= maximumPayloadBytes else {
            throw CocoaError(.fileWriteOutOfSpace)
        }
        return compact
    }

    static func publish(_ snapshot: VorssaintWidgetSnapshot, domain: CFString = Self.domain) throws {
        let data = try encodeBounded(snapshot)
        CFPreferencesSetValue(snapshotKey, data as CFData, domain,
                              kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        guard CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) else {
            throw CocoaError(.fileWriteUnknown)
        }
    }

    static func snapshot(domain: CFString = Self.domain) -> VorssaintWidgetSnapshot? {
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        guard let data = CFPreferencesCopyValue(snapshotKey, domain,
                                                kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? Data,
              data.count <= maximumPayloadBytes,
              let decoded = try? JSONDecoder().decode(VorssaintWidgetSnapshot.self, from: data),
              decoded.schema == VorssaintWidgetSnapshot.currentSchema else {
            return nil
        }
        return decoded
    }

    static func removeSnapshot(domain: CFString = Self.domain) {
        CFPreferencesSetValue(snapshotKey, nil, domain,
                              kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        if !CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) {
            NSLog("Vorssaint widget preferences could not be removed")
        }
    }
}

/// Protects macOS WidgetKit's daily timeline refresh budget and avoids
/// unnecessary background wakeups while still updating promptly on real state
/// transitions (device added/removed, charging toggled, significant charge/AI change).
struct WidgetReloadPolicy {
    var batteryPeriodicInterval: TimeInterval = 300
    var batteryMinCooldown: TimeInterval = 45
    var systemPeriodicInterval: TimeInterval = 300
    var systemMinCooldown: TimeInterval = 60
    var aiPeriodicInterval: TimeInterval = 300
    var aiMinCooldown: TimeInterval = 45
    var controlsPeriodicInterval: TimeInterval = 300

    private var hasInitialized = false
    private var lastReloadedLanguage: String?
    private var lastReloadedPreferences: WidgetPreferencesSnapshot?
    private var lastReloadedBatteries: [BatteryHubDevice]?
    private var lastReloadedSystem: WidgetSystemMetrics?
    private var lastReloadedAI: WidgetAIUsageSummary?
    private var lastReloadedControls: WidgetQuickControlsState?

    private var lastBatteryReload: Date = .distantPast
    private var lastSystemReload: Date = .distantPast
    private var lastAIReload: Date = .distantPast
    private var lastControlsReload: Date = .distantPast

    init() {}

    mutating func recordFullReload(for snapshot: VorssaintWidgetSnapshot, now: Date) {
        hasInitialized = true
        lastReloadedLanguage = snapshot.language
        lastReloadedPreferences = snapshot.effectivePreferences
        lastReloadedBatteries = snapshot.batteries
        lastReloadedSystem = snapshot.system
        lastReloadedAI = snapshot.ai
        lastReloadedControls = snapshot.quickControls
        lastBatteryReload = now
        lastSystemReload = now
        lastAIReload = now
        lastControlsReload = now
    }

    mutating func recordControlsReload(_ controls: WidgetQuickControlsState?, now: Date) {
        lastReloadedControls = controls
        lastControlsReload = now
    }

    mutating func kindsToReload(for next: VorssaintWidgetSnapshot, now: Date) -> Set<String> {
        guard hasInitialized else {
            recordFullReload(for: next, now: now)
            return [
                VorssaintWidgetKind.batteries,
                VorssaintWidgetKind.system,
                VorssaintWidgetKind.ai,
                VorssaintWidgetKind.controls,
            ]
        }

        var kinds: Set<String> = []

        let globalChanged = (lastReloadedLanguage != next.language)
            || (lastReloadedPreferences != next.effectivePreferences)
        if globalChanged {
            kinds.formUnion([
                VorssaintWidgetKind.batteries,
                VorssaintWidgetKind.system,
                VorssaintWidgetKind.ai,
                VorssaintWidgetKind.controls,
            ])
        }

        if !kinds.contains(VorssaintWidgetKind.controls) {
            if lastReloadedControls != next.quickControls
                || now.timeIntervalSince(lastControlsReload) >= controlsPeriodicInterval {
                kinds.insert(VorssaintWidgetKind.controls)
            }
        }

        if !kinds.contains(VorssaintWidgetKind.batteries),
           shouldReloadBatteries(previous: lastReloadedBatteries ?? [], next: next.batteries, now: now) {
            kinds.insert(VorssaintWidgetKind.batteries)
        }
        if !kinds.contains(VorssaintWidgetKind.system),
           shouldReloadSystem(previous: lastReloadedSystem, next: next.system, now: now) {
            kinds.insert(VorssaintWidgetKind.system)
        }
        if !kinds.contains(VorssaintWidgetKind.ai),
           shouldReloadAI(previous: lastReloadedAI, next: next.ai, now: now) {
            kinds.insert(VorssaintWidgetKind.ai)
        }

        // Update each kind's baseline ONLY when that kind is actually reloaded.
        // Suppressed publishes never overwrite the baseline, preserving gradual
        // drift detection and post-cooldown delivery of changes that occurred
        // inside a cooldown window.
        if globalChanged {
            lastReloadedLanguage = next.language
            lastReloadedPreferences = next.effectivePreferences
        }
        if kinds.contains(VorssaintWidgetKind.batteries) {
            lastReloadedBatteries = next.batteries
            lastBatteryReload = now
        }
        if kinds.contains(VorssaintWidgetKind.system) {
            lastReloadedSystem = next.system
            lastSystemReload = now
        }
        if kinds.contains(VorssaintWidgetKind.ai) {
            lastReloadedAI = next.ai
            lastAIReload = now
        }
        if kinds.contains(VorssaintWidgetKind.controls) {
            lastReloadedControls = next.quickControls
            lastControlsReload = now
        }
        return kinds
    }

    private func shouldReloadBatteries(previous: [BatteryHubDevice],
                                       next: [BatteryHubDevice],
                                       now: Date) -> Bool {
        let elapsed = now.timeIntervalSince(lastBatteryReload)
        if elapsed >= batteryPeriodicInterval { return true }
        let prevIDs = previous.map(\.id)
        let nextIDs = next.map(\.id)
        if prevIDs != nextIDs { return true }
        for (lhs, rhs) in zip(previous, next) {
            if lhs.isCharging != rhs.isCharging
                || lhs.externalPower != rhs.externalPower
                || lhs.isConnected != rhs.isConnected {
                return true
            }
            if elapsed >= batteryMinCooldown {
                if abs(lhs.percent - rhs.percent) >= 1
                    || lhs.components != rhs.components
                    || lhs.name != rhs.name {
                    return true
                }
            }
        }
        return false
    }

    private func shouldReloadSystem(previous: WidgetSystemMetrics?,
                                    next: WidgetSystemMetrics?,
                                    now: Date) -> Bool {
        guard let next else { return false }
        let elapsed = now.timeIntervalSince(lastSystemReload)
        if previous == nil { return true }
        if elapsed >= systemPeriodicInterval { return true }
        if let previous {
            if previous.temperatureUnit != next.temperatureUnit { return true }
            let prevThrottled = (previous.cpuSpeedLimitPercent ?? 100) < 100
            let nextThrottled = (next.cpuSpeedLimitPercent ?? 100) < 100
            if prevThrottled != nextThrottled { return true }
        }
        guard elapsed >= systemMinCooldown, let previous else { return false }
        if previous.cpuSpeedLimitPercent != next.cpuSpeedLimitPercent { return true }
        if previous.ssdHealthPercent != next.ssdHealthPercent { return true }
        if (previous.cpuPercent == nil) != (next.cpuPercent == nil) { return true }
        if let oldCPU = previous.cpuPercent, let newCPU = next.cpuPercent, abs(oldCPU - newCPU) >= 20 {
            return true
        }
        if (previous.ramPercent == nil) != (next.ramPercent == nil) { return true }
        if let oldRAM = previous.ramPercent, let newRAM = next.ramPercent, abs(oldRAM - newRAM) >= 10 {
            return true
        }
        return false
    }

    private func shouldReloadAI(previous: WidgetAIUsageSummary?,
                                next: WidgetAIUsageSummary?,
                                now: Date) -> Bool {
        let elapsed = now.timeIntervalSince(lastAIReload)
        if previous == nil && next != nil { return true }
        if elapsed >= aiPeriodicInterval { return true }
        guard elapsed >= aiMinCooldown else { return false }
        let prevActive = previous?.activeProviderName
        let nextActive = next?.activeProviderName
        if prevActive != nextActive { return true }
        if (previous?.todayRequests ?? 0) != (next?.todayRequests ?? 0) { return true }
        if (previous?.todayTokens ?? 0) != (next?.todayTokens ?? 0) { return true }
        if abs((previous?.todayCostUSD ?? 0) - (next?.todayCostUSD ?? 0)) >= 0.01 { return true }
        if previous?.weekTokens != next?.weekTokens { return true }
        if previous?.weekRequests != next?.weekRequests { return true }
        if abs((previous?.weekCostUSD ?? 0) - (next?.weekCostUSD ?? 0)) >= 0.01 { return true }
        if previous?.monthTokens != next?.monthTokens { return true }
        if previous?.monthRequests != next?.monthRequests { return true }
        if abs((previous?.monthCostUSD ?? 0) - (next?.monthCostUSD ?? 0)) >= 0.01 { return true }
        return false
    }
}
