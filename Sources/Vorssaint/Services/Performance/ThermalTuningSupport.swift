// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Pure models and math for Thermal, Fan Calibration & Processor Benchmark Studio:
/// - Real fan sweep calibration (`0% -> 25% -> 50% -> 75% -> 100%`) with wear/obstruction alert
/// - Thermal Watchdog with hysteresis (emergency 100% override at critical °C)
/// - Quick Thermal Presets (Auto, Silent, Balanced Pro, Max/Render, Turbo Cool)
/// - Controlled CPU/Thermal Stress Benchmark with 95 °C safety cutoff and summary report
enum ThermalTuningSupport {
    // MARK: - Thermal Watchdog

    static let minWatchdogCelsius = 85
    static let maxWatchdogCelsius = 100
    static let defaultWatchdogCelsius = 92
    static let watchdogReleaseHysteresisC = 5.0

    static func sanitizedWatchdogCelsius(_ value: Int) -> Int {
        min(max(value, minWatchdogCelsius), maxWatchdogCelsius)
    }

    /// Decides whether the thermal safety watchdog should force fans to 100%.
    /// Uses 5 °C hysteresis so fans never chatter around the critical threshold.
    static func shouldEngageWatchdog(currentMaxTempC: Double?,
                                     criticalThresholdC: Int,
                                     currentlyEngaged: Bool) -> Bool {
        guard let temp = currentMaxTempC, temp.isFinite else { return false }
        let ceiling = Double(sanitizedWatchdogCelsius(criticalThresholdC))
        if currentlyEngaged {
            return temp > (ceiling - watchdogReleaseHysteresisC)
        }
        return temp >= ceiling
    }

    // MARK: - Quick Thermal Presets

    enum ThermalPreset: String, CaseIterable, Codable, Identifiable, Sendable {
        case systemAuto
        case silent
        case balancedPro
        case maxRender
        case turboCool

        var id: String { rawValue }

        func fanConfiguration(preferredSensor: FanControlTemperatureSource = .hottestSoC) -> FanControlConfiguration {
            switch self {
            case .systemAuto:
                return FanControlConfiguration(mode: .system, manualLevel: 0, curves: [])
            case .silent:
                return .curve([
                    FanControlCurve(sensor: preferredSensor, points: [
                        FanControlCurvePoint(temperature: 58, coolingLevel: 0),
                        FanControlCurvePoint(temperature: 75, coolingLevel: 40),
                        FanControlCurvePoint(temperature: 88, coolingLevel: 90),
                    ])
                ])
            case .balancedPro:
                return .curve([
                    FanControlCurve(sensor: preferredSensor, points: [
                        FanControlCurvePoint(temperature: 48, coolingLevel: 15),
                        FanControlCurvePoint(temperature: 66, coolingLevel: 55),
                        FanControlCurvePoint(temperature: 82, coolingLevel: 100),
                    ])
                ])
            case .maxRender, .turboCool:
                return .manual(level: 100)
            }
        }
    }

    // MARK: - Real Fan Calibration Report

    static let calibrationStepLevels: [Int] = [0, 25, 50, 75, 100]

    struct FanCalibrationSample: Codable, Equatable, Identifiable, Sendable {
        let fanIndex: Int
        let coolingLevelPercent: Int
        let expectedRPM: Double
        let measuredRPM: Double

        var id: String { "\(fanIndex)-\(coolingLevelPercent)" }

        /// Flags wear or dust obstruction if sustained RPM falls below 70% of expected.
        var isUnderperforming: Bool {
            guard expectedRPM >= 1200 else { return false }
            return measuredRPM < expectedRPM * 0.70
        }

        var efficiencyPercent: Int {
            guard expectedRPM > 0 else { return 100 }
            return min(120, max(0, Int((measuredRPM / expectedRPM * 100.0).rounded())))
        }
    }

    struct FanCalibrationReport: Codable, Equatable, Sendable {
        let completedAt: Date
        let samples: [FanCalibrationSample]

        var fanIndices: [Int] {
            Array(Set(samples.map(\.fanIndex))).sorted()
        }

        var hasObstructionWarning: Bool {
            samples.contains(where: \.isUnderperforming)
        }

        func maxMeasuredRPM(forFan index: Int) -> Double? {
            samples.filter { $0.fanIndex == index }.map(\.measuredRPM).max()
        }

        func minMeasuredRPM(forFan index: Int) -> Double? {
            samples.filter { $0.fanIndex == index }.map(\.measuredRPM).min()
        }
    }

    // MARK: - Controlled CPU & Thermal Stress Benchmark

    enum BenchmarkMode: String, CaseIterable, Codable, Identifiable, Sendable {
        case singleCore
        case multiCore

        var id: String { rawValue }
    }

    enum BenchmarkDuration: Int, CaseIterable, Codable, Identifiable, Sendable {
        case seconds30 = 30
        case seconds60 = 60
        case seconds120 = 120

        var id: Int { rawValue }
    }

    static let benchmarkSafetyCutoffCelsius: Double = 95.0

    struct ThermalBenchmarkReport: Codable, Equatable, Identifiable, Sendable {
        let id: UUID
        let completedAt: Date
        let mode: BenchmarkMode
        let requestedSeconds: Int
        let elapsedSeconds: Int
        let startTempC: Double?
        let peakTempC: Double?
        let endTempC: Double?
        let minCPUSpeedLimitPercent: Int?
        let peakFanRPM: Double?
        let operationsScore: Int
        let abortedByThermalSafety: Bool

        var didThrottle: Bool {
            (minCPUSpeedLimitPercent ?? 100) < 100
        }
    }

    /// Evaluates whether an active thermal benchmark must immediately abort to
    /// protect hardware.
    static func shouldAbortBenchmarkForHeat(currentTempC: Double?) -> Bool {
        guard let temp = currentTempC, temp.isFinite else { return false }
        return temp >= benchmarkSafetyCutoffCelsius
    }

    // MARK: - macOS Power Mode (`pmset -g`)

    enum SystemPowerMode: String, Equatable, Sendable {
        case lowPower
        case automatic
        case highPower
        case unknown

        static func parseFromPmsetOutput(_ output: String) -> SystemPowerMode {
            for rawLine in output.components(separatedBy: .newlines) {
                let trimmed = rawLine.trimmingCharacters(in: .whitespaces).lowercased()
                if trimmed.hasPrefix("lowpowermode") {
                    let parts = trimmed.split(whereSeparator: \.isWhitespace)
                    if parts.count >= 2, parts[1] == "1" {
                        return .lowPower
                    }
                }
                if trimmed.hasPrefix("powermode") {
                    let parts = trimmed.split(whereSeparator: \.isWhitespace)
                    if parts.count >= 2 {
                        switch parts[1] {
                        case "1": return .lowPower
                        case "2": return .highPower
                        case "0": return .automatic
                        default: break
                        }
                    }
                }
            }
            return .automatic
        }
    }
}
