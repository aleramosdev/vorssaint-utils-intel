// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

/// Persisted per-device customization for the Desktop Widgets Battery Hub:
/// visibility toggles, manual ordering, user-added Bluetooth devices and a
/// 24-hour last-known charge cache for sleeping wireless devices.
struct WidgetDeviceConfig: Codable, Equatable {
    var hiddenDeviceIDs: Set<String> = []
    var customOrder: [String] = []
    var pinnedDevices: [BatteryHubDevice] = []
    var lastKnownDevices: [String: BatteryHubDevice] = [:]

    static let recentDeviceTTL: TimeInterval = 24 * 3600

    init(hiddenDeviceIDs: Set<String> = [],
         customOrder: [String] = [],
         pinnedDevices: [BatteryHubDevice] = [],
         lastKnownDevices: [String: BatteryHubDevice] = [:]) {
        self.hiddenDeviceIDs = hiddenDeviceIDs
        self.customOrder = customOrder
        self.pinnedDevices = pinnedDevices
        self.lastKnownDevices = lastKnownDevices
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        hiddenDeviceIDs = try container.decodeIfPresent(Set<String>.self, forKey: .hiddenDeviceIDs) ?? []
        customOrder = try container.decodeIfPresent([String].self, forKey: .customOrder) ?? []
        pinnedDevices = try container.decodeIfPresent([BatteryHubDevice].self, forKey: .pinnedDevices) ?? []
        lastKnownDevices = try container.decodeIfPresent([String: BatteryHubDevice].self, forKey: .lastKnownDevices) ?? [:]
    }

    /// Updates last-known readings from `liveDevices` and returns the full
    /// visible device list ordered by `customOrder` then category priority.
    static func composeVisibleDevices(liveDevices: [BatteryHubDevice],
                                      config: inout WidgetDeviceConfig,
                                      includeOfflineRecent: Bool,
                                      now: Date) -> [BatteryHubDevice] {
        var mergedByID: [String: BatteryHubDevice] = [:]
        var liveNames = Set<String>()

        for device in liveDevices {
            var current = device
            current.isConnected = true
            current.lastUpdated = now
            mergedByID[device.id] = current
            liveNames.insert(device.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
            if device.category != .mac {
                config.lastKnownDevices[device.id] = current
            }
        }

        // Prune expired last-known entries older than 24h.
        config.lastKnownDevices = config.lastKnownDevices.filter {
            now.timeIntervalSince($0.value.lastUpdated) <= recentDeviceTTL
        }

        if includeOfflineRecent {
            for (id, cached) in config.lastKnownDevices where mergedByID[id] == nil {
                let lowerName = cached.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard !liveNames.contains(lowerName) else { continue }
                var offline = cached
                offline.isConnected = false
                offline.isCharging = false
                mergedByID[id] = offline
            }
        }

        // Include user-pinned Bluetooth devices that are not currently live.
        for pinned in config.pinnedDevices where mergedByID[pinned.id] == nil {
            let lowerName = pinned.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !liveNames.contains(lowerName) else { continue }
            var offline = pinned
            offline.isConnected = false
            offline.isCharging = false
            mergedByID[pinned.id] = offline
        }

        let visible = mergedByID.values.filter { !config.hiddenDeviceIDs.contains($0.id) }
        return sortDevices(Array(visible), customOrder: config.customOrder)
    }

    static func sortDevices(_ devices: [BatteryHubDevice], customOrder: [String]) -> [BatteryHubDevice] {
        let rank = Dictionary(uniqueKeysWithValues: customOrder.enumerated().map { ($1, $0) })
        return devices.sorted { lhs, rhs in
            let leftRank = rank[lhs.id]
            let rightRank = rank[rhs.id]
            if let leftRank, let rightRank, leftRank != rightRank {
                return leftRank < rightRank
            }
            if leftRank != nil && rightRank == nil { return true }
            if leftRank == nil && rightRank != nil { return false }
            if lhs.category != rhs.category { return lhs.category < rhs.category }
            if lhs.isConnected != rhs.isConnected { return lhs.isConnected && !rhs.isConnected }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }
}

/// Central store for Widget customization settings and device hub choices.
final class WidgetCustomizationStore: ObservableObject {
    static let shared = WidgetCustomizationStore()

    @Published var preferences: WidgetPreferencesSnapshot {
        didSet {
            stateLock.withLock { lockedPreferences = preferences }
            persistPreferences()
        }
    }
    @Published var config: WidgetDeviceConfig {
        didSet {
            stateLock.withLock { lockedConfig = config }
            persistConfig()
        }
    }
    /// Every device known to the hub (including hidden ones) so Settings > Widgets
    /// lets the user toggle visibility and reorder seamlessly.
    @Published private(set) var allKnownDevices: [BatteryHubDevice] = []

    private let defaults: UserDefaults
    private let stateLock = NSLock()
    private var lockedPreferences: WidgetPreferencesSnapshot
    private var lockedConfig: WidgetDeviceConfig
    private var suppressPersist = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let initialPreferences: WidgetPreferencesSnapshot
        if let raw = defaults.data(forKey: DefaultsKey.widgetPreferences),
           let decoded = try? JSONDecoder().decode(WidgetPreferencesSnapshot.self, from: raw) {
            initialPreferences = decoded
        } else {
            initialPreferences = WidgetPreferencesSnapshot()
        }
        let initialConfig: WidgetDeviceConfig
        if let raw = defaults.data(forKey: DefaultsKey.widgetDeviceConfig),
           let decoded = try? JSONDecoder().decode(WidgetDeviceConfig.self, from: raw) {
            initialConfig = decoded
        } else {
            initialConfig = WidgetDeviceConfig()
        }
        self.lockedPreferences = initialPreferences
        self.lockedConfig = initialConfig
        self.preferences = initialPreferences
        self.config = initialConfig
    }

    /// Thread-safe snapshot of current preferences and device config for background queues.
    func snapshotState() -> (config: WidgetDeviceConfig, preferences: WidgetPreferencesSnapshot) {
        stateLock.withLock { (lockedConfig, lockedPreferences) }
    }

    func isVisible(_ deviceID: String) -> Bool {
        !config.hiddenDeviceIDs.contains(deviceID)
    }

    func setVisible(_ visible: Bool, for deviceID: String) {
        if visible {
            config.hiddenDeviceIDs.remove(deviceID)
        } else {
            config.hiddenDeviceIDs.insert(deviceID)
        }
    }

    func moveDevice(id: String, offset: Int) {
        var ids = allKnownDevices.map(\.id)
        guard let index = ids.firstIndex(of: id) else { return }
        let target = index + offset
        guard (0..<ids.count).contains(target) else { return }
        let item = ids.remove(at: index)
        ids.insert(item, at: target)
        config.customOrder = ids
        allKnownDevices = WidgetDeviceConfig.sortDevices(allKnownDevices, customOrder: ids)
    }

    func pinBluetoothDevice(_ discovered: DiscoveredBluetoothDevice, now: Date = Date()) {
        let device = BatteryHubDevice(
            id: discovered.id,
            name: discovered.name,
            category: discovered.category,
            symbolName: discovered.symbolName,
            percent: discovered.percent ?? BatteryHubDevice.unknownPercent,
            isCharging: discovered.isCharging,
            externalPower: discovered.isCharging,
            timeRemainingMinutes: nil,
            components: discovered.components,
            lastUpdated: now,
            isConnected: discovered.isConnected,
            transport: discovered.source
        )
        config.hiddenDeviceIDs.remove(device.id)
        if let idx = config.pinnedDevices.firstIndex(where: { $0.id == device.id }) {
            config.pinnedDevices[idx] = device
        } else {
            config.pinnedDevices.append(device)
        }
        if discovered.percent != nil {
            config.lastKnownDevices[device.id] = device
        }
    }

    func removePinnedOrCachedDevice(_ deviceID: String) {
        config.pinnedDevices.removeAll { $0.id == deviceID }
        config.lastKnownDevices.removeValue(forKey: deviceID)
        config.hiddenDeviceIDs.remove(deviceID)
        config.customOrder.removeAll { $0 == deviceID }
        allKnownDevices.removeAll { $0.id == deviceID }
    }

    func isPinned(_ deviceID: String) -> Bool {
        config.pinnedDevices.contains { $0.id == deviceID }
    }

    func mergeAndRecordLiveDevices(_ liveDevices: [BatteryHubDevice], now: Date) -> [BatteryHubDevice] {
        let captured = snapshotState()
        return mergeAndRecordLiveDevices(
            liveDevices,
            baseConfig: captured.config,
            includeOfflineRecent: captured.preferences.showOfflineRecentDevices,
            now: now
        )
    }

    func mergeAndRecordLiveDevices(_ liveDevices: [BatteryHubDevice],
                                   baseConfig: WidgetDeviceConfig,
                                   includeOfflineRecent: Bool,
                                   now: Date) -> [BatteryHubDevice] {
        var workingConfig = baseConfig
        let visible = WidgetDeviceConfig.composeVisibleDevices(
            liveDevices: liveDevices,
            config: &workingConfig,
            includeOfflineRecent: includeOfflineRecent,
            now: now
        )

        var liveUpdates: [String: BatteryHubDevice] = [:]
        for dev in liveDevices where dev.category != .mac {
            var current = dev
            current.isConnected = true
            current.lastUpdated = now
            liveUpdates[dev.id] = current
        }

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            // Merge ONLY fresh live readings and TTL pruning into the CURRENT
            // main-thread config so concurrent user deletions/pins/reorders are never lost.
            var updatedLastKnown = self.config.lastKnownDevices
            for (id, live) in liveUpdates {
                updatedLastKnown[id] = live
            }
            updatedLastKnown = updatedLastKnown.filter {
                now.timeIntervalSince($0.value.lastUpdated) <= WidgetDeviceConfig.recentDeviceTTL
            }

            if self.config.lastKnownDevices != updatedLastKnown {
                self.suppressPersist = true
                self.config.lastKnownDevices = updatedLastKnown
                self.suppressPersist = false
                self.persistConfig(notifyPublisher: false)
            }

            var allMap: [String: BatteryHubDevice] = [:]
            for dev in liveDevices {
                var live = dev
                live.isConnected = true
                allMap[dev.id] = live
            }
            for (id, cached) in self.config.lastKnownDevices where allMap[id] == nil {
                var offline = cached
                offline.isConnected = false
                offline.isCharging = false
                allMap[id] = offline
            }
            for pinned in self.config.pinnedDevices where allMap[pinned.id] == nil {
                var offline = pinned
                offline.isConnected = false
                offline.isCharging = false
                allMap[pinned.id] = offline
            }
            let sortedAll = WidgetDeviceConfig.sortDevices(
                Array(allMap.values),
                customOrder: self.config.customOrder
            )
            if self.allKnownDevices != sortedAll {
                self.allKnownDevices = sortedAll
            }
        }
        return visible
    }

    private func persistPreferences() {
        guard !suppressPersist else { return }
        if let data = try? JSONEncoder().encode(preferences) {
            defaults.set(data, forKey: DefaultsKey.widgetPreferences)
        }
        NotificationCenter.default.post(name: .vorssaintWidgetPreferencesChanged, object: nil)
    }

    private func persistConfig(notifyPublisher: Bool = true) {
        guard !suppressPersist else { return }
        if let data = try? JSONEncoder().encode(config) {
            defaults.set(data, forKey: DefaultsKey.widgetDeviceConfig)
        }
        if notifyPublisher {
            NotificationCenter.default.post(name: .vorssaintWidgetPreferencesChanged, object: nil)
        }
    }
}

extension Notification.Name {
    static let vorssaintWidgetPreferencesChanged = Notification.Name("com.vorssaint.utils.widgetPreferencesChanged")
}
