// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Reads paired iPhone and iPad battery telemetry over USB and local Wi-Fi
/// using a user-installed `libimobiledevice` toolchain (MacPorts `/opt/local/bin`
/// or Homebrew `/opt/homebrew/bin`, `/usr/local/bin`). Zero third-party binaries
/// or OpenSSL libraries are embedded in Vorssaint.
enum IOSDeviceBatterySampler {
    static let defaultSearchPaths = [
        "/opt/local/bin",
        "/opt/homebrew/bin",
        "/usr/local/bin",
    ]

    struct DiscoveredUDID: Equatable {
        let udid: String
        let isNetwork: Bool
    }

    static func findTool(_ name: String,
                         searchPaths: [String] = defaultSearchPaths,
                         fileManager: FileManager = .default) -> String? {
        for dir in searchPaths {
            let candidate = (dir as NSString).appendingPathComponent(name)
            if fileManager.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    static var ideviceIDPath: String? { findTool("idevice_id") }
    static var ideviceInfoPath: String? { findTool("ideviceinfo") }

    static var isLibimobiledeviceAvailable: Bool {
        ideviceIDPath != nil && ideviceInfoPath != nil
    }

    static func preferredInstallCommand(fileManager: FileManager = .default) -> String? {
        if fileManager.isExecutableFile(atPath: "/opt/local/bin/port") {
            return "sudo /opt/local/bin/port install libimobiledevice"
        }
        if fileManager.isExecutableFile(atPath: "/opt/homebrew/bin/brew") {
            return "/opt/homebrew/bin/brew install libimobiledevice"
        }
        if fileManager.isExecutableFile(atPath: "/usr/local/bin/brew") {
            return "/usr/local/bin/brew install libimobiledevice"
        }
        return nil
    }

    /// Parses output from `idevice_id` (`-l`, `-n`, or combined default output
    /// listing `<udid> (USB)` / `<udid> (Network)`).
    static func parseDeviceIDs(_ output: String, defaultNetwork: Bool = false) -> [DiscoveredUDID] {
        var result: [DiscoveredUDID] = []
        var seen: [String: Int] = [:]
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("ERROR:") else { continue }
            let parts = trimmed.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            guard let first = parts.first else { continue }
            let udid = String(first)
            guard udid.count >= 16, udid.count <= 64,
                  !udid.hasPrefix("-"), !udid.hasSuffix("-"),
                  udid.allSatisfy({ $0.isHexDigit || $0 == "-" }) else { continue }
            let suffix = parts.count > 1 ? String(parts[1]).lowercased() : ""
            let isNetwork: Bool
            if suffix.contains("network") {
                isNetwork = true
            } else if suffix.contains("usb") {
                isNetwork = false
            } else {
                isNetwork = defaultNetwork
            }
            if let existingIndex = seen[udid] {
                // Prefer USB over Wi-Fi when the same device is reachable via both.
                if result[existingIndex].isNetwork && !isNetwork {
                    result[existingIndex] = DiscoveredUDID(udid: udid, isNetwork: false)
                }
            } else {
                seen[udid] = result.count
                result.append(DiscoveredUDID(udid: udid, isNetwork: isNetwork))
            }
        }
        return result
    }

    /// Parses `key: value` output produced by `ideviceinfo`.
    static func parseKeyValueOutput(_ output: String) -> [String: String] {
        var dict: [String: String] = [:]
        for rawLine in output.split(whereSeparator: \.isNewline) {
            guard let colon = rawLine.firstIndex(of: ":") else { continue }
            let key = rawLine[..<colon].trimmingCharacters(in: .whitespacesAndNewlines)
            let value = rawLine[rawLine.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
            if !key.isEmpty && !value.isEmpty {
                dict[key] = value
            }
        }
        return dict
    }

    static func parseBatteryDevice(deviceInfoOutput: String,
                                   batteryOutput: String,
                                   udid: String,
                                   isNetwork: Bool,
                                   now: Date = Date()) -> BatteryHubDevice? {
        let info = parseKeyValueOutput(deviceInfoOutput)
        let battery = parseKeyValueOutput(batteryOutput)
        guard let rawPercent = battery["BatteryCurrentCapacity"],
              let percent = PeripheralBatterySupport.percent(from: rawPercent) else {
            return nil
        }
        let productType = (info["ProductType"] ?? "").lowercased()
        let category: BatteryDeviceCategory
        let symbolName: String
        if productType.hasPrefix("ipad") {
            category = .ipad
            symbolName = "ipad"
        } else {
            category = .iphone
            symbolName = "iphone"
        }
        let name = info["DeviceName"].flatMap { $0.isEmpty ? nil : $0 }
            ?? (category == .ipad ? "iPad" : "iPhone")
        let isCharging = PeripheralBatterySupport.bool(from: battery["BatteryIsCharging"])
        let externalPower = PeripheralBatterySupport.bool(from: battery["ExternalConnected"]) || isCharging
        return BatteryHubDevice(
            id: "iOS:\(udid)",
            name: name,
            category: category,
            symbolName: symbolName,
            percent: percent,
            isCharging: isCharging,
            externalPower: externalPower,
            timeRemainingMinutes: nil,
            components: [],
            lastUpdated: now,
            isConnected: true,
            transport: isNetwork ? "Wi-Fi" : "USB"
        )
    }

    /// Queries all paired iPhones and iPads reachable over USB or local Wi-Fi.
    /// Runs synchronously on a background queue with strict per-call and total
    /// wall-clock deadlines.
    static func sampleAll(timeout: TimeInterval = 2.5,
                          maxTotalDuration: TimeInterval = 8.0,
                          now: Date = Date()) -> [BatteryHubDevice] {
        guard let idTool = ideviceIDPath, let infoTool = ideviceInfoPath else { return [] }
        let cancel = BoundedProcessCancellation()
        let deadline = ProcessInfo.processInfo.systemUptime + max(1.0, maxTotalDuration)

        func remainingBudget(cappedBy cap: TimeInterval) -> TimeInterval? {
            let remaining = deadline - ProcessInfo.processInfo.systemUptime
            guard remaining > 0.2 else { return nil }
            return min(cap, remaining)
        }

        guard let usbTimeout = remainingBudget(cappedBy: 1.5) else { return [] }
        let usbRes = BoundedProcessRunner.run(idTool, ["-l"], timeout: usbTimeout, maxOutputBytes: 64 * 1024, cancellation: cancel)
        var discovered = parseDeviceIDs(String(decoding: usbRes.output, as: UTF8.self), defaultNetwork: false)

        if let netTimeout = remainingBudget(cappedBy: 1.5) {
            let netRes = BoundedProcessRunner.run(idTool, ["-n"], timeout: netTimeout, maxOutputBytes: 64 * 1024, cancellation: cancel)
            let netDiscovered = parseDeviceIDs(String(decoding: netRes.output, as: UTF8.self), defaultNetwork: true)
            let usbIDs = Set(discovered.map(\.udid))
            for item in netDiscovered where !usbIDs.contains(item.udid) {
                discovered.append(item)
            }
        }

        var devices: [BatteryHubDevice] = []
        for item in discovered.prefix(6) {
            guard let infoTimeout = remainingBudget(cappedBy: timeout) else { break }
            var baseArgs = ["-u", item.udid]
            if item.isNetwork { baseArgs.append("-n") }

            let infoRes = BoundedProcessRunner.run(
                infoTool, baseArgs,
                timeout: infoTimeout, maxOutputBytes: 128 * 1024, cancellation: cancel
            )
            guard infoRes.status == 0 else { continue }
            guard let batteryTimeout = remainingBudget(cappedBy: timeout) else { break }
            let batteryRes = BoundedProcessRunner.run(
                infoTool, baseArgs + ["-q", "com.apple.mobile.battery"],
                timeout: batteryTimeout, maxOutputBytes: 64 * 1024, cancellation: cancel
            )
            guard batteryRes.status == 0 else { continue }
            let infoText = String(decoding: infoRes.output, as: UTF8.self)
            let batteryText = String(decoding: batteryRes.output, as: UTF8.self)
            if let device = parseBatteryDevice(
                deviceInfoOutput: infoText,
                batteryOutput: batteryText,
                udid: item.udid,
                isNetwork: item.isNetwork,
                now: now
            ) {
                devices.append(device)
            }
        }
        return devices
    }

    static func parseBonjourWiFiDeviceCount(_ output: String) -> Int {
        var instances = Set<String>()
        for line in output.split(whereSeparator: \.isNewline) where line.contains(" Add ") && line.contains("_apple-mobdev2._tcp.") {
            let parts = line.split(separator: " ", omittingEmptySubsequences: true)
            if let last = parts.last {
                instances.insert(String(last))
            }
        }
        return instances.count
    }

    /// Lightweight Bonjour check for Wi-Fi-sync-enabled iPhones/iPads on the
    /// local network (`_apple-mobdev2._tcp`). Uses `BoundedProcessRunner.run`
    /// so stdout drains continuously without pipe deadlocks or `Thread.sleep`.
    static func countLocalWiFiDevices(timeout: TimeInterval = 1.0) -> Int {
        let clampedTimeout = max(0.2, min(timeout, 2.0))
        let result = BoundedProcessRunner.run(
            "/usr/bin/dns-sd", ["-B", "_apple-mobdev2._tcp", "local."],
            timeout: clampedTimeout, maxOutputBytes: 64 * 1024
        )
        let text = String(decoding: result.output, as: UTF8.self)
        return parseBonjourWiFiDeviceCount(text)
    }
}
