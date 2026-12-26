// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreWLAN
import Darwin
import Foundation
import IOKit
import OSLog

/// Live runtime service for the Phase 7 Deep System Inspector:
/// - Mac Hardware, CPU, GPU, DIMM memory & USB-C PD Charger profiling
/// - Wi-Fi & Network diagnostics (CoreWLAN, gateway, DNS, Ping/Jitter, DNS presets, opt-in Public IP)
/// - Storage APFS breakdown, NVMe SMART health, Time Machine local snapshots & Smart Eject / Disk Unlocker
/// - USB & Thunderbolt device tree with USB 2.0 bottleneck warnings
final class SystemInspectorService: ObservableObject {
    static let shared = SystemInspectorService()

    private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "VorssaintUtilsIntel",
                             category: "SystemInspector")
    private let hardwareQueue = DispatchQueue(label: "dev.aleramos.vorssaint.inspector.hardware", qos: .userInitiated)
    private let networkQueue = DispatchQueue(label: "dev.aleramos.vorssaint.inspector.network", qos: .userInitiated)
    private let storageQueue = DispatchQueue(label: "dev.aleramos.vorssaint.inspector.storage", qos: .userInitiated)
    private let usbQueue = DispatchQueue(label: "dev.aleramos.vorssaint.inspector.usb", qos: .userInitiated)

    // MARK: - Published State

    @Published private(set) var hardware: SystemInspectorSupport.HardwareProfile?
    @Published private(set) var isRefreshingHardware = false

    @Published private(set) var wifi: SystemInspectorSupport.WiFiDiagnostics?
    @Published private(set) var isRefreshingNetwork = false
    @Published private(set) var gatewayPing: SystemInspectorSupport.PingSummary?
    @Published private(set) var internetPing: SystemInspectorSupport.PingSummary?
    @Published private(set) var isRunningPing = false
    @Published private(set) var publicIP: String?
    @Published private(set) var isFetchingPublicIP = false
    @Published private(set) var networkActionStatus: String?

    @Published private(set) var volumes: [SystemInspectorSupport.StorageVolumeDetail] = []
    @Published private(set) var localSnapshots: [SystemInspectorSupport.LocalSnapshotEntry] = []
    @Published private(set) var isRefreshingStorage = false
    @Published private(set) var deletingSnapshotStamp: String?
    @Published private(set) var lockingProcessesByVolume: [String: [SystemInspectorSupport.DiskLockingProcess]] = [:]
    @Published private(set) var isEjecting = false
    @Published private(set) var ejectStatusMessage: String?

    @Published private(set) var usbDevices: [SystemInspectorSupport.USBDeviceDetail] = []
    @Published private(set) var isRefreshingUSB = false

    private init() {}

    func refreshAll() {
        refreshHardware()
        refreshNetwork()
        refreshStorage()
        refreshUSB()
    }

    // MARK: - 1. Hardware Deep Profiler

    func refreshHardware() {
        guard !isRefreshingHardware else { return }
        DispatchQueue.main.async { self.isRefreshingHardware = true }

        hardwareQueue.async { [weak self] in
            guard let self else { return }
            let modelID = Self.sysctlString("hw.model") ?? "Mac"
            let cpuBrand = Self.sysctlString("machdep.cpu.brand_string") ?? modelID
            let physCores = Self.sysctlInt("hw.physicalcpu") ?? ProcessInfo.processInfo.processorCount
            let logicalCores = Self.sysctlInt("hw.logicalcpu") ?? ProcessInfo.processInfo.processorCount
            let perfCores = Self.sysctlInt("hw.perflevel0.physicalcpu")
            let effCores = Self.sysctlInt("hw.perflevel1.physicalcpu")
            let l2KB = Self.sysctlInt64("hw.l2cachesize").map { Int($0 / 1024) }
            let l3KB = Self.sysctlInt64("hw.l3cachesize").map { Int($0 / 1024) }
            let uptime = Self.readUptimeSeconds()
            let totalMemoryGB = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824.0
            let serial = Self.readIOPlatformSerialNumber()
            let adapterPD = Self.readUSBPDAdapter()
            let osBuild = Self.sysctlString("kern.osversion") ?? ""
            let osVer = ProcessInfo.processInfo.operatingSystemVersion
            let osVersionLabel = "\(osVer.majorVersion).\(osVer.minorVersion).\(osVer.patchVersion)"
            #if arch(arm64)
            let arch = "Apple Silicon (arm64)"
            #else
            let arch = "Intel (x86_64)"
            #endif

            let profiler = BoundedProcessRunner.run(
                "/usr/sbin/system_profiler",
                ["SPHardwareDataType", "SPDisplaysDataType", "SPMemoryDataType", "-json"],
                timeout: 10.0,
                maxOutputBytes: 4 * 1024 * 1024
            )

            var modelName = modelID
            var bootROM: String?
            var gpus: [SystemInspectorSupport.GPUInfo] = []
            var memoryModules: [SystemInspectorSupport.MemoryModuleInfo] = []

            if profiler.status == 0, !profiler.output.isEmpty {
                gpus = SystemInspectorSupport.parseGPUs(fromSystemProfilerJSON: profiler.output)
                memoryModules = SystemInspectorSupport.parseMemoryModules(fromSystemProfilerJSON: profiler.output)
                if let root = try? JSONSerialization.jsonObject(with: profiler.output) as? [String: Any],
                   let hwItems = root["SPHardwareDataType"] as? [[String: Any]],
                   let first = hwItems.first {
                    if let name = first["machine_name"] as? String, !name.isEmpty {
                        modelName = name
                    }
                    bootROM = (first["boot_rom_version"] as? String)
                        ?? (first["os_loader_version"] as? String)
                }
            }

            let profile = SystemInspectorSupport.HardwareProfile(
                modelName: modelName,
                modelIdentifier: modelID,
                serialNumber: serial,
                architecture: arch,
                macOSVersion: osVersionLabel,
                macOSBuild: osBuild,
                bootROM: bootROM,
                uptimeSeconds: uptime,
                cpuBrand: cpuBrand,
                physicalCores: physCores,
                logicalCores: logicalCores,
                performanceCores: perfCores,
                efficiencyCores: effCores,
                l2CacheKB: l2KB,
                l3CacheKB: l3KB,
                totalMemoryGB: totalMemoryGB,
                gpus: gpus,
                memoryModules: memoryModules,
                adapterPD: adapterPD
            )

            DispatchQueue.main.async {
                self.hardware = profile
                self.isRefreshingHardware = false
            }
        }
    }

    // MARK: - 2. Wi-Fi & Network Deep Inspector

    func refreshNetwork() {
        guard !isRefreshingNetwork else { return }
        DispatchQueue.main.async { self.isRefreshingNetwork = true }

        networkQueue.async { [weak self] in
            guard let self else { return }
            let iface = CWWiFiClient.shared().interface()
            let bsdName = iface?.interfaceName ?? Self.readDefaultRouteInterface() ?? "en0"
            let serviceName = Self.mapBSDInterfaceToServiceName(bsdName)

            let rssiRaw = iface?.rssiValue() ?? 0
            let noiseRaw = iface?.noiseMeasurement() ?? 0
            let txRate = iface?.transmitRate() ?? 0
            let wlanChannel = iface?.wlanChannel()
            let ssid = iface?.ssid()
            let bssid = iface?.bssid()
            let isWiFiConnected = (iface != nil) && (rssiRaw != 0 || txRate > 0 || ssid != nil)

            let bandLabel: String? = wlanChannel.map { ch in
                switch ch.channelBand {
                case .band2GHz: return "2.4 GHz"
                case .band5GHz: return "5 GHz"
                case .band6GHz: return "6 GHz"
                case .bandUnknown: return nil
                @unknown default: return nil
                }
            } ?? nil

            let widthMHz: Int? = wlanChannel.flatMap { ch in
                switch ch.channelWidth {
                case .width20MHz: return 20
                case .width40MHz: return 40
                case .width80MHz: return 80
                case .width160MHz: return 160
                case .widthUnknown: return nil
                @unknown default: return nil
                }
            }

            let phyLabel: String? = iface.flatMap { Self.formatPHYMode($0.activePHYMode()) }
            let secLabel: String? = iface.flatMap { Self.formatSecurity($0.security()) }

            let localIP = Self.readLocalIPv4(interfaceName: bsdName)
            let gatewayIP = Self.readDefaultGateway()
            let scutilResult = BoundedProcessRunner.run(
                "/usr/sbin/scutil", ["--dns"], timeout: 2.0, maxOutputBytes: 128 * 1024
            )
            let dnsServers = scutilResult.status == 0
                ? SystemInspectorSupport.parseActiveDNSServers(
                    fromScutilOutput: String(decoding: scutilResult.output, as: UTF8.self)
                )
                : []

            let diag = SystemInspectorSupport.WiFiDiagnostics(
                isConnected: isWiFiConnected || localIP != nil,
                interfaceName: bsdName,
                networkServiceName: serviceName,
                ssid: ssid,
                bssid: bssid,
                band: bandLabel,
                channel: wlanChannel?.channelNumber,
                channelWidthMHz: widthMHz,
                phyMode: phyLabel,
                security: secLabel,
                rssi: isWiFiConnected && rssiRaw != 0 ? rssiRaw : nil,
                noise: isWiFiConnected && noiseRaw != 0 ? noiseRaw : nil,
                txRateMbps: isWiFiConnected && txRate > 0 ? txRate : nil,
                localIPv4: localIP,
                gatewayIP: gatewayIP,
                dnsServers: dnsServers
            )

            DispatchQueue.main.async {
                self.wifi = diag
                self.isRefreshingNetwork = false
            }
        }
    }

    func runLatencyCheck() {
        guard !isRunningPing else { return }
        let gateway = wifi?.gatewayIP
        DispatchQueue.main.async {
            self.isRunningPing = true
            self.gatewayPing = nil
            self.internetPing = nil
        }

        networkQueue.async { [weak self] in
            guard let self else { return }
            var gwSummary: SystemInspectorSupport.PingSummary?
            if let gateway, Self.isSafeIPv4Address(gateway) {
                let res = BoundedProcessRunner.run(
                    "/sbin/ping", ["-c", "4", "-i", "0.25", "-W", "1000", gateway],
                    timeout: 5.0, maxOutputBytes: 32 * 1024
                )
                gwSummary = SystemInspectorSupport.parsePingOutput(
                    String(decoding: res.output, as: UTF8.self), host: gateway
                )
            }

            let netRes = BoundedProcessRunner.run(
                "/sbin/ping", ["-c", "4", "-i", "0.25", "-W", "1000", "1.1.1.1"],
                timeout: 5.0, maxOutputBytes: 32 * 1024
            )
            let netSummary = SystemInspectorSupport.parsePingOutput(
                String(decoding: netRes.output, as: UTF8.self), host: "1.1.1.1"
            )

            DispatchQueue.main.async {
                self.gatewayPing = gwSummary
                self.internetPing = netSummary
                self.isRunningPing = false
            }
        }
    }

    func applyDNSPreset(_ preset: SystemInspectorSupport.DNSPreset, prompt: String) {
        guard let service = wifi?.networkServiceName,
              SystemInspectorSupport.isSafeNetworkServiceName(service) else {
            return
        }
        let serversArg = preset.servers.joined(separator: " ")
        let command = "/usr/sbin/networksetup -setdnsservers '\(service)' \(serversArg)"
        AdminShell.run(command, prompt: prompt) { [weak self] ok in
            DispatchQueue.main.async {
                self?.networkActionStatus = ok ? preset.title : nil
            }
            if ok {
                self?.refreshNetwork()
            }
        }
    }

    func flushDNSCache(prompt: String, doneLabel: String) {
        let command = "/usr/bin/dscacheutil -flushcache && /usr/bin/killall -HUP mDNSResponder"
        AdminShell.run(command, prompt: prompt) { [weak self] ok in
            DispatchQueue.main.async {
                self?.networkActionStatus = ok ? doneLabel : nil
            }
        }
    }

    /// Strictly opt-in lookup triggered only when the user explicitly clicks the button.
    func fetchPublicIPOnDemand() {
        guard !isFetchingPublicIP else { return }
        DispatchQueue.main.async { self.isFetchingPublicIP = true }

        guard let url = URL(string: "https://api.ipify.org") else {
            DispatchQueue.main.async { self.isFetchingPublicIP = false }
            return
        }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 4.0
        config.timeoutIntervalForResource = 5.0
        let session = URLSession(configuration: config)
        session.dataTask(with: url) { [weak self] data, response, _ in
            defer { session.finishTasksAndInvalidate() }
            var resolved: String?
            if let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
               let data,
               let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !text.isEmpty, text.count <= 64,
               text.unicodeScalars.allSatisfy({ CharacterSet(charactersIn: "0123456789abcdefABCDEF.:").contains($0) }) {
                resolved = text
            }
            DispatchQueue.main.async {
                self?.publicIP = resolved
                self?.isFetchingPublicIP = false
            }
        }.resume()
    }

    // MARK: - 3. Storage Volumes, APFS Snapshots & Smart Eject / Disk Unlocker

    func refreshStorage() {
        guard !isRefreshingStorage else { return }
        DispatchQueue.main.async { self.isRefreshingStorage = true }
        ThermalThrottleSampler.shared.refreshIfNeeded(force: true)

        storageQueue.async { [weak self] in
            guard let self else { return }
            let keys: [URLResourceKey] = [
                .volumeNameKey,
                .volumeTotalCapacityKey,
                .volumeAvailableCapacityKey,
                .volumeAvailableCapacityForImportantUsageKey,
                .volumeIsInternalKey,
                .volumeIsEjectableKey,
                .volumeIsRemovableKey,
                .volumeIsLocalKey,
            ]
            let urls = FileManager.default.mountedVolumeURLs(
                includingResourceValuesForKeys: keys,
                options: [.skipHiddenVolumes]
            ) ?? []

            let gib = 1_000_000_000.0 // Match macOS Finder/Storage base-10 GB reporting
            var volumeList: [SystemInspectorSupport.StorageVolumeDetail] = []
            for url in urls {
                guard let values = try? url.resourceValues(forKeys: Set(keys)),
                      values.volumeIsLocal != false,
                      let totalBytes = values.volumeTotalCapacity, totalBytes > 0 else { continue }
                let rawAvailBytes = Int64(values.volumeAvailableCapacity ?? 0)
                let importantAvailBytes = values.volumeAvailableCapacityForImportantUsage ?? rawAvailBytes
                let purgeableBytes = max(0, importantAvailBytes - rawAvailBytes)
                let totalGB = Double(totalBytes) / gib
                let realFreeGB = Double(rawAvailBytes) / gib
                let purgeableGB = Double(purgeableBytes) / gib
                let usedGB = max(0, totalGB - realFreeGB - purgeableGB)
                let isInternal = values.volumeIsInternal ?? (url.path == "/")
                let isEjectable = (values.volumeIsEjectable ?? false) || (values.volumeIsRemovable ?? false) || !isInternal
                volumeList.append(SystemInspectorSupport.StorageVolumeDetail(
                    id: url.path,
                    name: values.volumeName ?? url.lastPathComponent,
                    mountPath: url.path,
                    totalGB: totalGB,
                    usedGB: usedGB,
                    purgeableGB: purgeableGB,
                    realFreeGB: realFreeGB,
                    isInternal: isInternal,
                    isEjectable: isEjectable
                ))
            }

            let tmRes = BoundedProcessRunner.run(
                "/usr/bin/tmutil", ["listlocalsnapshots", "/"],
                timeout: 4.0, maxOutputBytes: 256 * 1024
            )
            let snapshots = tmRes.status == 0
                ? SystemInspectorSupport.parseLocalSnapshots(String(decoding: tmRes.output, as: UTF8.self))
                : []

            DispatchQueue.main.async {
                self.volumes = volumeList.sorted {
                    if $0.isInternal != $1.isInternal { return $0.isInternal }
                    return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
                }
                self.localSnapshots = snapshots
                self.isRefreshingStorage = false
            }
        }
    }

    func deleteSnapshot(_ entry: SystemInspectorSupport.LocalSnapshotEntry, prompt: String) {
        guard SystemInspectorSupport.isValidSnapshotDateStamp(entry.dateStamp),
              deletingSnapshotStamp == nil else { return }
        DispatchQueue.main.async { self.deletingSnapshotStamp = entry.dateStamp }

        let command = "/usr/bin/tmutil deletelocalsnapshots '\(entry.dateStamp)'"
        AdminShell.run(command, prompt: prompt) { [weak self] _ in
            DispatchQueue.main.async {
                self?.deletingSnapshotStamp = nil
            }
            self?.refreshStorage()
        }
    }

    func ejectVolume(_ volume: SystemInspectorSupport.StorageVolumeDetail, successLabel: String, busyLabel: String) {
        guard !isEjecting, !volume.isInternal else { return }
        DispatchQueue.main.async {
            self.isEjecting = true
            self.ejectStatusMessage = nil
        }

        storageQueue.async { [weak self] in
            guard let self else { return }
            let url = URL(fileURLWithPath: volume.mountPath)
            do {
                try NSWorkspace.shared.unmountAndEjectDevice(at: url)
                DispatchQueue.main.async {
                    self.lockingProcessesByVolume.removeValue(forKey: volume.mountPath)
                    self.ejectStatusMessage = successLabel
                    self.isEjecting = false
                }
                self.refreshStorage()
            } catch {
                let lockers = Self.inspectLockingProcesses(mountPath: volume.mountPath)
                DispatchQueue.main.async {
                    self.lockingProcessesByVolume[volume.mountPath] = lockers
                    self.ejectStatusMessage = busyLabel
                    self.isEjecting = false
                }
            }
        }
    }

    func ejectAllExternalVolumes(successFormat: String, busyLabel: String) {
        let external = volumes.filter { !$0.isInternal && $0.isEjectable }
        guard !isEjecting, !external.isEmpty else { return }
        DispatchQueue.main.async {
            self.isEjecting = true
            self.ejectStatusMessage = nil
        }

        storageQueue.async { [weak self] in
            guard let self else { return }
            var ejectedCount = 0
            var busyMap: [String: [SystemInspectorSupport.DiskLockingProcess]] = [:]

            for vol in external {
                do {
                    try NSWorkspace.shared.unmountAndEjectDevice(at: URL(fileURLWithPath: vol.mountPath))
                    ejectedCount += 1
                } catch {
                    busyMap[vol.mountPath] = Self.inspectLockingProcesses(mountPath: vol.mountPath)
                }
            }

            DispatchQueue.main.async {
                self.lockingProcessesByVolume = busyMap
                if busyMap.isEmpty {
                    self.ejectStatusMessage = String(format: successFormat, ejectedCount)
                } else {
                    self.ejectStatusMessage = busyLabel
                }
                self.isEjecting = false
            }
            self.refreshStorage()
        }
    }

    func inspectLocks(for volume: SystemInspectorSupport.StorageVolumeDetail) {
        storageQueue.async { [weak self] in
            let lockers = Self.inspectLockingProcesses(mountPath: volume.mountPath)
            DispatchQueue.main.async {
                self?.lockingProcessesByVolume[volume.mountPath] = lockers
            }
        }
    }

    func terminateLockingProcess(_ process: SystemInspectorSupport.DiskLockingProcess, mountPath: String) {
        let bundleID = NSRunningApplication(processIdentifier: process.pid)?.bundleIdentifier
        guard MemoryStudioSupport.canSafelyFreeze(
            pid: process.pid, ownPID: getpid(), name: process.command, bundleID: bundleID
        ) else {
            return
        }
        _ = kill(process.pid, SIGTERM)
        storageQueue.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            let updated = Self.inspectLockingProcesses(mountPath: mountPath)
            DispatchQueue.main.async {
                self?.lockingProcessesByVolume[mountPath] = updated
            }
        }
    }

    // MARK: - 4. USB & Thunderbolt Inspector

    func refreshUSB() {
        guard !isRefreshingUSB else { return }
        DispatchQueue.main.async { self.isRefreshingUSB = true }

        usbQueue.async { [weak self] in
            guard let self else { return }
            let res = BoundedProcessRunner.run(
                "/usr/sbin/system_profiler", ["SPUSBDataType", "-json"],
                timeout: 10.0, maxOutputBytes: 4 * 1024 * 1024
            )
            let devices = res.status == 0
                ? SystemInspectorSupport.parseUSBTree(fromSystemProfilerJSON: res.output)
                : []
            DispatchQueue.main.async {
                self.usbDevices = devices
                self.isRefreshingUSB = false
            }
        }
    }

    // MARK: - Private Low-Level Probes

    private static func inspectLockingProcesses(mountPath: String) -> [SystemInspectorSupport.DiskLockingProcess] {
        let res = BoundedProcessRunner.run(
            "/usr/sbin/lsof", ["+c", "0", "-F", "pcn", mountPath],
            timeout: 4.0, maxOutputBytes: 512 * 1024
        )
        let out = String(decoding: res.output, as: UTF8.self)
        return SystemInspectorSupport.parseLockingProcesses(fromLsofFieldOutput: out)
    }

    private static func sysctlString(_ name: String) -> String? {
        var size: Int = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 1 else { return nil }
        var buf = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return nil }
        let bytes = buf.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }

    private static func sysctlInt(_ name: String) -> Int? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return Int(value)
    }

    private static func sysctlInt64(_ name: String) -> Int64? {
        var value: Int64 = 0
        var size = MemoryLayout<Int64>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0, value > 0 else { return nil }
        return value
    }

    private static func readUptimeSeconds() -> TimeInterval {
        var bootTime = timeval()
        var size = MemoryLayout<timeval>.stride
        var mib: [Int32] = [CTL_KERN, KERN_BOOTTIME]
        guard sysctl(&mib, 2, &bootTime, &size, nil, 0) == 0 else {
            return ProcessInfo.processInfo.systemUptime
        }
        let bootDate = Date(timeIntervalSince1970: TimeInterval(bootTime.tv_sec) + TimeInterval(bootTime.tv_usec) / 1_000_000.0)
        return max(0, Date().timeIntervalSince(bootDate))
    }

    private static func readIOPlatformSerialNumber() -> String? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard let cfVal = IORegistryEntryCreateCFProperty(
            service, "IOPlatformSerialNumber" as CFString, kCFAllocatorDefault, 0
        )?.takeRetainedValue() else { return nil }
        return cfVal as? String
    }

    private static func readUSBPDAdapter() -> SystemInspectorSupport.USBPDAdapterInfo? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard let details = IORegistryEntryCreateCFProperty(
            service, "AdapterDetails" as CFString, kCFAllocatorDefault, 0
        )?.takeRetainedValue() as? [String: Any] else { return nil }
        let watts = (details["Watts"] as? Int) ?? 0
        guard watts > 0 else { return nil }
        let mv = details["AdapterVoltage"] as? Int
        let ma = details["Current"] as? Int
        let name = details["Name"] as? String
        return SystemInspectorSupport.USBPDAdapterInfo(
            watts: watts,
            voltageV: mv.map { Double($0) / 1000.0 },
            amperageA: ma.map { Double($0) / 1000.0 },
            name: name
        )
    }

    private static func readLocalIPv4(interfaceName: String) -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let current = ptr {
            let flags = Int32(current.pointee.ifa_flags)
            if (flags & IFF_UP) != 0,
               let addr = current.pointee.ifa_addr,
               addr.pointee.sa_family == UInt8(AF_INET),
               let namePtr = current.pointee.ifa_name,
               String(cString: namePtr) == interfaceName {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, socklen_t(addr.pointee.sa_len),
                               &host, socklen_t(host.count),
                               nil, 0, NI_NUMERICHOST) == 0 {
                    let bytes = host.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }
                    return String(decoding: bytes, as: UTF8.self)
                }
            }
            ptr = current.pointee.ifa_next
        }
        return nil
    }

    private static func readDefaultGateway() -> String? {
        let res = BoundedProcessRunner.run(
            "/sbin/route", ["-n", "get", "default"], timeout: 2.0, maxOutputBytes: 32 * 1024
        )
        guard res.status == 0 else { return nil }
        let text = String(decoding: res.output, as: UTF8.self)
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("gateway:") {
                return trimmed.replacingOccurrences(of: "gateway:", with: "")
                    .trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }

    private static func readDefaultRouteInterface() -> String? {
        let res = BoundedProcessRunner.run(
            "/sbin/route", ["-n", "get", "default"], timeout: 2.0, maxOutputBytes: 32 * 1024
        )
        guard res.status == 0 else { return nil }
        let text = String(decoding: res.output, as: UTF8.self)
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("interface:") {
                return trimmed.replacingOccurrences(of: "interface:", with: "")
                    .trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }

    private static func mapBSDInterfaceToServiceName(_ bsdName: String) -> String? {
        let res = BoundedProcessRunner.run(
            "/usr/sbin/networksetup", ["-listallhardwareports"], timeout: 2.0, maxOutputBytes: 64 * 1024
        )
        guard res.status == 0 else { return nil }
        let text = String(decoding: res.output, as: UTF8.self)
        var lastPort: String?
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("Hardware Port:") {
                lastPort = line.replacingOccurrences(of: "Hardware Port:", with: "")
                    .trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("Device:") {
                let dev = line.replacingOccurrences(of: "Device:", with: "")
                    .trimmingCharacters(in: .whitespaces)
                if dev == bsdName {
                    return lastPort
                }
            }
        }
        return nil
    }

    private static func isSafeIPv4Address(_ ip: String) -> Bool {
        let parts = ip.split(separator: ".")
        guard parts.count == 4 else { return false }
        return parts.allSatisfy { part in
            guard let val = Int(part) else { return false }
            return (0...255).contains(val)
        }
    }

    private static func formatPHYMode(_ mode: CWPHYMode) -> String? {
        switch mode {
        case .mode11a: return "802.11a"
        case .mode11b: return "802.11b"
        case .mode11g: return "802.11g"
        case .mode11n: return "Wi-Fi 4 (802.11n)"
        case .mode11ac: return "Wi-Fi 5 (802.11ac)"
        case .mode11ax: return "Wi-Fi 6 / 6E (802.11ax)"
        case .modeNone: return nil
        default:
            #if compiler(>=6.2)
            if mode == .mode11be { return "Wi-Fi 7 (802.11be)" }
            #endif
            return "Wi-Fi"
        }
    }

    private static func formatSecurity(_ sec: CWSecurity) -> String? {
        switch sec {
        case .none: return "Open"
        case .WEP: return "WEP"
        case .wpaPersonal, .wpaPersonalMixed: return "WPA Personal"
        case .wpa2Personal, .personal: return "WPA2 Personal"
        case .wpa3Personal: return "WPA3 Personal"
        case .wpa3Transition: return "WPA2/WPA3"
        case .wpaEnterprise, .wpaEnterpriseMixed: return "WPA Enterprise"
        case .wpa2Enterprise, .enterprise: return "WPA2 Enterprise"
        case .wpa3Enterprise: return "WPA3 Enterprise"
        case .dynamicWEP: return "Dynamic WEP"
        case .unknown: return nil
        default:
            #if compiler(>=6.2)
            if sec == .OWE { return "OWE (Enhanced Open)" }
            if sec == .oweTransition { return "OWE Transition" }
            #endif
            return nil
        }
    }
}
