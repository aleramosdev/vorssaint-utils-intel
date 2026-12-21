// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Pure parsers and health evaluators for Intel/macOS thermal throttling
/// (`pmset -g therm`) and SSD NVMe/SMART diagnostics (`diskutil info -plist`,
/// IOKit NVMe properties & optional `smartctl --json`).
enum ThermalAndDiskHealthSupport {
    enum ThermalSeverity: String, Codable, Equatable, Sendable {
        case nominal
        case moderate
        case severe
    }

    struct ThermalThrottleReading: Codable, Equatable, Sendable {
        let cpuSpeedLimitPercent: Int
        let cpuSchedulerLimitPercent: Int
        let availableCPUs: Int
        let thermalWarningLevel: Int

        var isThrottling: Bool {
            cpuSpeedLimitPercent < 100 || cpuSchedulerLimitPercent < 100 || thermalWarningLevel > 0
        }

        var severity: ThermalSeverity {
            if cpuSpeedLimitPercent < 70 || thermalWarningLevel >= 2 {
                return .severe
            }
            if isThrottling {
                return .moderate
            }
            return .nominal
        }
    }

    struct NVMeSmartHealthSummary: Codable, Equatable, Identifiable, Sendable {
        var id: String { "\(deviceName)|\(bsdName ?? "")" }
        let deviceName: String
        let bsdName: String?
        let temperatureCelsius: Double?
        let healthRemainingPercent: Int?
        let wearPercentUsed: Int?
        let powerOnHours: Int?
        let powerCycles: Int?
        let totalWrittenBytes: UInt64?
        let criticalWarning: Bool

        var isHealthy: Bool {
            !criticalWarning && (healthRemainingPercent ?? 100) >= 20
        }
    }

    struct LocalizedCopy: Equatable {
        let thermalThrottlingFormat: String
        let smartCriticalWarning: String
    }

    static func localizedStrings(for language: AppLanguage) -> LocalizedCopy {
        switch language {
        case .enUS:
            return LocalizedCopy(
                thermalThrottlingFormat: "Thermal throttling: CPU %d%%",
                smartCriticalWarning: "SMART critical warning detected"
            )
        case .ptBR:
            return LocalizedCopy(
                thermalThrottlingFormat: "Redução térmica: CPU %d%%",
                smartCriticalWarning: "Alerta crítico de SMART detectado"
            )
        case .es:
            return LocalizedCopy(
                thermalThrottlingFormat: "Limitación térmica: CPU %d%%",
                smartCriticalWarning: "Alerta crítica de SMART detectada"
            )
        case .fr:
            return LocalizedCopy(
                thermalThrottlingFormat: "Limitation thermique : CPU %d%%",
                smartCriticalWarning: "Alerte critique SMART détectée"
            )
        case .de:
            return LocalizedCopy(
                thermalThrottlingFormat: "Thermische Drosselung: CPU %d%%",
                smartCriticalWarning: "Kritische SMART-Warnung erkannt"
            )
        case .it:
            return LocalizedCopy(
                thermalThrottlingFormat: "Limitazione termica: CPU %d%%",
                smartCriticalWarning: "Avviso critico SMART rilevato"
            )
        case .tr:
            return LocalizedCopy(
                thermalThrottlingFormat: "Termal kısma: CPU %%%d",
                smartCriticalWarning: "Kritik SMART uyarısı algılandı"
            )
        case .ru:
            return LocalizedCopy(
                thermalThrottlingFormat: "Троттлинг: ЦП %d%%",
                smartCriticalWarning: "Обнаружено критическое предупреждение SMART"
            )
        case .uk:
            return LocalizedCopy(
                thermalThrottlingFormat: "Тротлінг: ЦП %d%%",
                smartCriticalWarning: "Виявлено критичне попередження SMART"
            )
        case .sk:
            return LocalizedCopy(
                thermalThrottlingFormat: "Tepelné obmedzenie: CPU %d%%",
                smartCriticalWarning: "Zistené kritické upozornenie SMART"
            )
        case .ja:
            return LocalizedCopy(
                thermalThrottlingFormat: "サーマルスロットリング: CPU %d%%",
                smartCriticalWarning: "SMART 重大な警告を検出しました"
            )
        case .ko:
            return LocalizedCopy(
                thermalThrottlingFormat: "열 스로틀링: CPU %d%%",
                smartCriticalWarning: "SMART 치명적 경고가 감지되었습니다"
            )
        case .zhHans:
            return LocalizedCopy(
                thermalThrottlingFormat: "过热降频：CPU %d%%",
                smartCriticalWarning: "检测到 SMART 严重警告"
            )
        case .zhHK:
            return LocalizedCopy(
                thermalThrottlingFormat: "過熱降頻：CPU %d%%",
                smartCriticalWarning: "偵測到 SMART 嚴重警告"
            )
        case .zhTW:
            return LocalizedCopy(
                thermalThrottlingFormat: "過熱降頻：CPU %d%%",
                smartCriticalWarning: "偵測到 SMART 嚴重警告"
            )
        }
    }

    /// Parses the output of `/usr/bin/pmset -g therm`, e.g.:
    /// `CPU_Scheduler_Limit = 100`
    /// `CPU_Available_CPUs = 12`
    /// `CPU_Speed_Limit = 78`
    static func parsePmsetThermOutput(_ output: String) -> ThermalThrottleReading? {
        var speedLimit: Int?
        var schedulerLimit: Int?
        var availableCPUs: Int?
        var warningLevel = 0
        var sawWarningLevel = false

        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.contains("CPU_Speed_Limit"), let value = trailingInt(in: line), value >= 0 {
                speedLimit = min(value, 100)
            } else if line.contains("CPU_Scheduler_Limit"), let value = trailingInt(in: line), value >= 0 {
                schedulerLimit = min(value, 100)
            } else if line.contains("CPU_Available_CPUs"), let value = trailingInt(in: line), value >= 1 {
                availableCPUs = value
            } else if line.localizedCaseInsensitiveContains("thermal warning level"),
                      !line.localizedCaseInsensitiveContains("no thermal warning"),
                      let value = trailingInt(in: line), value >= 0 {
                warningLevel = value
                sawWarningLevel = true
            }
        }

        guard speedLimit != nil || schedulerLimit != nil || (sawWarningLevel && warningLevel > 0) else {
            return nil
        }
        return ThermalThrottleReading(
            cpuSpeedLimitPercent: speedLimit ?? 100,
            cpuSchedulerLimitPercent: schedulerLimit ?? 100,
            availableCPUs: availableCPUs ?? 1,
            thermalWarningLevel: warningLevel
        )
    }

    private static func trailingInt(in line: String) -> Int? {
        guard let eqIndex = line.lastIndex(of: "=") else { return nil }
        let tail = line[line.index(after: eqIndex)...]
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tail.isEmpty else { return nil }
        var idx = tail.startIndex
        if tail[idx] == "-" {
            idx = tail.index(after: idx)
        }
        let digitStart = idx
        while idx < tail.endIndex, tail[idx].isNumber {
            idx = tail.index(after: idx)
        }
        guard idx > digitStart else { return nil }
        return Int(tail[..<idx])
    }

    private static func plausibleCelsius(fromRaw raw: Double?) -> Double? {
        guard let raw, raw.isFinite else { return nil }
        // NVMe SMART reports Kelvin (e.g. 312 K = 38.85°C) or direct °C (<= 180)
        let celsius = raw > 180 ? (raw - 273.15) : raw
        guard (1.0...125.0).contains(celsius) else { return nil }
        return celsius
    }

    private static func safeUInt64(_ value: Any?) -> UInt64? {
        if let number = value as? NSNumber {
            if number.int64Value < 0 { return nil }
            return number.uint64Value
        }
        if let string = value as? String {
            return UInt64(string.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return nil
    }

    private static func safeNonNegativeInt(_ value: Any?) -> Int? {
        if let number = value as? NSNumber {
            let signed = number.int64Value
            guard signed >= 0, signed <= Int64(Int.max) else { return nil }
            return Int(signed)
        }
        if let string = value as? String {
            guard let parsed = Int(string.trimmingCharacters(in: .whitespacesAndNewlines)), parsed >= 0 else {
                return nil
            }
            return parsed
        }
        return nil
    }

    private static func safeNVMeWrittenBytes(low: UInt64?, high: UInt64? = nil) -> UInt64? {
        guard let low else { return nil }
        let highWord = high ?? 0
        guard highWord <= UInt64(UInt32.max) else { return nil }
        let (units, addOverflow) = low.addingReportingOverflow(highWord << 32)
        guard !addOverflow else { return nil }
        // Each NVMe data unit = 1000 × 512 bytes = 512_000 bytes
        let (bytes, mulOverflow) = units.multipliedReportingOverflow(by: 512_000)
        return mulOverflow ? nil : bytes
    }

    /// Parses `diskutil info -plist /dev/<wholeDisk>` output, reading native
    /// macOS `SMARTDeviceSpecificKeysMayVaryNotGuaranteed` NVMe SMART fields.
    static func parseDiskutilInfoPlist(_ data: Data, fallbackBSDName: String? = nil) -> NVMeSmartHealthSummary? {
        guard !data.isEmpty else { return nil }
        var format = PropertyListSerialization.PropertyListFormat.xml
        guard let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: &format),
              let dict = plist as? [String: Any] else {
            return nil
        }
        let rawBSD = (dict["ParentWholeDisk"] as? String)
            ?? (dict["DeviceIdentifier"] as? String)
            ?? fallbackBSDName
        let bsdName = rawBSD?.replacingOccurrences(of: "/dev/", with: "")
        let deviceName = [
            dict["MediaName"] as? String,
            dict["IORegistryEntryName"] as? String,
            dict["VolumeName"] as? String,
        ]
        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
        .first(where: { !$0.isEmpty }) ?? "Internal SSD"

        let smartStatus = (dict["SMARTStatus"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let smartFailing = smartStatus?.localizedCaseInsensitiveContains("failing") == true

        if let vendorKeys = dict["SMARTDeviceSpecificKeysMayVaryNotGuaranteed"] as? [String: Any],
           let parsed = parseIOKitNVMeSmartDictionary(vendorKeys, deviceName: deviceName, bsdName: bsdName) {
            if smartFailing && !parsed.criticalWarning {
                return NVMeSmartHealthSummary(
                    deviceName: parsed.deviceName,
                    bsdName: parsed.bsdName,
                    temperatureCelsius: parsed.temperatureCelsius,
                    healthRemainingPercent: parsed.healthRemainingPercent,
                    wearPercentUsed: parsed.wearPercentUsed,
                    powerOnHours: parsed.powerOnHours,
                    powerCycles: parsed.powerCycles,
                    totalWrittenBytes: parsed.totalWrittenBytes,
                    criticalWarning: true
                )
            }
            return parsed
        }
        return nil
    }

    /// Parses `diskutil list -plist internal physical` output into whole-disk
    /// BSD names (e.g. `["disk0"]`).
    static func parseInternalWholeDisksPlist(_ data: Data) -> [String] {
        guard !data.isEmpty else { return [] }
        var format = PropertyListSerialization.PropertyListFormat.xml
        guard let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: &format),
              let dict = plist as? [String: Any] else {
            return []
        }
        var seen = Set<String>()
        var result: [String] = []
        if let wholeDisks = dict["WholeDisks"] as? [String] {
            for raw in wholeDisks {
                let normalized = raw.replacingOccurrences(of: "/dev/", with: "")
                if normalized.hasPrefix("disk"), seen.insert(normalized).inserted {
                    result.append(normalized)
                }
            }
        }
        return result
    }

    /// Parses NVMe SMART dictionaries exposed by `diskutil info -plist`
    /// (`SMARTDeviceSpecificKeysMayVaryNotGuaranteed`) or IOKit `NVMeSMARTData`.
    static func parseIOKitNVMeSmartDictionary(_ dict: [String: Any],
                                              deviceName: String,
                                              bsdName: String? = nil) -> NVMeSmartHealthSummary? {
        let rawTemp = (dict["TEMPERATURE"] as? NSNumber)?.doubleValue
            ?? (dict["Temperature"] as? NSNumber)?.doubleValue
        let tempC = plausibleCelsius(fromRaw: rawTemp)

        let pctUsed = safeNonNegativeInt(dict["PERCENTAGE_USED"])
            ?? safeNonNegativeInt(dict["PercentageUsed"])
            ?? safeNonNegativeInt(dict["Percentage Used"])
        let healthRemaining = pctUsed.map { min(max(100 - $0, 0), 100) }

        let powerHours = safeNonNegativeInt(dict["POWER_ON_HOURS_0"])
            ?? safeNonNegativeInt(dict["PowerOnHours"])
        let powerCycles = safeNonNegativeInt(dict["POWER_CYCLES_0"])
            ?? safeNonNegativeInt(dict["PowerCycles"])

        let lowUnits = safeUInt64(dict["DATA_UNITS_WRITTEN_0"])
            ?? safeUInt64(dict["DataUnitsWritten"])
        let highUnits = safeUInt64(dict["DATA_UNITS_WRITTEN_1"])
        let writtenBytes = safeNVMeWrittenBytes(low: lowUnits, high: highUnits)

        let crit = ((dict["CRITICAL_WARNING"] as? NSNumber)?.intValue
            ?? (dict["CriticalWarning"] as? NSNumber)?.intValue ?? 0) != 0

        guard tempC != nil || healthRemaining != nil || powerHours != nil || writtenBytes != nil || crit else {
            return nil
        }

        return NVMeSmartHealthSummary(
            deviceName: deviceName.isEmpty ? "NVMe SSD" : deviceName,
            bsdName: bsdName,
            temperatureCelsius: tempC,
            healthRemainingPercent: healthRemaining,
            wearPercentUsed: pctUsed,
            powerOnHours: powerHours,
            powerCycles: powerCycles,
            totalWrittenBytes: writtenBytes,
            criticalWarning: crit
        )
    }

    /// Parses optional `smartctl -a -j /dev/<wholeDisk>` JSON output for both
    /// NVMe drives (`nvme_smart_health_information_log`) and SATA SSDs
    /// (`ata_smart_attributes.table`).
    static func parseSmartctlJSON(_ data: Data, fallbackName: String = "SSD") -> NVMeSmartHealthSummary? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let modelName = (root["model_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = (modelName?.isEmpty == false) ? modelName! : fallbackName
        let deviceDict = root["device"] as? [String: Any]
        let bsd = (deviceDict?["name"] as? String)?.replacingOccurrences(of: "/dev/", with: "")

        let nvmeLog = root["nvme_smart_health_information_log"] as? [String: Any]
        let ataTable = (root["ata_smart_attributes"] as? [String: Any])?["table"] as? [[String: Any]] ?? []

        func ataAttribute(id: Int) -> [String: Any]? {
            ataTable.first { ($0["id"] as? NSNumber)?.intValue == id }
        }

        func ataRawValue(_ attr: [String: Any]?) -> UInt64? {
            guard let rawDict = attr?["raw"] as? [String: Any] else { return nil }
            return safeUInt64(rawDict["value"])
        }

        // Temperature (°C)
        let ataTempRaw: Double? = {
            let attr = ataAttribute(id: 194) ?? ataAttribute(id: 190)
            guard let raw = ataRawValue(attr) else { return nil }
            // SATA SMART raw temperature puts current °C in the low byte.
            return Double(raw & 0xFF)
        }()
        let rawTemp = (nvmeLog?["temperature"] as? NSNumber)?.doubleValue
            ?? ((root["temperature"] as? [String: Any])?["current"] as? NSNumber)?.doubleValue
            ?? ataTempRaw
        let tempC = plausibleCelsius(fromRaw: rawTemp)

        // Health / Wear percentage
        var pctUsed = safeNonNegativeInt(nvmeLog?["percentage_used"])
        var healthRemaining = pctUsed.map { min(max(100 - $0, 0), 100) }
        if healthRemaining == nil {
            // SATA SSD endurance attributes
            if let attr = ataAttribute(id: 231) ?? ataAttribute(id: 233) ?? ataAttribute(id: 177),
               let normalized = safeNonNegativeInt(attr["value"]), normalized <= 100 {
                healthRemaining = normalized
                pctUsed = 100 - normalized
            } else if let attr = ataAttribute(id: 202) {
                let attrName = (attr["name"] as? String)?.lowercased() ?? ""
                if attrName.contains("remain"),
                   let normalized = safeNonNegativeInt(attr["value"]), normalized <= 100 {
                    healthRemaining = normalized
                    pctUsed = 100 - normalized
                } else if let raw = ataRawValue(attr), raw <= 100 {
                    let used = Int(raw)
                    pctUsed = used
                    healthRemaining = 100 - used
                } else if let normalized = safeNonNegativeInt(attr["value"]), normalized <= 100 {
                    healthRemaining = normalized
                    pctUsed = 100 - normalized
                }
            }
        }

        // Power-on hours & power cycles
        let ataPowerHours: Int? = ataRawValue(ataAttribute(id: 9)).flatMap {
            $0 <= UInt64(Int.max) ? Int($0) : nil
        }
        let powerHours = safeNonNegativeInt(nvmeLog?["power_on_hours"])
            ?? safeNonNegativeInt((root["power_on_time"] as? [String: Any])?["hours"])
            ?? ataPowerHours

        let ataPowerCycles: Int? = ataRawValue(ataAttribute(id: 12)).flatMap {
            $0 <= UInt64(Int.max) ? Int($0) : nil
        }
        let powerCycles = safeNonNegativeInt(nvmeLog?["power_cycles"])
            ?? safeNonNegativeInt(root["power_cycle_count"])
            ?? ataPowerCycles

        // Total written bytes (overflow-safe)
        let nvmeWritten = safeNVMeWrittenBytes(low: safeUInt64(nvmeLog?["data_units_written"]))
        let ataWritten: UInt64? = {
            guard let attr = ataAttribute(id: 241), let raw = ataRawValue(attr) else { return nil }
            let attrName = (attr["name"] as? String)?.lowercased() ?? ""
            let multiplier: UInt64
            if attrName.contains("gib") {
                multiplier = 1_073_741_824
            } else if attrName.contains("32mib") {
                multiplier = 33_554_432
            } else {
                multiplier = 512
            }
            let (bytes, overflow) = raw.multipliedReportingOverflow(by: multiplier)
            return overflow ? nil : bytes
        }()
        let writtenBytes = nvmeWritten ?? ataWritten

        let smartPassed = (root["smart_status"] as? [String: Any])?["passed"] as? Bool
        let crit = ((nvmeLog?["critical_warning"] as? NSNumber)?.intValue ?? 0) != 0
            || (smartPassed == false)

        guard tempC != nil || healthRemaining != nil || powerHours != nil || writtenBytes != nil || crit else {
            return nil
        }
        return NVMeSmartHealthSummary(
            deviceName: name,
            bsdName: bsd,
            temperatureCelsius: tempC,
            healthRemainingPercent: healthRemaining,
            wearPercentUsed: pctUsed,
            powerOnHours: powerHours,
            powerCycles: powerCycles,
            totalWrittenBytes: writtenBytes,
            criticalWarning: crit
        )
    }
}
