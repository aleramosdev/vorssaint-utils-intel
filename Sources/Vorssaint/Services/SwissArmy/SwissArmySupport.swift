// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import CryptoKit
import Foundation
import Security

/// Pure models, engines, validators and parsers for Phase 8 — Swiss Army & Smart Automations:
/// 1. Smart Automations ("When X happens -> Do Y")
/// 2. Startup Items Manager (LaunchAgents / LaunchDaemons plist parser & path validator)
/// 3. Offline Dev Toolbox (UUID, ULID, Password, Base64, SHA-256, JWT, Unix Timestamp, JSON)
/// 4. `/etc/hosts` Profile Block Switcher
/// 5. Wake-on-LAN MAC parser & 102-byte Magic Packet builder
/// 6. Screen Ruler pixel/point/angle geometry & Shift axis snap
enum SwissArmySupport {
    // MARK: - 1. Smart Automations ("When X -> Do Y")

    enum AutomationTrigger: Codable, Equatable, Hashable, Sendable {
        case externalDisplayConnected
        case externalDisplayDisconnected
        case powerSourceBattery
        case powerSourceAC
        case wifiConnected(ssid: String)
        case appLaunched(bundleID: String)
        case appTerminated(bundleID: String)
    }

    enum AutomationAction: Codable, Equatable, Hashable, Sendable {
        case applyWorkspaceProfile(profileID: UUID, profileName: String)
        case setKeepAwake(enabled: Bool)
        case setTactileAudio(enabled: Bool)
        case setThermalPreset(preset: String)
        case applyDNSPreset(preset: String)
        case setDarkMode(enabled: Bool)
    }

    struct AutomationRule: Codable, Identifiable, Equatable, Sendable {
        let id: UUID
        var name: String
        var isEnabled: Bool
        var trigger: AutomationTrigger
        var action: AutomationAction
        var lastTriggeredAt: Date?

        init(id: UUID = UUID(),
             name: String,
             isEnabled: Bool = true,
             trigger: AutomationTrigger,
             action: AutomationAction,
             lastTriggeredAt: Date? = nil) {
            self.id = id
            self.name = name
            self.isEnabled = isEnabled
            self.trigger = trigger
            self.action = action
            self.lastTriggeredAt = lastTriggeredAt
        }
    }

    enum AutomationEvent: Equatable, Sendable {
        case externalDisplayConnected
        case externalDisplayDisconnected
        case powerSourceBattery
        case powerSourceAC
        case wifiConnected(ssid: String)
        case appLaunched(bundleID: String)
        case appTerminated(bundleID: String)
    }

    /// Returns all enabled rules matching a given runtime event (case-insensitive for SSID/bundleID).
    static func matchingRules(_ rules: [AutomationRule], for event: AutomationEvent) -> [AutomationRule] {
        rules.filter { rule in
            guard rule.isEnabled else { return false }
            switch (rule.trigger, event) {
            case (.externalDisplayConnected, .externalDisplayConnected),
                 (.externalDisplayDisconnected, .externalDisplayDisconnected),
                 (.powerSourceBattery, .powerSourceBattery),
                 (.powerSourceAC, .powerSourceAC):
                return true
            case let (.wifiConnected(expected), .wifiConnected(actual)):
                let lhs = expected.trimmingCharacters(in: .whitespacesAndNewlines)
                let rhs = actual.trimmingCharacters(in: .whitespacesAndNewlines)
                return !lhs.isEmpty && lhs.caseInsensitiveCompare(rhs) == .orderedSame
            case let (.appLaunched(expected), .appLaunched(actual)),
                 let (.appTerminated(expected), .appTerminated(actual)):
                let lhs = expected.trimmingCharacters(in: .whitespacesAndNewlines)
                let rhs = actual.trimmingCharacters(in: .whitespacesAndNewlines)
                return !lhs.isEmpty && lhs.caseInsensitiveCompare(rhs) == .orderedSame
            default:
                return false
            }
        }
    }

    static func encodeRules(_ rules: [AutomationRule]) -> Data? {
        try? JSONEncoder().encode(rules)
    }

    static func decodeRules(from data: Data?) -> [AutomationRule] {
        guard let data, !data.isEmpty else { return [] }
        return (try? JSONDecoder().decode([AutomationRule].self, from: data)) ?? []
    }

    // MARK: - 2. Startup Items (LaunchAgents & LaunchDaemons)

    enum StartupScope: String, CaseIterable, Identifiable, Sendable {
        case userAgent
        case globalAgent
        case globalDaemon

        var id: String { rawValue }
    }

    struct StartupItem: Identifiable, Equatable, Sendable {
        let id: String
        let label: String
        let program: String
        let scope: StartupScope
        let plistPath: String
        let runAtLoad: Bool
        let keepAlive: Bool
        let isDisabled: Bool
        let isAppleSystem: Bool
    }

    /// Strictly allows only third-party LaunchAgents / LaunchDaemons paths (never `/System/Library`).
    static func isManagedStartupPlistPath(_ path: String, homeDirectory: String = NSHomeDirectory()) -> Bool {
        guard path.hasSuffix(".plist"), !path.contains("..") else { return false }
        if path.hasPrefix("/System/") { return false }
        let userAgents = (homeDirectory as NSString).appendingPathComponent("Library/LaunchAgents/")
        return path.hasPrefix(userAgents)
            || path.hasPrefix("/Library/LaunchAgents/")
            || path.hasPrefix("/Library/LaunchDaemons/")
    }

    /// Strict validator for launchd labels before passing to `launchctl`.
    static func isSafeLaunchLabel(_ label: String) -> Bool {
        guard !label.isEmpty, label.count <= 160 else { return false }
        guard !label.hasPrefix("com.apple.") else { return false }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-"))
        return label.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    static func parseLaunchPlist(_ dict: [String: Any],
                                 path: String,
                                 scope: StartupScope,
                                 disabledOverrides: Set<String> = []) -> StartupItem? {
        guard let label = (dict["Label"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !label.isEmpty else {
            return nil
        }
        let program: String = {
            if let prog = dict["Program"] as? String, !prog.isEmpty { return prog }
            if let args = dict["ProgramArguments"] as? [String], let first = args.first, !first.isEmpty {
                return first
            }
            return label
        }()
        let runAtLoad = (dict["RunAtLoad"] as? Bool) ?? false
        let keepAlive: Bool = {
            if let b = dict["KeepAlive"] as? Bool { return b }
            if let d = dict["KeepAlive"] as? [String: Any] { return !d.isEmpty }
            return false
        }()
        let plistDisabled = (dict["Disabled"] as? Bool) ?? false
        let isDisabled = plistDisabled || disabledOverrides.contains(label)
        let isApple = label.hasPrefix("com.apple.")
        return StartupItem(
            id: "\(scope.rawValue)::\(label)::\(path)",
            label: label,
            program: program,
            scope: scope,
            plistPath: path,
            runAtLoad: runAtLoad,
            keepAlive: keepAlive,
            isDisabled: isDisabled,
            isAppleSystem: isApple
        )
    }

    // MARK: - 3. Offline Dev Toolbox

    struct DevToolboxAnswer: Equatable, Sendable {
        let title: String
        let detail: String
        let copyValue: String
        let symbol: String
    }

    /// Evaluates inline Command Bar dev queries (100% offline):
    /// `uuid`, `ulid`, `pw [len]`, `b64e <text>`, `b64d <b64>`, `sha256 <text>`,
    /// `jwt <token>`, `ts <epoch|now>`, `json <raw>`.
    static func evaluateDevToolboxQuery(_ rawQuery: String, now: Date = Date()) -> DevToolboxAnswer? {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()

        if lower == "uuid" {
            let value = generateUUID()
            return DevToolboxAnswer(title: value, detail: "UUID v4", copyValue: value, symbol: "number.square")
        }
        if lower == "ulid" {
            let value = generateULID(date: now)
            return DevToolboxAnswer(title: value, detail: "ULID", copyValue: value, symbol: "barcode")
        }
        if lower == "pw" || lower == "password" || lower.hasPrefix("pw ") || lower.hasPrefix("password ") {
            let parts = trimmed.split(separator: " ")
            let length = parts.count >= 2 ? (Int(parts[1]) ?? 20) : 20
            let clamped = min(64, max(8, length))
            let pw = generatePassword(length: clamped)
            return DevToolboxAnswer(title: pw, detail: "Secure Password (\(clamped) chars)", copyValue: pw, symbol: "key.fill")
        }
        if lower.hasPrefix("b64e ") {
            let payload = String(trimmed.dropFirst(5))
            guard !payload.isEmpty else { return nil }
            let encoded = encodeBase64(payload)
            return DevToolboxAnswer(title: encoded, detail: "Base64 Encoded", copyValue: encoded, symbol: "chevron.left.forwardslash.chevron.right")
        }
        if lower.hasPrefix("b64d ") {
            let payload = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let decoded = decodeBase64(payload) else { return nil }
            return DevToolboxAnswer(title: decoded, detail: "Base64 Decoded", copyValue: decoded, symbol: "chevron.left.forwardslash.chevron.right")
        }
        if lower.hasPrefix("sha256 ") {
            let payload = String(trimmed.dropFirst(7))
            guard !payload.isEmpty else { return nil }
            let hash = sha256Hex(payload)
            return DevToolboxAnswer(title: hash, detail: "SHA-256 Digest", copyValue: hash, symbol: "lock.shield")
        }
        if lower.hasPrefix("jwt ") {
            let token = String(trimmed.dropFirst(4)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let decoded = decodeJWT(token, now: now) else { return nil }
            let singleLine = decoded.payloadPretty.replacingOccurrences(of: "\n", with: " ")
            let status = decoded.isExpired == true ? "JWT (EXPIRED)" : "JWT Payload"
            return DevToolboxAnswer(title: singleLine, detail: status, copyValue: decoded.payloadPretty, symbol: "checkmark.seal")
        }
        if lower == "ts" || lower == "ts now" || lower == "epoch" || lower == "epoch now" {
            let secs = Int64(now.timeIntervalSince1970)
            let iso = formatISO8601(now)
            return DevToolboxAnswer(title: "\(secs)", detail: "Unix Epoch (\(iso))", copyValue: "\(secs)", symbol: "clock")
        }
        if lower.hasPrefix("ts ") || lower.hasPrefix("epoch ") {
            let arg = trimmed.split(separator: " ", maxSplits: 1).dropFirst().first.map(String.init) ?? ""
            guard let formatted = convertUnixTimestamp(arg) else { return nil }
            return DevToolboxAnswer(title: formatted.isoUTC, detail: "Local: \(formatted.localDisplay)", copyValue: formatted.isoUTC, symbol: "clock")
        }
        if lower.hasPrefix("json ") {
            let body = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let pretty = formatJSON(body) else { return nil }
            let preview = pretty.replacingOccurrences(of: "\n", with: " ")
            return DevToolboxAnswer(title: preview, detail: "Valid JSON (Copy Pretty)", copyValue: pretty, symbol: "curlybraces")
        }
        return nil
    }

    static func generateUUID() -> String {
        UUID().uuidString.lowercased()
    }

    /// Generates a 26-char Crockford Base32 ULID (48-bit ms timestamp + 80-bit CSPRNG entropy).
    static func generateULID(date: Date = Date()) -> String {
        let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
        var ms = UInt64(max(0, Int64(date.timeIntervalSince1970 * 1000.0)))
        var timeChars = [Character](repeating: "0", count: 10)
        for i in stride(from: 9, through: 0, by: -1) {
            timeChars[i] = alphabet[Int(ms & 0x1F)]
            ms >>= 5
        }
        var randomBytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, randomBytes.count, &randomBytes)
        var randChars = [Character](repeating: "0", count: 16)
        for i in 0..<16 {
            randChars[i] = alphabet[Int(randomBytes[i] & 0x1F)]
        }
        return String(timeChars) + String(randChars)
    }

    static func generatePassword(length: Int = 20) -> String {
        let clamped = min(64, max(8, length))
        let charset = Array("ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#$%^&*-_+=")
        var bytes = [UInt8](repeating: 0, count: clamped)
        _ = SecRandomCopyBytes(kSecRandomDefault, clamped, &bytes)
        return String(bytes.map { charset[Int($0) % charset.count] })
    }

    static func encodeBase64(_ text: String) -> String {
        Data(text.utf8).base64EncodedString()
    }

    static func decodeBase64(_ encoded: String) -> String? {
        var padded = encoded
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let rem = padded.count % 4
        if rem != 0 {
            padded += String(repeating: "=", count: 4 - rem)
        }
        guard let data = Data(base64Encoded: padded),
              let str = String(data: data, encoding: .utf8) else {
            return nil
        }
        return str
    }

    static func sha256Hex(_ text: String) -> String {
        let digest = SHA256.hash(data: Data(text.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    struct DecodedJWT: Equatable, Sendable {
        let headerPretty: String
        let payloadPretty: String
        let expiresAt: Date?
        let isExpired: Bool?
    }

    static func decodeJWT(_ token: String, now: Date = Date()) -> DecodedJWT? {
        let parts = token.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".")
        guard parts.count >= 2,
              let headerStr = decodeBase64(String(parts[0])),
              let payloadStr = decodeBase64(String(parts[1])),
              let headerPretty = formatJSON(headerStr),
              let payloadPretty = formatJSON(payloadStr) else {
            return nil
        }
        var expDate: Date?
        if let payloadData = payloadStr.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: payloadData) as? [String: Any],
           let expNum = obj["exp"] as? Double {
            expDate = Date(timeIntervalSince1970: expNum)
        } else if let payloadData = payloadStr.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: payloadData) as? [String: Any],
                  let expInt = obj["exp"] as? Int64 {
            expDate = Date(timeIntervalSince1970: TimeInterval(expInt))
        }
        let expired = expDate.map { $0 < now }
        return DecodedJWT(headerPretty: headerPretty, payloadPretty: payloadPretty, expiresAt: expDate, isExpired: expired)
    }

    static func formatJSON(_ raw: String) -> String? {
        guard let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
              JSONSerialization.isValidJSONObject(obj),
              let out = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]),
              let str = String(data: out, encoding: .utf8) else {
            return nil
        }
        return str
    }

    static func minifyJSON(_ raw: String) -> String? {
        guard let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
              JSONSerialization.isValidJSONObject(obj),
              let out = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]),
              let str = String(data: out, encoding: .utf8) else {
            return nil
        }
        return str
    }

    struct TimestampConversion: Equatable, Sendable {
        let unixSeconds: Int64
        let isoUTC: String
        let localDisplay: String
    }

    static func convertUnixTimestamp(_ input: String) -> TimestampConversion? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let raw = Double(trimmed), raw.isFinite else { return nil }
        // Treat >= 10^11 as milliseconds (typical JS epoch ms)
        let seconds = abs(raw) >= 100_000_000_000 ? raw / 1000.0 : raw
        let date = Date(timeIntervalSince1970: seconds)
        let iso = formatISO8601(date)
        let localFmt = DateFormatter()
        localFmt.dateStyle = .medium
        localFmt.timeStyle = .medium
        return TimestampConversion(unixSeconds: Int64(seconds), isoUTC: iso, localDisplay: localFmt.string(from: date))
    }

    static func formatISO8601(_ date: Date) -> String {
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withInternetDateTime]
        return fmt.string(from: date)
    }

    // MARK: - 4. `/etc/hosts` Profile Switcher

    struct HostsProfile: Codable, Identifiable, Equatable, Sendable {
        let id: UUID
        var name: String
        var entries: String

        init(id: UUID = UUID(), name: String, entries: String) {
            self.id = id
            self.name = name
            self.entries = entries
        }
    }

    static let hostsBlockBeginPrefix = "# >>> VORSSAINT-HOSTS-PROFILE:"
    static let hostsBlockEnd = "# <<< VORSSAINT-HOSTS-PROFILE <<<"

    /// Validates that each non-empty, non-comment line looks like a safe IP + hostname mapping.
    static func isSafeHostsEntries(_ text: String) -> Bool {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".:-_ \t#"))
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            guard line.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return false }
            let cols = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard cols.count >= 2 else { return false }
        }
        return true
    }

    /// Replaces or appends the Vorssaint-managed block in `/etc/hosts` without touching system lines.
    static func applyHostsProfileBlock(currentHosts: String, profile: HostsProfile?) -> String {
        var keptLines: [String] = []
        var insideBlock = false
        for line in currentHosts.components(separatedBy: .newlines) {
            if line.hasPrefix(hostsBlockBeginPrefix) {
                insideBlock = true
                continue
            }
            if insideBlock {
                if line.trimmingCharacters(in: .whitespaces) == hostsBlockEnd {
                    insideBlock = false
                }
                continue
            }
            keptLines.append(line)
        }
        while let last = keptLines.last, last.trimmingCharacters(in: .whitespaces).isEmpty {
            keptLines.removeLast()
        }
        guard let profile else {
            return keptLines.joined(separator: "\n") + "\n"
        }
        let cleanName = profile.name
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let body = profile.entries.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else {
            return keptLines.joined(separator: "\n") + "\n"
        }
        var output = keptLines
        output.append("")
        output.append("\(hostsBlockBeginPrefix) \(cleanName) >>>")
        output.append(body)
        output.append(hostsBlockEnd)
        return output.joined(separator: "\n") + "\n"
    }

    static func activeHostsProfileName(in hostsContent: String) -> String? {
        for line in hostsContent.components(separatedBy: .newlines) {
            if line.hasPrefix(hostsBlockBeginPrefix) {
                let raw = line
                    .replacingOccurrences(of: hostsBlockBeginPrefix, with: "")
                    .replacingOccurrences(of: ">>>", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                return raw.isEmpty ? nil : raw
            }
        }
        return nil
    }

    static func encodeHostsProfiles(_ profiles: [HostsProfile]) -> Data? {
        try? JSONEncoder().encode(profiles)
    }

    static func decodeHostsProfiles(from data: Data?) -> [HostsProfile] {
        guard let data, !data.isEmpty else { return [] }
        return (try? JSONDecoder().decode([HostsProfile].self, from: data)) ?? []
    }

    // MARK: - 5. Wake-on-LAN (Magic Packet Builder)

    struct WOLHost: Codable, Identifiable, Equatable, Sendable {
        let id: UUID
        var name: String
        var macAddress: String
        var broadcastIP: String
        var port: UInt16

        init(id: UUID = UUID(),
             name: String,
             macAddress: String,
             broadcastIP: String = "255.255.255.255",
             port: UInt16 = 9) {
            self.id = id
            self.name = name
            self.macAddress = macAddress
            self.broadcastIP = broadcastIP
            self.port = port
        }
    }

    /// Parses `AA:BB:CC:DD:EE:FF` or `AA-BB-CC-DD-EE-FF` into 6 bytes.
    static func parseMACAddress(_ mac: String) -> [UInt8]? {
        let cleaned = mac.trimmingCharacters(in: .whitespacesAndNewlines)
        let separator: Character = cleaned.contains(":") ? ":" : "-"
        let parts = cleaned.split(separator: separator)
        guard parts.count == 6 else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(6)
        for part in parts {
            guard part.count == 2, let byte = UInt8(part, radix: 16) else { return nil }
            bytes.append(byte)
        }
        return bytes
    }

    /// Builds a standard 102-byte Wake-on-LAN Magic Packet (`6 x 0xFF` + `16 x MAC`).
    static func buildMagicPacket(macAddress: String) -> Data? {
        guard let macBytes = parseMACAddress(macAddress) else { return nil }
        var packet = Data(repeating: 0xFF, count: 6)
        packet.reserveCapacity(102)
        for _ in 0..<16 {
            packet.append(contentsOf: macBytes)
        }
        return packet
    }

    static func isValidIPv4(_ ip: String) -> Bool {
        let parts = ip.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".")
        guard parts.count == 4 else { return false }
        return parts.allSatisfy { part in
            guard let v = Int(part), (0...255).contains(v) else { return false }
            return true
        }
    }

    static func encodeWOLHosts(_ hosts: [WOLHost]) -> Data? {
        try? JSONEncoder().encode(hosts)
    }

    static func decodeWOLHosts(from data: Data?) -> [WOLHost] {
        guard let data, !data.isEmpty else { return [] }
        return (try? JSONDecoder().decode([WOLHost].self, from: data)) ?? []
    }

    // MARK: - 6. Screen Ruler Geometry

    struct RulerMeasurement: Equatable, Sendable {
        let dxPt: Double
        let dyPt: Double
        let distancePt: Double
        let dxPx: Double
        let dyPx: Double
        let distancePx: Double
        let angleDegrees: Double
    }

    /// Snaps endpoint to nearest 0/45/90-degree axis when Shift is held.
    static func snappedPoint(from start: CGPoint, to end: CGPoint, snapAxes: Bool) -> CGPoint {
        guard snapAxes else { return end }
        let dx = Double(end.x - start.x)
        let dy = Double(end.y - start.y)
        let len = hypot(dx, dy)
        guard len > 0.5 else { return end }
        let angle = atan2(dy, dx)
        let step = Double.pi / 4.0 // 45 deg increments
        let snappedAngle = (angle / step).rounded() * step
        return CGPoint(
            x: start.x + CGFloat(cos(snappedAngle) * len),
            y: start.y + CGFloat(sin(snappedAngle) * len)
        )
    }

    static func measure(from start: CGPoint, to end: CGPoint, scaleFactor: Double) -> RulerMeasurement {
        let scale = max(1.0, scaleFactor)
        let dx = abs(Double(end.x - start.x))
        let dy = abs(Double(end.y - start.y))
        let dist = hypot(dx, dy)
        let rawAngle = atan2(Double(end.y - start.y), Double(end.x - start.x)) * 180.0 / Double.pi
        let normalizedAngle = rawAngle < 0 ? rawAngle + 360.0 : rawAngle
        return RulerMeasurement(
            dxPt: dx,
            dyPt: dy,
            distancePt: dist,
            dxPx: dx * scale,
            dyPx: dy * scale,
            distancePx: dist * scale,
            angleDegrees: normalizedAngle
        )
    }
}
