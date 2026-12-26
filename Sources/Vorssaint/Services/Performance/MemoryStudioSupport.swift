// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Pure models and algorithms for Memory Studio Pro:
/// - Exact kernel memory breakdown (App, Wired, Compressed, Cached, Free, Swap, Pressure)
/// - Memory Leak Trend Detector (detects sustained monotonic physical-footprint growth)
/// - Auto-Optimization Profiles (Conservative, Balanced, Optimized for 8/16 GB)
/// - Process Freezer (`SIGSTOP`/`SIGCONT`) safety allowlist/blocklist and crash recovery journal
enum MemoryStudioSupport {
    enum PressureLevel: String, Codable, Equatable, Sendable {
        case normal
        case warning
        case critical

        static func fromKernelLevel(_ raw: Int32) -> PressureLevel {
            switch raw {
            case 4: return .critical
            case 2: return .warning
            default: return .normal
            }
        }
    }

    struct MemoryBreakdown: Equatable, Sendable {
        let totalGB: Double
        let appGB: Double
        let wiredGB: Double
        let compressedGB: Double
        let cachedGB: Double
        let freeGB: Double
        let swapUsedGB: Double
        let swapTotalGB: Double
        let pressure: PressureLevel

        var usedGB: Double {
            max(0, appGB + wiredGB + compressedGB)
        }

        var usedPercent: Int {
            guard totalGB > 0 else { return 0 }
            return min(100, max(0, Int((usedGB / totalGB * 100.0).rounded())))
        }

        var availableGB: Double {
            max(0, freeGB + cachedGB)
        }
    }

    struct ProcessMemoryRow: Identifiable, Equatable, Sendable {
        let pid: Int32
        let name: String
        let bundleID: String?
        let megabytes: Double
        let isFrozen: Bool
        let isBackgroundThrottled: Bool
        let leakGrowthMB: Double?

        var id: Int32 { pid }
        var isSuspectedLeak: Bool { (leakGrowthMB ?? 0) >= 64.0 }
    }

    /// Detects sustained physical-footprint growth across consecutive samples so
    /// genuine memory leaks stand out from transient caches.
    struct LeakTrendDetector: Equatable, Sendable {
        struct Sample: Equatable, Sendable {
            let timestamp: TimeInterval
            let megabytes: Double
        }

        private var historyByPID: [Int32: [Sample]] = [:]
        private let maxSamplesPerPID = 8

        mutating func record(samples: [(pid: Int32, megabytes: Double)], at now: TimeInterval) {
            let activePIDs = Set(samples.map(\.pid))
            historyByPID = historyByPID.filter { activePIDs.contains($0.key) }
            for item in samples where item.megabytes.isFinite && item.megabytes > 0 {
                var arr = historyByPID[item.pid] ?? []
                arr.append(Sample(timestamp: now, megabytes: item.megabytes))
                if arr.count > maxSamplesPerPID {
                    arr.removeFirst(arr.count - maxSamplesPerPID)
                }
                historyByPID[item.pid] = arr
            }
        }

        /// Returns the total growth in MB when a process has grown monotonically
        /// across at least 4 samples by >= 64 MB, otherwise nil.
        func suspectedLeakGrowthMB(for pid: Int32) -> Double? {
            guard let arr = historyByPID[pid], arr.count >= 4 else { return nil }
            var strictlyRisingSteps = 0
            for idx in 1..<arr.count {
                if arr[idx].megabytes > arr[idx - 1].megabytes + 2.0 {
                    strictlyRisingSteps += 1
                } else if arr[idx].megabytes < arr[idx - 1].megabytes - 8.0 {
                    return nil
                }
            }
            guard strictlyRisingSteps >= 3 else { return nil }
            let delta = arr.last!.megabytes - arr.first!.megabytes
            return delta >= 64.0 ? delta : nil
        }

        mutating func reset() {
            historyByPID.removeAll()
        }
    }

    // MARK: - Automatic Memory Optimization Profiles

    enum AutoOptimizeProfile: String, CaseIterable, Codable, Identifiable, Sendable {
        case off
        case conservative
        case balanced
        case tight8GB16GB

        var id: String { rawValue }

        static func sanitized(_ raw: String?) -> AutoOptimizeProfile {
            raw.flatMap(AutoOptimizeProfile.init(rawValue:)) ?? .off
        }

        /// Minimum cooldown between automatic purges (seconds).
        var cooldownSeconds: TimeInterval {
            switch self {
            case .off: return .infinity
            case .conservative: return 600
            case .balanced: return 300
            case .tight8GB16GB: return 180
            }
        }
    }

    static func shouldTriggerAutoPurge(profile: AutoOptimizeProfile,
                                       breakdown: MemoryBreakdown,
                                       secondsSinceLastPurge: TimeInterval,
                                       inFullscreenOrRecording: Bool) -> Bool {
        guard profile != .off, !inFullscreenOrRecording else { return false }
        guard secondsSinceLastPurge >= profile.cooldownSeconds else { return false }
        // Never purge if there is nothing meaningful in reclaimable file cache.
        guard breakdown.cachedGB >= 0.35 else { return false }
        switch profile {
        case .off:
            return false
        case .conservative:
            return breakdown.pressure == .critical
        case .balanced:
            return breakdown.pressure != .normal || breakdown.availableGB < max(1.0, breakdown.totalGB * 0.12)
        case .tight8GB16GB:
            return breakdown.pressure != .normal || breakdown.availableGB < max(1.5, breakdown.totalGB * 0.18)
        }
    }

    // MARK: - Process Freezer Safety & Crash-Recovery Journal

    struct FrozenProcessRecord: Codable, Equatable, Identifiable, Sendable {
        let pid: Int32
        let name: String
        let bundleID: String?
        let frozenAt: Date

        var id: Int32 { pid }
    }

    /// Protected system and core desktop bundle IDs / names that must NEVER be
    /// frozen via `SIGSTOP` or background-throttled.
    static let protectedBundleIDs: Set<String> = [
        "com.apple.finder",
        "com.apple.dock",
        "com.apple.SystemUIServer",
        "com.apple.WindowManager",
        "com.apple.loginwindow",
        "com.apple.controlcenter",
        "com.apple.notificationcenterui",
        "com.apple.SecurityAgent",
        "dev.aleramos.vorssaint-utils-intel",
        "dev.aleramos.vorssaint-utils-intel.dev",
    ]

    static let protectedProcessNames: Set<String> = [
        "kernel_task", "launchd", "WindowServer", "loginwindow", "Finder",
        "Dock", "SystemUIServer", "ControlCenter", "coreaudiod", "bluetoothd",
        "VorssaintUtilsIntel", "VorssaintUtilsIntelDeveloper",
    ]

    static func canSafelyFreeze(pid: Int32,
                                ownPID: Int32,
                                name: String,
                                bundleID: String?) -> Bool {
        guard pid > 1, pid != ownPID else { return false }
        if protectedProcessNames.contains(name) { return false }
        if let bundleID, protectedBundleIDs.contains(bundleID) { return false }
        return true
    }

    static func encodeFrozenJournal(_ records: [FrozenProcessRecord]) -> Data? {
        try? JSONEncoder().encode(records)
    }

    static func decodeFrozenJournal(from data: Data?) -> [FrozenProcessRecord] {
        guard let data, !data.isEmpty else { return [] }
        return (try? JSONDecoder().decode([FrozenProcessRecord].self, from: data)) ?? []
    }
}
