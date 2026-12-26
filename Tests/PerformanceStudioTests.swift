// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum PerformanceStudioTests {
    static func run(_ suite: TestSuite) {
        // 1. Battery Sailing Mode (configurable hysteresis) & Heat Protection
        suite.expect(BatteryChargeLimitPolicy.shouldInhibitCharging(
            currentPercent: 78, limitPercent: 80, currentlyInhibited: true,
            mode: .limited, hysteresisPercent: 5
        ), "Sailing Mode 5% hysteresis keeps charging paused at 78% for 80% limit")
        suite.expect(!BatteryChargeLimitPolicy.shouldInhibitCharging(
            currentPercent: 75, limitPercent: 80, currentlyInhibited: true,
            mode: .limited, hysteresisPercent: 5
        ), "Sailing Mode 5% hysteresis resumes charging once battery drops to 75%")
        suite.expect(BatteryChargeLimitPolicy.shouldInhibitCharging(
            currentPercent: 55, limitPercent: 80, currentlyInhibited: false,
            mode: .limited, hysteresisPercent: 5, batteryTempC: 39.5, heatProtectionMaxC: 38
        ), "Heat Protection pauses charging at 39.5 C even when below 80% limit")
        suite.expect(BatteryChargeLimitPolicy.shouldInhibitCharging(
            currentPercent: 55, limitPercent: 80, currentlyInhibited: true,
            mode: .topUp, hysteresisPercent: 5, batteryTempC: 36.5, heatProtectionMaxC: 38
        ), "Heat Protection applies 2 C hysteresis (stays paused at 36.5 C for 38 C max)")
        suite.expect(!BatteryChargeLimitPolicy.shouldInhibitCharging(
            currentPercent: 55, limitPercent: 80, currentlyInhibited: true,
            mode: .limited, hysteresisPercent: 5, batteryTempC: 35.0, heatProtectionMaxC: 38
        ), "Heat Protection releases once battery cools below ceiling - 2 C")

        // 2. Memory Studio Breakdown, Leak Trend Detector & Auto-Optimize Profiles
        let tightVM = MemoryStudioSupport.MemoryBreakdown(
            totalGB: 16, appGB: 8.5, wiredGB: 3.0, compressedGB: 2.5,
            cachedGB: 1.5, freeGB: 0.5, swapUsedGB: 2.2, swapTotalGB: 4.0,
            pressure: .warning
        )
        suite.expect(tightVM.usedPercent == 88 && abs(tightVM.availableGB - 2.0) < 0.01,
                     "MemoryBreakdown computes accurate usedPercent and availableGB")
        suite.expect(MemoryStudioSupport.shouldTriggerAutoPurge(
            profile: .balanced, breakdown: tightVM, secondsSinceLastPurge: 400, inFullscreenOrRecording: false
        ), "Balanced auto-optimize triggers under warning pressure with reclaimable cache")
        suite.expect(!MemoryStudioSupport.shouldTriggerAutoPurge(
            profile: .balanced, breakdown: tightVM, secondsSinceLastPurge: 400, inFullscreenOrRecording: true
        ), "Auto-optimize pauses during fullscreen/recording")
        suite.expect(!MemoryStudioSupport.shouldTriggerAutoPurge(
            profile: .conservative, breakdown: tightVM, secondsSinceLastPurge: 700, inFullscreenOrRecording: false
        ), "Conservative profile waits for critical pressure")

        var detector = MemoryStudioSupport.LeakTrendDetector()
        detector.record(samples: [(pid: 500, megabytes: 200), (pid: 501, megabytes: 400)], at: 1)
        detector.record(samples: [(pid: 500, megabytes: 235), (pid: 501, megabytes: 380)], at: 2)
        detector.record(samples: [(pid: 500, megabytes: 270), (pid: 501, megabytes: 410)], at: 3)
        detector.record(samples: [(pid: 500, megabytes: 310), (pid: 501, megabytes: 405)], at: 4)
        suite.expect((detector.suspectedLeakGrowthMB(for: 500) ?? 0) >= 100,
                     "LeakTrendDetector flags monotonic >=64 MB growth across 4 samples")
        suite.expect(detector.suspectedLeakGrowthMB(for: 501) == nil,
                     "LeakTrendDetector ignores fluctuating process footprints")

        // 3. Process Freezer Safety & Crash Journal
        suite.expect(!MemoryStudioSupport.canSafelyFreeze(pid: 1, ownPID: 999, name: "launchd", bundleID: nil),
                     "Process Freezer refuses PID 1")
        suite.expect(!MemoryStudioSupport.canSafelyFreeze(pid: 999, ownPID: 999, name: "VorssaintUtilsIntel", bundleID: "dev.aleramos.vorssaint-utils-intel"),
                     "Process Freezer refuses own PID")
        suite.expect(!MemoryStudioSupport.canSafelyFreeze(pid: 200, ownPID: 999, name: "Finder", bundleID: "com.apple.finder"),
                     "Process Freezer refuses protected system apps like Finder")
        suite.expect(MemoryStudioSupport.canSafelyFreeze(pid: 1234, ownPID: 999, name: "Electron Helper", bundleID: "com.example.heavy"),
                     "Process Freezer allows ordinary user processes")
        let frozenRecords = [MemoryStudioSupport.FrozenProcessRecord(pid: 1234, name: "HeavyApp", bundleID: "com.example.heavy", frozenAt: Date(timeIntervalSince1970: 1_700_000_000))]
        let decodedFrozen = MemoryStudioSupport.decodeFrozenJournal(from: MemoryStudioSupport.encodeFrozenJournal(frozenRecords))
        suite.expect(decodedFrozen == frozenRecords, "FrozenProcessJournal JSON roundtrip matches exactly")

        // 4. Fan Calibration Report, Watchdog Hysteresis & Benchmark Safety Cutoff
        let healthySample = ThermalTuningSupport.FanCalibrationSample(fanIndex: 0, coolingLevelPercent: 100, expectedRPM: 5400, measuredRPM: 5280)
        let dustySample = ThermalTuningSupport.FanCalibrationSample(fanIndex: 1, coolingLevelPercent: 100, expectedRPM: 5400, measuredRPM: 3100)
        let calReport = ThermalTuningSupport.FanCalibrationReport(completedAt: Date(), samples: [healthySample, dustySample])
        suite.expect(!healthySample.isUnderperforming && dustySample.isUnderperforming && calReport.hasObstructionWarning,
                     "FanCalibrationReport detects worn/obstructed fan below 70% expected RPM")

        suite.expect(ThermalTuningSupport.shouldEngageWatchdog(currentMaxTempC: 92.5, criticalThresholdC: 92, currentlyEngaged: false),
                     "Thermal Watchdog engages at >= critical threshold")
        suite.expect(ThermalTuningSupport.shouldEngageWatchdog(currentMaxTempC: 89.0, criticalThresholdC: 92, currentlyEngaged: true),
                     "Thermal Watchdog holds 100% cooling within 5 C hysteresis band")
        suite.expect(!ThermalTuningSupport.shouldEngageWatchdog(currentMaxTempC: 86.0, criticalThresholdC: 92, currentlyEngaged: true),
                     "Thermal Watchdog releases once temperature drops below ceiling - 5 C")

        suite.expect(ThermalTuningSupport.shouldAbortBenchmarkForHeat(currentTempC: 95.0),
                     "Thermal Benchmark aborts at 95 C safety cutoff")
        suite.expect(!ThermalTuningSupport.shouldAbortBenchmarkForHeat(currentTempC: 89.0),
                     "Thermal Benchmark continues below 95 C safety cutoff")

        suite.expect(ThermalTuningSupport.SystemPowerMode.parseFromPmsetOutput(" lowpowermode 1\n") == .lowPower,
                     "SystemPowerMode parses lowpowermode 1 from pmset -g")
        suite.expect(ThermalTuningSupport.SystemPowerMode.parseFromPmsetOutput(" powermode 2\n") == .highPower,
                     "SystemPowerMode parses powermode 2 as highPower")

        // 5. All 15 languages cover PerformanceStudioStrings cleanly without em-dashes
        for lang in AppLanguage.allCases {
            let s = FeatureStrings.performanceStudio(lang)
            let fields = [
                s.tabMenuBar, s.tabPerformanceStudio, s.memoryStudioSection,
                s.purgeMemoryButton, s.topProcessesTitle, s.fanCalibrationSection,
                s.startCalibrationButton, s.thermalWatchdogToggle, s.benchmarkSection,
                s.batterySailingToggle, s.batteryHeatToggle, s.safetyCutoffBadge,
            ]
            suite.expect(fields.allSatisfy { !$0.isEmpty && !$0.contains("\u{2014}") },
                         "PerformanceStudioStrings populated cleanly for \(lang.rawValue)")
        }
    }
}
