// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum BatteryChargeLimitTests {
    static func run(_ suite: TestSuite) {
        suite.expect(BatteryChargeLimitPolicy.sanitizedLimit(20) == 50
                     && BatteryChargeLimitPolicy.sanitizedLimit(80) == 80
                     && BatteryChargeLimitPolicy.sanitizedLimit(140) == 100,
                     "battery charge limit clamps strictly into 50...100")

        suite.expect(BatteryChargeLimitPolicy.intelBCLMByte(mode: .limited, limitPercent: 80) == 80
                     && BatteryChargeLimitPolicy.intelBCLMByte(mode: .topUp, limitPercent: 80) == 100
                     && BatteryChargeLimitPolicy.intelBCLMByte(mode: .disabled, limitPercent: 80) == 100,
                     "Intel BCLM byte writes 100 whenever disabled or topping up")

        suite.expect(BatteryChargeLimitPolicy.appleSiliconInhibitByte(inhibited: true) == 0x02
                     && BatteryChargeLimitPolicy.appleSiliconInhibitByte(inhibited: false) == 0x00,
                     "Apple Silicon CH0B/CH0C inhibit byte maps to 0x02 / 0x00")

        // Hysteresis prevents rapid charger toggling around 80%
        suite.expect(BatteryChargeLimitPolicy.shouldInhibitCharging(currentPercent: 80, limitPercent: 80, currentlyInhibited: false, mode: .limited),
                     "reaching 80% engages charging inhibit")
        suite.expect(BatteryChargeLimitPolicy.shouldInhibitCharging(currentPercent: 78, limitPercent: 80, currentlyInhibited: true, mode: .limited),
                     "78% stays inhibited inside 3% hysteresis band")
        suite.expect(!BatteryChargeLimitPolicy.shouldInhibitCharging(currentPercent: 77, limitPercent: 80, currentlyInhibited: true, mode: .limited),
                     "dropping to 77% resumes charging below hysteresis band")
        suite.expect(!BatteryChargeLimitPolicy.shouldInhibitCharging(currentPercent: 90, limitPercent: 80, currentlyInhibited: true, mode: .topUp),
                     "top-up mode always allows charging regardless of current level")

        let state = BatteryChargeLimitPolicy.HardwareState(
            supported: true, usesDirectBCLM: true, chargingInhibited: false, currentBCLM: 80, succeeded: true
        )
        let decoded = BatteryChargeLimitPolicy.decode(BatteryChargeLimitPolicy.encode(state))
        suite.expect(decoded == state, "battery charge limit IPC payload round-trips cleanly")

        for lang in AppLanguage.allCases {
            let s = FeatureStrings.batteryChargeLimit(lang)
            let formatted = String(format: s.statusLimitedFormat, 80)
            suite.expect(!s.cardTitle.isEmpty && !s.enableToggle.isEmpty
                         && !s.topUpButton.isEmpty && !s.statusFailed.isEmpty
                         && formatted.contains("80") && formatted.contains("%"),
                         "BatteryChargeLimitStrings populated and formatted cleanly for \(lang.rawValue)")
        }

        let trFormatted = String(format: FeatureStrings.batteryChargeLimit(.tr).statusLimitedFormat, 80)
        suite.expect(trFormatted.contains("%80"),
                     "Turkish battery charge limit status places percent sign before the number (%80)")

        // Shared daemon protection: disabling Fan Control must never unregister the
        // privileged helper while Battery Charge Limiter is enabled.
        let defaults = FanControlResumeContract.UserDefaults.standard
        let savedValues = defaults.values
        let savedAvailable = FanControlResumeContract.Environment.available
        let savedService = FanControlResumeContract.Service.shared
        defer {
            defaults.values = savedValues
            FanControlResumeContract.Environment.available = savedAvailable
            FanControlResumeContract.Service.shared = savedService
        }

        FanControlResumeContract.Service.appService.unregisterCalls = 0
        FanControlResumeContract.Service.appService.unregisterAttempts = 0
        FanControlResumeContract.Service.appService.status = .enabled
        FanControlResumeContract.Environment.available = false
        defaults.values = [DefaultsKey.batteryChargeLimitEnabled: true]
        let gatedService = FanControlResumeContract.Service()
        gatedService.accessState = .enabled
        gatedService.statusResponse = .success(.empty)
        FanControlResumeContract.Service.shared = gatedService
        gatedService.syncWithPreferences()
        gatedService.finishUnregisterCheck(reserved: true, controlConfirmed: true)
        suite.expect(FanControlResumeContract.Service.appService.unregisterCalls == 0
                     && !defaults.bool(forKey: DefaultsKey.fanControlUnregisterPending),
                     "disabling Fan Control keeps shared privileged helper while Battery Charge Limiter is enabled")

        // Once Battery Charge Limiter is also disabled, unregister proceeds normally.
        defaults.values[DefaultsKey.batteryChargeLimitEnabled] = false
        gatedService.finishUnregisterCheck(reserved: true, controlConfirmed: true)
        suite.expect(FanControlResumeContract.Service.appService.unregisterCalls == 1,
                     "disabling both Fan Control and Battery Charge Limiter allows daemon unregistration")
    }
}
