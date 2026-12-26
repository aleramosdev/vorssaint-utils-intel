// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

/// Manages saved Wake-on-LAN hosts (sending real 102-byte UDP Magic Packets)
/// and `/etc/hosts` Profile Switching with automatic local backup.
final class WakeOnLANService: ObservableObject {
    static let shared = WakeOnLANService()

    private let queue = DispatchQueue(label: "dev.aleramos.vorssaint.swissarmy.wol", qos: .userInitiated)

    @Published private(set) var hosts: [SwissArmySupport.WOLHost] = []
    @Published private(set) var lastWOLStatus: String?

    @Published private(set) var hostsProfiles: [SwissArmySupport.HostsProfile] = []
    @Published private(set) var activeHostsProfileName: String?
    @Published private(set) var lastHostsStatus: String?

    private init() {
        load()
        refreshActiveHostsProfile()
    }

    // MARK: - Wake-on-LAN Hosts

    @discardableResult
    func addHost(name: String, macAddress: String, broadcastIP: String = "255.255.255.255", port: UInt16 = 9) -> Bool {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty,
              SwissArmySupport.parseMACAddress(macAddress) != nil,
              SwissArmySupport.isValidIPv4(broadcastIP) else {
            return false
        }
        let host = SwissArmySupport.WOLHost(
            name: cleanName,
            macAddress: macAddress.uppercased().trimmingCharacters(in: .whitespacesAndNewlines),
            broadcastIP: broadcastIP.trimmingCharacters(in: .whitespacesAndNewlines),
            port: port
        )
        hosts.append(host)
        persistWOL()
        return true
    }

    func deleteHost(_ id: UUID) {
        hosts.removeAll { $0.id == id }
        persistWOL()
    }

    func sendWakePacket(to host: SwissArmySupport.WOLHost, successLabel: String, failureLabel: String) {
        guard let packet = SwissArmySupport.buildMagicPacket(macAddress: host.macAddress),
              SwissArmySupport.isValidIPv4(host.broadcastIP) else {
            DispatchQueue.main.async { self.lastWOLStatus = failureLabel }
            return
        }

        queue.async { [weak self] in
            let ok = Self.sendUDPBroadcast(packet: packet, ip: host.broadcastIP, port: host.port)
            DispatchQueue.main.async {
                self?.lastWOLStatus = ok ? "\(successLabel): \(host.name)" : failureLabel
            }
        }
    }

    private static func sendUDPBroadcast(packet: Data, ip: String, port: UInt16) -> Bool {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return false }
        defer { close(fd) }

        var broadcastEnable: Int32 = 1
        guard setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &broadcastEnable, socklen_t(MemoryLayout<Int32>.size)) == 0 else {
            return false
        }

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        guard inet_pton(AF_INET, ip, &addr.sin_addr) == 1 else { return false }

        let sent: Int = packet.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return -1 }
            return withUnsafePointer(to: &addr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                    sendto(fd, base, packet.count, 0, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        return sent == packet.count
    }

    // MARK: - `/etc/hosts` Profiles

    func refreshActiveHostsProfile() {
        queue.async { [weak self] in
            let content = (try? String(contentsOfFile: "/etc/hosts", encoding: .utf8)) ?? ""
            let active = SwissArmySupport.activeHostsProfileName(in: content)
            DispatchQueue.main.async {
                self?.activeHostsProfileName = active
            }
        }
    }

    @discardableResult
    func addHostsProfile(name: String, entries: String) -> Bool {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty, SwissArmySupport.isSafeHostsEntries(entries) else { return false }
        hostsProfiles.append(SwissArmySupport.HostsProfile(name: cleanName, entries: entries))
        persistHostsProfiles()
        return true
    }

    func deleteHostsProfile(_ id: UUID) {
        hostsProfiles.removeAll { $0.id == id }
        persistHostsProfiles()
    }

    func applyHostsProfile(_ profile: SwissArmySupport.HostsProfile?,
                           adminPrompt: String,
                           doneLabel: String) {
        if let profile, !SwissArmySupport.isSafeHostsEntries(profile.entries) { return }

        queue.async { [weak self] in
            let current = (try? String(contentsOfFile: "/etc/hosts", encoding: .utf8)) ?? ""
            // Create local automatic backup under Application Support before any write.
            Self.backupCurrentHosts(current)

            let updated = SwissArmySupport.applyHostsProfileBlock(currentHosts: current, profile: profile)
            let tempURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("vorssaint-hosts-\(UUID().uuidString).tmp")
            do {
                try updated.write(to: tempURL, atomically: true, encoding: .utf8)
            } catch {
                return
            }

            let escapedTemp = tempURL.path.replacingOccurrences(of: "'", with: "'\\''")
            let cmd = "/bin/cp '\(escapedTemp)' /etc/hosts && /bin/chmod 644 /etc/hosts && /usr/bin/dscacheutil -flushcache && /usr/bin/killall -HUP mDNSResponder"
            AdminShell.run(cmd, prompt: adminPrompt) { ok in
                try? FileManager.default.removeItem(at: tempURL)
                DispatchQueue.main.async {
                    if ok {
                        self?.activeHostsProfileName = profile?.name
                        self?.lastHostsStatus = doneLabel
                    }
                }
            }
        }
    }

    private static func backupCurrentHosts(_ content: String) {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        guard let dir = appSupport?.appendingPathComponent("Vorssaint/hosts-backups", isDirectory: true) else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let stamp = Int(Date().timeIntervalSince1970)
        let file = dir.appendingPathComponent("hosts-\(stamp).bak")
        try? content.write(to: file, atomically: true, encoding: .utf8)
    }

    // MARK: - Persistence

    private func load() {
        hosts = SwissArmySupport.decodeWOLHosts(from: UserDefaults.standard.data(forKey: DefaultsKey.wolHostsData))
        hostsProfiles = SwissArmySupport.decodeHostsProfiles(from: UserDefaults.standard.data(forKey: DefaultsKey.hostsProfilesData))
    }

    private func persistWOL() {
        if let data = SwissArmySupport.encodeWOLHosts(hosts) {
            UserDefaults.standard.set(data, forKey: DefaultsKey.wolHostsData)
        }
    }

    private func persistHostsProfiles() {
        if let data = SwissArmySupport.encodeHostsProfiles(hostsProfiles) {
            UserDefaults.standard.set(data, forKey: DefaultsKey.hostsProfilesData)
        }
    }
}
