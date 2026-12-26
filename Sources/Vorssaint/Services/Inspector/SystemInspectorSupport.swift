// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Pure models, parsers and validators for the Phase 7 Deep System Inspector:
/// - Hardware, CPU, GPU, DIMM memory & USB-C PD Charger profile
/// - Wi-Fi signal quality (RSSI/SNR), DNS presets, ping/jitter parser & scutil DNS parser
/// - APFS volume breakdown, Time Machine local snapshot parser & `lsof` Disk Unlocker parser
/// - USB / Thunderbolt device tree parser & USB 2.0 bottleneck detection
enum SystemInspectorSupport {
    // MARK: - 1. Hardware, GPU, DIMM & USB-C PD Profile

    struct GPUInfo: Identifiable, Equatable, Sendable {
        let id: String
        let name: String
        let vramLabel: String?
        let metalFamily: String?
        let vendor: String?
    }

    struct MemoryModuleInfo: Identifiable, Equatable, Sendable {
        let id: String
        let slot: String
        let sizeLabel: String
        let typeLabel: String
        let speedLabel: String
    }

    struct USBPDAdapterInfo: Equatable, Sendable {
        let watts: Int
        let voltageV: Double?
        let amperageA: Double?
        let name: String?
    }

    struct HardwareProfile: Equatable, Sendable {
        let modelName: String
        let modelIdentifier: String
        let serialNumber: String?
        let architecture: String
        let macOSVersion: String
        let macOSBuild: String
        let bootROM: String?
        let uptimeSeconds: TimeInterval
        let cpuBrand: String
        let physicalCores: Int
        let logicalCores: Int
        let performanceCores: Int?
        let efficiencyCores: Int?
        let l2CacheKB: Int?
        let l3CacheKB: Int?
        let totalMemoryGB: Double
        let gpus: [GPUInfo]
        let memoryModules: [MemoryModuleInfo]
        let adapterPD: USBPDAdapterInfo?
    }

    static func maskSerialNumber(_ serial: String?) -> String {
        guard let serial, !serial.isEmpty else { return "--" }
        guard serial.count > 4 else { return String(repeating: "•", count: serial.count) }
        let suffix = serial.suffix(4)
        return String(repeating: "•", count: max(4, serial.count - 4)) + suffix
    }

    static func formatUptime(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let days = total / 86_400
        let hours = (total % 86_400) / 3600
        let mins = (total % 3600) / 60
        if days > 0 { return "\(days)d \(hours)h \(mins)m" }
        if hours > 0 { return "\(hours)h \(mins)m" }
        return "\(mins)m"
    }

    /// Parses `system_profiler SPDisplaysDataType -json` into structured GPUs.
    static func parseGPUs(fromSystemProfilerJSON data: Data) -> [GPUInfo] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = root["SPDisplaysDataType"] as? [[String: Any]] else {
            return []
        }
        return list.enumerated().map { idx, item in
            let name = (item["sppci_model"] as? String)
                ?? (item["_name"] as? String)
                ?? "GPU \(idx + 1)"
            let vram = (item["spdisplays_vram"] as? String)
                ?? (item["spdisplays_vram_shared"] as? String)
            let metal = (item["spdisplays_mtlgpufamilysupport"] as? String)
                ?? (item["spdisplays_metal"] as? String)
            let vendor = item["spdisplays_vendor"] as? String
            return GPUInfo(id: "\(idx)-\(name)", name: name, vramLabel: vram, metalFamily: metal, vendor: vendor)
        }
    }

    /// Parses `system_profiler SPMemoryDataType -json` into DIMM modules (Intel)
    /// or Unified Memory summary (Apple Silicon).
    static func parseMemoryModules(fromSystemProfilerJSON data: Data) -> [MemoryModuleInfo] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = root["SPMemoryDataType"] as? [[String: Any]] else {
            return []
        }
        var modules: [MemoryModuleInfo] = []
        for (bankIdx, entry) in list.enumerated() {
            if let items = entry["_items"] as? [[String: Any]], !items.isEmpty {
                for (slotIdx, dimm) in items.enumerated() {
                    let slot = (dimm["_name"] as? String) ?? "Slot \(slotIdx + 1)"
                    let size = (dimm["dimm_size"] as? String) ?? "--"
                    let type = (dimm["dimm_type"] as? String) ?? ""
                    let speed = (dimm["dimm_speed"] as? String) ?? ""
                    modules.append(MemoryModuleInfo(
                        id: "\(bankIdx)-\(slotIdx)-\(slot)",
                        slot: slot,
                        sizeLabel: size,
                        typeLabel: type,
                        speedLabel: speed
                    ))
                }
            } else if let size = entry["SPMemoryDataType"] as? String ?? entry["dimm_type"] as? String {
                let type = (entry["dimm_type"] as? String) ?? "Unified"
                modules.append(MemoryModuleInfo(
                    id: "unified-\(bankIdx)",
                    slot: "Unified",
                    sizeLabel: size,
                    typeLabel: type,
                    speedLabel: (entry["dimm_manufacturer"] as? String) ?? ""
                ))
            }
        }
        return modules
    }

    // MARK: - 2. Wi-Fi, Signal Quality, Ping & DNS

    enum SignalQuality: String, Equatable, Sendable {
        case excellent
        case good
        case fair
        case weak
    }

    static func signalQuality(rssi: Int, noise: Int?) -> SignalQuality {
        let snr = noise.map { rssi - $0 }
        if rssi >= -55 && (snr ?? 35) >= 30 { return .excellent }
        if rssi >= -67 && (snr ?? 25) >= 20 { return .good }
        if rssi >= -75 && (snr ?? 15) >= 12 { return .fair }
        return .weak
    }

    struct WiFiDiagnostics: Equatable, Sendable {
        let isConnected: Bool
        let interfaceName: String
        let networkServiceName: String?
        let ssid: String?
        let bssid: String?
        let band: String?
        let channel: Int?
        let channelWidthMHz: Int?
        let phyMode: String?
        let security: String?
        let rssi: Int?
        let noise: Int?
        let txRateMbps: Double?
        let localIPv4: String?
        let gatewayIP: String?
        let dnsServers: [String]

        var snr: Int? {
            guard let rssi, let noise else { return nil }
            return rssi - noise
        }

        var quality: SignalQuality? {
            guard let rssi else { return nil }
            return SystemInspectorSupport.signalQuality(rssi: rssi, noise: noise)
        }
    }

    struct PingSummary: Equatable, Sendable {
        let host: String
        let minMs: Double
        let avgMs: Double
        let maxMs: Double
        let jitterMs: Double
        let packetLossPercent: Double
    }

    /// Parses standard macOS `/sbin/ping` output for packet loss and RTT stats.
    static func parsePingOutput(_ output: String, host: String) -> PingSummary? {
        var loss: Double = 100.0
        var minMs: Double?
        var avgMs: Double?
        var maxMs: Double?
        var stddevMs: Double?

        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.contains("packet loss") {
                if let pctToken = line.components(separatedBy: ",").first(where: { $0.contains("packet loss") }) {
                    let numStr = pctToken
                        .replacingOccurrences(of: "% packet loss", with: "")
                        .trimmingCharacters(in: .whitespaces)
                    if let parsed = Double(numStr) { loss = parsed }
                }
            }
            if line.hasPrefix("round-trip") || line.hasPrefix("rtt ") {
                if let eqIdx = line.firstIndex(of: "=") {
                    let rhs = line[line.index(after: eqIdx)...]
                        .trimmingCharacters(in: .whitespaces)
                        .components(separatedBy: " ").first ?? ""
                    let parts = rhs.split(separator: "/").compactMap { Double($0) }
                    if parts.count >= 4 {
                        minMs = parts[0]
                        avgMs = parts[1]
                        maxMs = parts[2]
                        stddevMs = parts[3]
                    }
                }
            }
        }
        guard let minMs, let avgMs, let maxMs else { return nil }
        return PingSummary(
            host: host,
            minMs: minMs,
            avgMs: avgMs,
            maxMs: maxMs,
            jitterMs: stddevMs ?? 0,
            packetLossPercent: loss
        )
    }

    static func parseActiveDNSServers(fromScutilOutput output: String) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("nameserver[") else { continue }
            if let colon = line.firstIndex(of: ":") {
                let ip = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                if !ip.isEmpty && seen.insert(ip).inserted {
                    result.append(ip)
                }
            }
        }
        return result
    }

    enum DNSPreset: String, CaseIterable, Identifiable, Sendable {
        case automaticDHCP
        case cloudflare
        case quad9
        case google
        case adGuard

        var id: String { rawValue }

        var title: String {
            switch self {
            case .automaticDHCP: return "DHCP (Auto)"
            case .cloudflare: return "Cloudflare 1.1.1.1"
            case .quad9: return "Quad9 9.9.9.9"
            case .google: return "Google 8.8.8.8"
            case .adGuard: return "AdGuard DNS"
            }
        }

        var servers: [String] {
            switch self {
            case .automaticDHCP: return ["Empty"]
            case .cloudflare: return ["1.1.1.1", "1.0.0.1"]
            case .quad9: return ["9.9.9.9", "149.112.112.112"]
            case .google: return ["8.8.8.8", "8.8.4.4"]
            case .adGuard: return ["94.140.14.14", "94.140.15.15"]
            }
        }
    }

    /// Strict validator for macOS `networksetup` service names before passing to shell.
    static func isSafeNetworkServiceName(_ name: String) -> Bool {
        guard !name.isEmpty, name.count <= 64 else { return false }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -_.()/"))
        return name.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    // MARK: - 3. Storage Volumes, APFS Snapshots & Smart Eject

    struct StorageVolumeDetail: Identifiable, Equatable, Sendable {
        let id: String
        let name: String
        let mountPath: String
        let totalGB: Double
        let usedGB: Double
        let purgeableGB: Double
        let realFreeGB: Double
        let isInternal: Bool
        let isEjectable: Bool

        var usedPercent: Int {
            guard totalGB > 0 else { return 0 }
            return min(100, max(0, Int((usedGB / totalGB * 100.0).rounded())))
        }
    }

    struct LocalSnapshotEntry: Identifiable, Equatable, Sendable {
        let dateStamp: String // strictly validated YYYY-MM-DD-HHMMSS
        let fullName: String

        var id: String { fullName }
    }

    static func isValidSnapshotDateStamp(_ stamp: String) -> Bool {
        // Exactly YYYY-MM-DD-HHMMSS (17 chars)
        let bytes = Array(stamp.utf8)
        guard bytes.count == 17 else { return false }
        for (idx, b) in bytes.enumerated() {
            if idx == 4 || idx == 7 || idx == 10 {
                guard b == UInt8(ascii: "-") else { return false }
            } else {
                guard b >= UInt8(ascii: "0") && b <= UInt8(ascii: "9") else { return false }
            }
        }
        return true
    }

    /// Parses `tmutil listlocalsnapshots /` output into validated snapshot entries.
    static func parseLocalSnapshots(_ output: String) -> [LocalSnapshotEntry] {
        var entries: [LocalSnapshotEntry] = []
        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard line.hasPrefix("com.apple.TimeMachine.") else { continue }
            let body = line
                .replacingOccurrences(of: "com.apple.TimeMachine.", with: "")
                .replacingOccurrences(of: ".local", with: "")
            if isValidSnapshotDateStamp(body) {
                entries.append(LocalSnapshotEntry(dateStamp: body, fullName: line))
            }
        }
        return entries.sorted { $0.dateStamp > $1.dateStamp }
    }

    struct DiskLockingProcess: Identifiable, Equatable, Sendable {
        let pid: Int32
        let command: String
        let samplePath: String?

        var id: Int32 { pid }
    }

    /// Parses `lsof +c 0 -F pcn <mountPoint>` field output into unique locking processes.
    static func parseLockingProcesses(fromLsofFieldOutput output: String) -> [DiskLockingProcess] {
        var result: [DiskLockingProcess] = []
        var seen = Set<Int32>()
        var currentPID: Int32?
        var currentCmd: String?
        var currentPath: String?

        func flush() {
            if let pid = currentPID, pid > 1, let cmd = currentCmd, !cmd.isEmpty, seen.insert(pid).inserted {
                result.append(DiskLockingProcess(pid: pid, command: cmd, samplePath: currentPath))
            }
            currentPID = nil
            currentCmd = nil
            currentPath = nil
        }

        for rawLine in output.components(separatedBy: .newlines) {
            guard let prefix = rawLine.first else { continue }
            let value = String(rawLine.dropFirst())
            switch prefix {
            case "p":
                flush()
                currentPID = Int32(value)
            case "c":
                currentCmd = value
            case "n":
                if currentPath == nil { currentPath = value }
            default:
                break
            }
        }
        flush()
        return result
    }

    // MARK: - 4. USB & Thunderbolt Device Tree + Bottleneck Detection

    struct USBDeviceDetail: Identifiable, Equatable, Sendable {
        let id: String
        let name: String
        let manufacturer: String?
        let speedLabel: String
        let speedMbps: Int
        let currentMA: Int?
        let vendorID: String?
        let productID: String?

        /// Flags high-bandwidth storage/capture/dock peripherals running at only USB 2.0 (<= 480 Mbps).
        var isUSB2Bottleneck: Bool {
            guard speedMbps > 0, speedMbps <= 480 else { return false }
            let lower = name.lowercased()
            let highSpeedKeywords = [
                "ssd", "nvme", "external", "storage", "disk", "drive", "enclosure",
                "t7", "t5", "t9", "sandisk", "crucial", "samsung", "wd ", "seagate",
                "lacie", "dock", "capture", "cam link", "ethernet", "2.5g", "gigabit",
            ]
            return highSpeedKeywords.contains { lower.contains($0) }
        }
    }

    static func parseSpeedMbps(from label: String) -> Int {
        let lower = label.lowercased()
        let digits = lower
            .components(separatedBy: CharacterSet(charactersIn: "0123456789.").inverted)
            .compactMap { Double($0) }
            .first ?? 0
        if lower.contains("gb/s") || lower.contains("gbps") {
            return Int((digits * 1000.0).rounded())
        }
        if lower.contains("mb/s") || lower.contains("mbps") {
            return Int(digits.rounded())
        }
        return 0
    }

    static func parseUSBTree(fromSystemProfilerJSON data: Data) -> [USBDeviceDetail] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let buses = root["SPUSBDataType"] as? [[String: Any]] else {
            return []
        }
        var out: [USBDeviceDetail] = []
        var counter = 0

        func walk(_ node: [String: Any], depth: Int) {
            if depth > 0 {
                let name = (node["_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "USB Device"
                let lower = name.lowercased()
                let isGenericHub = lower.contains("root hub") || lower.contains("host controller")
                if !isGenericHub {
                    let speedLabel = (node["device_speed"] as? String) ?? ""
                    let speedMbps = parseSpeedMbps(from: speedLabel)
                    let mfr = node["manufacturer"] as? String
                    let vid = node["vendor_id"] as? String
                    let pid = node["product_id"] as? String
                    let currentStr = (node["bus_power_used"] as? String) ?? (node["bus_power"] as? String)
                    let currentMA = currentStr.flatMap {
                        Int($0.components(separatedBy: CharacterSet.decimalDigits.inverted).joined())
                    }
                    counter += 1
                    out.append(USBDeviceDetail(
                        id: "\(counter)-\(name)",
                        name: name,
                        manufacturer: mfr,
                        speedLabel: speedLabel.isEmpty ? "--" : speedLabel,
                        speedMbps: speedMbps,
                        currentMA: currentMA,
                        vendorID: vid,
                        productID: pid
                    ))
                }
            }
            if let children = node["_items"] as? [[String: Any]] {
                for child in children {
                    walk(child, depth: depth + 1)
                }
            }
        }

        for bus in buses {
            walk(bus, depth: 0)
        }
        return out
    }
}
