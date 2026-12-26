// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Pure SMC battery charge limiting policy shared between the main app, the
/// privileged SMC helper daemon and unit tests.
enum BatteryChargeLimitPolicy {
    static let minLimit = 50
    static let maxLimit = 100
    static let defaultLimit = 80
    static let hysteresisPercent = 3
    static let minSailingDrop = 2
    static let maxSailingDrop = 15
    static let defaultSailingDrop = 5
    static let minHeatProtectionC = 34
    static let maxHeatProtectionC = 45
    static let defaultHeatProtectionC = 38
    static let heatProtectionHysteresisC = 2.0

    enum Mode: String, Codable, Equatable, Sendable {
        case disabled
        case limited
        case topUp
    }

    struct HardwareState: Codable, Equatable, Sendable {
        var supported: Bool
        var usesDirectBCLM: Bool
        var chargingInhibited: Bool
        var currentBCLM: Int?
        var succeeded: Bool

        static let unsupported = HardwareState(
            supported: false,
            usesDirectBCLM: false,
            chargingInhibited: false,
            currentBCLM: nil,
            succeeded: false
        )
    }

    static func sanitizedLimit(_ value: Int) -> Int {
        min(max(value, minLimit), maxLimit)
    }

    static func sanitizedSailingDrop(_ value: Int) -> Int {
        min(max(value, minSailingDrop), maxSailingDrop)
    }

    static func sanitizedHeatProtectionMaxC(_ value: Int) -> Int {
        min(max(value, minHeatProtectionC), maxHeatProtectionC)
    }

    /// Evaluates whether software-assisted charging inhibit (`CH0B`/`CH0C` on
    /// Apple Silicon or fallback on Intel) should pause battery charging right
    /// now, applying configurable Sailing Mode hysteresis and optional thermal
    /// Heat Protection so the battery stays cool and avoids micro-cycling.
    static func shouldInhibitCharging(currentPercent: Int,
                                      limitPercent: Int,
                                      currentlyInhibited: Bool,
                                      mode: Mode,
                                      hysteresisPercent: Int = hysteresisPercent,
                                      batteryTempC: Double? = nil,
                                      heatProtectionMaxC: Int? = nil) -> Bool {
        // Heat Protection pauses charging even during Top-Up if the pack is hot.
        if mode != .disabled,
           let tempC = batteryTempC, tempC.isFinite,
           let maxC = heatProtectionMaxC {
            let ceiling = Double(sanitizedHeatProtectionMaxC(maxC))
            if currentlyInhibited && tempC >= (ceiling - heatProtectionHysteresisC) {
                return true
            }
            if tempC >= ceiling {
                return true
            }
        }
        guard mode == .limited else { return false }
        let limit = sanitizedLimit(limitPercent)
        if limit >= maxLimit { return false }
        let drop = max(1, min(maxSailingDrop, hysteresisPercent))
        if currentlyInhibited {
            return currentPercent > max(minLimit - 5, limit - drop)
        }
        return currentPercent >= limit
    }

    /// Validated `BCLM` SMC byte (`50...100`) for Intel MacBooks. Always writes
    /// `100` when disabled or topping up to 100%.
    static func intelBCLMByte(mode: Mode, limitPercent: Int) -> UInt8 {
        guard mode == .limited else { return UInt8(maxLimit) }
        return UInt8(sanitizedLimit(limitPercent))
    }

    /// Validated `CH0B` / `CH0C` SMC byte for Apple Silicon charge inhibit:
    /// `0x02` pauses battery charging while keeping the Mac powered on AC,
    /// `0x00` restores normal charging.
    static func appleSiliconInhibitByte(inhibited: Bool) -> UInt8 {
        inhibited ? 0x02 : 0x00
    }

    static func encode(_ state: HardwareState) -> Data {
        (try? JSONEncoder().encode(state))
            ?? Data(#"{"supported":false,"usesDirectBCLM":false,"chargingInhibited":false,"succeeded":false}"#.utf8)
    }

    static func decode(_ data: Data) -> HardwareState? {
        try? JSONDecoder().decode(HardwareState.self, from: data)
    }
}
