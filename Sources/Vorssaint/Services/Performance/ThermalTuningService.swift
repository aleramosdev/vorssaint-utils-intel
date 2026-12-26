// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation
import OSLog

/// Coordinates Real Fan Calibration sweeps, Quick Thermal Presets, Thermal
/// Watchdog emergency fan overrides, macOS Power Mode inspection, and the
/// controlled CPU/Thermal Stress Benchmark with a 95 °C hardware safety cutoff.
final class ThermalTuningService: ObservableObject {
    static let shared = ThermalTuningService()

    // Fan Calibration State
    @Published private(set) var isCalibratingFans = false
    @Published private(set) var calibrationStepIndex = 0
    @Published private(set) var calibrationCurrentLevel = 0
    @Published private(set) var lastCalibrationReport: ThermalTuningSupport.FanCalibrationReport?
    @Published private(set) var activePreset: ThermalTuningSupport.ThermalPreset = .systemAuto
    @Published private(set) var watchdogOverrideActive = false

    // CPU & Thermal Benchmark State
    @Published private(set) var isBenchmarkRunning = false
    @Published private(set) var benchmarkElapsedSeconds = 0
    @Published private(set) var benchmarkTotalSeconds = 30
    @Published private(set) var benchmarkLiveTempC: Double?
    @Published private(set) var benchmarkLiveFanRPM: Double?
    @Published private(set) var lastBenchmarkReport: ThermalTuningSupport.ThermalBenchmarkReport?

    // macOS Power Mode (`pmset -g`)
    @Published private(set) var systemPowerMode: ThermalTuningSupport.SystemPowerMode = .unknown

    private static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "dev.aleramos.vorssaint-utils-intel",
        category: "thermal-tuning"
    )

    private var calibrationWork: DispatchWorkItem?
    private var calibrationSamples: [ThermalTuningSupport.FanCalibrationSample] = []
    private var turboCoolTimer: DispatchWorkItem?
    private var watchdogTimer: Timer?

    // Benchmark concurrency
    private let benchmarkLock = NSLock()
    private var benchmarkCancelFlag = false
    private var benchmarkOpsCounter: Int64 = 0
    private var benchmarkTickTimer: Timer?
    private var benchmarkMode: ThermalTuningSupport.BenchmarkMode = .multiCore
    private var benchmarkStartTempC: Double?
    private var benchmarkPeakTempC: Double?
    private var benchmarkMinSpeedLimit: Int?
    private var benchmarkPeakRPM: Double?

    private init() {
        syncWatchdog()
    }

    func suspend() {
        stopFanCalibration(restoreAuto: true)
        stopBenchmark()
        turboCoolTimer?.cancel()
        turboCoolTimer = nil
        watchdogTimer?.invalidate()
        watchdogTimer = nil
    }

    // MARK: - Power Mode (`pmset -g`)

    func refreshSystemPowerMode() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let res = BoundedProcessRunner.run("/usr/bin/pmset", ["-g"], timeout: 3, maxOutputBytes: 32 * 1024)
            let text = String(decoding: res.output, as: UTF8.self)
            let parsed = res.status == 0 ? ThermalTuningSupport.SystemPowerMode.parseFromPmsetOutput(text) : .unknown
            DispatchQueue.main.async {
                self?.systemPowerMode = parsed
            }
        }
    }

    // MARK: - Quick Thermal Presets

    func applyPreset(_ preset: ThermalTuningSupport.ThermalPreset) {
        stopFanCalibration(restoreAuto: false)
        turboCoolTimer?.cancel()
        turboCoolTimer = nil
        activePreset = preset

        let fans = FanControlService.shared
        if preset == .systemAuto {
            fans.returnToSystem()
            return
        }
        let available = fans.snapshot.availableTemperatureSources
        let sensor: FanControlTemperatureSource = available.contains(.hottestSoC)
            ? .hottestSoC
            : (available.contains(.hottestCPU) ? .hottestCPU : .averageCPU)
        let config = preset.fanConfiguration(preferredSensor: sensor)
        fans.applyConfiguration(config)

        if preset == .turboCool {
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.activePreset == .turboCool else { return }
                self.applyPreset(.systemAuto)
            }
            turboCoolTimer = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 300, execute: work)
        }
    }

    // MARK: - Thermal Emergency Watchdog

    func syncWatchdog() {
        let enabled = UserDefaults.standard.bool(forKey: DefaultsKey.thermalWatchdogEnabled)
        if enabled {
            if watchdogTimer == nil {
                let t = Timer(timeInterval: 5.0, repeats: true) { [weak self] _ in
                    self?.evaluateWatchdog()
                }
                t.tolerance = 1.0
                RunLoop.main.add(t, forMode: .common)
                watchdogTimer = t
            }
        } else {
            watchdogTimer?.invalidate()
            watchdogTimer = nil
            if watchdogOverrideActive {
                watchdogOverrideActive = false
                FanControlService.shared.returnToSystem()
            }
        }
    }

    private func evaluateWatchdog() {
        guard !isCalibratingFans,
              FanControlService.shared.accessState == .enabled else { return }
        let ceiling = ThermalTuningSupport.sanitizedWatchdogCelsius(
            UserDefaults.standard.integer(forKey: DefaultsKey.thermalWatchdogCriticalC)
        )
        let maxTemp = currentHottestTemperatureC()
        let shouldOverride = ThermalTuningSupport.shouldEngageWatchdog(
            currentMaxTempC: maxTemp,
            criticalThresholdC: ceiling,
            currentlyEngaged: watchdogOverrideActive
        )
        if shouldOverride && !watchdogOverrideActive {
            watchdogOverrideActive = true
            Self.log.notice("Thermal Watchdog engaged at \(maxTemp ?? 0)°C (limit \(ceiling)°C) — forcing 100% cooling")
            FanControlService.shared.applyConfiguration(.manual(level: 100))
        } else if !shouldOverride && watchdogOverrideActive {
            watchdogOverrideActive = false
            Self.log.notice("Thermal Watchdog released — returning fans to automatic")
            FanControlService.shared.returnToSystem()
        }
    }

    // MARK: - Real Fan Calibration Sweep (0% -> 25% -> 50% -> 75% -> 100%)

    func startFanCalibration() {
        guard !isCalibratingFans else { return }
        guard FanControlService.shared.accessState == .enabled else {
            FanControlService.shared.authorize()
            return
        }
        isCalibratingFans = true
        calibrationStepIndex = 0
        calibrationSamples = []
        runNextCalibrationStep()
    }

    func stopFanCalibration(restoreAuto: Bool = true) {
        calibrationWork?.cancel()
        calibrationWork = nil
        if isCalibratingFans {
            isCalibratingFans = false
            if restoreAuto {
                FanControlService.shared.returnToSystem()
                activePreset = .systemAuto
            }
        }
    }

    private func runNextCalibrationStep() {
        guard isCalibratingFans else { return }
        let steps = ThermalTuningSupport.calibrationStepLevels
        guard calibrationStepIndex < steps.count else {
            let report = ThermalTuningSupport.FanCalibrationReport(
                completedAt: Date(),
                samples: calibrationSamples
            )
            lastCalibrationReport = report
            isCalibratingFans = false
            FanControlService.shared.returnToSystem()
            activePreset = .systemAuto
            return
        }

        let level = steps[calibrationStepIndex]
        calibrationCurrentLevel = level
        FanControlService.shared.applyConfiguration(.manual(level: level))

        // Wait 4.0 seconds for fan motors to settle at the target step, then sample actual RPM
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isCalibratingFans else { return }
            FanControlService.shared.refresh()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self, self.isCalibratingFans else { return }
                let fans = FanControlService.shared.snapshot.fans
                for fan in fans {
                    let expected = FanControlPolicy.coolingTargetRPM(
                        minimum: fan.minimumRPM,
                        maximum: fan.maximumRPM,
                        level: level
                    ) ?? fan.targetRPM
                    self.calibrationSamples.append(ThermalTuningSupport.FanCalibrationSample(
                        fanIndex: fan.index,
                        coolingLevelPercent: level,
                        expectedRPM: expected,
                        measuredRPM: fan.actualRPM
                    ))
                }
                self.calibrationStepIndex += 1
                self.runNextCalibrationStep()
            }
        }
        calibrationWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0, execute: work)
    }

    // MARK: - Controlled CPU & Thermal Stress Benchmark (95 °C Cutoff)

    func startBenchmark(mode: ThermalTuningSupport.BenchmarkMode,
                        duration: ThermalTuningSupport.BenchmarkDuration) {
        guard !isBenchmarkRunning else { return }
        isBenchmarkRunning = true
        benchmarkMode = mode
        benchmarkTotalSeconds = duration.rawValue
        benchmarkElapsedSeconds = 0
        benchmarkStartTempC = currentHottestTemperatureC()
        benchmarkPeakTempC = benchmarkStartTempC
        benchmarkLiveTempC = benchmarkStartTempC
        benchmarkMinSpeedLimit = 100
        benchmarkPeakRPM = FanControlService.shared.snapshot.fans.map(\.actualRPM).max()
        benchmarkLiveFanRPM = benchmarkPeakRPM

        benchmarkLock.withLock {
            benchmarkCancelFlag = false
            benchmarkOpsCounter = 0
        }

        let coreCount = mode == .singleCore
            ? 1
            : max(1, ProcessInfo.processInfo.activeProcessorCount)

        for idx in 0..<coreCount {
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                self?.runStressWorker(seed: idx + 1)
            }
        }

        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.tickBenchmark()
        }
        RunLoop.main.add(timer, forMode: .common)
        benchmarkTickTimer = timer
    }

    func stopBenchmark(abortedForHeat: Bool = false) {
        guard isBenchmarkRunning else { return }
        benchmarkTickTimer?.invalidate()
        benchmarkTickTimer = nil
        let totalOps = benchmarkLock.withLock { () -> Int64 in
            benchmarkCancelFlag = true
            return benchmarkOpsCounter
        }
        let elapsed = max(1, benchmarkElapsedSeconds)
        let endTemp = currentHottestTemperatureC()
        let score = Int(min(Int64(Int.max), totalOps / Int64(elapsed)))
        lastBenchmarkReport = ThermalTuningSupport.ThermalBenchmarkReport(
            id: UUID(),
            completedAt: Date(),
            mode: benchmarkMode,
            requestedSeconds: benchmarkTotalSeconds,
            elapsedSeconds: benchmarkElapsedSeconds,
            startTempC: benchmarkStartTempC,
            peakTempC: benchmarkPeakTempC,
            endTempC: endTemp,
            minCPUSpeedLimitPercent: benchmarkMinSpeedLimit,
            peakFanRPM: benchmarkPeakRPM,
            operationsScore: score,
            abortedByThermalSafety: abortedForHeat
        )
        isBenchmarkRunning = false
    }

    private func tickBenchmark() {
        guard isBenchmarkRunning else { return }
        benchmarkElapsedSeconds += 1
        FanControlService.shared.refresh()

        let temp = currentHottestTemperatureC()
        benchmarkLiveTempC = temp
        if let temp {
            benchmarkPeakTempC = max(benchmarkPeakTempC ?? temp, temp)
        }
        if let rpm = FanControlService.shared.snapshot.fans.map(\.actualRPM).max() {
            benchmarkLiveFanRPM = rpm
            benchmarkPeakRPM = max(benchmarkPeakRPM ?? rpm, rpm)
        }
        if let limit = ThermalThrottleSampler.shared.thermal?.cpuSpeedLimitPercent {
            benchmarkMinSpeedLimit = min(benchmarkMinSpeedLimit ?? 100, limit)
        }
        if benchmarkElapsedSeconds % 3 == 0 {
            ThermalThrottleSampler.shared.refreshIfNeeded(force: true)
        }

        if ThermalTuningSupport.shouldAbortBenchmarkForHeat(currentTempC: temp) {
            Self.log.notice("Thermal Benchmark aborted at \(temp ?? 0)°C by 95°C safety cutoff")
            stopBenchmark(abortedForHeat: true)
            return
        }
        if benchmarkElapsedSeconds >= benchmarkTotalSeconds {
            stopBenchmark(abortedForHeat: false)
        }
    }

    private func runStressWorker(seed: Int) {
        var acc = Double(seed) * 1.000123
        var batchOps: Int64 = 0
        while true {
            for _ in 0..<25_000 {
                acc = sin(acc) * cos(acc) + 1.00001
                if acc > 1000 { acc -= 999 }
            }
            batchOps += 1
            let shouldStop = benchmarkLock.withLock { () -> Bool in
                benchmarkOpsCounter &+= batchOps
                batchOps = 0
                return benchmarkCancelFlag
            }
            if shouldStop { break }
        }
        _ = acc
    }

    private func currentHottestTemperatureC() -> Double? {
        let smcTemps = FanControlService.shared.snapshot.temperatures?.map(\.celsius) ?? []
        let monitorCPU = SystemMonitor.shared.snapshot.cpuTemperature
        let monitorGPU = SystemMonitor.shared.snapshot.gpuTemperature
        let candidates = smcTemps + [monitorCPU, monitorGPU].compactMap { $0 }
        return candidates.filter { $0.isFinite && $0 > 5 && $0 < 130 }.max()
    }
}
