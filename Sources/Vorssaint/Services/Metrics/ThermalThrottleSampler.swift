// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import IOKit

/// Live sampler for macOS/Intel CPU thermal throttling (`pmset -g therm`) and
/// NVMe/SMART SSD health diagnostics via native `diskutil info -plist` (with
/// optional `smartctl -a -j` fallback across actual internal whole disks).
final class ThermalThrottleSampler: ObservableObject {
    static let shared = ThermalThrottleSampler()

    @Published private(set) var thermal: ThermalAndDiskHealthSupport.ThermalThrottleReading?
    @Published private(set) var nvmeHealth: [ThermalAndDiskHealthSupport.NVMeSmartHealthSummary] = []

    private let queue = DispatchQueue(label: "dev.aleramos.vorssaint-utils-intel.thermal-smart", qos: .utility)
    private let lock = NSLock()
    private var lastThermalSample = Date.distantPast
    private var lastSMARTSample = Date.distantPast

    private init() {}

    var primaryNVMeHealth: ThermalAndDiskHealthSupport.NVMeSmartHealthSummary? {
        nvmeHealth.first
    }

    func nvmeHealth(forWholeDisk wholeDisk: String?) -> ThermalAndDiskHealthSupport.NVMeSmartHealthSummary? {
        guard let wholeDisk, !wholeDisk.isEmpty else { return nil }
        let normalized = wholeDisk.replacingOccurrences(of: "/dev/", with: "")
        return nvmeHealth.first {
            $0.bsdName?.replacingOccurrences(of: "/dev/", with: "") == normalized
        }
    }

    func refreshIfNeeded(force: Bool = false) {
        let now = Date()
        let shouldThermal: Bool = lock.withLock {
            guard force || now.timeIntervalSince(lastThermalSample) >= 6 else { return false }
            lastThermalSample = now
            return true
        }
        let shouldSMART: Bool = lock.withLock {
            guard force || now.timeIntervalSince(lastSMARTSample) >= 45 else { return false }
            lastSMARTSample = now
            return true
        }
        guard shouldThermal || shouldSMART else { return }

        queue.async { [weak self] in
            guard let self else { return }
            if shouldThermal {
                let result = Shell.run("/usr/bin/pmset", ["-g", "therm"], timeout: 2.0)
                if result.status == 0 {
                    let parsed = ThermalAndDiskHealthSupport.parsePmsetThermOutput(result.output)
                    let activeThermal = (parsed?.isThrottling == true) ? parsed : nil
                    DispatchQueue.main.async {
                        if self.thermal != activeThermal { self.thermal = activeThermal }
                    }
                }
            }
            if shouldSMART {
                let sampled = Self.sampleNVMeSmartHealth()
                DispatchQueue.main.async {
                    if self.nvmeHealth != sampled { self.nvmeHealth = sampled }
                }
            }
        }
    }

    /// Synchronous snapshot read used by background widget publishing and Disk UI.
    static func sampleNVMeSmartHealth() -> [ThermalAndDiskHealthSupport.NVMeSmartHealthSummary] {
        let wholeDisks = discoverInternalWholeDisks()
        var results: [ThermalAndDiskHealthSupport.NVMeSmartHealthSummary] = []
        var coveredDisks = Set<String>()

        // 1. Primary native macOS source: `diskutil info -plist /dev/<wholeDisk>`
        for disk in wholeDisks {
            if let summary = sampleViaDiskutil(wholeDisk: disk) {
                results.append(summary)
                coveredDisks.insert(disk)
            }
        }

        // 2. Fallback via `smartctl -a -j /dev/<wholeDisk>` for any internal
        // whole disk not covered by diskutil (e.g. SATA SSDs or older NVMe stacks).
        let uncovered = wholeDisks.filter { !coveredDisks.contains($0) }
        if !uncovered.isEmpty, let smartctlPath = discoverSmartctlBinary() {
            for disk in uncovered {
                if let summary = sampleViaSmartctl(binary: smartctlPath, wholeDisk: disk) {
                    results.append(summary)
                    coveredDisks.insert(disk)
                }
            }
        }

        // 3. Final fallback for custom/third-party NVMe kexts exposing IOKit dicts.
        if results.isEmpty {
            results = sampleViaIOKitNVMe()
        }
        return results
    }

    private static func discoverInternalWholeDisks() -> [String] {
        let physical = BoundedProcessRunner.run(
            "/usr/sbin/diskutil", ["list", "-plist", "internal", "physical"],
            timeout: 3.0, maxOutputBytes: 512 * 1024
        )
        if physical.status == 0 {
            let disks = ThermalAndDiskHealthSupport.parseInternalWholeDisksPlist(physical.output)
            if !disks.isEmpty { return disks }
        }

        let allInternal = BoundedProcessRunner.run(
            "/usr/sbin/diskutil", ["list", "-plist", "internal"],
            timeout: 3.0, maxOutputBytes: 512 * 1024
        )
        if allInternal.status == 0 {
            let disks = ThermalAndDiskHealthSupport.parseInternalWholeDisksPlist(allInternal.output)
            if !disks.isEmpty { return disks }
        }

        return discoverInternalWholeDisksViaIOKit()
    }

    private static func discoverInternalWholeDisksViaIOKit() -> [String] {
        var iterator: io_iterator_t = IO_OBJECT_NULL
        guard let matching = IOServiceMatching("IONVMeBlockStorageDevice"),
              IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return []
        }
        defer { IOObjectRelease(iterator) }

        var seen = Set<String>()
        var disks: [String] = []
        while true {
            let entry = IOIteratorNext(iterator)
            guard entry != IO_OBJECT_NULL else { break }
            defer { IOObjectRelease(entry) }

            if let bsd = IORegistryEntrySearchCFProperty(
                entry, kIOServicePlane, "BSD Name" as CFString, kCFAllocatorDefault,
                IOOptionBits(kIORegistryIterateRecursively)
            ) as? String {
                let normalized = bsd.replacingOccurrences(of: "/dev/", with: "")
                if normalized.hasPrefix("disk"), seen.insert(normalized).inserted {
                    disks.append(normalized)
                }
            }
        }
        return disks
    }

    private static func sampleViaDiskutil(wholeDisk: String) -> ThermalAndDiskHealthSupport.NVMeSmartHealthSummary? {
        let run = BoundedProcessRunner.run(
            "/usr/sbin/diskutil", ["info", "-plist", "/dev/\(wholeDisk)"],
            timeout: 3.0, maxOutputBytes: 512 * 1024
        )
        guard run.status == 0, !run.output.isEmpty else { return nil }
        return ThermalAndDiskHealthSupport.parseDiskutilInfoPlist(run.output, fallbackBSDName: wholeDisk)
    }

    private static func sampleViaIOKitNVMe() -> [ThermalAndDiskHealthSupport.NVMeSmartHealthSummary] {
        var iterator: io_iterator_t = IO_OBJECT_NULL
        guard let matching = IOServiceMatching("IONVMeBlockStorageDevice"),
              IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return []
        }
        defer { IOObjectRelease(iterator) }

        var summaries: [ThermalAndDiskHealthSupport.NVMeSmartHealthSummary] = []
        while true {
            let entry = IOIteratorNext(iterator)
            guard entry != IO_OBJECT_NULL else { break }
            defer { IOObjectRelease(entry) }

            let product = (IORegistryEntryCreateCFProperty(
                entry, "Model Number" as CFString, kCFAllocatorDefault, 0
            )?.takeRetainedValue() as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                ?? (IORegistryEntrySearchCFProperty(
                    entry, kIOServicePlane, "Product Name" as CFString, kCFAllocatorDefault,
                    IOOptionBits(kIORegistryIterateRecursively)
                ) as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                ?? "NVMe SSD"

            let bsdName = IORegistryEntrySearchCFProperty(
                entry, kIOServicePlane, "BSD Name" as CFString, kCFAllocatorDefault,
                IOOptionBits(kIORegistryIterateRecursively)
            ) as? String

            let smartDict = (IORegistryEntryCreateCFProperty(
                entry, "NVMeSMARTData" as CFString, kCFAllocatorDefault, 0
            )?.takeRetainedValue() as? [String: Any])
                ?? (IORegistryEntryCreateCFProperty(
                    entry, "SMART Data" as CFString, kCFAllocatorDefault, 0
                )?.takeRetainedValue() as? [String: Any])

            if let smartDict,
               let summary = ThermalAndDiskHealthSupport.parseIOKitNVMeSmartDictionary(
                smartDict, deviceName: product, bsdName: bsdName
               ) {
                summaries.append(summary)
            }
        }
        return summaries
    }

    private static func discoverSmartctlBinary() -> String? {
        let candidates = [
            "/opt/local/sbin/smartctl",
            "/opt/local/bin/smartctl",
            "/opt/homebrew/sbin/smartctl",
            "/opt/homebrew/bin/smartctl",
            "/usr/local/sbin/smartctl",
            "/usr/local/bin/smartctl",
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private static func sampleViaSmartctl(binary: String, wholeDisk: String) -> ThermalAndDiskHealthSupport.NVMeSmartHealthSummary? {
        let run = BoundedProcessRunner.run(
            binary, ["-a", "-j", "/dev/\(wholeDisk)"],
            timeout: 3.0, maxOutputBytes: 512 * 1024
        )
        guard !run.output.isEmpty else { return nil }
        guard let parsed = ThermalAndDiskHealthSupport.parseSmartctlJSON(run.output, fallbackName: "Internal SSD") else {
            return nil
        }
        if parsed.bsdName == nil {
            return ThermalAndDiskHealthSupport.NVMeSmartHealthSummary(
                deviceName: parsed.deviceName,
                bsdName: wholeDisk,
                temperatureCelsius: parsed.temperatureCelsius,
                healthRemainingPercent: parsed.healthRemainingPercent,
                wearPercentUsed: parsed.wearPercentUsed,
                powerOnHours: parsed.powerOnHours,
                powerCycles: parsed.powerCycles,
                totalWrittenBytes: parsed.totalWrittenBytes,
                criticalWarning: parsed.criticalWarning
            )
        }
        return parsed
    }
}
