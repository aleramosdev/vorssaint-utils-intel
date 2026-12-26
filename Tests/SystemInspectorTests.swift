// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum SystemInspectorTests {
    static func run(_ suite: TestSuite) {
        // 1. Serial number masking & uptime formatting
        suite.expect(SystemInspectorSupport.maskSerialNumber(nil) == "--",
                     "maskSerialNumber returns placeholder for nil")
        suite.expect(SystemInspectorSupport.maskSerialNumber("C02ZK123MD6R") == "••••••••MD6R",
                     "maskSerialNumber masks prefix and reveals last 4 characters")
        suite.expect(SystemInspectorSupport.maskSerialNumber("ABCD") == "••••",
                     "maskSerialNumber masks short serial numbers completely")
        suite.expect(SystemInspectorSupport.formatUptime(93_784) == "1d 2h 3m",
                     "formatUptime formats days, hours and minutes")
        suite.expect(SystemInspectorSupport.formatUptime(3_900) == "1h 5m",
                     "formatUptime formats hours and minutes when under 1 day")
        suite.expect(SystemInspectorSupport.formatUptime(240) == "4m",
                     "formatUptime formats minutes when under 1 hour")

        // 2. GPU & Memory Module JSON parsers
        let gpuJSON = """
        {
          "SPDisplaysDataType": [
            {
              "sppci_model": "AMD Radeon Pro 5500M",
              "spdisplays_vram": "8 GB",
              "spdisplays_mtlgpufamilysupport": "Metal 3",
              "spdisplays_vendor": "AMD"
            },
            {
              "_name": "Intel UHD Graphics 630",
              "spdisplays_vram_shared": "1536 MB"
            }
          ]
        }
        """.data(using: .utf8)!
        let gpus = SystemInspectorSupport.parseGPUs(fromSystemProfilerJSON: gpuJSON)
        suite.expect(gpus.count == 2
                     && gpus[0].name == "AMD Radeon Pro 5500M"
                     && gpus[0].vramLabel == "8 GB"
                     && gpus[0].metalFamily == "Metal 3"
                     && gpus[1].name == "Intel UHD Graphics 630"
                     && gpus[1].vramLabel == "1536 MB",
                     "parseGPUs extracts discrete and integrated GPUs from system_profiler JSON")

        let dimmJSON = """
        {
          "SPMemoryDataType": [
            {
              "_items": [
                { "_name": "BANK 0/DIMM0", "dimm_size": "16 GB", "dimm_type": "DDR4", "dimm_speed": "2667 MHz" },
                { "_name": "BANK 2/DIMM0", "dimm_size": "16 GB", "dimm_type": "DDR4", "dimm_speed": "2667 MHz" }
              ]
            }
          ]
        }
        """.data(using: .utf8)!
        let dimms = SystemInspectorSupport.parseMemoryModules(fromSystemProfilerJSON: dimmJSON)
        suite.expect(dimms.count == 2 && dimms[0].slot == "BANK 0/DIMM0" && dimms[0].speedLabel == "2667 MHz",
                     "parseMemoryModules parses Intel DIMM slots")

        // 3. Wi-Fi Signal Quality, Ping/Jitter, scutil DNS & service name validation
        suite.expect(SystemInspectorSupport.signalQuality(rssi: -48, noise: -92) == .excellent,
                     "RSSI -48 / SNR 44 classifies as excellent")
        suite.expect(SystemInspectorSupport.signalQuality(rssi: -62, noise: -90) == .good,
                     "RSSI -62 / SNR 28 classifies as good")
        suite.expect(SystemInspectorSupport.signalQuality(rssi: -72, noise: -90) == .fair,
                     "RSSI -72 / SNR 18 classifies as fair")
        suite.expect(SystemInspectorSupport.signalQuality(rssi: -82, noise: -90) == .weak,
                     "RSSI -82 / SNR 8 classifies as weak")

        let pingSample = """
        PING 1.1.1.1 (1.1.1.1): 56 data bytes
        64 bytes from 1.1.1.1: icmp_seq=0 ttl=57 time=12.412 ms
        64 bytes from 1.1.1.1: icmp_seq=1 ttl=57 time=14.100 ms
        --- 1.1.1.1 ping statistics ---
        4 packets transmitted, 4 packets received, 0.0% packet loss
        round-trip min/avg/max/stddev = 12.412/13.500/15.200/1.125 ms
        """
        let ping = SystemInspectorSupport.parsePingOutput(pingSample, host: "1.1.1.1")
        suite.expect(ping != nil
                     && abs((ping?.avgMs ?? 0) - 13.5) < 0.01
                     && abs((ping?.jitterMs ?? 0) - 1.125) < 0.01
                     && (ping?.packetLossPercent ?? 100) == 0.0,
                     "parsePingOutput parses min/avg/max/jitter and packet loss")

        let scutilSample = """
        DNS configuration
        resolver #1
          nameserver[0] : 1.1.1.1
          nameserver[1] : 1.0.0.1
          nameserver[2] : 1.1.1.1
        """
        suite.expect(SystemInspectorSupport.parseActiveDNSServers(fromScutilOutput: scutilSample) == ["1.1.1.1", "1.0.0.1"],
                     "parseActiveDNSServers deduplicates active nameservers in order")

        suite.expect(SystemInspectorSupport.isSafeNetworkServiceName("Wi-Fi")
                     && SystemInspectorSupport.isSafeNetworkServiceName("USB 10/100/1000 LAN")
                     && !SystemInspectorSupport.isSafeNetworkServiceName("Wi-Fi; rm -rf /")
                     && !SystemInspectorSupport.isSafeNetworkServiceName("Wi-Fi'$(id)")
                     && !SystemInspectorSupport.isSafeNetworkServiceName(""),
                     "isSafeNetworkServiceName accepts valid service names and blocks shell metacharacters")

        // 4. Time Machine Local Snapshots & Disk Unlocker lsof parser
        suite.expect(SystemInspectorSupport.isValidSnapshotDateStamp("2026-12-26-143022")
                     && !SystemInspectorSupport.isValidSnapshotDateStamp("2026-12-26;whoami")
                     && !SystemInspectorSupport.isValidSnapshotDateStamp("short"),
                     "isValidSnapshotDateStamp strictly enforces YYYY-MM-DD-HHMMSS")

        let tmSample = """
        Snapshots for disk /:
        com.apple.TimeMachine.2026-12-25-101500.local
        com.apple.TimeMachine.2026-12-26-143022.local
        com.apple.TimeMachine.bad;injection.local
        """
        let snaps = SystemInspectorSupport.parseLocalSnapshots(tmSample)
        suite.expect(snaps.count == 2 && snaps[0].dateStamp == "2026-12-26-143022" && snaps[1].dateStamp == "2026-12-25-101500",
                     "parseLocalSnapshots validates stamps and sorts newest first")

        let lsofSample = """
        p1
        claunchd
        n/Volumes/Backup
        p4242
        cFinder
        n/Volumes/Backup/file.mov
        n/Volumes/Backup/other.mov
        p5150
        cffmpeg
        n/Volumes/Backup/render.mp4
        """
        let lockers = SystemInspectorSupport.parseLockingProcesses(fromLsofFieldOutput: lsofSample)
        suite.expect(lockers.count == 2
                     && lockers[0].pid == 4242 && lockers[0].command == "Finder"
                     && lockers[1].pid == 5150 && lockers[1].command == "ffmpeg"
                     && lockers[1].samplePath == "/Volumes/Backup/render.mp4",
                     "parseLockingProcesses extracts unique non-PID-1 locking processes with sample path")

        // 5. USB Device Tree & USB 2.0 Bottleneck Detector
        suite.expect(SystemInspectorSupport.parseSpeedMbps(from: "Up to 10 Gb/s") == 10_000
                     && SystemInspectorSupport.parseSpeedMbps(from: "Up to 480 Mb/s") == 480
                     && SystemInspectorSupport.parseSpeedMbps(from: "Up to 12 Mb/s") == 12,
                     "parseSpeedMbps converts Gb/s and Mb/s labels accurately")

        let usbJSON = """
        {
          "SPUSBDataType": [
            {
              "_name": "USB31Bus",
              "_items": [
                {
                  "_name": "Samsung Portable SSD T7",
                  "manufacturer": "Samsung",
                  "device_speed": "Up to 480 Mb/s",
                  "bus_power_used": "500 mA",
                  "vendor_id": "0x04e8",
                  "product_id": "0x4001"
                },
                {
                  "_name": "SanDisk Extreme SSD",
                  "manufacturer": "SanDisk",
                  "device_speed": "Up to 10 Gb/s",
                  "bus_power_used": "896 mA"
                },
                {
                  "_name": "Apple Magic Keyboard",
                  "manufacturer": "Apple Inc.",
                  "device_speed": "Up to 12 Mb/s"
                }
              ]
            }
          ]
        }
        """.data(using: .utf8)!
        let usbDevices = SystemInspectorSupport.parseUSBTree(fromSystemProfilerJSON: usbJSON)
        suite.expect(usbDevices.count == 3
                     && usbDevices[0].isUSB2Bottleneck
                     && !usbDevices[1].isUSB2Bottleneck
                     && !usbDevices[2].isUSB2Bottleneck,
                     "parseUSBTree flags high-speed SSD running at 480 Mb/s as USB 2.0 bottleneck without false positives")

        // 6. Localization completeness across all 15 languages
        for lang in AppLanguage.allCases {
            let str = FeatureStrings.systemInspector(lang)
            suite.expect(!str.tabHardwareInspector.isEmpty
                         && !str.hardwareSection.isEmpty
                         && !str.networkSection.isEmpty
                         && !str.storageSection.isEmpty
                         && !str.usbSection.isEmpty
                         && str.ejectedCountFormat.contains("%d"),
                         "SystemInspectorStrings complete in \(lang.rawValue)")
        }
    }
}
