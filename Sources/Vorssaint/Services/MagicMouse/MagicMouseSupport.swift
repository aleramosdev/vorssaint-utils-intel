// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Carbon.HIToolbox
import Foundation

/// Pure models, Magic Mouse Multi-Touch gesture recognizer, Edge/Palm guard,
/// mouse acceleration curve math, per-device VID/PID profiles and side-button
/// click-and-drag window gesture tracker. Zero AppKit/IOKit calls so every
/// rule is covered directly by unit tests.
enum MagicMouseSupport {
    // MARK: - Pointer Device Classification (VID/PID)

    enum PointerKind: String, Codable, Equatable, Sendable {
        case magicMouse
        case magicTrackpad
        case builtInTrackpad
        case externalMouse
    }

    struct DetectedPointerDevice: Identifiable, Equatable, Hashable, Codable, Sendable {
        let vendorID: Int
        let productID: Int
        let productName: String
        let kind: PointerKind
        let isBuiltIn: Bool

        var id: String { "\(vendorID):\(productID)" }

        var hexIDLabel: String {
            String(format: "0x%04X:0x%04X", vendorID, productID)
        }

        static func classify(vendorID: Int, productID: Int, productName: String, isBuiltIn: Bool) -> PointerKind {
            let lower = productName.lowercased()
            let isAppleVendor = vendorID == 0x05AC || vendorID == 0x004C
            let magicMouseProductIDs: Set<Int> = [0x030D, 0x0269, 0x0323]
            let magicTrackpadProductIDs: Set<Int> = [0x030E, 0x0265, 0x0324]

            if (isAppleVendor && magicMouseProductIDs.contains(productID)) || lower.contains("magic mouse") {
                return .magicMouse
            }
            if (isAppleVendor && magicTrackpadProductIDs.contains(productID)) || lower.contains("magic trackpad") {
                return .magicTrackpad
            }
            if isBuiltIn || lower.contains("internal trackpad") || lower.contains("apple internal") {
                return .builtInTrackpad
            }
            return .externalMouse
        }
    }

    // MARK: - Magic Mouse Multi-Touch Gestures & Actions

    enum GestureKind: String, CaseIterable, Codable, Identifiable, Hashable, Sendable {
        case threeFingerTap
        case tipTapLeft
        case tipTapRight
        case twoFingerSwipeUp
        case twoFingerSwipeDown
        case threeFingerSwipeLeft
        case threeFingerSwipeRight

        var id: String { rawValue }
    }

    enum GestureAction: String, CaseIterable, Codable, Identifiable, Hashable, Sendable {
        case none
        case middleClick
        case previousTab
        case nextTab
        case navigateBack
        case navigateForward
        case missionControl
        case appExpose
        case spaceLeft
        case spaceRight
        case mediaPlayPause
        case volumeUp
        case volumeDown

        var id: String { rawValue }
    }

    struct TouchPoint: Equatable, Sendable {
        let x: Float // normalized 0...1 (left -> right)
        let y: Float // normalized 0...1 (bottom -> top)
    }

    /// Pure state machine recognizing Magic Mouse Multi-Touch gestures with
    /// configurable edge rejection (`edgeGuardMargin`) and anti-double-fire cooldown.
    struct GestureRecognizer: Equatable, Sendable {
        private var singleFingerSince: TimeInterval?
        private var singleFingerX: Float = 0.5
        private var tipTapCandidate: GestureKind?
        private var tipTapStartedAt: TimeInterval = 0

        private var threeFingerStartedAt: TimeInterval?
        private var threeFingerStartCenter: TouchPoint?
        private var threeFingerMovedTooFar = false

        private var swipeAnchorFingers: Int = 0
        private var swipeStartCenter: TouchPoint?
        private var lastGestureFiredAt: TimeInterval = -10

        var edgeGuardMargin: Float = 0.12
        private let gestureCooldown: TimeInterval = 0.32

        /// Returns true if all current touches sit exclusively in the left/right
        /// edge palm-guard zones (used to block phantom horizontal scroll).
        func isTouchInEdgeGuardOnly(points: [TouchPoint]) -> Bool {
            guard edgeGuardMargin > 0.005, !points.isEmpty else { return false }
            let leftEdge = edgeGuardMargin
            let rightEdge = 1.0 - edgeGuardMargin
            return points.allSatisfy { $0.x <= leftEdge || $0.x >= rightEdge }
        }

        mutating func processFrame(points rawPoints: [TouchPoint], now: TimeInterval) -> GestureKind? {
            // Filter out resting edge touches if palm guard is active and at least
            // one active touch sits inside the usable surface.
            let points: [TouchPoint]
            if edgeGuardMargin > 0.005 {
                let inner = rawPoints.filter { $0.x > edgeGuardMargin && $0.x < (1.0 - edgeGuardMargin) }
                points = inner.isEmpty ? rawPoints : inner
            } else {
                points = rawPoints
            }

            let count = points.count
            let center: TouchPoint? = count > 0 ? TouchPoint(
                x: points.reduce(0) { $0 + $1.x } / Float(count),
                y: points.reduce(0) { $0 + $1.y } / Float(count)
            ) : nil

            // 1. Complete a pending 3-finger tap when all fingers lift.
            if count == 0 {
                var fired: GestureKind?
                if let start = threeFingerStartedAt,
                   !threeFingerMovedTooFar,
                   (now - start) <= 0.28,
                   (now - lastGestureFiredAt) >= gestureCooldown {
                    fired = .threeFingerTap
                    lastGestureFiredAt = now
                }
                resetAll()
                return fired
            }

            // 2. TipTap detection: 1 finger resting (>= 0.08s), 2nd finger taps
            //    left or right and lifts while 1st stays down.
            if count == 1, let p = points.first {
                if let candidate = tipTapCandidate {
                    let elapsed = now - tipTapStartedAt
                    tipTapCandidate = nil
                    if elapsed >= 0.01, elapsed <= 0.26, (now - lastGestureFiredAt) >= gestureCooldown {
                        lastGestureFiredAt = now
                        singleFingerSince = now
                        singleFingerX = p.x
                        swipeAnchorFingers = 0
                        swipeStartCenter = nil
                        return candidate
                    }
                }
                if singleFingerSince == nil {
                    singleFingerSince = now
                    singleFingerX = p.x
                } else {
                    // Track resting finger drift gently
                    singleFingerX = singleFingerX * 0.8 + p.x * 0.2
                }
                threeFingerStartedAt = nil
                threeFingerStartCenter = nil
                swipeAnchorFingers = 0
                swipeStartCenter = nil
                return nil
            }

            if count == 2, let center {
                // Check if transitioning from a resting single finger into a TipTap
                if let restSince = singleFingerSince,
                   (now - restSince) >= 0.08,
                   tipTapCandidate == nil {
                    let sortedX = points.map(\.x).sorted()
                    let leftDelta = abs(sortedX[0] - singleFingerX)
                    let rightDelta = abs(sortedX[1] - singleFingerX)
                    if leftDelta > rightDelta && (singleFingerX - sortedX[0]) >= 0.08 {
                        tipTapCandidate = .tipTapLeft
                        tipTapStartedAt = now
                    } else if rightDelta > leftDelta && (sortedX[1] - singleFingerX) >= 0.08 {
                        tipTapCandidate = .tipTapRight
                        tipTapStartedAt = now
                    }
                }
                // Also track 2-finger vertical swipe
                if swipeAnchorFingers != 2 {
                    swipeAnchorFingers = 2
                    swipeStartCenter = center
                } else if let start = swipeStartCenter, (now - lastGestureFiredAt) >= gestureCooldown {
                    let dy = center.y - start.y
                    let dx = abs(center.x - start.x)
                    if abs(dy) >= 0.25 && abs(dy) > dx * 1.4 {
                        tipTapCandidate = nil
                        singleFingerSince = nil
                        swipeStartCenter = center
                        lastGestureFiredAt = now
                        return dy > 0 ? .twoFingerSwipeUp : .twoFingerSwipeDown
                    }
                }
                threeFingerStartedAt = nil
                threeFingerStartCenter = nil
                return nil
            }

            // 3. Three-finger tap & horizontal swipe
            if count == 3, let center {
                singleFingerSince = nil
                tipTapCandidate = nil
                if threeFingerStartedAt == nil {
                    threeFingerStartedAt = now
                    threeFingerStartCenter = center
                    threeFingerMovedTooFar = false
                } else if let start = threeFingerStartCenter {
                    let dist = hypot(center.x - start.x, center.y - start.y)
                    if dist > 0.08 {
                        threeFingerMovedTooFar = true
                    }
                }

                if swipeAnchorFingers != 3 {
                    swipeAnchorFingers = 3
                    swipeStartCenter = center
                } else if let start = swipeStartCenter, (now - lastGestureFiredAt) >= gestureCooldown {
                    let dx = center.x - start.x
                    let dy = abs(center.y - start.y)
                    if abs(dx) >= 0.24 && abs(dx) > dy * 1.4 {
                        threeFingerMovedTooFar = true
                        swipeStartCenter = center
                        lastGestureFiredAt = now
                        return dx < 0 ? .threeFingerSwipeLeft : .threeFingerSwipeRight
                    }
                }
                return nil
            }

            // 4+ fingers cancels Magic Mouse 2/3-finger gestures cleanly
            threeFingerMovedTooFar = true
            tipTapCandidate = nil
            return nil
        }

        mutating func resetAll() {
            singleFingerSince = nil
            tipTapCandidate = nil
            threeFingerStartedAt = nil
            threeFingerStartCenter = nil
            threeFingerMovedTooFar = false
            swipeAnchorFingers = 0
            swipeStartCenter = nil
        }
    }

    // MARK: - Acceleration Curve Presets & Per-Device Profiles

    enum MouseCurvePreset: String, CaseIterable, Codable, Identifiable, Sendable {
        case macClassic
        case linearGamer
        case windowsLike
        case precision

        var id: String { rawValue }

        /// Evaluates a normalized curve gain `0...1` -> `0...1.6` for both live
        /// SwiftUI chart rendering and real-time pointer delta scaling.
        func gain(forNormalizedSpeed speed: Double) -> Double {
            let s = min(max(speed.isFinite ? speed : 0, 0), 1)
            switch self {
            case .linearGamer:
                return 1.0
            case .macClassic:
                return 0.72 + 0.68 * pow(s, 1.35)
            case .windowsLike:
                return 0.80 + 0.55 * (1.0 - exp(-2.8 * s))
            case .precision:
                return 0.55 + 0.85 * pow(s, 1.8)
            }
        }
    }

    /// Transforms raw pointer movement delta using the selected acceleration
    /// preset and sensitivity multiplier (`0.25...3.0`).
    static func transformDelta(dx: Double,
                               dy: Double,
                               preset: MouseCurvePreset,
                               sensitivity: Double) -> (dx: Double, dy: Double) {
        guard dx.isFinite, dy.isFinite else { return (0, 0) }
        let sens = min(max(sensitivity.isFinite ? sensitivity : 1.0, 0.25), 3.0)
        let mag = hypot(dx, dy)
        guard mag > 0 else { return (0, 0) }
        let normalizedSpeed = min(mag / 30.0, 1.0)
        let multiplier = preset.gain(forNormalizedSpeed: normalizedSpeed) * sens
        return (dx * multiplier, dy * multiplier)
    }

    struct MouseDeviceProfile: Identifiable, Equatable, Codable, Sendable {
        var id: String // "vid:pid" or "default"
        var deviceName: String
        var curvePreset: MouseCurvePreset
        var sensitivity: Double
        var customCurveEnabled: Bool

        init(id: String,
             deviceName: String,
             curvePreset: MouseCurvePreset = .linearGamer,
             sensitivity: Double = 1.0,
             customCurveEnabled: Bool = false) {
            self.id = id
            self.deviceName = deviceName
            self.curvePreset = curvePreset
            self.sensitivity = min(max(sensitivity, 0.25), 3.0)
            self.customCurveEnabled = customCurveEnabled
        }
    }

    // MARK: - Side-Button Click-and-Drag Window Gestures

    enum DragDirection: String, CaseIterable, Codable, Identifiable, Sendable {
        case up, down, left, right
        var id: String { rawValue }
    }

    enum DragWindowAction: String, CaseIterable, Codable, Identifiable, Sendable {
        case none
        case maximizeWindow
        case centerWindow
        case leftHalfWindow
        case rightHalfWindow
        case missionControl
        case spaceLeft
        case spaceRight

        var id: String { rawValue }
    }

    struct DragGestureConfig: Equatable, Codable, Sendable {
        var enabled: Bool = false
        /// CoreGraphics mouse button number (3 = Back side button, 4 = Forward side button, 2 = Middle).
        var buttonNumber: Int64 = 3
        var thresholdPoints: Double = 56
        var upAction: DragWindowAction = .maximizeWindow
        var downAction: DragWindowAction = .centerWindow
        var leftAction: DragWindowAction = .leftHalfWindow
        var rightAction: DragWindowAction = .rightHalfWindow

        func action(for direction: DragDirection) -> DragWindowAction {
            switch direction {
            case .up: return upAction
            case .down: return downAction
            case .left: return leftAction
            case .right: return rightAction
            }
        }
    }

    /// Pure tracker that detects whether holding the configured mouse button
    /// produced a directional drag beyond `thresholdPoints` (triggering a
    /// gesture) or was just a plain click (letting the click pass through).
    struct DragGestureTracker: Equatable, Sendable {
        private(set) var isTracking = false
        private var startX: Double = 0
        private var startY: Double = 0
        private(set) var triggeredDirection: DragDirection?

        mutating func begin(x: Double, y: Double) {
            isTracking = true
            startX = x
            startY = y
            triggeredDirection = nil
        }

        mutating func update(x: Double, y: Double, threshold: Double) -> DragDirection? {
            guard isTracking, triggeredDirection == nil else { return nil }
            let dx = x - startX
            let dy = y - startY
            let minDist = max(24, threshold)
            guard hypot(dx, dy) >= minDist else { return nil }
            let dir: DragDirection
            if abs(dx) >= abs(dy) {
                dir = dx < 0 ? .left : .right
            } else {
                // CoreGraphics screen Y increases downward (top = 0)
                dir = dy < 0 ? .up : .down
            }
            triggeredDirection = dir
            return dir
        }

        mutating func finish() -> DragDirection? {
            let result = triggeredDirection
            isTracking = false
            triggeredDirection = nil
            return result
        }
    }

    // MARK: - Persisted State

    struct PersistedState: Codable, Equatable, Sendable {
        var magicMouseEnabled: Bool = false
        var edgeGuardEnabled: Bool = true
        var edgeGuardMarginPercent: Int = 12 // 0...22%
        var gestureActions: [GestureKind: GestureAction] = [
            .threeFingerTap: .middleClick,
            .tipTapLeft: .previousTab,
            .tipTapRight: .nextTab,
            .twoFingerSwipeUp: .missionControl,
            .twoFingerSwipeDown: .appExpose,
            .threeFingerSwipeLeft: .spaceLeft,
            .threeFingerSwipeRight: .spaceRight,
        ]
        var customCurveEnabled: Bool = false
        var activeCurvePreset: MouseCurvePreset = .linearGamer
        var sensitivity: Double = 1.0
        var deviceProfiles: [MouseDeviceProfile] = []
        var dragGestures: DragGestureConfig = DragGestureConfig()

        func action(for gesture: GestureKind) -> GestureAction {
            gestureActions[gesture] ?? .none
        }
    }

    static func encodeState(_ state: PersistedState) -> Data? {
        try? JSONEncoder().encode(state)
    }

    static func decodeState(from data: Data?) -> PersistedState {
        guard let data, !data.isEmpty else { return PersistedState() }
        return (try? JSONDecoder().decode(PersistedState.self, from: data)) ?? PersistedState()
    }
}
