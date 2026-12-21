// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum PeripheralBatteryKind: String, Comparable {
    case keyboard, mouse, trackpad, audio, gamepad, ups, device

    var menuLabel: String {
        switch self {
        case .keyboard: return "KBD"
        case .mouse: return "MOU"
        case .trackpad: return "TRK"
        case .audio: return "AUD"
        case .gamepad: return "GMP"
        case .ups: return "UPS"
        case .device: return "PER"
        }
    }

    static func < (lhs: PeripheralBatteryKind, rhs: PeripheralBatteryKind) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

struct PeripheralBatteryDevice: Identifiable, Equatable {
    let id: String
    let name: String
    let percent: Int
    let kind: PeripheralBatteryKind
    var isCharging: Bool = false
    var components: [BatteryComponentReading] = []
}

struct BluetoothBatteryReading: Equatable {
    let id: String
    let name: String
    let percent: Int
    var isCharging: Bool = false
}

/// Decoded Apple Continuity BLE proximity battery payload (Company ID 0x004C)
/// for AirPods / Beats open-case and closed-case broadcasts.
struct AppleProximityBatteryReading: Equatable {
    let leftPercent: Int?
    let leftCharging: Bool
    let rightPercent: Int?
    let rightCharging: Bool
    let casePercent: Int?
    let caseCharging: Bool

    var components: [BatteryComponentReading] {
        var result: [BatteryComponentReading] = []
        if let leftPercent {
            result.append(BatteryComponentReading(label: "L", percent: leftPercent, isCharging: leftCharging))
        }
        if let rightPercent {
            result.append(BatteryComponentReading(label: "R", percent: rightPercent, isCharging: rightCharging))
        }
        if let casePercent {
            result.append(BatteryComponentReading(label: "Case", percent: casePercent, isCharging: caseCharging))
        }
        return result
    }

    var lowestPercent: Int? {
        components.map(\.percent).min()
    }
}

enum PeripheralBatterySupport {
    static let percentKeys = [
        "BatteryPercent",
        "BatteryPercentRemaining",
        "BatteryLevel",
        "Battery Level",
        "Battery",
    ]

    static func percent(from value: Any?) -> Int? {
        let raw: Double?
        switch value {
        case let number as NSNumber:
            raw = number.doubleValue
        case let int as Int:
            raw = Double(int)
        case let double as Double:
            raw = double
        case let float as Float:
            raw = Double(float)
        case let string as String:
            let cleaned = string
                .replacingOccurrences(of: "%", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            raw = Double(cleaned)
        default:
            raw = nil
        }
        guard let raw, raw.isFinite else { return nil }
        // Failable, not clamping: a value past Int.max is a device lying, not a
        // 0...100 reading, so it returns nil like every other unusable input.
        guard let rounded = Int(exactly: raw.rounded()) else { return nil }
        guard (0...100).contains(rounded) else { return nil }
        return rounded
    }

    static func percent(in properties: [String: Any]) -> Int? {
        for key in percentKeys {
            if let percent = percent(from: properties[key]) {
                return percent
            }
        }
        return nil
    }

    static func bool(from value: Any?) -> Bool {
        switch value {
        case let number as NSNumber:
            return number.boolValue
        case let string as String:
            let normalized = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return ["1", "true", "yes", "y"].contains(normalized)
        default:
            return false
        }
    }

    static func int(from value: Any?) -> Int? {
        switch value {
        case let number as NSNumber:
            return number.intValue
        case let int as Int:
            return int
        case let string as String:
            return Int(string.trimmingCharacters(in: .whitespacesAndNewlines))
        default:
            return nil
        }
    }

    static func string(from value: Any?) -> String? {
        guard let string = value as? String else { return nil }
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func name(in properties: [String: Any]) -> String? {
        for key in ["Product", "ProductName", "DeviceName", "IOProviderClass"] {
            if let name = string(from: properties[key]) {
                return name
            }
        }
        return nil
    }

    static func isBuiltIn(_ properties: [String: Any]) -> Bool {
        for key in ["Built-In", "BuiltIn", "Builtin", "built-in"] {
            if bool(from: properties[key]) {
                return true
            }
        }
        return false
    }

    static func usagePairs(from value: Any?) -> [[String: Any]] {
        guard let pairs = value as? [Any] else { return [] }
        return pairs.compactMap { pair in
            if let dict = pair as? [String: Any] {
                return dict
            }
            if let dict = pair as? NSDictionary {
                return dict as? [String: Any]
            }
            return nil
        }
    }

    static func charging(in properties: [String: Any]) -> Bool {
        if bool(from: properties["IsCharging"]) || bool(from: properties["BatteryCharging"]) {
            return true
        }
        if let flags = int(from: properties["BatteryStatusFlags"]) {
            // Apple HID BatteryStatusFlags: bit 0/1 indicate charging/external
            // power; value 4 specifically signals not charging.
            if flags == 4 { return false }
            if (flags & 0x03) != 0 { return true }
        }
        return false
    }

    static func kind(product: String,
                     minorType: String? = nil,
                     primaryUsagePage: Int?,
                     primaryUsage: Int?,
                     usagePairs: [[String: Any]]) -> PeripheralBatteryKind {
        let normalized = [product, minorType]
            .compactMap { $0 }
            .joined(separator: " ")
            .lowercased()
        if normalized.contains("keyboard") { return .keyboard }
        if normalized.contains("mouse") { return .mouse }
        if normalized.contains("trackpad") || normalized.contains("track pad") { return .trackpad }
        if normalized.contains("airpods")
            || normalized.contains("beats")
            || normalized.contains("headphone")
            || normalized.contains("headset")
            || normalized.contains("buds") {
            return .audio
        }
        if normalized.contains("xbox")
            || normalized.contains("dualsense")
            || normalized.contains("dualshock")
            || normalized.contains("gamepad")
            || normalized.contains("joy-con")
            || normalized.contains("pro controller")
            || normalized.contains("wireless controller")
            || normalized.contains("8bitdo") {
            return .gamepad
        }
        if containsWholeWord("ups", in: normalized)
            || normalized.contains("back-ups")
            || normalized.contains("smart-ups")
            || normalized.contains("cyberpower") {
            return .ups
        }

        var usages: [(page: Int, usage: Int)] = []
        if let primaryUsagePage, let primaryUsage {
            usages.append((primaryUsagePage, primaryUsage))
        }
        for pair in usagePairs {
            let page = int(from: pair["DeviceUsagePage"])
                ?? int(from: pair["PrimaryUsagePage"])
                ?? int(from: pair["UsagePage"])
            let usage = int(from: pair["DeviceUsage"])
                ?? int(from: pair["PrimaryUsage"])
                ?? int(from: pair["Usage"])
            if let page, let usage {
                usages.append((page, usage))
            }
        }

        if usages.contains(where: { $0.page == 1 && ($0.usage == 4 || $0.usage == 5) }) {
            return .gamepad
        }
        if usages.contains(where: { $0.page == 1 && $0.usage == 2 }) {
            return .mouse
        }
        if usages.contains(where: { ($0.page == 1 && $0.usage == 6) || $0.page == 7 }) {
            return .keyboard
        }
        if usages.contains(where: { $0.page == 13 && $0.usage == 5 }) {
            return .trackpad
        }
        return .device
    }

    private static func containsWholeWord(_ word: String, in text: String) -> Bool {
        text.split { !$0.isLetter && !$0.isNumber }.contains { $0 == word }
    }

    static func shouldInclude(name: String?, isBuiltIn: Bool, percent: Int?) -> Bool {
        guard let name, !name.isEmpty, percent != nil else { return false }
        return !isBuiltIn
    }

    static func bluetoothDevices(fromSystemProfilerJSON data: Data) -> [PeripheralBatteryDevice] {
        var devices: [PeripheralBatteryDevice] = []
        for (name, properties) in connectedBluetoothEntries(from: data) {
            guard let percent = bluetoothPercent(in: properties) else { continue }
            let minorType = string(from: properties["device_minorType"])
            let kind = kind(product: name,
                            minorType: minorType,
                            primaryUsagePage: nil,
                            primaryUsage: nil,
                            usagePairs: [])
            let id = string(from: properties["device_address"])
                .map { "Bluetooth:\($0)" }
                ?? "BluetoothName:\(name.lowercased())"
            let components = bluetoothComponents(in: properties)
            devices.append(PeripheralBatteryDevice(id: id,
                                                   name: name,
                                                   percent: percent,
                                                   kind: kind,
                                                   isCharging: false,
                                                   components: components))
        }
        return sorted(devices)
    }

    static func bluetoothComponents(in properties: [String: Any]) -> [BatteryComponentReading] {
        var result: [BatteryComponentReading] = []
        if let left = percent(from: properties["device_batteryLevelLeft"]) {
            result.append(BatteryComponentReading(label: "L", percent: left))
        }
        if let right = percent(from: properties["device_batteryLevelRight"]) {
            result.append(BatteryComponentReading(label: "R", percent: right))
        }
        if let caseLevel = percent(from: properties["device_batteryLevelCase"]) {
            result.append(BatteryComponentReading(label: "Case", percent: caseLevel))
        }
        return result
    }

    /// Parses USB HID UPS entries from `IOPSCopyPowerSourcesInfo` descriptions.
    static func upsDevices(fromPowerSourcesDescriptions descriptions: [[String: Any]]) -> [PeripheralBatteryDevice] {
        var devices: [PeripheralBatteryDevice] = []
        for (index, desc) in descriptions.enumerated() {
            guard string(from: desc["Type"]) == "UPS" else { continue }
            let percentValue: Int?
            if let current = int(from: desc["Current Capacity"]),
               let maxCap = int(from: desc["Max Capacity"]), maxCap > 0 {
                percentValue = min(100, max(0, Int((Double(current) / Double(maxCap) * 100.0).rounded())))
            } else {
                percentValue = percent(from: desc["Current Capacity"])
            }
            guard let pct = percentValue else { continue }
            let name = string(from: desc["Name"]) ?? "UPS"
            let isCharging = bool(from: desc["Is Charging"])
            let serial = string(from: desc["Hardware Serial Number"])
            let id = serial.map { "UPS:\($0)" } ?? "UPS:\(name.lowercased()):\(index)"
            devices.append(PeripheralBatteryDevice(id: id,
                                                   name: name,
                                                   percent: pct,
                                                   kind: .ups,
                                                   isCharging: isCharging))
        }
        return sorted(devices)
    }

    /// Clean-room decoder for Apple Continuity BLE proximity manufacturer data
    /// (excluding the leading 2-byte `0x004C` company identifier, or accepting
    /// packets with `0x4C, 0x00` prefix). Supports type `0x07` (open case, >= 9
    /// bytes after company ID).
    static func parseAppleProximityPacket(_ rawData: Data) -> AppleProximityBatteryReading? {
        let bytes: [UInt8]
        if rawData.count >= 2, rawData[rawData.startIndex] == 0x4C, rawData[rawData.index(after: rawData.startIndex)] == 0x00 {
            bytes = Array(rawData.dropFirst(2))
        } else {
            bytes = Array(rawData)
        }
        guard bytes.count >= 9 else { return nil }

        func decodeNibble(_ nibble: UInt8) -> Int? {
            guard nibble <= 10 else { return nil }
            return Int(nibble) * 10
        }

        let packetType = bytes[0]
        if packetType == 0x07, bytes.count >= 9, bytes[1] >= 0x19, bytes[2] == 0x01 {
            // Continuity Proximity Pairing payload:
            // byte 5: flipped bit (bit 5 = 0x20 indicates left/right swap)
            // byte 6: upper nibble = bud B, lower nibble = bud A (0..10 -> 0..100%, 0xF = disconnected)
            // byte 7: upper nibble = charging flags (bit 0 = bud A, bit 1 = bud B, bit 2 = case),
            //         lower nibble = case battery (0..10 -> 0..100%, 0xF = disconnected)
            let isFlipped = (bytes[5] & 0x20) == 0
            let budA = decodeNibble(bytes[6] & 0x0F)
            let budB = decodeNibble((bytes[6] >> 4) & 0x0F)
            let caseLevel = decodeNibble(bytes[7] & 0x0F)
            let chargeFlags = (bytes[7] >> 4) & 0x0F
            let budACharging = (chargeFlags & 0x01) != 0
            let budBCharging = (chargeFlags & 0x02) != 0
            let caseCharging = (chargeFlags & 0x04) != 0
            let left = isFlipped ? budA : budB
            let right = isFlipped ? budB : budA
            let leftCharging = isFlipped ? budACharging : budBCharging
            let rightCharging = isFlipped ? budBCharging : budACharging
            guard left != nil || right != nil || caseLevel != nil else { return nil }
            return AppleProximityBatteryReading(
                leftPercent: left,
                leftCharging: leftCharging,
                rightPercent: right,
                rightCharging: rightCharging,
                casePercent: caseLevel,
                caseCharging: caseCharging
            )
        }
        return nil
    }

    static func bluetoothKindsByName(fromSystemProfilerJSON data: Data) -> [String: PeripheralBatteryKind] {
        var result: [String: PeripheralBatteryKind] = [:]
        for (name, properties) in connectedBluetoothEntries(from: data) {
            let minorType = string(from: properties["device_minorType"])
            result[normalizedBluetoothName(name)] = kind(product: name,
                                                         minorType: minorType,
                                                         primaryUsagePage: nil,
                                                         primaryUsage: nil,
                                                         usagePairs: [])
        }
        return result
    }

    static func mergingBluetoothReadings(_ readings: [BluetoothBatteryReading],
                                         into devices: [PeripheralBatteryDevice],
                                         knownKinds: [String: PeripheralBatteryKind]) -> [PeripheralBatteryDevice] {
        var result = devices
        var seenIDs = Set(devices.map(\.id))
        var seenNames = Set(devices.map { normalizedBluetoothName($0.name) })

        for reading in readings {
            let normalizedName = normalizedBluetoothName(reading.name)
            let id = "BluetoothGATT:\(reading.id)"
            guard !normalizedName.isEmpty,
                  (0...100).contains(reading.percent),
                  seenIDs.insert(id).inserted,
                  seenNames.insert(normalizedName).inserted else {
                continue
            }
            let kind = knownKinds[normalizedName]
                ?? kind(product: reading.name,
                        primaryUsagePage: nil,
                        primaryUsage: nil,
                        usagePairs: [])
            result.append(PeripheralBatteryDevice(id: id,
                                                  name: reading.name,
                                                  percent: reading.percent,
                                                  kind: kind,
                                                  isCharging: reading.isCharging))
        }
        return sorted(result)
    }

    private static func connectedBluetoothEntries(from data: Data) -> [(String, [String: Any])] {
        guard !data.isEmpty,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let controllers = root["SPBluetoothDataType"] as? [Any] else {
            return []
        }

        var entries: [(String, [String: Any])] = []
        for controllerValue in controllers {
            guard let controller = dictionary(from: controllerValue),
                  let connected = controller["device_connected"] as? [Any] else {
                continue
            }
            for entryValue in connected {
                guard let entry = dictionary(from: entryValue) else { continue }
                for (name, propertiesValue) in entry {
                    guard let properties = dictionary(from: propertiesValue) else { continue }
                    entries.append((name, properties))
                }
            }
        }
        return entries
    }

    private static func normalizedBluetoothName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func bluetoothPercent(in properties: [String: Any]) -> Int? {
        for key in ["device_batteryLevelMain", "device_batteryLevel"] {
            if let percent = percent(from: properties[key]) {
                return percent
            }
        }

        let partKeys = [
            "device_batteryLevelLeft",
            "device_batteryLevelRight",
            "device_batteryLevelCase",
        ]
        var values = partKeys.compactMap { percent(from: properties[$0]) }
        let knownKeys = Set(partKeys + ["device_batteryLevelMain", "device_batteryLevel"])
        values += properties
            .filter { key, _ in key.hasPrefix("device_batteryLevel") && !knownKeys.contains(key) }
            .compactMap { percent(from: $0.value) }
        return values.min()
    }

    private static func dictionary(from value: Any) -> [String: Any]? {
        if let dictionary = value as? [String: Any] {
            return dictionary
        }
        if let dictionary = value as? NSDictionary {
            return dictionary as? [String: Any]
        }
        return nil
    }

    static func sorted(_ devices: [PeripheralBatteryDevice]) -> [PeripheralBatteryDevice] {
        devices.sorted {
            if $0.percent != $1.percent { return $0.percent < $1.percent }
            if $0.kind != $1.kind { return $0.kind < $1.kind }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    static func menuBarMetric(for devices: [PeripheralBatteryDevice]) -> (label: String, value: String)? {
        let devices = sorted(devices)
        guard let first = devices.first else { return nil }
        let extra = devices.count > 1 ? "+\(min(9, devices.count - 1))" : ""
        return (first.kind.menuLabel, "\(first.percent)%\(extra)")
    }
}

/// A cache keeps the time of its observation, including per-device sources:
/// refreshing HID does not make a cached Bluetooth percentage current.
struct PeripheralBatterySample: Equatable {
    var devices: [PeripheralBatteryDevice] = []
    var observedAt: [String: TimeInterval] = [:]
}

enum PeripheralBatteryRefreshPolicy {
    static func shouldStartBluetoothRefresh(now: TimeInterval,
                                            lastStartedAt: TimeInterval,
                                            lastFinishedAt: TimeInterval,
                                            isRunning: Bool,
                                            interval: TimeInterval) -> Bool {
        guard !isRunning else { return false }
        let lastAttempt = max(lastStartedAt, lastFinishedAt)
        return now - lastAttempt >= interval
    }
}
