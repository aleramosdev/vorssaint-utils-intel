// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import Combine
import CoreAudio
import CoreGraphics
import Darwin
import Foundation
import ImageIO
import VMStatisticsCompat

enum MetricsFeatureTests {
    static func run(_ suite: TestSuite) {
        func expectEqual(_ actual: String, _ expected: String, _ label: String,
                         file: StaticString = #filePath, line: UInt = #line) {
            suite.expect(actual == expected, "\(label): got \(actual), expected \(expected)",
                         file: file, line: line)
        }
        let originalLocale = MetricFormat.locale
        // MARK: Byte / rate formatting

        // Pinned, because everything below reads a decimal point and this
        // machine's region is only one of the ones the app ships for.
        MetricFormat.locale = Locale(identifier: "en_US_POSIX")
        expectEqual(MetricFormat.bytes(0), "0 B", "bytes zero")
        expectEqual(MetricFormat.bytes(512), "512 B", "bytes < 1K")
        expectEqual(MetricFormat.bytes(1024), "1.0 KB", "bytes 1K")
        expectEqual(MetricFormat.bytes(1536), "1.5 KB", "bytes 1.5K")
        // Nine of the fifteen languages here are spoken where a decimal is
        // written with a comma, and the panel wrote a point at everyone.
        MetricFormat.locale = Locale(identifier: "pt_BR")
        expectEqual(MetricFormat.bytes(1536), "1,5 KB", "a comma region reads its own decimal")
        expectEqual(MetricFormat.temperature(21.4, unit: .celsius), "21 °C",
                    "a whole number is untouched by the region")
        MetricFormat.locale = Locale(identifier: "en_US_POSIX")
        expectEqual(MetricFormat.bytes(10 * 1024), "10 KB", "bytes 10K drops decimal")
        expectEqual(MetricFormat.bytes(1024 * 1024), "1.0 MB", "bytes 1M")
        expectEqual(MetricFormat.bytes(3 * 1024 * 1024 * 1024), "3.0 GB", "bytes 3G")
        // A value that only reaches the next unit after rounding used to print as
        // "1,024 KB", one unit behind the compact menu-bar form, which already
        // promoted that edge. Both must name the unit the number reads as.
        expectEqual(MetricFormat.bytes(1023), "1023 B", "bytes just under a kilobyte stay in bytes")
        expectEqual(MetricFormat.bytes(1_048_063), "1023 KB", "a total just short of the kilobyte edge stays in kilobytes")
        expectEqual(MetricFormat.bytes(1_048_064), "1.0 MB", "a total that rounds to a megabyte is shown in megabytes")
        expectEqual(MetricFormat.bytes(1_048_575), "1.0 MB", "a megabyte total is never labelled 1,024 KB")
        expectEqual(MetricFormat.bytes(1_000_000_000), "954 MB", "byte totals keep the binary 1024 base")
        expectEqual(MetricFormat.diskBytes(245_107_195_904), "245 GB", "disk bytes use decimal storage units")
        expectEqual(MetricFormat.diskBytes(1_000_204_845_056), "1.0 TB", "disk bytes show decimal terabytes")
        expectEqual(MetricFormat.diskBytes(123_456_789_000), "123 GB", "disk bytes match Finder-style GB")
        expectEqual(MetricFormat.diskBytes(1_000_000_000), "1.0 GB", "disk bytes keep the decimal 1000 base")
        expectEqual(MetricFormat.diskBytesPrecise(14_878_047_232_000), "14.88 TB",
                    "precise disk bytes keep SMART totals readable")

        expectEqual(MetricFormat.bytesPerSec(0), "0 B/s", "rate zero")
        expectEqual(MetricFormat.bytesPerSec(2 * 1024 * 1024), "2.0 MB/s", "rate 2M")
        expectEqual(MetricFormat.bytesPerSec(1500 * 1024), "1.5 MB/s", "rate 1.5M")
        expectEqual(MetricFormat.bytesPerSec(1023.4), "1023 B/s", "a rate just under a kilobyte stays in bytes")
        expectEqual(MetricFormat.bytesPerSec(1023.6), "1.0 KB/s", "a rate that rounds to a kilobyte is shown in kilobytes")
        expectEqual(MetricFormat.bytesPerSec(1023.6 * 1024), "1.0 MB/s", "a rate that rounds to a megabyte is shown in megabytes")

        suite.expect(MetricFormat.graphCeiling(1.3 * 1024 * 1024, unitStep: 1024) == 2 * 1024 * 1024,
                     "a byte-rate graph tops out on a round rate")
        suite.expect(MetricFormat.graphCeiling(600 * 1024, unitStep: 1024) == 1024 * 1024,
                     "past 500 KB/s the next step is 1 MB/s")
        suite.expect(MetricFormat.graphCeiling(12.4, unitStep: 1000) == 20, "a power graph tops out on 20 W")
        suite.expect(MetricFormat.graphCeiling(20, unitStep: 1000) == 20, "a peak on a step keeps that step")
        expectEqual(MetricFormat.bytesPerSecCompact(0), "0B", "compact zero")
        expectEqual(MetricFormat.bytesPerSecCompact(320 * 1024), "320K", "compact 320K")
        expectEqual(MetricFormat.bytesPerSecCompact(1.2 * 1024 * 1024), "1.2M", "compact 1.2M")
        expectEqual(MetricFormat.bytesPerSecCompact(1022), "1022B", "compact 1022B remains stable")
        expectEqual(MetricFormat.bytesPerSecCompact(1023.4), "1023B", "compact keeps sub-kilobyte values")
        expectEqual(MetricFormat.bytesPerSecCompact(1023.6), "1.0K", "compact promotes rounded kilobyte edge")
        expectEqual(MetricFormat.bytesPerSecCompact(9.96 * 1024), "10K", "compact drops redundant decimal at 10K")
        expectEqual(MetricFormat.bytesPerSecCompact(1023.6 * 1024), "1.0M", "compact promotes rounded megabyte edge")
        expectEqual(MetricFormat.bytesPerSecCompact(9.96 * 1024 * 1024), "10M", "compact drops redundant decimal at 10M")

        expectEqual(MetricFormat.bitsPerSec(0), "0 bps", "bit rate zero")
        expectEqual(MetricFormat.bitsPerSec(100), "800 bps", "bit rate sub-kilobit")
        expectEqual(MetricFormat.bitsPerSec(1_500), "12 Kbps", "bit rate 12 Kbps")
        expectEqual(MetricFormat.bitsPerSec(1_200_000), "9.6 Mbps", "bit rate 9.6 Mbps")
        expectEqual(MetricFormat.bitsPerSec(125_000_000), "1.0 Gbps", "bit rate gigabit")
        expectEqual(MetricFormat.bitsPerSec(124.9), "999 bps", "bit rate keeps 999 bps")
        expectEqual(MetricFormat.bitsPerSec(124.95), "1.0 Kbps", "bit rate promotes the rounded kilobit edge")
        expectEqual(MetricFormat.bitsPerSec(124_950), "1.0 Mbps", "bit rate promotes the rounded megabit edge")
        expectEqual(MetricFormat.bitsPerSec(.infinity), "0 bps", "bit rate non-finite")

        expectEqual(MetricFormat.networkRate(1_500, inBits: true), "12 Kbps", "network rate in bits")
        expectEqual(MetricFormat.networkRate(1_500 * 1024, inBits: false), "1.5 MB/s", "network rate in bytes")
        expectEqual(MetricFormat.networkRateCompact(40_000, inBits: true), "320Kb", "compact network rate in bits")
        expectEqual(MetricFormat.networkRateCompact(320 * 1024, inBits: false), "320K", "compact network rate in bytes")

        // Someone who never picked a unit keeps the bytes they always saw,
        // and a stray value does not switch them to bits either.
        let savedSpeedUnit = UserDefaults.standard.object(forKey: DefaultsKey.networkSpeedUnit)
        UserDefaults.standard.removeObject(forKey: DefaultsKey.networkSpeedUnit)
        expectEqual(MetricFormat.networkRateCompact(320 * 1024), "320K", "network rate keeps bytes with no unit saved")
        UserDefaults.standard.set("bit", forKey: DefaultsKey.networkSpeedUnit)
        expectEqual(MetricFormat.networkRate(1_500 * 1024), "1.5 MB/s", "an unknown network unit reads as bytes")
        UserDefaults.standard.set(NetworkSpeedUnit.bits.rawValue, forKey: DefaultsKey.networkSpeedUnit)
        expectEqual(MetricFormat.networkRateCompact(40_000), "320Kb", "network rate follows a saved choice of bits")
        if let savedSpeedUnit {
            UserDefaults.standard.set(savedSpeedUnit, forKey: DefaultsKey.networkSpeedUnit)
        } else {
            UserDefaults.standard.removeObject(forKey: DefaultsKey.networkSpeedUnit)
        }

        // The menu bar sizes the rate block from five monospaced characters
        // after the arrow, the same in both units, so no compact rate may
        // print longer in either one.
        var widestRate = ""
        var sweptRate = 0.1
        while sweptRate < 1e14 {
            for inBits in [false, true] {
                let text = MetricFormat.networkRateCompact(sweptRate, inBits: inBits)
                if text.count > widestRate.count { widestRate = text }
            }
            sweptRate *= 1.01
        }
        suite.expect(widestRate.count == 5, "compact network rates fit the reserved menu bar block, widest \(widestRate)")

        let bitsCeiling = MetricFormat.networkGraphCeiling(2_000, inBits: true)
        suite.expect(bitsCeiling == 2_500, "bit graph ceiling rounds in bits and plots in bytes")
        expectEqual(MetricFormat.networkRate(bitsCeiling, inBits: true), "20 Kbps", "bit graph ceiling label")
        let bytesCeiling = MetricFormat.networkGraphCeiling(1_500, inBits: false)
        suite.expect(bytesCeiling == 2_048, "byte graph ceiling keeps the 1024 steps")
        expectEqual(MetricFormat.networkRate(bytesCeiling, inBits: false), "2.0 KB/s", "byte graph ceiling label")

        expectEqual(MetricFormat.bitsPerSecCompact(0), "0b", "bits zero")
        expectEqual(MetricFormat.bitsPerSecCompact(.nan), "0b", "bits non-finite")
        expectEqual(MetricFormat.bitsPerSecCompact(100), "800b", "bits sub-kilobit")
        expectEqual(MetricFormat.bitsPerSecCompact(124.9), "999b", "bits keeps 999b")
        expectEqual(MetricFormat.bitsPerSecCompact(124.95), "1.0Kb", "bits promotes rounded kilobit edge")
        expectEqual(MetricFormat.bitsPerSecCompact(40_000), "320Kb", "bits 320Kb")
        expectEqual(MetricFormat.bitsPerSecCompact(1_200_000), "9.6Mb", "bits 9.6Mb")
        expectEqual(MetricFormat.bitsPerSecCompact(1_245_000), "10Mb", "bits drops redundant decimal at 10Mb")
        expectEqual(MetricFormat.bitsPerSecCompact(124_950), "1.0Mb", "bits promotes rounded megabit edge")
        expectEqual(MetricFormat.bitsPerSecCompact(1_000_000_000), "8.0Gb", "bits gigabit")

        // MARK: Disk helpers

        suite.expect(DiskSupport.nvmeBytes(low: 2, high: nil) == 1_024_000,
               "NVMe data units convert to 512,000 byte units")
        suite.expect(DiskSupport.nvmeBytes(low: 1, high: 1) == 2_199_023_256_064_000,
               "NVMe high data unit word is included")
        suite.expectClose(DiskSupport.celsius(fromSMARTTemperature: 302) ?? -1, 28.85,
                    "SMART Kelvin temperature converts to Celsius")
        suite.expectClose(DiskSupport.celsius(fromSMARTTemperature: 33) ?? -1, 33,
                    "SMART Celsius temperature is preserved")
        suite.expect(DiskSupport.celsius(fromSMARTTemperature: 999) == nil,
               "SMART invalid temperature is ignored")
        suite.expect(DiskSupport.healthPercent(fromPercentageUsed: 1) == 99,
               "SMART health subtracts percentage used")
        suite.expect(DiskSupport.healthPercent(fromPercentageUsed: 150) == 0,
               "SMART health clamps exhausted drives")
        suite.expect(DiskSupport.healthPercent(fromPercentageUsed: UInt64.max) == 0,
               "A percentage-used value beyond Int.max clamps to 0 instead of aborting the process")
        suite.expect(DiskSupport.fileSystemLabel(type: "apfs") == "APFS",
               "file system label maps apfs")
        suite.expect(DiskSupport.fileSystemLabel(type: " APFS \n") == "APFS",
               "file system label trims and ignores case")
        suite.expect(DiskSupport.fileSystemLabel(type: "hfs", name: "Journaled HFS+") == "HFS+",
               "file system label maps journaled hfs")
        suite.expect(DiskSupport.fileSystemLabel(type: "exfat") == "exFAT",
               "file system label keeps exFAT capitalization")
        suite.expect(DiskSupport.fileSystemLabel(type: "ntfs") == "NTFS",
               "file system label maps ntfs")
        suite.expect(DiskSupport.fileSystemLabel(type: "msdos", name: "Legacy FAT32") == "FAT32",
               "file system label reads FAT width from the name")
        suite.expect(DiskSupport.fileSystemLabel(type: "msdos", name: "Legacy FAT16") == "FAT16",
               "file system label reads FAT16 from the name")
        suite.expect(DiskSupport.fileSystemLabel(type: "msdos") == "FAT",
               "file system label falls back to plain FAT")
        suite.expect(DiskSupport.fileSystemLabel(type: "cd9660") == "ISO 9660",
               "file system label maps optical media")
        suite.expect(DiskSupport.fileSystemLabel(type: "udf") == "UDF",
               "file system label uppercases short unknown tokens")
        suite.expect(DiskSupport.fileSystemLabel(type: "lifs") == "LIFS",
               "file system label keeps acronym-sized tokens")
        suite.expect(DiskSupport.fileSystemLabel(type: "someverylongdriver") == nil,
               "file system label drops long driver tokens")
        suite.expect(DiskSupport.fileSystemLabel(type: "a") == nil,
               "file system label drops single letters")
        suite.expect(DiskSupport.fileSystemLabel(type: "123456") == nil,
               "file system label needs at least one letter")
        suite.expect(DiskSupport.fileSystemLabel(type: "") == nil,
               "file system label ignores empty type")
        suite.expect(DiskSupport.fileSystemLabel(type: nil) == nil,
               "file system label ignores missing type")
        let diskRate = MetricFormat.diskSpeed(
            previous: DiskIOCounters(read: 1_000, written: 500),
            current: DiskIOCounters(read: 3_048, written: 1_524),
            elapsed: 2
        )
        suite.expectClose(diskRate.read, 1_024, "disk read speed uses elapsed time")
        suite.expectClose(diskRate.write, 512, "disk write speed uses elapsed time")
        let resetDiskRate = MetricFormat.diskSpeed(
            previous: DiskIOCounters(read: 3_048, written: 1_524),
            current: DiskIOCounters(read: 2_000, written: 800),
            elapsed: 2
        )
        suite.expectClose(resetDiskRate.read, 0, "disk read counter reset does not spike")
        suite.expectClose(resetDiskRate.write, 0, "disk write counter reset does not spike")
        let smart = DiskSupport.smartReading(
            status: "Verified",
            vendorKeys: [
                "DATA_UNITS_READ_0": 2,
                "DATA_UNITS_WRITTEN_0": 4,
                "TEMPERATURE": 302,
                "PERCENTAGE_USED": 7,
                "POWER_CYCLES_0": 11,
                "POWER_ON_HOURS_0": 12,
                "UNSAFE_SHUTDOWNS_0": 13,
                "MEDIA_ERRORS_0": 14,
            ]
        )
        suite.expect(smart?.status == "Verified", "SMART status is preserved")
        suite.expect(smart?.totalReadBytes == 1_024_000, "SMART total read uses NVMe units")
        suite.expect(smart?.totalWrittenBytes == 2_048_000, "SMART total written uses NVMe units")
        suite.expectClose(smart?.temperatureCelsius ?? -1, 28.85, "SMART reading includes temperature")
        suite.expect(smart?.healthPercent == 93, "SMART reading includes estimated health")
        suite.expect(smart?.powerCycles == 11, "SMART reading includes power cycles")
        suite.expect(smart?.powerOnHours == 12, "SMART reading includes power-on hours")
        suite.expect(smart?.unsafeShutdowns == 13, "SMART reading includes unsafe shutdowns")
        suite.expect(smart?.mediaErrors == 14, "SMART reading includes media errors")

        let diskDevice = DiskDeviceReading(
            id: "disk3s1",
            name: "Macintosh HD",
            mountPath: "/",
            bsdName: "disk3s1",
            wholeDisk: "disk3",
            ioCounterID: "disk3",
            fileSystem: "APFS",
            totalBytes: 245_000_000_000,
            freeBytes: 110_000_000_000,
            purgeableBytes: 28_000_000_000,
            usedBytes: 163_000_000_000,
            isInternal: true,
            isRemovable: false,
            isEjectable: false,
            smart: nil,
            readBytesPerSec: nil,
            writeBytesPerSec: nil,
            totalReadBytes: nil,
            totalWrittenBytes: nil
        )
        suite.expect(Defaults.registeredDefaults[DiskMenuBarStyle.defaultsKey] as? String == "percent",
                     "disk menu bar style registers the existing percentage default")
        suite.expect(SettingsBackupSupport.exportKeys().contains(DiskMenuBarStyle.defaultsKey),
                     "disk menu bar style travels in settings backups")
        for style in DiskMenuBarStyle.allCases {
            let restored = SettingsBackupSupport.sanitizedSettings(from: [
                SettingsBackupSupport.formatVersionKey: SettingsBackupSupport.formatVersion,
                SettingsBackupSupport.settingsKey: [DiskMenuBarStyle.defaultsKey: style.rawValue],
            ])
            suite.expect(restored?[DiskMenuBarStyle.defaultsKey] as? String == style.rawValue,
                         "settings backup restores disk menu bar style \(style.rawValue)")
        }
        expectEqual(DiskMenuBarStyle.percent.value(for: diskDevice), "67%", "disk menu bar used percentage")
        expectEqual(DiskMenuBarStyle.percent.minimumValue, "100%", "percentage reserves percentage width")
        expectEqual(DiskMenuBarStyle.free.minimumValue, "1000 GB", "available space reserves numeric width")
        suite.expect(DiskMenuBarStyle.percent.showsPercentage,
                     "used percentage supports bars")
        suite.expect(!DiskMenuBarStyle.free.showsPercentage && !DiskMenuBarStyle.used.showsPercentage,
                     "raw capacity options remain numeric")
        expectEqual(DiskMenuBarStyle.free.value(for: diskDevice), "110 GB", "disk menu bar reports available bytes directly")
        expectEqual(DiskMenuBarStyle.used.value(for: diskDevice), "163 GB", "disk menu bar reports used bytes directly")
        var emptyDisk = diskDevice
        emptyDisk.totalBytes = 0
        emptyDisk.freeBytes = 0
        emptyDisk.usedBytes = 0
        expectEqual(DiskMenuBarStyle.percent.value(for: emptyDisk), "0%", "disk menu bar zero capacity")
        expectEqual(DiskMenuBarStyle.free.value(for: emptyDisk), "0 B", "disk menu bar zero available space")
        expectEqual(DiskMenuBarStyle.used.value(for: emptyDisk), "0 B", "disk menu bar zero used space")
        suite.expect(diskDevice.purgeableBytes == 28_000_000_000, "disk reading preserves purgeable bytes")
        suite.expectClose(diskDevice.usedFraction, 163.0 / 245.0, "disk used fraction reflects physical used bytes")

        let maxCapacityStringJSON = Data(#"{"SPPowerDataType":[{"sppower_battery_health_info":{"sppower_battery_health_maximum_capacity":"93%"}}]}"#.utf8)
        suite.expect(MaxCapacityProbe.percent(fromSystemProfilerJSON: maxCapacityStringJSON) == 93,
               "battery maximum capacity parses percentage strings")
        let maxCapacityNumberJSON = Data(#"{"SPPowerDataType":[{"sppower_battery_health_info":{"sppower_battery_health_maximum_capacity":93}}]}"#.utf8)
        suite.expect(MaxCapacityProbe.percent(fromSystemProfilerJSON: maxCapacityNumberJSON) == 93,
               "battery maximum capacity parses numeric JSON")
        let maxCapacityNestedJSON = Data(#"{"SPPowerDataType":[{"_items":[{"_items":[{"Maximum Capacity":"93%"}]}]}]}"#.utf8)
        suite.expect(MaxCapacityProbe.percent(fromSystemProfilerJSON: maxCapacityNestedJSON) == 93,
               "battery maximum capacity parses nested System Report keys")
        let maxCapacityUnavailableJSON = Data(#"{"SPPowerDataType":[{"sppower_battery_health_info":{"sppower_battery_health_maximum_capacity":"EM_DASH"}}]}"#.utf8)
        suite.expect(MaxCapacityProbe.percent(fromSystemProfilerJSON: maxCapacityUnavailableJSON) == nil,
               "battery maximum capacity ignores placeholder values")

        suite.expect(BatteryTimeSupport.remainingSeconds(timeToEmptyMinutes: 222,
                                                   externalConnected: false,
                                                   isCharging: false) == 13_320,
               "battery time converts the public time-to-empty minutes")
        suite.expect(BatteryTimeSupport.remainingSeconds(timeToEmptyMinutes: -1,
                                                   externalConnected: false,
                                                   isCharging: false) == nil,
               "battery time preserves the system calculating state")
        suite.expect(BatteryTimeSupport.remainingSeconds(timeToEmptyMinutes: 222,
                                                   externalConnected: true,
                                                   isCharging: false) == nil,
               "battery time stays hidden on external power")
        suite.expect(BatteryTimeSupport.remainingSeconds(timeToEmptyMinutes: 222,
                                                   externalConnected: false,
                                                   isCharging: true) == nil,
               "battery time stays hidden while charging")
        suite.expect(BatteryTimeSupport.remainingSeconds(timeToEmptyMinutes: 65_535,
                                                   externalConnected: false,
                                                   isCharging: false) == nil,
               "battery time ignores the public unavailable sentinel")
        suite.expect(BatteryTimeSupport.formatted(seconds: 13_320) == "3h 42m",
               "battery time formats hours and minutes")
        suite.expect(BatteryTimeSupport.formatted(seconds: 3600) == "1h 0m",
               "battery time formats an exact hour")
        suite.expect(BatteryTimeSupport.formatted(seconds: 30) == "0h 1m",
               "battery time keeps a positive final minute visible")
        suite.expect(BatteryTimeSupport.formatted(seconds: 1e21) == nil,
               "battery time returns nil rather than trapping on an absurd input")

        expectEqual(BatteryPowerSupport.menuBarSymbol(percent: 80,
                                                      isCharging: false,
                                                      externalConnected: true),
                    "battery.100.bolt",
                    "a charge held at a limit still reads as external power")
        expectEqual(BatteryPowerSupport.menuBarSymbol(percent: 100,
                                                      isCharging: false,
                                                      externalConnected: true),
                    "battery.100.bolt",
                    "a full battery on its adapter still reads as external power")
        expectEqual(BatteryPowerSupport.menuBarSymbol(percent: 42,
                                                      isCharging: true,
                                                      externalConnected: true),
                    "battery.100.bolt",
                    "a charge in progress keeps the bolt")
        expectEqual(BatteryPowerSupport.menuBarSymbol(percent: 42,
                                                      isCharging: true,
                                                      externalConnected: false),
                    "battery.100.bolt",
                    "a charge reported before its adapter keeps the bolt")
        expectEqual(BatteryPowerSupport.menuBarSymbol(percent: 42,
                                                      isCharging: false,
                                                      externalConnected: false),
                    "battery.50",
                    "an unplugged Mac shows its charge level, never the bolt")
        expectEqual(BatteryPowerSupport.menuBarSymbol(percent: 5,
                                                      isCharging: false,
                                                      externalConnected: false),
                    "battery.0",
                    "an unplugged Mac keeps the level thresholds it always had")

        suite.expect(BatteryPowerSupport.state(isCharging: false,
                                               externalConnected: true,
                                               hasBattery: true) == .externalPower,
               "a stopped charge on the adapter is external power, not battery power")
        suite.expect(BatteryPowerSupport.state(isCharging: true,
                                               externalConnected: true,
                                               hasBattery: true) == .charging,
               "a charge in progress is named as charging")
        suite.expect(BatteryPowerSupport.state(isCharging: false,
                                               externalConnected: false,
                                               hasBattery: true) == .onBattery,
               "an unplugged Mac with a battery is on battery power")
        suite.expect(BatteryPowerSupport.state(isCharging: false,
                                               externalConnected: false,
                                               hasBattery: false) == .unavailable,
               "a Mac with no battery and no adapter reading has nothing to report")
        suite.expect(BatteryPowerSupport.state(isCharging: true,
                                               externalConnected: false,
                                               hasBattery: true) == .charging,
               "a charge claimed without an adapter flag is still never battery power")

        suite.expect(MetricFormat.systemPowerWatts(measured: 3,
                                             batteryWatts: 10,
                                             externalConnected: true) == 3,
               "system power keeps its independent sensor while connected to power")
        suite.expect(MetricFormat.systemPowerWatts(measured: nil,
                                             batteryWatts: 10,
                                             externalConnected: true) == nil,
               "system power does not mirror adapter input while connected to power")
        suite.expect(MetricFormat.systemPowerWatts(measured: nil,
                                             batteryWatts: -4,
                                             externalConnected: false) == 4,
               "battery discharge remains a valid system-power fallback")
        suite.expect(MetricFormat.systemPowerWatts(measured: nil,
                                             batteryWatts: -4,
                                             externalConnected: true) == nil,
               "battery flow alone does not claim total system power while plugged in")
        suite.expect(MetricFormat.systemPowerWatts(measured: nil,
                                             batteryWatts: nil,
                                             externalConnected: true) == nil,
               "a desktop without a system sensor does not claim adapter input as system power")
        suite.expect(MetricFormat.systemPowerWatts(measured: 30,
                                             batteryWatts: nil,
                                             externalConnected: true) == 30,
               "a desktop keeps its independent system total sensor")
        suite.expect(MetricFormat.adapterPowerWatts(measured: nil,
                                                   dcInRailWatts: 198,
                                                   hasInternalBattery: false,
                                                   externalConnected: true) == 198,
               "a desktop reports its DC-In rail as adapter input when the adapter total is unavailable")
        suite.expect(MetricFormat.adapterPowerWatts(measured: 210,
                                                   dcInRailWatts: 198,
                                                   hasInternalBattery: false,
                                                   externalConnected: true) == 210,
               "the measured adapter total takes priority over the desktop rail")
        suite.expect(MetricFormat.adapterPowerWatts(measured: 210,
                                                   dcInRailWatts: 198,
                                                   hasInternalBattery: false,
                                                   externalConnected: false) == 210,
               "the measured adapter total does not depend on a power-connection flag")
        suite.expect(MetricFormat.adapterPowerWatts(measured: nil,
                                                   dcInRailWatts: 198,
                                                   hasInternalBattery: false,
                                                   externalConnected: false) == nil,
               "a desktop without a confirmed power connection does not use the DC-In rail")
        suite.expect(MetricFormat.adapterPowerWatts(measured: nil,
                                                   dcInRailWatts: 13,
                                                   hasInternalBattery: true,
                                                   externalConnected: true) == nil,
               "a Mac with a battery never uses the desktop DC-In rail fallback")
        suite.expect(MetricFormat.adapterPowerWatts(measured: 13,
                                                   dcInRailWatts: 198,
                                                   hasInternalBattery: true,
                                                   externalConnected: true) == 13,
               "a Mac with a battery keeps its measured adapter input")
        suite.expect(MetricFormat.adapterPowerWatts(measured: nil,
                                                   dcInRailWatts: nil,
                                                   hasInternalBattery: false,
                                                   externalConnected: true) == nil,
               "an unavailable desktop rail does not create an adapter reading")

        // MARK: Peripheral battery helpers

        suite.expect(PeripheralBatterySupport.percent(from: "87%") == 87,
               "peripheral battery parses percentage strings")
        suite.expect(PeripheralBatterySupport.percent(from: NSNumber(value: 62.4)) == 62,
               "peripheral battery rounds numeric values")
        suite.expect(PeripheralBatterySupport.percent(from: 140) == nil,
               "peripheral battery ignores invalid percentages")
        suite.expect(PeripheralBatterySupport.percent(from: NSNumber(value: UInt64.max)) == nil,
               "peripheral battery returns nil rather than trapping on a huge device number")
        suite.expect(PeripheralBatterySupport.percent(from: NSNumber(value: Double.greatestFiniteMagnitude)) == nil,
               "peripheral battery returns nil rather than trapping on the largest finite number")
        suite.expect(PeripheralBatterySupport.percent(from: "1e300") == nil,
               "peripheral battery returns nil rather than trapping on an absurd percentage string")
        suite.expect(PeripheralBatterySupport.percent(from: 55) == 55,
               "peripheral battery keeps an integer percentage")
        suite.expect(PeripheralBatterySupport.percent(from: "80") == 80,
               "peripheral battery parses a bare percentage string")
        suite.expect(PeripheralBatterySupport.percent(from: NSNumber(value: 42.6)) == 43,
               "peripheral battery rounds a fractional percentage up")
        suite.expect(PeripheralBatterySupport.percent(from: NSNumber(value: 42.4)) == 42,
               "peripheral battery rounds a fractional percentage down")
        suite.expect(PeripheralBatterySupport.percent(from: -5) == nil,
               "peripheral battery ignores a negative percentage")
        suite.expect(PeripheralBatterySupport.percent(from: 0) == 0,
               "peripheral battery keeps an empty battery as zero rather than nil")
        suite.expect(PeripheralBatterySupport.percent(from: 100) == 100,
               "peripheral battery keeps a full battery")
        suite.expect(PeripheralBatterySupport.percent(from: Double.nan) == nil,
               "peripheral battery ignores a not-a-number reading")
        suite.expect(PeripheralBatterySupport.percent(from: "abc") == nil,
               "peripheral battery ignores unreadable text")
        suite.expect(PeripheralBatterySupport.percent(from: nil) == nil,
               "peripheral battery ignores a missing value")
        let usageMouse = [["DeviceUsagePage": 1, "DeviceUsage": 2]]
        suite.expect(PeripheralBatterySupport.kind(product: "Wireless Device",
                                             primaryUsagePage: nil,
                                             primaryUsage: nil,
                                             usagePairs: usageMouse) == .mouse,
               "peripheral battery infers mouse from HID usage")
        suite.expect(PeripheralBatterySupport.kind(product: "soundcore Space Q45",
                                             minorType: "Headset",
                                             primaryUsagePage: nil,
                                             primaryUsage: nil,
                                             usagePairs: []) == .audio,
               "peripheral battery infers Bluetooth headsets as audio devices")
        let bluetoothJSON = Data("""
        {"SPBluetoothDataType":[{"device_connected":[
          {"soundcore Space Q45":{"device_address":"F4:9D:8A:A2:4C:12","device_batteryLevelMain":"100%","device_minorType":"Headset"}},
          {"AirPods Pro":{"device_address":"E5:04:BE:68:C2:93","device_batteryLevelCase":"88%","device_batteryLevelLeft":"92%","device_batteryLevelRight":"90%"}},
          {"Travel Pointer":{"device_address":"F0:00:00:00:00:01","device_minorType":"Mouse"}}
        ],"device_not_connected":[
          {"Old Mouse":{"device_address":"00:00:00:00:00:00","device_batteryLevelMain":"12%","device_minorType":"Mouse"}}
        ]}]}
        """.utf8)
        let bluetoothDevices = PeripheralBatterySupport.bluetoothDevices(fromSystemProfilerJSON: bluetoothJSON)
        suite.expect(bluetoothDevices.contains(PeripheralBatteryDevice(id: "Bluetooth:F4:9D:8A:A2:4C:12",
                                                                 name: "soundcore Space Q45",
                                                                 percent: 100,
                                                                 kind: .audio)),
               "peripheral battery parses connected Bluetooth headset battery")
        suite.expect(bluetoothDevices.contains(PeripheralBatteryDevice(
            id: "Bluetooth:E5:04:BE:68:C2:93",
            name: "AirPods Pro",
            percent: 88,
            kind: .audio,
            isCharging: false,
            components: [
                BatteryComponentReading(label: "L", percent: 92),
                BatteryComponentReading(label: "R", percent: 90),
                BatteryComponentReading(label: "Case", percent: 88),
            ]
        )), "peripheral battery uses the lowest connected AirPods component and preserves L/R/Case readings")
        suite.expect(!bluetoothDevices.contains { $0.name == "Old Mouse" },
               "peripheral battery ignores disconnected Bluetooth devices")
        let bluetoothKinds = PeripheralBatterySupport.bluetoothKindsByName(
            fromSystemProfilerJSON: bluetoothJSON
        )
        suite.expect(bluetoothKinds["travel pointer"] == .mouse,
               "peripheral battery keeps the kind of connected devices without profiler charge data")
        let gattDevices = PeripheralBatterySupport.mergingBluetoothReadings(
            [
                BluetoothBatteryReading(id: "pointer", name: "Travel Pointer", percent: 73),
                BluetoothBatteryReading(id: "pointer", name: "Renamed Pointer", percent: 64),
                BluetoothBatteryReading(id: "duplicate", name: "soundcore space q45", percent: 17),
                BluetoothBatteryReading(id: "invalid", name: "Invalid Accessory", percent: 101),
            ],
            into: bluetoothDevices,
            knownKinds: bluetoothKinds
        )
        suite.expect(gattDevices.contains(PeripheralBatteryDevice(id: "BluetoothGATT:pointer",
                                                            name: "Travel Pointer",
                                                            percent: 73,
                                                            kind: .mouse)),
               "peripheral battery adds a standard Bluetooth battery reading with its known kind")
        suite.expect(gattDevices.first { $0.name.caseInsensitiveCompare("soundcore Space Q45") == .orderedSame }?.percent == 100,
               "peripheral battery keeps richer profiler data instead of a duplicate standard reading")
        suite.expect(!gattDevices.contains { $0.name == "Renamed Pointer" },
               "peripheral battery keeps one row per Bluetooth identity")
        suite.expect(!gattDevices.contains { $0.name == "Invalid Accessory" },
               "peripheral battery rejects invalid standard Bluetooth percentages")
        let keyboard = PeripheralBatteryDevice(id: "keyboard",
                                               name: "Magic Keyboard",
                                               percent: 78,
                                               kind: .keyboard)
        let mouse = PeripheralBatteryDevice(id: "mouse",
                                            name: "Magic Mouse",
                                            percent: 24,
                                            kind: .mouse)
        suite.expect(PeripheralBatterySupport.sorted([keyboard, mouse]).map(\.id) == ["mouse", "keyboard"],
               "peripheral battery devices sort by lowest charge first")
        let menuMetric = PeripheralBatterySupport.menuBarMetric(for: [keyboard, mouse])
        suite.expect(menuMetric?.label == "MOU" && menuMetric?.value == "24%+1",
               "peripheral battery menu metric shows the lowest device and extra count")
        suite.expect(PeripheralBatteryRefreshPolicy.shouldStartBluetoothRefresh(
            now: 300,
            lastStartedAt: -.greatestFiniteMagnitude,
            lastFinishedAt: -.greatestFiniteMagnitude,
            isRunning: false,
            interval: 300
        ), "peripheral Bluetooth refresh starts when no cache exists")
        suite.expect(!PeripheralBatteryRefreshPolicy.shouldStartBluetoothRefresh(
            now: 400,
            lastStartedAt: 300,
            lastFinishedAt: 305,
            isRunning: true,
            interval: 300
        ), "peripheral Bluetooth refresh is single-flight")
        suite.expect(!PeripheralBatteryRefreshPolicy.shouldStartBluetoothRefresh(
            now: 500,
            lastStartedAt: 300,
            lastFinishedAt: 305,
            isRunning: false,
            interval: 300
        ), "peripheral Bluetooth refresh respects its cache interval")
        suite.expect(PeripheralBatteryRefreshPolicy.shouldStartBluetoothRefresh(
            now: 606,
            lastStartedAt: 300,
            lastFinishedAt: 305,
            isRunning: false,
            interval: 300
        ), "peripheral Bluetooth refresh runs again only after the interval")

        // Phase 5: Charging flags, Gamepad & UPS classification, Apple Continuity BLE decoder, Widget IPC & reload policy
        suite.expect(PeripheralBatterySupport.charging(in: ["BatteryStatusFlags": 1])
                && PeripheralBatterySupport.charging(in: ["BatteryStatusFlags": 2])
                && PeripheralBatterySupport.charging(in: ["IsCharging": true])
                && !PeripheralBatterySupport.charging(in: ["BatteryStatusFlags": 4])
                && !PeripheralBatterySupport.charging(in: ["BatteryStatusFlags": 0]),
               "peripheral battery decodes HID BatteryStatusFlags charging state")
        suite.expect(PeripheralBatterySupport.kind(product: "DualSense Wireless Controller",
                                             primaryUsagePage: 1,
                                             primaryUsage: 5,
                                             usagePairs: []) == .gamepad
                && PeripheralBatterySupport.kind(product: "Xbox Wireless Controller",
                                             primaryUsagePage: nil,
                                             primaryUsage: nil,
                                             usagePairs: []) == .gamepad
                && PeripheralBatterySupport.kind(product: "Back-UPS ES 700G",
                                             primaryUsagePage: nil,
                                             primaryUsage: nil,
                                             usagePairs: []) == .ups,
               "peripheral battery classifies gamepads and UPS power supplies")
        let upsParsed = PeripheralBatterySupport.upsDevices(fromPowerSourcesDescriptions: [
            ["Type": "InternalBattery", "Name": "InternalBattery-0", "Current Capacity": 80, "Max Capacity": 100],
            ["Type": "UPS", "Name": "APC Back-UPS 650", "Current Capacity": 94, "Max Capacity": 100,
             "Is Charging": true, "Hardware Serial Number": "UPS12345"],
        ])
        suite.expect(upsParsed.count == 1
                && upsParsed[0].id == "UPS:UPS12345"
                && upsParsed[0].percent == 94
                && upsParsed[0].kind == .ups
                && upsParsed[0].isCharging,
               "UPS parser extracts external USB HID UPS units and skips internal Mac batteries")
        // Apple Continuity 0x07 open-case payload with 0x004C company prefix:
        // flipped bit clear -> budA = L (80%), budB = R (90%), case = 70%, L & case charging
        let airpodsPacket = Data([0x4C, 0x00, 0x07, 0x19, 0x01, 0x0E, 0x20, 0x00, 0x98, 0x57, 0x00, 0x00])
        let decodedAirPods = PeripheralBatterySupport.parseAppleProximityPacket(airpodsPacket)
        suite.expect(decodedAirPods?.leftPercent == 80
                && decodedAirPods?.rightPercent == 90
                && decodedAirPods?.casePercent == 70
                && decodedAirPods?.leftCharging == true
                && decodedAirPods?.rightCharging == false
                && decodedAirPods?.caseCharging == true
                && decodedAirPods?.lowestPercent == 70,
               "Apple Continuity proximity packet decodes L/R/Case levels and charging flags")
        suite.expect(PeripheralBatterySupport.parseAppleProximityPacket(Data([0x4C, 0x00, 0x10, 0x05])) == nil,
               "Apple Continuity proximity decoder ignores unrelated or truncated packets")

        // Widget snapshot bounded encoding & reload throttling policy
        let baseDate = Date(timeIntervalSince1970: 1_750_000_000)
        let snap1 = VorssaintWidgetSnapshot(
            generatedAt: baseDate,
            language: "pt-BR",
            batteries: [
                BatteryHubDevice(id: "Mac:internal", name: "MacBook Pro", category: .mac,
                                 symbolName: "laptopcomputer", percent: 80, isCharging: false, lastUpdated: baseDate),
            ],
            system: WidgetSystemMetrics(cpuPercent: 20, ramPercent: 50, cpuTempC: 55, diskFreeGB: 120),
            ai: WidgetAIUsageSummary(todayTokens: 1000, todayCostUSD: 0.05, todayRequests: 2)
        )
        let encodedSnap = try? WidgetSnapshotExchange.encodeBounded(snap1)
        suite.expect(encodedSnap != nil && (encodedSnap?.count ?? 0) <= WidgetSnapshotExchange.maximumPayloadBytes,
               "widget snapshot encodes compactly within CFPreferences payload budget")
        suite.expect(VorssaintWidgetKind.all.count == 10,
               "VorssaintWidgetKind.all lists all 10 native desktop widget kinds")
        var reloadPolicy = WidgetReloadPolicy()
        let firstReload = reloadPolicy.kindsToReload(for: snap1, now: baseDate)
        suite.expect(firstReload == Set(VorssaintWidgetKind.all),
               "widget reload policy reloads all ten widget kinds on initial snapshot")
        let steadyReload = reloadPolicy.kindsToReload(for: snap1, now: baseDate.addingTimeInterval(10))
        suite.expect(steadyReload.isEmpty,
               "widget reload policy throttles identical snapshots inside cooldown")
        var chargingSnap = snap1
        chargingSnap.batteries[0].isCharging = true
        let chargingReload = reloadPolicy.kindsToReload(for: chargingSnap, now: baseDate.addingTimeInterval(12))
        suite.expect(chargingReload == [VorssaintWidgetKind.batteries],
               "widget reload policy triggers immediate battery widget reload on charging transition")
        var controlsSnap = chargingSnap
        controlsSnap.quickControls = WidgetQuickControlsState(
            keepAwakeActive: true,
            tactileAudioActive: false,
            activeDisplayProfileName: "Studio",
            activeWorkspaceProfileName: "Dev",
            displayProfilesCount: 1,
            workspaceProfilesCount: 1
        )
        let controlsReload = reloadPolicy.kindsToReload(for: controlsSnap, now: baseDate.addingTimeInterval(14))
        suite.expect(controlsReload == [VorssaintWidgetKind.controls],
               "widget reload policy triggers immediate quick controls reload when live toggle state changes")
        var throttleSnap = controlsSnap
        throttleSnap.system?.cpuSpeedLimitPercent = 72
        let throttleReload = reloadPolicy.kindsToReload(for: throttleSnap, now: baseDate.addingTimeInterval(16))
        suite.expect(throttleReload == [VorssaintWidgetKind.system],
               "widget reload policy triggers immediate system reload when thermal throttling activates")
        let periodicReload = reloadPolicy.kindsToReload(for: throttleSnap, now: baseDate.addingTimeInterval(320))
        suite.expect(periodicReload == Set(VorssaintWidgetKind.all),
               "widget reload policy refreshes all ten widgets once periodic interval elapses")

        // Cooldown retention: a battery drop inside cooldown must not overwrite the baseline,
        // so once cooldown passes the unchanged drop still triggers a reload.
        var retentionPolicy = WidgetReloadPolicy()
        _ = retentionPolicy.kindsToReload(for: snap1, now: baseDate)
        var droppedBatterySnap = snap1
        droppedBatterySnap.batteries[0] = BatteryHubDevice(
            id: "Mac:internal", name: "MacBook Pro", category: .mac,
            symbolName: "laptopcomputer", percent: 79, isCharging: false, lastUpdated: baseDate.addingTimeInterval(10)
        )
        suite.expect(retentionPolicy.kindsToReload(for: droppedBatterySnap, now: baseDate.addingTimeInterval(10)).isEmpty,
               "widget reload policy suppresses a 1% battery drop inside cooldown")
        suite.expect(retentionPolicy.kindsToReload(for: droppedBatterySnap, now: baseDate.addingTimeInterval(50)) == [VorssaintWidgetKind.batteries],
               "widget reload policy retains its last-reloaded battery baseline and reloads after cooldown")

        // Gradual drift: small CPU increments that stay under 20% per tick must accumulate
        // against the last-reloaded baseline and trigger once total drift reaches 20%.
        var driftPolicy = WidgetReloadPolicy()
        _ = driftPolicy.kindsToReload(for: snap1, now: baseDate)
        var driftSnap = snap1
        driftSnap.system?.cpuPercent = 28
        suite.expect(driftPolicy.kindsToReload(for: driftSnap, now: baseDate.addingTimeInterval(70)).isEmpty,
               "widget reload policy suppresses sub-threshold CPU drift (+8%)")
        driftSnap.system?.cpuPercent = 36
        suite.expect(driftPolicy.kindsToReload(for: driftSnap, now: baseDate.addingTimeInterval(140)).isEmpty,
               "widget reload policy suppresses sub-threshold CPU drift (+16%)")
        driftSnap.system?.cpuPercent = 42
        suite.expect(driftPolicy.kindsToReload(for: driftSnap, now: baseDate.addingTimeInterval(210)) == [VorssaintWidgetKind.system],
               "widget reload policy triggers system reload once cumulative CPU drift reaches 20%")

        // Immediate reload on battery isConnected state transition.
        var connPolicy = WidgetReloadPolicy()
        _ = connPolicy.kindsToReload(for: snap1, now: baseDate)
        var disconnectedSnap = snap1
        disconnectedSnap.batteries[0].isConnected = false
        suite.expect(connPolicy.kindsToReload(for: disconnectedSnap, now: baseDate.addingTimeInterval(5)) == [VorssaintWidgetKind.batteries],
               "widget reload policy triggers immediate battery reload when a device disconnects")

        // AI token, cost, week, and month deltas trigger reload after AI cooldown.
        var aiPolicy = WidgetReloadPolicy()
        _ = aiPolicy.kindsToReload(for: snap1, now: baseDate)
        var aiTokenSnap = snap1
        aiTokenSnap.ai?.todayTokens = 1500
        suite.expect(aiPolicy.kindsToReload(for: aiTokenSnap, now: baseDate.addingTimeInterval(10)).isEmpty,
               "widget reload policy throttles AI token changes inside cooldown")
        suite.expect(aiPolicy.kindsToReload(for: aiTokenSnap, now: baseDate.addingTimeInterval(50)) == [VorssaintWidgetKind.ai],
               "widget reload policy reloads AI widget on todayTokens delta after cooldown")
        var aiWeekSnap = aiTokenSnap
        aiWeekSnap.ai?.weekTokens = 9000
        suite.expect(aiPolicy.kindsToReload(for: aiWeekSnap, now: baseDate.addingTimeInterval(100)) == [VorssaintWidgetKind.ai],
               "widget reload policy reloads AI widget on weekTokens delta after cooldown")
        var aiMonthCostSnap = aiWeekSnap
        aiMonthCostSnap.ai?.monthCostUSD = 4.25
        suite.expect(aiPolicy.kindsToReload(for: aiMonthCostSnap, now: baseDate.addingTimeInterval(150)) == [VorssaintWidgetKind.ai],
               "widget reload policy reloads AI widget on monthCostUSD delta after cooldown")

        // Independent controls periodic cadence: reloading batteries mid-window does not
        // postpone controls, and recording a controls reload resets controls' own clock.
        var controlsCadencePolicy = WidgetReloadPolicy()
        _ = controlsCadencePolicy.kindsToReload(for: snap1, now: baseDate)
        var midChargingSnap = snap1
        midChargingSnap.batteries[0].isCharging = true
        suite.expect(controlsCadencePolicy.kindsToReload(for: midChargingSnap, now: baseDate.addingTimeInterval(200)) == [VorssaintWidgetKind.batteries],
               "battery charging reload updates only battery baseline")
        let at305 = controlsCadencePolicy.kindsToReload(for: midChargingSnap, now: baseDate.addingTimeInterval(305))
        suite.expect(at305.contains(VorssaintWidgetKind.controls)
                && at305.contains(VorssaintWidgetKind.system)
                && at305.contains(VorssaintWidgetKind.ai)
                && !at305.contains(VorssaintWidgetKind.batteries),
               "controls reloads on its own periodic interval independently of battery reloads")
        controlsCadencePolicy.recordControlsReload(midChargingSnap.quickControls, now: baseDate.addingTimeInterval(550))
        let at610 = controlsCadencePolicy.kindsToReload(for: midChargingSnap, now: baseDate.addingTimeInterval(610))
        suite.expect(!at610.contains(VorssaintWidgetKind.controls),
               "recording a fast controls reload advances controls periodic cadence")

        // Oversized payload trimming in encodeBounded covers batteries, topProviders,
        // weekTopProviders, monthTopProviders, memory.topProcesses and storage.volumes.
        let longName = String(repeating: "DeviceProviderName", count: 8)
        let manyProviders = (0..<160).map { i in
            WidgetAIProviderEntry(id: "prov-\(i)", name: "\(longName)-\(i)", todayTokens: 10_000 - i, todayCostUSD: 1.25)
        }
        let manyBatteries = (0..<30).map { i in
            BatteryHubDevice(id: "bt-\(i)", name: "\(longName)-Bat-\(i)", category: .audio,
                             symbolName: "headphones", percent: 50, lastUpdated: baseDate)
        }
        let manyMemoryProcs = (0..<12).map { i in
            WidgetProcessMemoryEntry(id: "proc-\(i)", name: "\(longName)-App-\(i)", megabytes: 1024 - i * 10)
        }
        let manyVolumes = (0..<10).map { i in
            WidgetVolumeEntry(id: "/Volumes/Disk-\(i)", name: "\(longName)-Vol-\(i)",
                              freeGB: 100, totalGB: 500, isInternal: i == 0)
        }
        let oversizedSnap = VorssaintWidgetSnapshot(
            generatedAt: baseDate,
            language: "en-US",
            batteries: manyBatteries,
            system: WidgetSystemMetrics(cpuPercent: 15, ramPercent: 40),
            ai: WidgetAIUsageSummary(
                todayTokens: 500_000,
                todayCostUSD: 12.0,
                todayRequests: 50,
                topProviders: manyProviders,
                weekTokens: 2_000_000,
                weekCostUSD: 40.0,
                weekRequests: 200,
                weekTopProviders: manyProviders,
                monthTokens: 8_000_000,
                monthCostUSD: 120.0,
                monthRequests: 800,
                monthTopProviders: manyProviders
            ),
            memory: WidgetMemoryMetrics(
                usedPercent: 68, usedGB: 21.8, totalGB: 32.0,
                appGB: 12.4, wiredGB: 4.1, compressedGB: 5.3, cachedGB: 6.2,
                swapUsedGB: 1.2, pressureLevel: "warning",
                topProcesses: manyMemoryProcs
            ),
            storage: WidgetStorageMetrics(
                volumes: manyVolumes, purgeableGB: 18.5, localSnapshotsCount: 3,
                ssdHealthPercent: 97, ssdTempC: 38.0, ssdCriticalWarning: false
            )
        )
        let boundedData = try? WidgetSnapshotExchange.encodeBounded(oversizedSnap)
        let boundedDecoded = boundedData.flatMap { try? JSONDecoder().decode(VorssaintWidgetSnapshot.self, from: $0) }
        suite.expect(boundedData != nil && (boundedData?.count ?? Int.max) <= WidgetSnapshotExchange.maximumPayloadBytes,
               "encodeBounded shrinks oversized widget payloads below the 64 KB CFPreferences budget")
        suite.expect(boundedDecoded?.batteries.count == 12
                && boundedDecoded?.ai?.topProviders.count == 4
                && boundedDecoded?.ai?.weekTopProviders?.count == 4
                && boundedDecoded?.ai?.monthTopProviders?.count == 4
                && boundedDecoded?.memory?.topProcesses.count == 3
                && boundedDecoded?.storage?.volumes.count == 4,
               "encodeBounded trims batteries to 12, AI providers to 4, memory topProcesses to 3 and storage volumes to 4")

        // Full Codable round-trips & resilient empty-JSON decoding for all 6 new telemetry models.
        let fullMemory = WidgetMemoryMetrics(
            usedPercent: 64, usedGB: 10.2, totalGB: 16.0,
            appGB: 6.1, wiredGB: 2.3, compressedGB: 1.8, cachedGB: 3.4,
            swapUsedGB: 0.75, pressureLevel: "normal",
            topProcesses: [WidgetProcessMemoryEntry(id: "42:Xcode", name: "Xcode", megabytes: 3200)]
        )
        let fullNetwork = WidgetNetworkMetrics(
            isConnected: true, isWiFi: true, interfaceName: "Wi-Fi",
            ssid: "Studio5G", band: "5 GHz", rssi: -54, noise: -92,
            txRateMbps: 866.0, downBytesPerSec: 12_500_000, upBytesPerSec: 2_400_000,
            localIP: "192.168.1.42"
        )
        let sampleVolume = WidgetVolumeEntry(id: "/", name: "Macintosh HD", freeGB: 125.0, totalGB: 500.0, isInternal: true)
        suite.expectClose(sampleVolume.usedGB, 375.0, "WidgetVolumeEntry computes usedGB from totalGB - freeGB")
        suite.expect(sampleVolume.usedPercent == 75, "WidgetVolumeEntry computes usedPercent cleanly")
        let fullStorage = WidgetStorageMetrics(
            volumes: [sampleVolume], purgeableGB: 14.2, localSnapshotsCount: 2,
            ssdHealthPercent: 98, ssdTempC: 36.5, ssdCriticalWarning: false
        )
        let fullThermals = WidgetThermalsMetrics(
            macModel: "MacBookPro16,1", cpuTempC: 62.5, gpuTempC: 58.0, ssdTempC: 36.5,
            batteryTempC: 31.2, fanRPMs: [2150, 2000], fanMaxPercent: 35,
            systemWatts: 24.8, cpuSpeedLimitPercent: 100, temperatureUnit: "C"
        )
        let fullDisplay = WidgetDisplayMetrics(
            primaryDisplayName: "Studio Display", logicalWidth: 2560, logicalHeight: 1440,
            refreshHz: 60, isHiDPI: true, brightnessPercent: 72, displayCount: 2,
            activeDisplayProfileName: "Work", displayProfilesCount: 3,
            activeWorkspaceProfileName: "Code", workspaceProfilesCount: 2,
            blackoutActive: false
        )
        let fullPower = WidgetPowerMetrics(
            hasBattery: true, percent: 80, isCharging: false, externalPower: true,
            timeRemainingMinutes: nil, healthPercent: 94, cycleCount: 142,
            batteryWatts: 0.0, adapterWatts: 96, chargeLimitEnabled: true,
            chargeLimitPercent: 80, topUpActive: false
        )
        let fullTelemetrySnap = VorssaintWidgetSnapshot(
            generatedAt: baseDate,
            language: "en-US",
            batteries: snap1.batteries,
            system: snap1.system,
            ai: snap1.ai,
            preferences: WidgetPreferencesSnapshot(showSystemSSDHealth: false),
            memory: fullMemory,
            network: fullNetwork,
            storage: fullStorage,
            thermals: fullThermals,
            display: fullDisplay,
            power: fullPower
        )
        let fullEncoded = try? JSONEncoder().encode(fullTelemetrySnap)
        let fullDecoded = fullEncoded.flatMap { try? JSONDecoder().decode(VorssaintWidgetSnapshot.self, from: $0) }
        suite.expect(fullDecoded == fullTelemetrySnap,
               "VorssaintWidgetSnapshot round-trips all 6 expanded telemetry models and preferences losslessly")

        // Resilient backward-compatible Codable decoding for widget models.
        let emptyJSON = Data("{}".utf8)
        let decodedPrefs = try? JSONDecoder().decode(WidgetPreferencesSnapshot.self, from: emptyJSON)
        suite.expect(decodedPrefs == WidgetPreferencesSnapshot()
                && decodedPrefs?.showSystemSSDHealth == true,
               "WidgetPreferencesSnapshot decodes missing fields with safe defaults including showSystemSSDHealth")
        suite.expect((try? JSONDecoder().decode(WidgetMemoryMetrics.self, from: emptyJSON)) == WidgetMemoryMetrics(),
               "WidgetMemoryMetrics decodes empty JSON with safe defaults")
        suite.expect((try? JSONDecoder().decode(WidgetNetworkMetrics.self, from: emptyJSON)) == WidgetNetworkMetrics(),
               "WidgetNetworkMetrics decodes empty JSON with safe defaults")
        suite.expect((try? JSONDecoder().decode(WidgetStorageMetrics.self, from: emptyJSON)) == WidgetStorageMetrics(),
               "WidgetStorageMetrics decodes empty JSON with safe defaults")
        suite.expect((try? JSONDecoder().decode(WidgetThermalsMetrics.self, from: emptyJSON)) == WidgetThermalsMetrics(),
               "WidgetThermalsMetrics decodes empty JSON with safe defaults")
        suite.expect((try? JSONDecoder().decode(WidgetDisplayMetrics.self, from: emptyJSON)) == WidgetDisplayMetrics(),
               "WidgetDisplayMetrics decodes empty JSON with safe defaults")
        suite.expect((try? JSONDecoder().decode(WidgetPowerMetrics.self, from: emptyJSON)) == WidgetPowerMetrics(),
               "WidgetPowerMetrics decodes empty JSON with safe defaults")

        // WidgetReloadPolicy for all 6 new kinds: immediate transitions, cooldown retention & drift.
        var expandedPolicy = WidgetReloadPolicy()
        _ = expandedPolicy.kindsToReload(for: fullTelemetrySnap, now: baseDate)
        suite.expect(expandedPolicy.kindsToReload(for: fullTelemetrySnap, now: baseDate.addingTimeInterval(5)).isEmpty,
               "expanded reload policy throttles identical telemetry inside cooldown")

        var memPressureSnap = fullTelemetrySnap
        memPressureSnap.memory?.pressureLevel = "critical"
        suite.expect(expandedPolicy.kindsToReload(for: memPressureSnap, now: baseDate.addingTimeInterval(10)) == [VorssaintWidgetKind.memory],
               "memory widget reloads immediately when pressure level changes")

        var netSSIDSnap = memPressureSnap
        netSSIDSnap.network?.ssid = "Office6G"
        suite.expect(expandedPolicy.kindsToReload(for: netSSIDSnap, now: baseDate.addingTimeInterval(12)) == [VorssaintWidgetKind.network],
               "network widget reloads immediately on SSID transition")

        var storageWarnSnap = netSSIDSnap
        storageWarnSnap.storage?.ssdCriticalWarning = true
        suite.expect(expandedPolicy.kindsToReload(for: storageWarnSnap, now: baseDate.addingTimeInterval(14)) == [VorssaintWidgetKind.storage],
               "storage widget reloads immediately on SSD critical warning")

        var thermThrottleSnap = storageWarnSnap
        thermThrottleSnap.thermals?.cpuSpeedLimitPercent = 75
        suite.expect(expandedPolicy.kindsToReload(for: thermThrottleSnap, now: baseDate.addingTimeInterval(16)) == [VorssaintWidgetKind.thermals],
               "thermals widget reloads immediately when thermal throttling engages")

        var displayBlackoutSnap = thermThrottleSnap
        displayBlackoutSnap.display?.blackoutActive = true
        suite.expect(expandedPolicy.kindsToReload(for: displayBlackoutSnap, now: baseDate.addingTimeInterval(18)) == [VorssaintWidgetKind.display],
               "display widget reloads immediately when blackout toggles")

        var powerTopUpSnap = displayBlackoutSnap
        powerTopUpSnap.power?.topUpActive = true
        suite.expect(expandedPolicy.kindsToReload(for: powerTopUpSnap, now: baseDate.addingTimeInterval(20)) == [VorssaintWidgetKind.power],
               "power widget reloads immediately when battery top-up toggles")

        // Cooldown suppression & baseline retention on new kinds (e.g. memory % drift).
        var memDriftSnap = powerTopUpSnap
        memDriftSnap.memory?.usedPercent = 74
        suite.expect(expandedPolicy.kindsToReload(for: memDriftSnap, now: baseDate.addingTimeInterval(25)).isEmpty,
               "memory percentage jump is suppressed inside cooldown without overwriting baseline")
        suite.expect(expandedPolicy.kindsToReload(for: memDriftSnap, now: baseDate.addingTimeInterval(75)) == [VorssaintWidgetKind.memory],
               "memory percentage jump triggers once memoryMinCooldown elapses")
        let decodedConfig = try? JSONDecoder().decode(WidgetDeviceConfig.self, from: emptyJSON)
        suite.expect(decodedConfig == WidgetDeviceConfig(),
               "WidgetDeviceConfig decodes missing fields with safe defaults")
        let partialBattery = try? JSONDecoder().decode(
            BatteryHubDevice.self,
            from: Data(#"{"id":"bt-1","name":"Mouse"}"#.utf8)
        )
        suite.expect(partialBattery?.id == "bt-1"
                && partialBattery?.name == "Mouse"
                && partialBattery?.percent == BatteryHubDevice.unknownPercent
                && partialBattery?.hasKnownPercent == false
                && partialBattery?.displayPercentText == "--",
               "BatteryHubDevice decodes partial JSON without fabricating a battery percentage")
        let partialSnap = try? JSONDecoder().decode(
            VorssaintWidgetSnapshot.self,
            from: Data(#"{"generatedAt":0}"#.utf8)
        )
        suite.expect(partialSnap?.schema == VorssaintWidgetSnapshot.currentSchema
                && partialSnap?.language == "en-US"
                && partialSnap?.batteries.isEmpty == true
                && partialSnap?.system == nil
                && partialSnap?.ai == nil,
               "VorssaintWidgetSnapshot decodes partial JSON with backward-compatible defaults")

        suite.expect(WidgetActionCommand(rawValue: "toggleKeepAwake") == .toggleKeepAwake
                && WidgetActionCommand(rawValue: "toggleTactileAudio") == .toggleTactileAudio
                && WidgetActionCommand(rawValue: "cycleDisplayProfile") == .cycleDisplayProfile
                && WidgetActionCommand(rawValue: "cycleWorkspaceProfile") == .cycleWorkspaceProfile
                && WidgetActionCommand(rawValue: "refreshBatteries") == .refreshBatteries
                && WidgetActionCommand(rawValue: "toggleDisplayBlackout") == .toggleDisplayBlackout
                && WidgetActionCommand(rawValue: "toggleBatteryTopUp") == .toggleBatteryTopUp
                && WidgetActionCommand(rawValue: "refreshAllWidgets") == .refreshAllWidgets,
               "widget action commands round-trip cleanly across extension IPC")
        suite.expect(WidgetStrings.supportedCodes == Set(AppLanguage.allCases.map(\.rawValue)),
               "widget strings cover every supported app language")
        for code in WidgetStrings.supportedCodes {
            let localized = WidgetStrings.localized(code)
            let values = Mirror(reflecting: localized).children.compactMap { $0.value as? String }
            suite.expect(values.allSatisfy { !$0.isEmpty && !$0.contains("\u{2014}") },
                         "widget strings for \(code) are non-empty and free of em-dashes")
        }
        // Deterministic Chinese script & region resolution (never dictionary iteration order).
        let zhTW = WidgetStrings.localized("zh-TW")
        let zhHK = WidgetStrings.localized("zh-HK")
        let zhHans = WidgetStrings.localized("zh-Hans")
        for _ in 0..<10 {
            let twMatch = WidgetStrings.localized("zh-Hant-TW")
            let hkMatch = WidgetStrings.localized("zh-Hant-HK")
            let cnMatch = WidgetStrings.localized("zh-Hans-CN")
            suite.expect(twMatch.batteriesTitle == zhTW.batteriesTitle && twMatch.noDevices == zhTW.noDevices,
                         "WidgetStrings.localized(\"zh-Hant-TW\") deterministically resolves to zh-TW")
            suite.expect(hkMatch.activeState == zhHK.activeState && hkMatch.pluggedIn == zhHK.pluggedIn,
                         "WidgetStrings.localized(\"zh-Hant-HK\") deterministically resolves to zh-HK")
            suite.expect(cnMatch.batteriesTitle == zhHans.batteriesTitle && cnMatch.noDevices == zhHans.noDevices,
                         "WidgetStrings.localized(\"zh-Hans-CN\") deterministically resolves to zh-Hans")
        }

        // iOS USB & Wi-Fi battery parser, Bluetooth paired discovery, and Widget device customization
        let udids = IOSDeviceBatterySampler.parseDeviceIDs("""
        00008130-0011223344556677 (Network)
        00008130-0011223344556677 (USB)
        00008120-AABBCCDDEEFF0011 (Network)
        """)
        suite.expect(udids.count == 2
                && udids[0].udid == "00008130-0011223344556677" && !udids[0].isNetwork
                && udids[1].udid == "00008120-AABBCCDDEEFF0011" && udids[1].isNetwork,
               "iOS device ID parser deduplicates UDIDs and prefers USB over Wi-Fi")
        let parsedIPhone = IOSDeviceBatterySampler.parseBatteryDevice(
            deviceInfoOutput: "DeviceName: iPhone de Alessandro\nProductType: iPhone16,2\n",
            batteryOutput: "BatteryCurrentCapacity: 78\nBatteryIsCharging: true\nExternalConnected: true\n",
            udid: "00008130-0011223344556677",
            isNetwork: true,
            now: baseDate
        )
        suite.expect(parsedIPhone?.category == .iphone
                && parsedIPhone?.symbolName == "iphone"
                && parsedIPhone?.name == "iPhone de Alessandro"
                && parsedIPhone?.percent == 78
                && parsedIPhone?.isCharging == true
                && parsedIPhone?.transport == "Wi-Fi",
               "iOS battery parser extracts iPhone name, charge, charging state and Wi-Fi transport")
        let pairedBT = BluetoothDiscoverySupport.devices(fromSystemProfilerJSON: bluetoothJSON)
        suite.expect(pairedBT.contains(where: { $0.name == "Old Mouse" && !$0.isConnected && $0.isPaired })
                && pairedBT.contains(where: { $0.name == "AirPods Pro" && $0.isConnected && $0.components.count == 3 }),
               "Bluetooth discovery surfaces both connected and paired-disconnected devices")
        var devConfig = WidgetDeviceConfig()
        let macDev = BatteryHubDevice(id: "Mac:internal", name: "MacBook Pro", category: .mac,
                                      symbolName: "laptopcomputer", percent: 90, lastUpdated: baseDate)
        let mouseDev = BatteryHubDevice(id: "Bluetooth:AA:BB", name: "Magic Mouse", category: .mouse,
                                        symbolName: "computermouse", percent: 55, lastUpdated: baseDate)
        let firstCompose = WidgetDeviceConfig.composeVisibleDevices(
            liveDevices: [macDev, mouseDev], config: &devConfig, includeOfflineRecent: true, now: baseDate
        )
        suite.expect(firstCompose.map(\.id) == ["Mac:internal", "Bluetooth:AA:BB"],
               "widget device composition sorts Mac ahead of Bluetooth peripherals by default")
        let sleepCompose = WidgetDeviceConfig.composeVisibleDevices(
            liveDevices: [macDev], config: &devConfig, includeOfflineRecent: true, now: baseDate.addingTimeInterval(600)
        )
        suite.expect(sleepCompose.count == 2 && sleepCompose[1].id == "Bluetooth:AA:BB" && !sleepCompose[1].isConnected,
               "widget device composition preserves sleeping Bluetooth devices with last-known battery")
        devConfig.hiddenDeviceIDs.insert("Bluetooth:AA:BB")
        let hiddenCompose = WidgetDeviceConfig.composeVisibleDevices(
            liveDevices: [macDev, mouseDev], config: &devConfig, includeOfflineRecent: true, now: baseDate.addingTimeInterval(610)
        )
        suite.expect(hiddenCompose.map(\.id) == ["Mac:internal"],
               "widget device composition respects user-hidden devices")
        let storeDomain = "com.vorssaint.tests.widget-customization-store"
        let storeDefaults = UserDefaults(suiteName: storeDomain)!
        storeDefaults.removePersistentDomain(forName: storeDomain)
        defer { storeDefaults.removePersistentDomain(forName: storeDomain) }
        let testStore = WidgetCustomizationStore(defaults: storeDefaults)
        let unknownPercentBT = DiscoveredBluetoothDevice(
            id: "Bluetooth:11:22:33",
            name: "BT Keyboard",
            address: "11:22:33",
            category: .keyboard,
            symbolName: "keyboard",
            percent: nil,
            isCharging: false,
            components: [],
            isConnected: true,
            isPaired: true,
            rssi: -50,
            source: "Bluetooth"
        )
        testStore.pinBluetoothDevice(unknownPercentBT, now: baseDate)
        suite.expect(testStore.config.pinnedDevices.first?.percent == BatteryHubDevice.unknownPercent
                && testStore.config.pinnedDevices.first?.hasKnownPercent == false
                && testStore.config.pinnedDevices.first?.displayPercentText == "--",
               "pinBluetoothDevice does not fabricate 100% when discovered battery percent is nil")
        let composedWithPinned = testStore.mergeAndRecordLiveDevices([macDev], now: baseDate)
        let pinnedOut = composedWithPinned.first(where: { $0.id == "Bluetooth:11:22:33" })
        suite.expect(pinnedOut != nil && pinnedOut?.isConnected == false && pinnedOut?.hasKnownPercent == false,
               "non-live pinned Bluetooth device is marked disconnected with unknown percent")
        for language in AppLanguage.allCases {
            let ws = FeatureStrings.widgetSettings(language)
            let values = Mirror(reflecting: ws).children.compactMap { $0.value as? String }
            suite.expect(values.allSatisfy { !$0.isEmpty && !$0.contains("\u{2014}") },
                         "widget settings strings for \(language.rawValue) are complete and free of em-dashes")
        }

        // MARK: Watts & percent

        expectEqual(MetricFormat.watts(8.5), "8.5 W", "watts under 10")
        expectEqual(MetricFormat.watts(23.4), "23 W", "watts over 10 rounds")
        expectEqual(MetricFormat.wattsCompact(8.6), "9W", "watts compact rounds")
        expectEqual(MetricFormat.percent(0), "0%", "percent 0")
        expectEqual(MetricFormat.percent(0.125), "13%", "percent rounds")
        expectEqual(MetricFormat.percent(1), "100%", "percent full")
        expectEqual(MetricFormat.percent(1.4), "100%", "percent clamps high")
        expectEqual(MetricFormat.percent(-0.2), "0%", "percent clamps low")
        suite.expectClose(MetricFormat.boundedPercentage(130), 100,
                    "process percentage clamps above full hardware utilization")
        suite.expectClose(MetricFormat.boundedPercentage(-5), 0,
                    "process percentage clamps negative utilization")
        suite.expect(MetricFormat.machTimeNanoseconds(48_000_000,
                                                numerator: 125,
                                                denominator: 3) == 2_000_000_000,
               "libproc CPU ticks convert through the platform Mach timebase")
        suite.expectClose(MetricFormat.processCPUPercentage(previousNanoseconds: 1_000_000_000,
                                                       currentNanoseconds: 2_800_000_000,
                                                       elapsed: 2,
                                                       processorCount: 18), 5,
                    "process CPU delta uses the monitor wall-clock interval and machine capacity")
        suite.expectClose(MetricFormat.processCPUPercentage(previousNanoseconds: 2_000_000_000,
                                                       currentNanoseconds: 1_000_000_000,
                                                       elapsed: 2,
                                                       processorCount: 18), 0,
                    "process CPU counter resets do not create utilization spikes")
        suite.expectClose(MetricFormat.processReconciliationScale(sampledTotal: 12,
                                                             aggregatePercentage: 7), 7.0 / 12.0,
                    "process usage scales down when attribution exceeds the aggregate")
        suite.expectClose(MetricFormat.processReconciliationScale(sampledTotal: 5,
                                                             aggregatePercentage: 7), 1,
                    "unattributed aggregate usage does not inflate process rows")
        expectEqual(MetricFormat.menuBarMemoryPercent(used: 79, total: 100), "79%",
                    "menu bar memory shows the current RAM percentage")
        expectEqual(MetricFormat.menuBarMemoryPercent(used: nil, total: 100), "--%",
                    "menu bar memory keeps a placeholder when used RAM is unavailable")
        expectEqual(MetricFormat.menuBarMemoryPercent(used: 79, total: nil), "--%",
                    "menu bar memory keeps a placeholder when total RAM is unavailable")
        expectEqual(MetricFormat.menuBarMemoryPercent(used: 79, total: 0), "--%",
                    "menu bar memory keeps a placeholder when total RAM is invalid")
        suite.expectClose(MetricFormat.stabilizedGPUUsage(previous: 0.03, current: 0.80), 0.23,
                    "GPU usage readout caps one-tick upward spikes")
        suite.expectClose(MetricFormat.stabilizedGPUUsage(previous: 0.23, current: 0.80), 0.43,
                    "GPU usage readout still climbs during sustained load")
        suite.expectClose(MetricFormat.stabilizedGPUUsage(previous: 0.60, current: 0.10), 0.275,
                    "GPU usage readout falls quickly after transient load")
        suite.expectClose(MetricFormat.stabilizedGPUUsage(previous: nil, current: 1.4), 1.0,
                    "GPU usage readout clamps first sample")
        expectEqual(MetricFormat.temperature(0, unit: .celsius), "0 °C", "celsius freezing")
        expectEqual(MetricFormat.temperature(0, unit: .fahrenheit), "32 °F", "fahrenheit freezing")
        expectEqual(MetricFormat.temperature(41, unit: .fahrenheit), "106 °F", "fahrenheit rounds")
        expectEqual(MetricFormat.temperatureCompact(49.6, unit: .celsius), "50°", "compact celsius rounds")
        expectEqual(MetricFormat.temperatureCompact(49.6, unit: .fahrenheit), "121°", "compact fahrenheit rounds")
        expectEqual(MetricFormat.temperatureUnitSuffix(.celsius), "°C", "celsius suffix is explicit")
        expectEqual(MetricFormat.temperatureUnitSuffix(.fahrenheit), "°F", "fahrenheit suffix is explicit")
        let alertStrings = FeatureStrings.monitorAlerts(.enUS)
        expectEqual(String(format: alertStrings.cpuTemperatureBodyFormat,
                           MetricFormat.temperature(90, unit: .fahrenheit)),
                    "CPU reached 194 °F.", "CPU temperature alert uses the selected unit")
        expectEqual(String(format: alertStrings.batteryTemperatureBodyFormat,
                           MetricFormat.temperature(40, unit: .fahrenheit)),
                    "Battery reached 104 °F.", "battery temperature alert uses the selected unit")
        expectEqual(String(format: alertStrings.cpuTemperatureBodyFormat,
                           MetricFormat.temperature(90, unit: .celsius)),
                    "CPU reached 90 °C.", "CPU temperature alert still supports Celsius")

        // MARK: Temperature sensor selection

        let m4MaxPlatform = TemperatureSensorSelector.platform(
            brandString: "Apple M4 Max", modelIdentifier: "Mac16,5",
            performanceCoreCount: 10, efficiencyCoreCount: 4
        )
        suite.expect(m4MaxPlatform == .appleM4MaxFamily,
                     "the measured M4 Max configuration enables the verified Pro/Max map")
        let otherM4MaxConfigurations: [(String?, Int?, Int?)] = [
            ("Mac16,5", 12, 4), ("Mac16,6", 10, 4), ("Mac16,5", 10, 3),
            (nil, 10, 4), ("Mac16,5", nil, 4), ("Mac16,5", 10, nil),
            (nil, nil, nil),
        ]
        for (model, performance, efficiency) in otherM4MaxConfigurations {
            let platform = TemperatureSensorSelector.platform(
                brandString: "Apple M4 Max", modelIdentifier: model,
                performanceCoreCount: performance, efficiencyCoreCount: efficiency
            )
            suite.expect(platform == .appleM4Family,
                         "other or incompletely identified M4 Max configurations preserve the existing M4 map")
            suite.expectClose(TemperatureSensorSelector.displayedCPUTemperature(
                readings: [("Tp01", 80), ("Te05", 60), ("Tpx5", 100), ("Tp3X", 110)], platform: platform
            ) ?? -1, 80, "other M4 Max configurations keep their mapped display and alert temperature")
            suite.expectClose(TemperatureSensorSelector.displayedCPUTemperature(
                readings: [("Tp0M", 67)], platform: platform
            ) ?? -1, 67, "other M4 Max configurations preserve display fallback when no mapped sensor answers")
        }
        suite.expect(TemperatureSensorSelector.platform(brandString: "  Apple M4 Max\n") == .appleM4Family,
                     "M4 Max identification by brand alone preserves the existing M4 map")
        suite.expect(TemperatureSensorSelector.platform(
            brandString: "  Apple M4 Max\n", modelIdentifier: "Mac16,5",
            performanceCoreCount: 10, efficiencyCoreCount: 4
        ) == m4MaxPlatform,
                     "M4 Max identification ignores surrounding whitespace")
        suite.expect(TemperatureSensorSelector.isCPUCoreKey("Tpx5", platform: m4MaxPlatform)
                     && !TemperatureSensorSelector.isCPUCoreKey("Tp01", platform: m4MaxPlatform),
                     "M4 Max selects its measured regions instead of the base M4 map")
        for (name, sample) in [("loaded", M4MaxTemperatureFixtures.loaded),
                               ("parked", M4MaxTemperatureFixtures.parked),
                               ("idle", M4MaxTemperatureFixtures.idle)] {
            suite.expectClose(TemperatureSensorSelector.displayedCPUTemperature(
                readings: sample.cpu, platform: m4MaxPlatform
            ) ?? -1, sample.hottest, "M4 Max reads the measured hottest region when \(name)")
            suite.expectClose(TemperatureSensorSelector.displayedCPUTemperature(
                readings: sample.cpu + [("Tp3X", 110)], platform: m4MaxPlatform
            ) ?? -1, sample.hottest, "an auxiliary hotspot cannot override mapped M4 Max \(name) regions")
        }
        let m4MaxBroken: [(key: String, value: Double)] = [
            ("Tex0", .nan), ("Tex1", .infinity), ("Tex2", 9), ("Tex3", 125),
            ("Tpx0", 0), ("Tpx1", -4), ("Tp0M", 88),
        ]
        suite.expectClose(TemperatureSensorSelector.displayedCPUTemperature(
            readings: m4MaxBroken, platform: m4MaxPlatform
        ) ?? -1, 88, "M4 Max display preserves family fallback when its mapped set has no valid reading")
        suite.expectClose(TemperatureSensorSelector.displayedCPUTemperature(
            readings: m4MaxBroken + [("Tex1", 53.234375)], platform: m4MaxPlatform
        ) ?? -1, 53.234375, "one valid M4 Max region outranks auxiliary readings despite missing or invalid peers")
        suite.expect(TemperatureSensorSelector.displayedCPUTemperature(
            readings: Array(m4MaxBroken.dropLast()), platform: m4MaxPlatform
        ) == nil, "M4 Max does not fabricate temperatures from invalid readings")
        suite.expect(TemperatureSensorSelector.isCPUTemperatureKey("Tex1", platform: m4MaxPlatform)
                     && TemperatureSensorSelector.isCPUTemperatureKey("Tp0M", platform: m4MaxPlatform)
                     && !TemperatureSensorSelector.isCPUTemperatureKey("Tf26", platform: m4MaxPlatform)
                     && !TemperatureSensorSelector.isCPUTemperatureKey("Tg05", platform: m4MaxPlatform),
                     "M4 Max discovery keeps CPU families without admitting Tf or GPU sensors")
        let otherM4Platforms: [(String, CPUTemperaturePlatform)] = [
            ("Apple M4", .appleM4Family), ("Apple M4 Pro", .appleM4ProFamily),
            ("Apple M4 Ultra", .appleM4Family), ("Apple M5 Max", .appleM5Family),
        ]
        for (brand, expected) in otherM4Platforms {
            suite.expect(TemperatureSensorSelector.platform(
                brandString: brand, modelIdentifier: nil,
                performanceCoreCount: nil, efficiencyCoreCount: nil
            ) == expected, "M4 Max hardware validation does not restrict \(brand)")
            suite.expect(TemperatureSensorSelector.platform(
                brandString: brand, modelIdentifier: "Mac16,5",
                performanceCoreCount: 10, efficiencyCoreCount: 4
            ) == expected, "matching model and core counts cannot opt another chip into the M4 Max map")
        }

        suite.expect(TemperatureSensorSelector.platform(brandString: "Apple M1") == .appleM1Family,
               "Apple M1 uses the mapped CPU core sensor set")
        suite.expect(TemperatureSensorSelector.platform(brandString: "Apple M2 Pro") == .appleM2Family,
               "Apple M2 Pro uses the mapped CPU core sensor set")
        suite.expect(TemperatureSensorSelector.platform(brandString: "Apple M3 Max") == .appleM3Family,
               "Apple M3 Max uses the mapped CPU core sensor set")
        suite.expect(TemperatureSensorSelector.platform(brandString: "Apple M4 Ultra") == .appleM4Family,
               "Apple M4 Ultra uses the mapped CPU core sensor set")
        suite.expect(TemperatureSensorSelector.platform(brandString: "Apple M5") == .appleM5Family,
               "Apple M5 uses the mapped CPU core sensor set")
        suite.expect(TemperatureSensorSelector.platform(brandString: "Apple M10") == .unmappedAppleSilicon
               && TemperatureSensorSelector.platform(brandString: "Apple A19 Pro") == .unmappedAppleSilicon,
               "an Apple chip with no verified core map is recognised as its own case")
        let a18Platform = TemperatureSensorSelector.platform(brandString: "Apple A18 Pro")
        suite.expect(a18Platform == .generic,
               "A18 Pro preserves the CPU temperature path available before 3.3.3")
        suite.expect(TemperatureSensorSelector.platform(brandString: "  Apple A18 Pro\n") == a18Platform,
               "A18 Pro identification ignores surrounding whitespace")
        suite.expect(TemperatureSensorSelector.platform(brandString: "Apple A18 Pro Max") == .unmappedAppleSilicon,
               "A18 Pro compatibility does not guess support for another chip")
        suite.expect(!TemperatureSensorSelector.hasCPUCoreSet(platform: a18Platform),
               "A18 Pro discovery keeps its fallback readings without inventing a per-core map")
        // A small hardware diagnostic sample, followed by synthetic failure cases.
        let a18Sensors: [(key: String, value: Double)] = [
            ("Te05", 66.3), ("Tp05", 66.6), ("Tp0t", 75.0),
            ("Tg0D", 63.1), ("TB0T", 25.1),
        ]
        let a18CPUReadings = a18Sensors.filter {
            TemperatureSensorSelector.isCPUTemperatureKey($0.key, platform: a18Platform)
        }
        suite.expect(a18CPUReadings.map(\.key) == ["Te05", "Tp05", "Tp0t"],
               "A18 Pro discovery retains both CPU families and excludes GPU and battery")
        suite.expectClose(TemperatureSensorSelector.displayedCPUTemperature(
            readings: a18CPUReadings, platform: a18Platform
        ) ?? -1, 75.0, "A18 Pro restores the previous hottest CPU-family reading")
        for key in ["Te05", "Tp05", "Tp0t"] {
            suite.expectClose(TemperatureSensorSelector.displayedCPUTemperature(
                readings: [(key, 66.3)], platform: a18Platform
            ) ?? -1, 66.3, "A18 Pro keeps a readable CPU sensor when other sensors are absent: \(key)")
        }
        let a18InvalidReadings: [(key: String, value: Double)] = [
            ("Tp00", 0), ("Tp01", 7), ("Te05", 125),
            ("Te0S", .nan), ("Tp05", .infinity),
        ]
        suite.expect(TemperatureSensorSelector.displayedCPUTemperature(
            readings: a18InvalidReadings, platform: a18Platform
        ) == nil, "A18 Pro rejects broken readings instead of fabricating a temperature")
        suite.expectClose(TemperatureSensorSelector.displayedCPUTemperature(
            readings: a18InvalidReadings + [("Tp0t", 75)], platform: a18Platform
        ) ?? -1, 75, "broken A18 Pro sensors do not suppress another valid reading")
        suite.expect(TemperatureSensorSelector.displayedCPUTemperature(
            readings: [], platform: a18Platform
        ) == nil, "A18 Pro remains unavailable when no CPU sensor answers")
        suite.expect(TemperatureSensorSelector.platform(brandString: "Generic CPU") == .generic,
               "other processors keep the generic CPU sensor path")
        suite.expect(TemperatureSensorSelector.platform(brandString: "Intel(R) Core(TM) i9-9900K CPU @ 3.60GHz") == .intelFamily,
               "Intel Core processor uses the mapped Intel CPU family")
        suite.expect(TemperatureSensorSelector.platform(brandString: "Intel Xeon W-3275M") == .intelFamily,
               "Intel Xeon processor uses the mapped Intel CPU family")
        suite.expect(TemperatureSensorSelector.hasCPUCoreSet(platform: .intelFamily),
               "Intel platform carries a core sensor set")
        suite.expect(TemperatureSensorSelector.isCPUCoreKey("TC0C", platform: .intelFamily),
               "TC0C is an Intel CPU core key")
        suite.expect(TemperatureSensorSelector.isCPUTemperatureKey("TC0D", platform: .intelFamily),
               "TC0D is an Intel CPU temperature key")
        let intelSensors: [(key: String, value: Double)] = [
            ("TC0C", 52.0), ("TC1C", 58.0), ("TC0P", 55.0),
            ("TG0D", 45.0), ("TB0T", 28.0)
        ]
        suite.expectClose(TemperatureSensorSelector.displayedCPUTemperature(
            readings: intelSensors, platform: .intelFamily
        ) ?? -1, 58.0, "Intel platform selects the hottest CPU core sensor reading")
        // Temperature keys read with --sensors on a MacBookPro16,1 (Core i9-9880H,
        // Intel UHD 630 + Radeon Pro 5300M), macOS 26.7.1. The integrated GPU
        // reports as TCGC, inside the CPU's TC namespace.
        let macBookPro16_1Keys = ["TC0E", "TC0F", "TC0P", "TC1C", "TC8C", "TCGC", "TCMX", "TCSA", "TCXC",
                                  "TG0P", "TG1P", "TGDD", "TGVP", "TB0T", "TA0V", "TH0a", "Ts0P"]
        suite.expect(macBookPro16_1Keys.filter(TemperatureSensorSelector.isGPUTemperatureKey)
                == ["TCGC", "TG0P", "TG1P", "TGDD", "TGVP"],
               "Intel GPU discovery covers the discrete GPU and the integrated TCGC sensor")
        suite.expect(macBookPro16_1Keys.filter {
                    TemperatureSensorSelector.isCPUTemperatureKey($0, platform: .intelFamily)
                        && !TemperatureSensorSelector.isGPUTemperatureKey($0)
                } == ["TC0E", "TC0F", "TC0P", "TC1C", "TC8C", "TCMX", "TCSA", "TCXC"],
               "Intel CPU discovery keeps the package sensors and leaves the integrated GPU out")
        suite.expect(TemperatureSensorSelector.isGPUTemperatureKey("Tg0D")
                && TemperatureSensorSelector.isGPUTemperatureKey("TC0G")
                && !TemperatureSensorSelector.isGPUTemperatureKey("Tp01")
                && !TemperatureSensorSelector.isGPUTemperatureKey("TC0P"),
               "the shared GPU rule keeps Apple Silicon's Tg sensors and no CPU sensor")
        suite.expect(TemperatureSensorSelector.isCPUTemperatureKey("Tf4E", platform: .appleM3Family)
                && !TemperatureSensorSelector.isCPUTemperatureKey("Tf4E", platform: .appleM4Family)
                && TemperatureSensorSelector.isCPUTemperatureKey("Tp01", platform: .appleM4Family),
               "M3 discovery includes its mapped Tf family without broadening later chips")
        let m1CPU = TemperatureSensorSelector.displayedCPUTemperature(
            readings: [("Tp09", 43.0), ("Tp01", 49.0), ("Tp02", 70.0)],
            platform: .appleM1Family
        )
        suite.expectClose(m1CPU ?? -1, 49.0, "M1 family uses hottest mapped CPU core")
        let m2CPU = TemperatureSensorSelector.displayedCPUTemperature(
            readings: [("Tp1h", 7.0), ("Tp0j", 52.0), ("Tp0k", 75.0)],
            platform: .appleM2Family
        )
        suite.expectClose(m2CPU ?? -1, 52.0, "M2 family ignores broken low CPU readings")
        suite.expect(TemperatureSensorSelector.displayedCPUTemperature(
            readings: [("Tp1h", 7.0), ("Tp1t", 6.0)],
            platform: .appleM2Family
        ) == nil, "M2 family rejects a sample made only of broken low readings")
        // Some Macs of a mapped generation do not carry that generation's core
        // sensors at all. Before 3.3.3 they showed the hottest CPU-family
        // reading; the restriction that replaced it left them with nothing.
        suite.expectClose(TemperatureSensorSelector.displayedCPUTemperature(
            readings: [("Tp02", 44.0), ("Te04", 51.0)],
            platform: .appleM1Family
        ) ?? -1, 51.0, "an M1 without its mapped core sensors reads its CPU family again")
        suite.expectClose(TemperatureSensorSelector.displayedCPUTemperature(
            readings: [("Tp02", 44.0), ("Te04", 51.0)],
            platform: .unmappedAppleSilicon
        ) ?? -1, 51.0, "an Apple chip with no map at all reads its CPU family again")
        suite.expect(TemperatureSensorSelector.isCPUTemperatureKey("Tp01", platform: .unmappedAppleSilicon)
                && TemperatureSensorSelector.isCPUTemperatureKey("Te05", platform: .unmappedAppleSilicon)
                && !TemperatureSensorSelector.isCPUTemperatureKey("Tg0D", platform: .unmappedAppleSilicon),
               "an unmapped Apple chip discovers its CPU families and still excludes the GPU")
        // A mapped sensor that failed this sample is a different matter: it is
        // never quietly replaced by whatever else the Mac happens to expose.
        suite.expectClose(TemperatureSensorSelector.displayedCPUTemperature(
            readings: [("Tp01", 7.0), ("Tp0b", 44.0), ("Tp02", 71.0)],
            platform: .appleM1Family
        ) ?? -1, 44.0, "a readable mapped M1 core outranks a hotter sensor outside the map")
        var chipTemperatureCache: CachedSensorReading?
        suite.expectClose(TemperatureSensorSelector.stabilizedTemperature(
            49.25, cache: &chipTemperatureCache, now: 100, maxAge: 30,
            minimum: TemperatureSensorSelector.minimumChipTemperature
        ) ?? -1, 49.25, "legitimate chip temperature becomes the cached reading")
        suite.expectClose(TemperatureSensorSelector.stabilizedTemperature(
            7, cache: &chipTemperatureCache, now: 101, maxAge: 30,
            minimum: TemperatureSensorSelector.minimumChipTemperature
        ) ?? -1, 49.25, "broken low CPU or GPU reading preserves the last valid value")
        suite.expect(chipTemperatureCache?.updatedAt == 100 && chipTemperatureCache?.missedSamples == 1,
               "broken low chip reading does not become a fresh cached value")
        suite.expectClose(TemperatureSensorSelector.stabilizedTemperature(
            50, cache: &chipTemperatureCache, now: 102, maxAge: 30,
            minimum: TemperatureSensorSelector.minimumChipTemperature
        ) ?? -1, 50, "next legitimate chip reading replaces the bridged value")
        var batteryTemperatureCache: CachedSensorReading?
        suite.expectClose(TemperatureSensorSelector.stabilizedTemperature(
            7, cache: &batteryTemperatureCache, now: 100, maxAge: 30
        ) ?? -1, 7, "chip floor does not reject a legitimate low battery reading")
        suite.expectClose(TemperatureSensorSelector.stabilizedTemperature(
            1, cache: &batteryTemperatureCache, now: 101, maxAge: 30
        ) ?? -1, 7, "an invalid battery sample bridges the last valid reading")
        suite.expect(batteryTemperatureCache?.updatedAt == 100,
               "a bridged battery temperature keeps the real sample timestamp")
        var invalidBatteryTemperatureCache: CachedSensorReading?
        suite.expect(TemperatureSensorSelector.stabilizedTemperature(
            1, cache: &invalidBatteryTemperatureCache, now: 100, maxAge: 30
        ) == nil, "existing battery lower bound remains unchanged")
        let m3CPU = TemperatureSensorSelector.displayedCPUTemperature(
            readings: [("Te05", 44.0), ("Tf4E", 53.0), ("Tf4F", 76.0)],
            platform: .appleM3Family
        )
        suite.expectClose(m3CPU ?? -1, 53.0, "M3 family uses hottest mapped CPU core")
        let m4CPU = TemperatureSensorSelector.displayedCPUTemperature(
            readings: [("Tp00", 44.5), ("Tp01", 51.6), ("Tp0W", 67.0), ("Te04", 43.2)],
            platform: .appleM4Family
        )
        suite.expectClose(m4CPU ?? -1, 51.6, "M4 family uses hottest mapped CPU core instead of auxiliary hotspots")
        let m5CPU = TemperatureSensorSelector.displayedCPUTemperature(
            readings: [("Tp00", 45.0), ("Tp0y", 54.0), ("Tp0z", 80.0)],
            platform: .appleM5Family
        )
        suite.expectClose(m5CPU ?? -1, 54.0, "M5 family uses hottest mapped CPU core")
        let m4InvalidCPU = TemperatureSensorSelector.displayedCPUTemperature(
            readings: [("Tp01", 0.5), ("Tp05", 130.0), ("Tp09", 49.25), ("Tp0W", 67.0)],
            platform: .appleM4Family
        )
        suite.expectClose(m4InvalidCPU ?? -1, 49.25, "mapped CPU core selection ignores invalid temperatures")
        // A mapped core that answers always wins, so an auxiliary hotspot can
        // never stand in for one while the core set is talking. A tick with no
        // plausible core reading falls back to the CPU families, exactly as it
        // did before 3.3.3.
        suite.expectClose(TemperatureSensorSelector.displayedCPUTemperature(
            readings: [("Tp01", 44.5), ("Tp0W", 67.0)],
            platform: .appleM4Family
        ) ?? -1, 44.5, "a mapped core outranks a hotter auxiliary sensor")
        suite.expectClose(TemperatureSensorSelector.displayedCPUTemperature(
            readings: [("Tp00", 44.5), ("Tp0W", 67.0)],
            platform: .appleM4Family
        ) ?? -1, 67.0, "an M4 carrying none of its mapped cores reads its CPU family again")
        suite.expect(TemperatureSensorSelector.displayedCPUTemperature(
            readings: [("Tp0W", 130.0)],
            platform: .unmappedAppleSilicon
        ) == nil, "the compatibility reading still refuses an implausible temperature")

        // Real sensor dumps, so the restored reading is checked against the
        // machines that lost it rather than against invented keys.
        //
        // Mac mini (2020), Macmini9,1, Apple M1, reported on 3.3.2 (issue
        // #1353): none of its sensors were in the original M1 core set,
        // which is what 3.3.3 required before showing anything.
        let macMini9_1M1Sensors: [(key: String, value: Double)] = [
            ("Te0a", 36.31), ("Te0b", 36.31), ("Te0x", 38.08), ("Te0z", 38.08),
            ("Te3a", 37.95), ("Te3b", 46.65), ("Te3x", 40.02), ("Te3z", 60.02),
            ("Tp2a", 38.94), ("Tp2b", 48.04), ("Tp2x", 45.98), ("Tp2z", 60.98),
            ("Tp3a", 39.62), ("Tp3b", 47.02), ("Tp3x", 48.59), ("Tp3z", 60.59),
            ("Tp4a", 40.71), ("Tp4b", 50.81), ("Tp4x", 47.61), ("Tp4z", 64.61),
            ("Tp5a", 38.77), ("Tp5b", 48.97), ("Tp5x", 41.22), ("Tp5z", 57.22),
            ("Tp7a", 38.84), ("Tp7b", 47.94), ("Tp7x", 43.00), ("Tp7z", 58.00),
            ("Tp8a", 39.50), ("Tp8b", 46.90), ("Tp8x", 45.34), ("Tp8z", 57.34),
            ("Tp9a", 40.15), ("Tp9b", 50.25), ("Tp9x", 44.97), ("Tp9z", 61.97),
        ]
        suite.expect(macMini9_1M1Sensors.allSatisfy {
            TemperatureSensorSelector.isCPUTemperatureKey($0.key, platform: .appleM1Family)
        }, "this M1 exposes every one of its sensors as a CPU sensor")
        suite.expect(macMini9_1M1Sensors.filter {
            TemperatureSensorSelector.isCPUCoreKey($0.key, platform: .appleM1Family)
        }.map(\.key) == ["Te0a", "Te3a", "Tp2a", "Tp3a", "Tp4a", "Tp5a", "Tp7a", "Tp8a", "Tp9a"],
               "this M1 layout maps only its a variants as cores")
        let otherMappedPlatforms: [CPUTemperaturePlatform] = [
            .appleM2Family, .appleM3Family, .appleM4Family, .appleM4ProFamily, .appleM5Family,
        ]
        for platform in otherMappedPlatforms {
            suite.expect(!macMini9_1M1Sensors.contains {
                TemperatureSensorSelector.isCPUCoreKey($0.key, platform: platform)
            }, "the alternate M1 layout does not become a core set on another chip generation")
        }
        // 3.3.4 showed 64.61 here, the Tp4z variant, which reads well above
        // the die sensors.
        suite.expectClose(TemperatureSensorSelector.displayedCPUTemperature(
            readings: macMini9_1M1Sensors, platform: .appleM1Family
        ) ?? -1, 40.71, "this M1 shows its hottest core instead of an offset variant")

        // MacBook Pro 13-inch, MacBookPro17,1, Apple M1, macOS 27, read with
        // --sensors after a minute of full CPU load. The named HID die
        // sensors peaked at 78.23 in the same sample; the hottest variant
        // the compatibility reading would pick is Tp9z at 93.88.
        let macBookPro17_1M1Sensors: [(key: String, value: Double)] = [
            ("Te0a", 62.95), ("Te0b", 62.95), ("Te0x", 65.42), ("Te0z", 65.42),
            ("Te3a", 59.55), ("Te3b", 68.25), ("Te3x", 60.88), ("Te3z", 80.88),
            ("Tp2a", 71.69), ("Tp2b", 80.79), ("Tp2x", 75.19), ("Tp2z", 90.19),
            ("Tp3a", 75.11), ("Tp3b", 82.51), ("Tp3x", 79.67), ("Tp3z", 91.67),
            ("Tp4a", 71.72), ("Tp4b", 81.82), ("Tp4x", 75.33), ("Tp4z", 92.33),
            ("Tp5a", 67.30), ("Tp5b", 77.50), ("Tp5x", 68.91), ("Tp5z", 84.91),
            ("Tp7a", 71.16), ("Tp7b", 80.26), ("Tp7x", 75.34), ("Tp7z", 90.34),
            ("Tp8a", 74.52), ("Tp8b", 81.92), ("Tp8x", 79.39), ("Tp8z", 91.39),
            ("Tp9a", 72.42), ("Tp9b", 82.52), ("Tp9x", 76.88), ("Tp9z", 93.88),
        ]
        suite.expectClose(TemperatureSensorSelector.displayedCPUTemperature(
            readings: macBookPro17_1M1Sensors, platform: .appleM1Family
        ) ?? -1, 75.11, "a loaded MacBook Pro M1 shows its hottest core, not an offset variant")
        suite.expectClose(TemperatureSensorSelector.displayedCPUTemperature(
            readings: macBookPro17_1M1Sensors.filter { !$0.key.hasSuffix("a") },
            platform: .appleM1Family
        ) ?? -1, 93.88, "an offset variant is only the compatibility reading when no core answers")
        suite.expectClose(TemperatureSensorSelector.displayedCPUTemperature(
            readings: [("Tp09", 43.0), ("Tp01", 49.0), ("Tp2z", 70.0)],
            platform: .appleM1Family
        ) ?? -1, 49.0, "the first M1 layout keeps its cores ahead of the second layout's variants")

        // This project's own Mac, Apple M4, read with --sensors: its mapped
        // cores answer and sit well below the hottest auxiliary sensor, so it
        // is proof that restoring the sweep leaves a mapped Mac untouched.
        let appleM4Sensors: [(key: String, value: Double)] = [
            ("Te05", 45.01), ("Te09", 44.70), ("Te0H", 45.29), ("Te0S", 44.84),
            ("Tp01", 46.12), ("Tp00", 39.02), ("Tp0W", 62.56), ("Tp3X", 69.00),
        ]
        suite.expectClose(TemperatureSensorSelector.displayedCPUTemperature(
            readings: appleM4Sensors, platform: .appleM4Family
        ) ?? -1, 46.12, "a mapped M4 keeps reading its own cores, not the hotter hotspot")
        suite.expectClose(TemperatureSensorSelector.displayedCPUTemperature(
            readings: appleM4Sensors,
            platform: TemperatureSensorSelector.platform(brandString: "Apple M4")
        ) ?? -1, 46.12, "a base M4 identified by its brand keeps its mapped cores")

        // MacBook Pro 14-inch, Mac16,8, Apple M4 Pro, macOS 15.7.1 (issue
        // #2460). Te09, Te0H and Tp0V of the base M4 set do not exist here,
        // and the keys it does map sit well below the hottest cores. Each
        // Tpx/Tex key repeats the hottest of a few Tp/Te sensors next to it.
        // One sample of --sensors under load:
        let appleM4ProSensors: [(key: String, value: Double)] = [
            ("Te05", 74.15), ("Te0S", 72.94), ("Te06", 79.64), ("Tex1", 79.64),
            ("Tp01", 77.10), ("Tp05", 79.19), ("Tp09", 73.73), ("Tp0D", 74.44),
            ("Tp0Y", 87.08), ("Tp0b", 77.96), ("Tp0e", 73.06),
            ("Tp06", 91.91), ("Tp0c", 92.77), ("Tpx1", 92.77),
            ("Tp0M", 96.59), ("Tp23", 96.59), ("TpxD", 96.59),
            ("Tp0U", 97.84), ("Tpx5", 97.84), ("Tp29", 95.81),
            ("Tp1o", 93.22), ("Tpx9", 93.22), ("Tp2G", 92.84),
        ]
        // Light idle (CPU 85 % idle), every P core parked: their sensors read
        // 0, negative or a few degrees, and only the E-core family answers.
        let appleM4ProIdleParked: [(key: String, value: Double)] = [
            ("Te04", 49.00), ("Te05", 54.80), ("Te06", 58.05), ("Te0R", 48.93),
            ("Te0S", 54.53), ("Te0T", 57.19),
            ("Tex0", 53.00), ("Tex1", 58.05), ("Tex2", 52.93), ("Tex3", 57.19),
            ("Tpx0", 0), ("Tpx1", 0), ("Tpx5", 0), ("Tpx9", 0), ("TpxD", 0),
            ("Tp01", 2.20), ("Tp05", 1.50), ("Tp0Y", 0), ("Tp0U", 0),
            ("Tp0W", -4.00), ("Tp00", -4.00), ("Tp2W", 5.20), ("Tp0v", 5.20),
        ]
        // Light idle (CPU 87 % idle) with part of the P cores awake: the base
        // M4 set stops at Te05 while TpxD repeats a core at 76.48.
        let appleM4ProIdleAwake: [(key: String, value: Double)] = [
            ("Te05", 54.51), ("Te0S", 53.94), ("Tex1", 59.67), ("Tex3", 57.88),
            ("Tpx5", 0), ("Tpx8", 56.84), ("Tpx9", 75.73), ("TpxB", 62.69),
            ("TpxD", 76.48), ("Tp23", 76.48), ("Tp29", 75.84), ("Tp1o", 75.73),
            ("Tp20", 68.09), ("Tp01", 2.20), ("Tp0Y", 0), ("Tp0W", -4.00),
        ]
        // Light idle (CPU 88 % idle) with the P-core summaries at 0 while ten
        // parked P sensors, Tp0Y of the base M4 set among them, hold at 40.
        let appleM4ProIdleHeld: [(key: String, value: Double)] = [
            ("Te05", 60.81), ("Te0S", 60.93), ("Te06", 64.52),
            ("Tex0", 59.45), ("Tex1", 64.52), ("Tex2", 59.34), ("Tex3", 63.88),
            ("Tpx0", 0), ("Tpx5", 0), ("TpxD", 0),
            ("Tp01", 40.00), ("Tp0Y", 40.00), ("Tp0W", 40.00), ("Tp23", 0),
        ]
        let m4ProPlatform = TemperatureSensorSelector.platform(brandString: "Apple M4 Pro")
        suite.expect(TemperatureSensorSelector.platform(brandString: " Apple M4 Pro\n") == m4ProPlatform,
               "M4 Pro identification ignores surrounding whitespace")
        suite.expect(TemperatureSensorSelector.hasCPUCoreSet(platform: m4ProPlatform),
               "an M4 Pro has its own CPU sensor set")
        let m4ProCPUReadings = appleM4ProSensors.filter {
            TemperatureSensorSelector.isCPUTemperatureKey($0.key, platform: m4ProPlatform)
        }
        suite.expect(m4ProCPUReadings.count == appleM4ProSensors.count
                && !TemperatureSensorSelector.isCPUTemperatureKey("Tg0k", platform: m4ProPlatform)
                && !TemperatureSensorSelector.isCPUTemperatureKey("TB0T", platform: m4ProPlatform),
               "M4 Pro discovery keeps both CPU families and excludes GPU and battery")
        suite.expectClose(TemperatureSensorSelector.displayedCPUTemperature(
            readings: m4ProCPUReadings, platform: m4ProPlatform
        ) ?? -1, 97.84, "an M4 Pro under load shows its hottest core, not the base M4 set")
        suite.expectClose(TemperatureSensorSelector.displayedCPUTemperature(
            readings: appleM4ProIdleParked, platform: m4ProPlatform
        ) ?? -1, 58.05, "an idle M4 Pro with its P cores parked reads its hottest E core")
        suite.expectClose(TemperatureSensorSelector.displayedCPUTemperature(
            readings: appleM4ProIdleAwake, platform: m4ProPlatform
        ) ?? -1, 76.48, "an idle M4 Pro reads a P core that is awake")
        suite.expectClose(TemperatureSensorSelector.displayedCPUTemperature(
            readings: appleM4ProIdleHeld, platform: m4ProPlatform
        ) ?? -1, 64.52, "an idle M4 Pro ignores parked P sensors holding a fixed value")
        // A key outside the set that runs hot at idle, as Tp0W does on the
        // base M4, must not become the reading while the set answers.
        suite.expectClose(TemperatureSensorSelector.displayedCPUTemperature(
            readings: appleM4ProIdleParked + [("Tp0W", 68.0), ("Tp3X", 69.0)],
            platform: m4ProPlatform
        ) ?? -1, 58.05, "an M4 Pro keeps a hotter auxiliary sensor out of the idle reading")
        suite.expectClose(TemperatureSensorSelector.displayedCPUTemperature(
            readings: [("Tex1", 0), ("Tpx5", 7.0), ("TpxD", 130.0), ("Te05", 54.80)],
            platform: m4ProPlatform
        ) ?? -1, 54.80, "an M4 Pro whose set has no plausible reading still shows its CPU family")
        let genericCPU = TemperatureSensorSelector.displayedCPUTemperature(
            readings: [("Tp00", 44.5), ("Tp01", 51.6)],
            platform: .generic
        )
        suite.expectClose(genericCPU ?? -1, 51.6, "generic CPU sensor selection preserves previous hottest behavior")

        // MARK: Hot CPU alert

        var spikeGate = SustainedAlertGate()
        suite.expect(!spikeGate.shouldAlert(reading: 99, threshold: 90, readAt: 100),
               "a single hot reading is not a hot CPU yet")
        suite.expect(!spikeGate.shouldAlert(reading: 99, threshold: 90, readAt: 108),
               "a second hot reading inside the window still waits")
        suite.expect(spikeGate.shouldAlert(reading: 99, threshold: 90, readAt: 112),
               "a temperature that holds past the window alerts")

        var carriedGate = SustainedAlertGate()
        suite.expect(!carriedGate.shouldAlert(reading: 101, threshold: 90, readAt: 200),
               "the reading behind a spike starts the window")
        var carriedAlerts = 0
        for _ in 0..<60 {
            if carriedGate.shouldAlert(reading: 101, threshold: 90, readAt: 200) {
                carriedAlerts += 1
            }
        }
        suite.expect(carriedAlerts == 0,
               "the same reading served again never ages into an alert on its own")

        var coolingGate = SustainedAlertGate()
        _ = coolingGate.shouldAlert(reading: 99, threshold: 90, readAt: 300)
        suite.expect(!coolingGate.shouldAlert(reading: 52, threshold: 90, readAt: 315),
               "a reading back under the limit does not alert")
        suite.expect(!coolingGate.shouldAlert(reading: 99, threshold: 90, readAt: 330),
               "cooling down restarts the window instead of resuming the old one")
        suite.expect(coolingGate.shouldAlert(reading: 99, threshold: 90, readAt: 345),
               "the restarted window alerts on its own merits")

        var quietGate = SustainedAlertGate()
        suite.expect(!quietGate.shouldAlert(reading: 89, threshold: 90, readAt: 400),
               "a reading under the limit is not hot")
        suite.expect(!quietGate.shouldAlert(reading: 89, threshold: 90, readAt: 500),
               "staying under the limit never alerts")
        suite.expect(!quietGate.shouldAlert(reading: nil, threshold: 90, readAt: 600),
               "a missing temperature does not alert")
        suite.expect(!quietGate.shouldAlert(reading: 99, threshold: 90, readAt: nil),
               "a temperature with no reading time does not alert")

        // MARK: CPU cores

        let idleTicks = CPUCoreTicks(user: 0, system: 0, idle: 0, nice: 0)
        suite.expect(CPUCoreTicks(user: 20, system: 20, idle: 50, nice: 10).usage(since: idleTicks) == 0.5,
               "per-core usage counts user, system and nice as busy")
        suite.expect(idleTicks.usage(since: idleTicks) == nil,
               "unchanged counters do not invent a zero reading")
        let earlierTicks = CPUCoreTicks(user: 100, system: 100, idle: 100, nice: 100)
        suite.expect(CPUCoreTicks(user: 110, system: 110, idle: 120, nice: 100).usage(since: earlierTicks) == 0.5,
               "per-core readings use the interval delta, not lifetime totals")
        suite.expect(idleTicks.usage(since: earlierTicks) == nil,
               "reset counters need a fresh baseline")
        let beforeWrap = CPUCoreTicks(user: UInt32.max - 4, system: 0, idle: 0, nice: 0)
        suite.expect(CPUCoreTicks(user: 5, system: 0, idle: 10, nice: 0).usage(since: beforeWrap) == 0.5,
               "a 32-bit tick rollover keeps the interval delta")

        let twoLevels = [(name: "Performance", count: 4), (name: "Efficiency", count: 6)]
        let registryCores = (0..<10).map { (id: $0, type: $0 < 6 ? "E" : "P") }
        suite.expect(CPUCoreTopology.groups(levels: twoLevels, cores: registryCores.reversed(), slots: Array(0..<10))
                == [CPUCoreGroup(name: "Performance", indices: Array(6..<10)),
                    CPUCoreGroup(name: "Efficiency", indices: Array(0..<6))],
               "core classes follow the registry's logical IDs, not perflevel order")
        suite.expect(CPUCoreTopology.groups(levels: twoLevels, cores: registryCores,
                                            slots: [6, 0, 7, 1, 8, 2, 9, 3, 4, 5]).first?.indices == [0, 2, 4, 6],
               "group indices address the sampler's processor order")
        for broken in [Array(registryCores.dropLast()), registryCores + [registryCores[0]],
                       registryCores.map { (id: $0.id, type: "?") }] {
            suite.expect(CPUCoreTopology.groups(levels: twoLevels, cores: broken, slots: Array(0..<10)).map(\.name) == ["CPU"],
                   "missing, duplicated or unknown registry cores fall back to one CPU group")
        }
        for width in [160.0, 280, 500] {
            for counts in [[4, 6], [2, 4, 6], [32, 16], [1]] {
                var start = 0
                let groups = counts.enumerated().map { index, count in
                    defer { start += count }
                    return CPUCoreGroup(name: ["Super", "Performance", "Efficiency"][index % 3],
                                        indices: Array(start..<(start + count)))
                }
                let rows = CPUCoreLayout.rows(groups: groups, width: width)
                suite.expect(rows.flatMap { $0 }.flatMap(\.group.indices) == Array(0..<start),
                       "the core layout keeps every core exactly once (\(counts) at \(width))")
                suite.expect(rows.allSatisfy { row in
                    row.reduce(0, { $0 + $1.width }) + Double(max(0, row.count - 1)) * 12 <= width + 0.01
                }, "core rows stay inside their width (\(counts) at \(width))")
                suite.expect(rows.joined().allSatisfy { segment in
                    let count = Double(segment.group.indices.count)
                    return count * segment.barWidth + (count - 1) * 4 <= segment.width + 0.01
                }, "core bars stay inside their group (\(counts) at \(width))")
            }
        }
        let wrapped = CPUCoreLayout.rows(groups: [CPUCoreGroup(name: "Performance", indices: Array(0..<10)),
                                                  CPUCoreGroup(name: "Efficiency", indices: Array(10..<14))], width: 272)
        let performanceBar = wrapped.joined().first { $0.group.name == "Performance" }?.barWidth ?? 0
        let efficiencyBar = wrapped.joined().first { $0.group.name == "Efficiency" }?.barWidth ?? .infinity
        suite.expect(wrapped.count == 2 && performanceBar > efficiencyBar,
               "efficiency cores wrapped onto a row of their own never get wider bars than performance cores")

        // MARK: Uptime formatting

        expectEqual(MetricFormat.uptime(0), "0min", "uptime zero")
        expectEqual(MetricFormat.uptime(59), "0min", "uptime under one minute")
        expectEqual(MetricFormat.uptime(60), "1min", "uptime one minute")
        expectEqual(MetricFormat.uptime(3_600), "1h 0min", "uptime one hour")
        expectEqual(MetricFormat.uptime(93_600), "1d 2h", "uptime days and hours")
        expectEqual(MetricFormat.uptime(8 * 86_400 + 21 * 3_600 + 8 * 60), "8d 21h",
                    "uptime keeps days compact")

        // MARK: Memory used

        let used = MetricFormat.memoryUsed(totalBytes: 16 * 1024,
                                           appBytes: 5 * 1024,
                                           pageSize: 1024,
                                           wiredPages: 2,
                                           compressorPages: 1,
                                           tagStoragePages: 1)
        suite.expect(used == 9 * 1024, "memory used includes app, wired, compressed and tagged storage")
        suite.expect(MetricFormat.memoryUsed(totalBytes: 16, appBytes: 20,
                                       pageSize: 1, wiredPages: 0,
                                       compressorPages: 0, tagStoragePages: 0) == 16,
               "memory used clamps impossible used memory")

        var vmStats = vorssaint_vm_statistics64_rev3_t()
        vmStats.wire_count = 2
        vmStats.purgeable_count = 3
        vmStats.compressor_page_count = 4
        vmStats.external_page_count = 5
        vmStats.internal_page_count = 6
        vmStats.total_tag_storage_pages = 7
        suite.expect(VMStatisticsDecoder.decode(vmStats,
                                          returnedCount: VMStatisticsDecoder.rev1Count - 1) == nil,
               "VM statistics rejects a truncated legacy payload")
        suite.expect(VMStatisticsDecoder.decode(vmStats,
                                          returnedCount: VMStatisticsDecoder.rev1Count) ==
                   VMStatisticsSnapshot(wiredPages: 2,
                                        purgeablePages: 3,
                                        compressorPages: 4,
                                        externalPages: 5,
                                        internalPages: 6,
                                        tagStoragePages: 0),
               "VM statistics decodes the typed legacy prefix")
        suite.expect(VMStatisticsDecoder.decode(vmStats,
                                          returnedCount: VMStatisticsDecoder.rev2Count)?.tagStoragePages == 0,
               "VM statistics does not read tagged storage from a rev2 payload")
        suite.expect(VMStatisticsDecoder.decode(vmStats,
                                          returnedCount: VMStatisticsDecoder.rev3Count)?.tagStoragePages == 7,
               "VM statistics reads tagged storage from a rev3 payload")
        suite.expect(VMStatisticsDecoder.validatedTagStoragePages(2, totalBytes: 16, pageSize: 4) == 2,
               "VM statistics accepts plausible tagged storage")
        suite.expect(VMStatisticsDecoder.validatedTagStoragePages(5, totalBytes: 16, pageSize: 4) == 0,
               "VM statistics rejects tagged storage larger than physical memory")
        suite.expect(VMStatisticsDecoder.validatedTagStoragePages(1, totalBytes: 16, pageSize: 0) == 0,
               "VM statistics rejects tagged storage without a page size")

        // MARK: App memory

        let appUsed = MetricFormat.appMemory(totalBytes: 16 * 1024,
                                             pageSize: 1024,
                                             internalPages: 10,
                                             purgeablePages: 3)
        suite.expect(appUsed == 7 * 1024, "app memory excludes purgeable pages from internal pages")
        suite.expect(MetricFormat.appMemory(totalBytes: 16 * 1024, pageSize: 1024,
                                      internalPages: 2, purgeablePages: 5) == 0,
               "app memory is zero when purgeable pages exceed internal pages")
        suite.expect(MetricFormat.appMemory(totalBytes: 16, pageSize: 1,
                                      internalPages: 100, purgeablePages: 0) == 16,
               "app memory clamps to total physical memory")
        suite.expect(MetricFormat.appMemory(totalBytes: 0, pageSize: 1024,
                                      internalPages: 10, purgeablePages: 0) == 0,
               "app memory is zero when total is zero")
        suite.expect(MetricFormat.appMemory(totalBytes: 16 * 1024, pageSize: 0,
                                      internalPages: 10, purgeablePages: 0) == 0,
               "app memory is zero when page size is zero")
        suite.expect(MetricFormat.selectedMemory(used: 12, app: 7, metric: "app") == 7,
               "the shared memory selector returns app memory")
        suite.expect(MetricFormat.selectedMemory(used: 12, app: 7, metric: "unknown") == 12,
               "an unknown shared memory selector falls back to used memory")

        suite.expect(MetricFormat.compressedMemory(totalBytes: 16 * 1024, pageSize: 1024, compressorPages: 5)
               == 5 * 1024,
               "compressed memory is compressor pages in bytes")
        suite.expect(MetricFormat.compressedMemory(totalBytes: 16, pageSize: 1, compressorPages: 100) == 16,
               "compressed memory clamps to total physical memory")
        suite.expect(MetricFormat.compressedMemory(totalBytes: 0, pageSize: 1024, compressorPages: 5) == 0,
               "compressed memory is zero when total is zero")
        suite.expect(MetricFormat.cachedFiles(totalBytes: 16 * 1024, pageSize: 1024, fileBackedPages: 3)
               == 3 * 1024,
               "cached files are file-backed pages in bytes")
        suite.expect(MetricFormat.cachedFiles(totalBytes: 16, pageSize: 1, fileBackedPages: 100) == 16,
               "cached files clamp to total physical memory")
        suite.expect(MetricFormat.cachedFiles(totalBytes: 16 * 1024, pageSize: 0, fileBackedPages: 3) == 0,
               "cached files are zero when page size is zero")

        // MARK: Connected USB Devices

        let validUSBProps: [String: Any] = [
            "USB Product Name": "SanDisk Extreme",
            "USB Vendor Name": "SanDisk",
            "idVendor": 0x0781,
            "idProduct": 0x5583,
            "locationID": 0x01100000,
        ]
        let parsedUSB = USBDeviceSampler.parseDevice(properties: validUSBProps)
        suite.expect(parsedUSB?.name == "SanDisk Extreme" && parsedUSB?.vendorName == "SanDisk",
                     "external USB product and vendor names are retained")
        suite.expect(parsedUSB?.id == "\(0x0781)-\(0x5583)-loc\(0x01100000)",
                     "USB devices fall back to their physical location for a stable identity")

        let rootHubProps: [String: Any] = ["idVendor": 0, "idProduct": 0]
        suite.expect(USBDeviceSampler.parseDevice(properties: rootHubProps) == nil,
                     "root controller hubs are excluded")
        let externalHubProps: [String: Any] = ["bDeviceClass": 9, "idVendor": 1, "idProduct": 1]
        suite.expect(USBDeviceSampler.parseDevice(properties: externalHubProps) == nil,
                     "external USB hubs are excluded so their bus entries do not inflate the count")
        let billboardProps: [String: Any] = ["bDeviceClass": 17, "idVendor": 1, "idProduct": 1]
        suite.expect(USBDeviceSampler.parseDevice(properties: billboardProps) == nil,
                     "USB-C billboard devices are excluded because they only report the display mode")
        let unnamedProps: [String: Any] = ["idVendor": 2, "idProduct": 3, "locationID": 5]
        suite.expect(USBDeviceSampler.parseDevice(properties: unnamedProps)?.name == "",
                     "a device without a product name stays unnamed so the list shows its translated fallback")
        let builtInProps: [String: Any] = ["Built-In": true, "idVendor": 1, "idProduct": 1]
        suite.expect(USBDeviceSampler.parseDevice(properties: builtInProps) == nil,
                     "built-in USB hardware is excluded")
        let nonRemovableProps: [String: Any] = ["non-removable": "yes", "idVendor": 1, "idProduct": 1]
        suite.expect(USBDeviceSampler.parseDevice(properties: nonRemovableProps) == nil,
                     "non-removable USB hardware is excluded")

        let duplicateUSB = ConnectedUSBDevice(id: "same", name: "First", vendorName: nil,
                                              vendorId: 1, productId: 1, locationId: 1)
        let uniqueUSB = ConnectedUSBDevice(id: "other", name: "Second", vendorName: nil,
                                           vendorId: 1, productId: 2, locationId: 2)
        suite.expect(USBDeviceSampler.deduplicated([duplicateUSB, duplicateUSB, uniqueUSB]).map(\.id)
                         == ["same", "other"],
                     "USB devices are deduplicated by their stable registry identifier")
        for language in AppLanguage.allCases {
            let strings = FeatureStrings.connectedDevices(language)
            suite.expect(!strings.title.isEmpty && !strings.hubDescription.isEmpty
                    && !strings.noDevices.isEmpty && !strings.unnamedDevice.isEmpty
                    && !strings.menuBarLabel.isEmpty && !strings.oneConnected.isEmpty,
                         "connected device strings are complete for \(language.rawValue)")
        }

        // MARK: Vorssaint Utils Intel Brand & Zero-Upstream-Server Privacy Contract

        suite.expect(AppInfo.name == "Vorssaint Utils Intel",
                     "Vorssaint Utils Intel ships with its own distinct brand name")
        let appPlist = NSDictionary(contentsOfFile: "Resources/Info.plist")
        suite.expect((appPlist?["CFBundleIdentifier"] as? String) == "dev.aleramos.vorssaint-utils-intel"
                && (appPlist?["CFBundleName"] as? String) == "Vorssaint Utils Intel"
                && (appPlist?["CFBundleDisplayName"] as? String) == "Vorssaint Utils Intel"
                && (appPlist?["CFBundleExecutable"] as? String) == "VorssaintUtilsIntel",
                     "Info.plist uses Vorssaint Utils Intel's own bundle identifier and executable name")
        suite.expect(ScreenshotSharingSupport.productionEndpoint == nil
                && RecordingSharingSupport.productionEndpoint == nil
                && (Defaults.registeredDefaults[DefaultsKey.screenshotSharingEnabled] as? Bool) == false
                && (Defaults.registeredDefaults[DefaultsKey.recorderSharingEnabled] as? Bool) == false,
                     "temporary cloud link uploads have no default upstream server and default to off")
        let feedbackSource = (try? String(contentsOfFile: "Sources/Vorssaint/Services/Feedback/FeedbackService.swift", encoding: .utf8)) ?? ""
        let screenshotShareSource = (try? String(contentsOfFile: "Sources/Vorssaint/Services/QuickTools/ScreenshotSharingSupport.swift", encoding: .utf8)) ?? ""
        let recordingShareSource = (try? String(contentsOfFile: "Sources/Vorssaint/Services/Recorder/RecordingSharingSupport.swift", encoding: .utf8)) ?? ""
        suite.expect(!feedbackSource.contains("screenshots.vorssaint.com")
                && !screenshotShareSource.contains("screenshots.vorssaint.com")
                && !recordingShareSource.contains("screenshots.vorssaint.com")
                && feedbackSource.contains("aleramosdev/vorssaint-utils-intel/issues/new"),
                     "no feedback or sharing service points to upstream screenshots.vorssaint.com")

        MetricFormat.locale = originalLocale
    }
}
