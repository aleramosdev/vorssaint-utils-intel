// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum ThermalAndDiskHealthTests {
    static func run(_ suite: TestSuite) {
        // MARK: - pmset -g therm parser

        let nominalOutput = """
        Note: No thermal warning level has been recorded
        Note: No performance warning level has been recorded
        2026-12-13 15:00:00 -0300 CPU Power notify
            CPU_Scheduler_Limit     = 100
            CPU_Available_CPUs      = 12
            CPU_Speed_Limit         = 100
        """
        let nominal = ThermalAndDiskHealthSupport.parsePmsetThermOutput(nominalOutput)
        suite.expect(nominal?.cpuSpeedLimitPercent == 100
                     && nominal?.availableCPUs == 12
                     && nominal?.isThrottling == false
                     && nominal?.severity == .nominal,
                     "nominal pmset therm output reports 100% CPU speed and no throttling")

        let throttledOutput = """
        Thermal warning level = 1
            CPU_Scheduler_Limit     = 100
            CPU_Available_CPUs      = 16
            CPU_Speed_Limit         = 64
        """
        let throttled = ThermalAndDiskHealthSupport.parsePmsetThermOutput(throttledOutput)
        suite.expect(throttled?.cpuSpeedLimitPercent == 64
                     && throttled?.isThrottling == true
                     && throttled?.severity == .severe,
                     "throttled pmset therm output flags severe Intel thermal throttling below 70%")

        let warningOnlyOutput = """
        Thermal warning level = 2
        """
        let warningOnly = ThermalAndDiskHealthSupport.parsePmsetThermOutput(warningOnlyOutput)
        suite.expect(warningOnly?.thermalWarningLevel == 2
                     && warningOnly?.cpuSpeedLimitPercent == 100
                     && warningOnly?.isThrottling == true
                     && warningOnly?.severity == .severe,
                     "pmset therm preserves thermal warning level even when CPU_Speed_Limit is absent")

        let negativeValuesOutput = """
        Thermal warning level = -1
            CPU_Speed_Limit         = -5
            CPU_Scheduler_Limit     = -1
        """
        suite.expect(ThermalAndDiskHealthSupport.parsePmsetThermOutput(negativeValuesOutput) == nil,
                     "pmset therm rejects negative sentinel values instead of reporting 0% throttling")

        let noThrottleNoteOutput = """
        Note: No thermal warning level has been recorded
        Note: No performance warning level has been recorded
        """
        suite.expect(ThermalAndDiskHealthSupport.parsePmsetThermOutput(noThrottleNoteOutput) == nil,
                     "pmset therm with no CPU speed limit and no warning returns nil")

        // MARK: - IOKit / diskutil NVMe SMART Dictionary Parser

        let nvmeDict: [String: Any] = [
            "TEMPERATURE": NSNumber(value: 315), // 41.85 C
            "PERCENTAGE_USED": NSNumber(value: 6),
            "POWER_ON_HOURS_0": NSNumber(value: 1420),
            "POWER_CYCLES_0": NSNumber(value: 210),
            "DATA_UNITS_WRITTEN_0": NSNumber(value: 20_000_000),
            "CRITICAL_WARNING": NSNumber(value: 0),
        ]
        let nvme = ThermalAndDiskHealthSupport.parseIOKitNVMeSmartDictionary(
            nvmeDict, deviceName: "Samsung SSD 980 PRO", bsdName: "disk0"
        )
        suite.expect(nvme?.healthRemainingPercent == 94
                     && nvme?.powerOnHours == 1420
                     && nvme?.isHealthy == true
                     && abs((nvme?.temperatureCelsius ?? 0) - 41.85) < 0.05,
                     "IOKit NVMe SMART dictionary converts Kelvin temperature and wear percentage accurately")

        // Plausibility checks, negative wear rejection, 64-bit high word, and overflow safety
        let implausibleDict: [String: Any] = [
            "TEMPERATURE": NSNumber(value: 999),
            "PERCENTAGE_USED": NSNumber(value: -5),
            "DATA_UNITS_WRITTEN_0": NSNumber(value: 1),
            "DATA_UNITS_WRITTEN_1": NSNumber(value: 1),
            "POWER_ON_HOURS_0": NSNumber(value: 500),
        ]
        let implausible = ThermalAndDiskHealthSupport.parseIOKitNVMeSmartDictionary(
            implausibleDict, deviceName: "Test NVMe", bsdName: "disk0"
        )
        let expectedHighBytes = (UInt64(1) + (UInt64(1) << 32)) * 512_000
        suite.expect(implausible?.temperatureCelsius == nil
                     && implausible?.wearPercentUsed == nil
                     && implausible?.healthRemainingPercent == nil
                     && implausible?.totalWrittenBytes == expectedHighBytes,
                     "NVMe SMART rejects implausible temps and negative wear while supporting 64-bit DATA_UNITS_WRITTEN_1")

        let overflowDict: [String: Any] = [
            "DATA_UNITS_WRITTEN_0": NSNumber(value: UInt64.max),
            "POWER_ON_HOURS_0": NSNumber(value: 10),
        ]
        let overflowed = ThermalAndDiskHealthSupport.parseIOKitNVMeSmartDictionary(
            overflowDict, deviceName: "Overflow NVMe", bsdName: "disk0"
        )
        suite.expect(overflowed?.totalWrittenBytes == nil,
                     "NVMe SMART returns nil instead of wrapping on DATA_UNITS_WRITTEN overflow")

        // MARK: - diskutil info -plist and list -plist parsers

        let diskutilPlistObj: [String: Any] = [
            "DeviceIdentifier": "disk0",
            "ParentWholeDisk": "disk0",
            "MediaName": "APPLE SSD AP1024Q",
            "SMARTStatus": "Failing",
            "SMARTDeviceSpecificKeysMayVaryNotGuaranteed": [
                "TEMPERATURE": 310,
                "PERCENTAGE_USED": 12,
                "POWER_ON_HOURS_0": 980,
                "DATA_UNITS_WRITTEN_0": 1_000_000,
                "CRITICAL_WARNING": 0,
            ],
        ]
        let diskutilPlistData = (try? PropertyListSerialization.data(
            fromPropertyList: diskutilPlistObj, format: .xml, options: 0
        )) ?? Data()
        let parsedDiskutil = ThermalAndDiskHealthSupport.parseDiskutilInfoPlist(diskutilPlistData)
        suite.expect(parsedDiskutil?.deviceName == "APPLE SSD AP1024Q"
                     && parsedDiskutil?.bsdName == "disk0"
                     && parsedDiskutil?.healthRemainingPercent == 88
                     && parsedDiskutil?.criticalWarning == true
                     && parsedDiskutil?.isHealthy == false,
                     "diskutil info -plist parser extracts SMARTDeviceSpecificKeysMayVaryNotGuaranteed and Failing status")

        let listPlistData = (try? PropertyListSerialization.data(
            fromPropertyList: ["WholeDisks": ["disk0", "disk1", "disk0"]], format: .xml, options: 0
        )) ?? Data()
        suite.expect(ThermalAndDiskHealthSupport.parseInternalWholeDisksPlist(listPlistData) == ["disk0", "disk1"],
                     "diskutil list -plist parser deduplicates internal whole disks")

        // MARK: - smartctl JSON Parser (NVMe + SATA)

        let smartctlJSON = Data("""
        {
          "model_name": "WD_BLACK SN850X",
          "device": { "name": "/dev/disk0" },
          "nvme_smart_health_information_log": {
            "critical_warning": 0,
            "temperature": 44,
            "percentage_used": 3,
            "power_cycles": 85,
            "power_on_hours": 612,
            "data_units_written": 10000000
          }
        }
        """.utf8)
        let smartctl = ThermalAndDiskHealthSupport.parseSmartctlJSON(smartctlJSON)
        suite.expect(smartctl?.deviceName == "WD_BLACK SN850X"
                     && smartctl?.bsdName == "disk0"
                     && smartctl?.healthRemainingPercent == 97
                     && smartctl?.temperatureCelsius == 44
                     && smartctl?.powerOnHours == 612,
                     "smartctl JSON parser extracts NVMe wear health, temperature and hours")

        let sataJSON = Data("""
        {
          "model_name": "Samsung SSD 870 EVO 1TB",
          "device": { "name": "/dev/disk1" },
          "smart_status": { "passed": false },
          "ata_smart_attributes": {
            "table": [
              { "id": 9, "name": "Power_On_Hours", "value": 99, "raw": { "value": 2400 } },
              { "id": 12, "name": "Power_Cycle_Count", "value": 99, "raw": { "value": 320 } },
              { "id": 194, "name": "Temperature_Celsius", "value": 64, "raw": { "value": 36 } },
              { "id": 177, "name": "Wear_Leveling_Count", "value": 91, "raw": { "value": 9 } },
              { "id": 241, "name": "Total_LBAs_Written", "value": 99, "raw": { "value": 1000000 } }
            ]
          }
        }
        """.utf8)
        let sata = ThermalAndDiskHealthSupport.parseSmartctlJSON(sataJSON)
        suite.expect(sata?.deviceName == "Samsung SSD 870 EVO 1TB"
                     && sata?.bsdName == "disk1"
                     && sata?.temperatureCelsius == 36
                     && sata?.healthRemainingPercent == 91
                     && sata?.wearPercentUsed == 9
                     && sata?.powerOnHours == 2400
                     && sata?.powerCycles == 320
                     && sata?.totalWrittenBytes == 512_000_000
                     && sata?.criticalWarning == true,
                     "smartctl JSON parser supports SATA ata_smart_attributes.table and failed SMART status")

        // MARK: - Localization across all 15 languages

        for lang in AppLanguage.allCases {
            let copy = ThermalAndDiskHealthSupport.localizedStrings(for: lang)
            let rendered = String(format: copy.thermalThrottlingFormat, 75)
            suite.expect(!copy.smartCriticalWarning.isEmpty
                         && rendered.contains("75") && rendered.contains("%"),
                         "ThermalAndDiskHealthSupport localized strings populated for \(lang.rawValue)")
        }
        let trThermal = String(format: ThermalAndDiskHealthSupport.localizedStrings(for: .tr).thermalThrottlingFormat, 75)
        suite.expect(trThermal.contains("%75"),
                     "Turkish thermal throttling banner uses %75 format")
    }
}
