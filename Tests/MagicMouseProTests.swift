// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum MagicMouseProTests {
    static func run(_ suite: TestSuite) {
        // 1. Pointer device VID/PID classification
        suite.expect(MagicMouseSupport.DetectedPointerDevice.classify(
            vendorID: 0x05AC, productID: 0x0269, productName: "Apple Mouse", isBuiltIn: false
        ) == .magicMouse, "Apple VID 0x05AC + PID 0x0269 classifies as Magic Mouse 2")
        suite.expect(MagicMouseSupport.DetectedPointerDevice.classify(
            vendorID: 0x004C, productID: 0x0323, productName: "Magic Mouse", isBuiltIn: false
        ) == .magicMouse, "Apple Bluetooth VID 0x004C + PID 0x0323 classifies as Magic Mouse USB-C")
        suite.expect(MagicMouseSupport.DetectedPointerDevice.classify(
            vendorID: 0x046D, productID: 0xB034, productName: "MX Master 3S", isBuiltIn: false
        ) == .externalMouse, "Logitech MX Master 3S classifies as externalMouse")
        suite.expect(MagicMouseSupport.DetectedPointerDevice.classify(
            vendorID: 0x05AC, productID: 0x0340, productName: "Apple Internal Trackpad", isBuiltIn: true
        ) == .builtInTrackpad, "Built-in trackpad classifies as builtInTrackpad")

        // 2. Edge / Palm Guard detection
        var rec = MagicMouseSupport.GestureRecognizer()
        rec.edgeGuardMargin = 0.14
        suite.expect(rec.isTouchInEdgeGuardOnly(points: [.init(x: 0.05, y: 0.5)]),
                     "Single finger on far left edge triggers Edge Guard")
        suite.expect(rec.isTouchInEdgeGuardOnly(points: [.init(x: 0.94, y: 0.5)]),
                     "Single finger on far right edge triggers Edge Guard")
        suite.expect(!rec.isTouchInEdgeGuardOnly(points: [.init(x: 0.5, y: 0.5)]),
                     "Center finger is outside Edge Guard dead zone")

        // 3. 3-Finger Tap recognition (and movement rejection)
        let threeCenter: [MagicMouseSupport.TouchPoint] = [
            .init(x: 0.35, y: 0.5), .init(x: 0.50, y: 0.5), .init(x: 0.65, y: 0.5),
        ]
        suite.expect(rec.processFrame(points: threeCenter, now: 1.0) == nil,
                     "3-finger touch down arms tap without firing immediately")
        suite.expect(rec.processFrame(points: [], now: 1.12) == .threeFingerTap,
                     "3-finger release within 280ms fires threeFingerTap")

        // 4. TipTap Left & Right
        let restFinger: [MagicMouseSupport.TouchPoint] = [.init(x: 0.55, y: 0.5)]
        _ = rec.processFrame(points: restFinger, now: 2.0)
        _ = rec.processFrame(points: restFinger, now: 2.12) // resting >= 80ms
        _ = rec.processFrame(points: [.init(x: 0.30, y: 0.5), .init(x: 0.55, y: 0.5)], now: 2.15)
        suite.expect(rec.processFrame(points: restFinger, now: 2.22) == .tipTapLeft,
                     "Resting finger + quick left tap fires tipTapLeft")

        _ = rec.processFrame(points: restFinger, now: 3.0)
        _ = rec.processFrame(points: restFinger, now: 3.12)
        _ = rec.processFrame(points: [.init(x: 0.55, y: 0.5), .init(x: 0.80, y: 0.5)], now: 3.15)
        suite.expect(rec.processFrame(points: restFinger, now: 3.22) == .tipTapRight,
                     "Resting finger + quick right tap fires tipTapRight")

        // 5. 2-Finger vertical swipe & 3-Finger horizontal swipe
        _ = rec.processFrame(points: [], now: 4.0)
        _ = rec.processFrame(points: [.init(x: 0.4, y: 0.3), .init(x: 0.6, y: 0.3)], now: 4.1)
        suite.expect(rec.processFrame(points: [.init(x: 0.4, y: 0.65), .init(x: 0.6, y: 0.65)], now: 4.2) == .twoFingerSwipeUp,
                     "2-finger upward swipe fires twoFingerSwipeUp")

        _ = rec.processFrame(points: [], now: 5.0)
        _ = rec.processFrame(points: [.init(x: 0.55, y: 0.5), .init(x: 0.65, y: 0.5), .init(x: 0.75, y: 0.5)], now: 5.1)
        suite.expect(rec.processFrame(points: [.init(x: 0.25, y: 0.5), .init(x: 0.35, y: 0.5), .init(x: 0.45, y: 0.5)], now: 5.2) == .threeFingerSwipeLeft,
                     "3-finger leftward swipe fires threeFingerSwipeLeft")

        // 6. Acceleration Curve presets & transformDelta math
        let linear = MagicMouseSupport.transformDelta(dx: 10, dy: -5, preset: .linearGamer, sensitivity: 1.5)
        suite.expect(abs(linear.dx - 15.0) < 0.001 && abs(linear.dy + 7.5) < 0.001,
                     "Linear Gamer curve scales delta uniformly by exact sensitivity")
        let slowPrecision = MagicMouseSupport.MouseCurvePreset.precision.gain(forNormalizedSpeed: 0.05)
        let fastPrecision = MagicMouseSupport.MouseCurvePreset.precision.gain(forNormalizedSpeed: 0.95)
        suite.expect(slowPrecision < 0.7 && fastPrecision > 1.2,
                     "Precision curve slows fine movements while accelerating fast flicks")
        let nanGuard = MagicMouseSupport.transformDelta(dx: .nan, dy: 4, preset: .macClassic, sensitivity: 1.0)
        suite.expect(nanGuard.dx == 0 && nanGuard.dy == 0,
                     "transformDelta rejects NaN deltas safely")

        // 7. Side-Button Click-and-Drag Window Gesture Tracker
        var tracker = MagicMouseSupport.DragGestureTracker()
        tracker.begin(x: 200, y: 200)
        suite.expect(tracker.update(x: 215, y: 205, threshold: 56) == nil,
                     "Small jitter below threshold does not fire drag gesture")
        suite.expect(tracker.update(x: 205, y: 120, threshold: 56) == .up,
                     "Upward drag (decreasing CG Y) past threshold fires .up")
        suite.expect(tracker.update(x: 205, y: 60, threshold: 56) == nil,
                     "Same drag never fires twice before button release")
        suite.expect(tracker.finish() == .up && !tracker.isTracking,
                     "finish() reports triggered direction and resets tracker")

        // Plain click without dragging returns nil on finish so click passes through
        tracker.begin(x: 100, y: 100)
        _ = tracker.update(x: 104, y: 103, threshold: 56)
        suite.expect(tracker.finish() == nil,
                     "Plain button click below drag threshold passes through cleanly")

        // 8. PersistedState JSON roundtrip
        var st = MagicMouseSupport.PersistedState()
        st.magicMouseEnabled = true
        st.edgeGuardMarginPercent = 16
        st.customCurveEnabled = true
        st.activeCurvePreset = .precision
        st.sensitivity = 1.35
        st.dragGestures.enabled = true
        st.dragGestures.buttonNumber = 4
        let decoded = MagicMouseSupport.decodeState(from: MagicMouseSupport.encodeState(st))
        suite.expect(decoded == st, "MagicMouseSupport PersistedState JSON roundtrip matches exactly")

        // 9. All 15 languages cover MagicMouseStrings cleanly without em-dashes
        for lang in AppLanguage.allCases {
            let s = FeatureStrings.magicMouse(lang)
            let fields = [
                s.tabGeneral, s.tabMagicPro, s.detectedDevicesTitle,
                s.magicMouseSection, s.magicMouseToggle, s.edgeGuardToggle,
                s.gestureThreeFingerTap, s.gestureTipTapLeft, s.gestureTipTapRight,
                s.curveSection, s.curveToggle, s.presetLinearGamer,
                s.presetWindowsLike, s.presetMacClassic, s.presetPrecision,
                s.dragSection, s.dragToggle, s.activeBadge,
            ]
            suite.expect(fields.allSatisfy { !$0.isEmpty && !$0.contains("\u{2014}") },
                         "MagicMouseStrings populated cleanly for \(lang.rawValue)")
        }
    }
}
