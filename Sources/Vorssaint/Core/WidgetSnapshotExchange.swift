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
    static let memory = "dev.aleramos.vorssaint-utils-intel.widget.memory"
    static let network = "dev.aleramos.vorssaint-utils-intel.widget.network"
    static let storage = "dev.aleramos.vorssaint-utils-intel.widget.storage"
    static let thermals = "dev.aleramos.vorssaint-utils-intel.widget.thermals"
    static let display = "dev.aleramos.vorssaint-utils-intel.widget.display"
    static let power = "dev.aleramos.vorssaint-utils-intel.widget.power"

    static let all: [String] = [
        batteries, system, ai, controls,
        memory, network, storage, thermals, display, power,
    ]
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
    case toggleDisplayBlackout
    case toggleBatteryTopUp
    case refreshAllWidgets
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
    static let maximumPayloadBytes = 64 * 1024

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
        if var memory = trimmed.memory, memory.topProcesses.count > 3 {
            memory.topProcesses = Array(memory.topProcesses.prefix(3))
            trimmed.memory = memory
        }
        if var storage = trimmed.storage, storage.volumes.count > 4 {
            storage.volumes = Array(storage.volumes.prefix(4))
            trimmed.storage = storage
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
    var memoryPeriodicInterval: TimeInterval = 300
    var memoryMinCooldown: TimeInterval = 60
    var networkPeriodicInterval: TimeInterval = 300
    var networkMinCooldown: TimeInterval = 45
    var storagePeriodicInterval: TimeInterval = 300
    var storageMinCooldown: TimeInterval = 90
    var thermalsPeriodicInterval: TimeInterval = 300
    var thermalsMinCooldown: TimeInterval = 60
    var displayPeriodicInterval: TimeInterval = 300
    var displayMinCooldown: TimeInterval = 30
    var powerPeriodicInterval: TimeInterval = 300
    var powerMinCooldown: TimeInterval = 45

    private var hasInitialized = false
    private var lastReloadedLanguage: String?
    private var lastReloadedPreferences: WidgetPreferencesSnapshot?
    private var lastReloadedBatteries: [BatteryHubDevice]?
    private var lastReloadedSystem: WidgetSystemMetrics?
    private var lastReloadedAI: WidgetAIUsageSummary?
    private var lastReloadedControls: WidgetQuickControlsState?
    private var lastReloadedMemory: WidgetMemoryMetrics?
    private var lastReloadedNetwork: WidgetNetworkMetrics?
    private var lastReloadedStorage: WidgetStorageMetrics?
    private var lastReloadedThermals: WidgetThermalsMetrics?
    private var lastReloadedDisplay: WidgetDisplayMetrics?
    private var lastReloadedPower: WidgetPowerMetrics?

    private var lastBatteryReload: Date = .distantPast
    private var lastSystemReload: Date = .distantPast
    private var lastAIReload: Date = .distantPast
    private var lastControlsReload: Date = .distantPast
    private var lastMemoryReload: Date = .distantPast
    private var lastNetworkReload: Date = .distantPast
    private var lastStorageReload: Date = .distantPast
    private var lastThermalsReload: Date = .distantPast
    private var lastDisplayReload: Date = .distantPast
    private var lastPowerReload: Date = .distantPast

    init() {}

    mutating func recordFullReload(for snapshot: VorssaintWidgetSnapshot, now: Date) {
        hasInitialized = true
        lastReloadedLanguage = snapshot.language
        lastReloadedPreferences = snapshot.effectivePreferences
        lastReloadedBatteries = snapshot.batteries
        lastReloadedSystem = snapshot.system
        lastReloadedAI = snapshot.ai
        lastReloadedControls = snapshot.quickControls
        lastReloadedMemory = snapshot.memory
        lastReloadedNetwork = snapshot.network
        lastReloadedStorage = snapshot.storage
        lastReloadedThermals = snapshot.thermals
        lastReloadedDisplay = snapshot.display
        lastReloadedPower = snapshot.power
        lastBatteryReload = now
        lastSystemReload = now
        lastAIReload = now
        lastControlsReload = now
        lastMemoryReload = now
        lastNetworkReload = now
        lastStorageReload = now
        lastThermalsReload = now
        lastDisplayReload = now
        lastPowerReload = now
    }

    mutating func recordControlsReload(_ controls: WidgetQuickControlsState?, now: Date) {
        lastReloadedControls = controls
        lastControlsReload = now
    }

    mutating func recordDisplayReload(_ display: WidgetDisplayMetrics?, now: Date) {
        lastReloadedDisplay = display
        lastDisplayReload = now
    }

    mutating func recordPowerReload(_ power: WidgetPowerMetrics?, now: Date) {
        lastReloadedPower = power
        lastPowerReload = now
    }

    mutating func kindsToReload(for next: VorssaintWidgetSnapshot, now: Date) -> Set<String> {
        guard hasInitialized else {
            recordFullReload(for: next, now: now)
            return Set(VorssaintWidgetKind.all)
        }

        var kinds: Set<String> = []

        let globalChanged = (lastReloadedLanguage != next.language)
            || (lastReloadedPreferences != next.effectivePreferences)
        if globalChanged {
            kinds.formUnion(VorssaintWidgetKind.all)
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
        if !kinds.contains(VorssaintWidgetKind.memory),
           shouldReloadMemory(previous: lastReloadedMemory, next: next.memory, now: now) {
            kinds.insert(VorssaintWidgetKind.memory)
        }
        if !kinds.contains(VorssaintWidgetKind.network),
           shouldReloadNetwork(previous: lastReloadedNetwork, next: next.network, now: now) {
            kinds.insert(VorssaintWidgetKind.network)
        }
        if !kinds.contains(VorssaintWidgetKind.storage),
           shouldReloadStorage(previous: lastReloadedStorage, next: next.storage, now: now) {
            kinds.insert(VorssaintWidgetKind.storage)
        }
        if !kinds.contains(VorssaintWidgetKind.thermals),
           shouldReloadThermals(previous: lastReloadedThermals, next: next.thermals, now: now) {
            kinds.insert(VorssaintWidgetKind.thermals)
        }
        if !kinds.contains(VorssaintWidgetKind.display),
           shouldReloadDisplay(previous: lastReloadedDisplay, next: next.display, now: now) {
            kinds.insert(VorssaintWidgetKind.display)
        }
        if !kinds.contains(VorssaintWidgetKind.power),
           shouldReloadPower(previous: lastReloadedPower, next: next.power, now: now) {
            kinds.insert(VorssaintWidgetKind.power)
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
        if kinds.contains(VorssaintWidgetKind.memory) {
            lastReloadedMemory = next.memory
            lastMemoryReload = now
        }
        if kinds.contains(VorssaintWidgetKind.network) {
            lastReloadedNetwork = next.network
            lastNetworkReload = now
        }
        if kinds.contains(VorssaintWidgetKind.storage) {
            lastReloadedStorage = next.storage
            lastStorageReload = now
        }
        if kinds.contains(VorssaintWidgetKind.thermals) {
            lastReloadedThermals = next.thermals
            lastThermalsReload = now
        }
        if kinds.contains(VorssaintWidgetKind.display) {
            lastReloadedDisplay = next.display
            lastDisplayReload = now
        }
        if kinds.contains(VorssaintWidgetKind.power) {
            lastReloadedPower = next.power
            lastPowerReload = now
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

    private func shouldReloadMemory(previous: WidgetMemoryMetrics?,
                                    next: WidgetMemoryMetrics?,
                                    now: Date) -> Bool {
        let elapsed = now.timeIntervalSince(lastMemoryReload)
        if previous == nil && next != nil { return true }
        if elapsed >= memoryPeriodicInterval { return true }
        guard let previous, let next else { return false }
        if previous.pressureLevel != next.pressureLevel { return true }
        guard elapsed >= memoryMinCooldown else { return false }
        if abs(previous.usedPercent - next.usedPercent) >= 8 { return true }
        if previous.topProcesses.first?.id != next.topProcesses.first?.id { return true }
        if (previous.swapUsedGB == nil) != (next.swapUsedGB == nil) { return true }
        if let oldSwap = previous.swapUsedGB, let newSwap = next.swapUsedGB, abs(oldSwap - newSwap) >= 0.5 {
            return true
        }
        return false
    }

    private func shouldReloadNetwork(previous: WidgetNetworkMetrics?,
                                     next: WidgetNetworkMetrics?,
                                     now: Date) -> Bool {
        let elapsed = now.timeIntervalSince(lastNetworkReload)
        if previous == nil && next != nil { return true }
        if elapsed >= networkPeriodicInterval { return true }
        guard let previous, let next else { return false }
        if previous.isConnected != next.isConnected
            || previous.isWiFi != next.isWiFi
            || previous.ssid != next.ssid
            || previous.interfaceName != next.interfaceName
            || previous.localIP != next.localIP {
            return true
        }
        guard elapsed >= networkMinCooldown else { return false }
        if previous.band != next.band { return true }
        if (previous.rssi == nil) != (next.rssi == nil) { return true }
        if let oldRSSI = previous.rssi, let newRSSI = next.rssi, abs(oldRSSI - newRSSI) >= 8 {
            return true
        }
        if abs((previous.downBytesPerSec ?? 0) - (next.downBytesPerSec ?? 0)) >= 256 * 1024 {
            return true
        }
        if abs((previous.upBytesPerSec ?? 0) - (next.upBytesPerSec ?? 0)) >= 256 * 1024 {
            return true
        }
        return false
    }

    private func shouldReloadStorage(previous: WidgetStorageMetrics?,
                                     next: WidgetStorageMetrics?,
                                     now: Date) -> Bool {
        let elapsed = now.timeIntervalSince(lastStorageReload)
        if previous == nil && next != nil { return true }
        if elapsed >= storagePeriodicInterval { return true }
        guard let previous, let next else { return false }
        if previous.volumes.map(\.id) != next.volumes.map(\.id)
            || previous.ssdCriticalWarning != next.ssdCriticalWarning {
            return true
        }
        guard elapsed >= storageMinCooldown else { return false }
        if previous.ssdHealthPercent != next.ssdHealthPercent { return true }
        if previous.localSnapshotsCount != next.localSnapshotsCount { return true }
        if let oldPurge = previous.purgeableGB, let newPurge = next.purgeableGB, abs(oldPurge - newPurge) >= 2.0 {
            return true
        }
        for (lhs, rhs) in zip(previous.volumes, next.volumes) {
            if abs(lhs.usedPercent - rhs.usedPercent) >= 2 || abs(lhs.freeGB - rhs.freeGB) >= 2.0 {
                return true
            }
        }
        return false
    }

    private func shouldReloadThermals(previous: WidgetThermalsMetrics?,
                                      next: WidgetThermalsMetrics?,
                                      now: Date) -> Bool {
        let elapsed = now.timeIntervalSince(lastThermalsReload)
        if previous == nil && next != nil { return true }
        if elapsed >= thermalsPeriodicInterval { return true }
        guard let previous, let next else { return false }
        if previous.temperatureUnit != next.temperatureUnit { return true }
        let prevThrottled = (previous.cpuSpeedLimitPercent ?? 100) < 100
        let nextThrottled = (next.cpuSpeedLimitPercent ?? 100) < 100
        if prevThrottled != nextThrottled { return true }
        guard elapsed >= thermalsMinCooldown else { return false }
        if previous.cpuSpeedLimitPercent != next.cpuSpeedLimitPercent { return true }
        if (previous.cpuTempC == nil) != (next.cpuTempC == nil) { return true }
        if let oldCPU = previous.cpuTempC, let newCPU = next.cpuTempC, abs(oldCPU - newCPU) >= 4.0 {
            return true
        }
        if (previous.gpuTempC == nil) != (next.gpuTempC == nil) { return true }
        if let oldGPU = previous.gpuTempC, let newGPU = next.gpuTempC, abs(oldGPU - newGPU) >= 4.0 {
            return true
        }
        if previous.fanRPMs.count != next.fanRPMs.count { return true }
        for (lhs, rhs) in zip(previous.fanRPMs, next.fanRPMs) {
            if abs(lhs - rhs) >= 300 { return true }
        }
        if let oldPct = previous.fanMaxPercent, let newPct = next.fanMaxPercent, abs(oldPct - newPct) >= 10 {
            return true
        }
        if let oldWatts = previous.systemWatts, let newWatts = next.systemWatts, abs(oldWatts - newWatts) >= 5.0 {
            return true
        }
        return false
    }

    private func shouldReloadDisplay(previous: WidgetDisplayMetrics?,
                                     next: WidgetDisplayMetrics?,
                                     now: Date) -> Bool {
        let elapsed = now.timeIntervalSince(lastDisplayReload)
        if previous == nil && next != nil { return true }
        if elapsed >= displayPeriodicInterval { return true }
        guard let previous, let next else { return false }
        if previous.blackoutActive != next.blackoutActive
            || previous.displayCount != next.displayCount
            || previous.primaryDisplayName != next.primaryDisplayName
            || previous.logicalWidth != next.logicalWidth
            || previous.logicalHeight != next.logicalHeight
            || previous.refreshHz != next.refreshHz
            || previous.isHiDPI != next.isHiDPI
            || previous.activeDisplayProfileName != next.activeDisplayProfileName
            || previous.activeWorkspaceProfileName != next.activeWorkspaceProfileName
            || previous.displayProfilesCount != next.displayProfilesCount
            || previous.workspaceProfilesCount != next.workspaceProfilesCount {
            return true
        }
        guard elapsed >= displayMinCooldown else { return false }
        if (previous.brightnessPercent == nil) != (next.brightnessPercent == nil) { return true }
        if let oldB = previous.brightnessPercent, let newB = next.brightnessPercent, abs(oldB - newB) >= 5 {
            return true
        }
        return false
    }

    private func shouldReloadPower(previous: WidgetPowerMetrics?,
                                   next: WidgetPowerMetrics?,
                                   now: Date) -> Bool {
        let elapsed = now.timeIntervalSince(lastPowerReload)
        if previous == nil && next != nil { return true }
        if elapsed >= powerPeriodicInterval { return true }
        guard let previous, let next else { return false }
        if previous.hasBattery != next.hasBattery
            || previous.isCharging != next.isCharging
            || previous.externalPower != next.externalPower
            || previous.chargeLimitEnabled != next.chargeLimitEnabled
            || previous.chargeLimitPercent != next.chargeLimitPercent
            || previous.topUpActive != next.topUpActive
            || previous.adapterWatts != next.adapterWatts {
            return true
        }
        guard elapsed >= powerMinCooldown else { return false }
        if (previous.percent == nil) != (next.percent == nil) { return true }
        if let oldPct = previous.percent, let newPct = next.percent, abs(oldPct - newPct) >= 1 {
            return true
        }
        if previous.healthPercent != next.healthPercent || previous.cycleCount != next.cycleCount {
            return true
        }
        if let oldW = previous.batteryWatts, let newW = next.batteryWatts, abs(oldW - newW) >= 3.0 {
            return true
        }
        return false
    }
}
