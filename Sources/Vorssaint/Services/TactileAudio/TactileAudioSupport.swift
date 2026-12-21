// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Carbon.HIToolbox
import CoreGraphics
import Darwin
import Foundation

/// Pure models, bundled studio switch metadata, physical row mapping, audio
/// trimming/normalization, 3D spatial key mapping, soundpack manifest
/// validation, contextual auto-mute evaluation and HUD formatting for Tactile
/// Audio. Zero audio hardware or AppKit dependencies.
enum TactileAudioSupport {
    static let sampleRate: Double = 48_000.0
    static let defaultCommunityCatalogURL =
        "https://raw.githubusercontent.com/aleramosdev/vorssaint-utils-intel/main/Resources/TactilePacks/catalog.json"

    // MARK: - Built-In Switch Profiles (14 Studio-Recorded Acoustic Profiles)

    enum SwitchCategory: String, CaseIterable, Codable, Identifiable, Sendable {
        case tactile
        case linear
        case clicky
        case vintage

        var id: String { rawValue }
    }

    enum BuiltInProfile: String, CaseIterable, Codable, Identifiable, Sendable {
        case holyPanda = "holy-panda"
        case alpaca = "alpaca"
        case cream = "cream"
        case inkBlack = "ink-black"
        case inkRed = "ink-red"
        case turquoise = "turquoise"
        case mxBlue = "mx-blue"
        case mxBrown = "mx-brown"
        case mxBlack = "mx-black"
        case boxNavy = "box-navy"
        case alpsBlue = "alps-blue"
        case bucklingSpring = "buckling-spring"
        case topre = "topre"
        case vintageTypewriter = "vintage-typewriter"

        var id: String { rawValue }

        var bundledFolderName: String { rawValue }

        var category: SwitchCategory {
            switch self {
            case .holyPanda, .mxBrown, .topre:
                return .tactile
            case .alpaca, .cream, .inkBlack, .inkRed, .turquoise, .mxBlack:
                return .linear
            case .mxBlue, .boxNavy:
                return .clicky
            case .bucklingSpring, .alpsBlue, .vintageTypewriter:
                return .vintage
            }
        }

        var displayName: String {
            switch self {
            case .holyPanda: return "Holy Panda"
            case .alpaca: return "Durock Alpaca"
            case .cream: return "NovelKeys Cream"
            case .inkBlack: return "Gateron Ink Black"
            case .inkRed: return "Gateron Ink Red"
            case .turquoise: return "Gateron Turquoise"
            case .mxBlue: return "Cherry MX Blue"
            case .mxBrown: return "Cherry MX Brown"
            case .mxBlack: return "Cherry MX Black"
            case .boxNavy: return "Kailh Box Navy"
            case .alpsBlue: return "Alps SKCM Blue"
            case .bucklingSpring: return "IBM Model M"
            case .topre: return "Topre Capacitive"
            case .vintageTypewriter: return "Vintage Typewriter"
            }
        }

        var subtitleTag: String {
            switch self {
            case .holyPanda: return "Deep Tactile"
            case .alpaca: return "Lubed Linear"
            case .cream: return "Creamy POM"
            case .inkBlack: return "Deep Linear"
            case .inkRed: return "Light Linear"
            case .turquoise: return "Crisp Linear"
            case .mxBlue: return "Clicky Jacket"
            case .mxBrown: return "Classic Tactile"
            case .mxBlack: return "Heavy Linear"
            case .boxNavy: return "Heavy Click-Bar"
            case .alpsBlue: return "1980s Clicky"
            case .bucklingSpring: return "Buckling Spring"
            case .topre: return "Electro-Capacitive"
            case .vintageTypewriter: return "Mechanical + Bell"
            }
        }

        /// Maps current and legacy profile identifiers cleanly so saved user
        /// preferences always resolve to an authentic built-in soundbank.
        static func resolved(_ raw: String?) -> BuiltInProfile {
            guard let raw else { return .holyPanda }
            if let exact = BuiltInProfile(rawValue: raw) { return exact }
            switch raw {
            case "linearDeep": return .alpaca
            case "creamyMarble": return .cream
            case "tactileCrisp": return .holyPanda
            case "clickyClassic": return .mxBlue
            case "electroCapacitive": return .topre
            case "studioLowProfile": return .turquoise
            case "retroTypewriter": return .vintageTypewriter
            case "silentDampened": return .inkBlack
            default: return .holyPanda
            }
        }
    }

    enum KeyGroup: String, CaseIterable, Codable, Hashable, Sendable {
        case alpha
        case space
        case enter
        case backspace
        case modifier
        case mouseLeft
        case mouseRight
        case mouseMiddle

        static func classify(keyCode: UInt16) -> KeyGroup {
            switch Int(keyCode) {
            case kVK_Space:
                return .space
            case kVK_Return, kVK_ANSI_KeypadEnter:
                return .enter
            case kVK_Delete, kVK_ForwardDelete:
                return .backspace
            case kVK_Command, kVK_RightCommand, kVK_Shift, kVK_RightShift,
                 kVK_Option, kVK_RightOption, kVK_Control, kVK_RightControl,
                 kVK_CapsLock, kVK_Function, kVK_Tab, kVK_Escape:
                return .modifier
            default:
                return .alpha
            }
        }

        var isSpecialKey: Bool {
            switch self {
            case .space, .enter, .backspace, .modifier: return true
            case .alpha, .mouseLeft, .mouseRight, .mouseMiddle: return false
            }
        }

        var isMouse: Bool {
            switch self {
            case .mouseLeft, .mouseRight, .mouseMiddle: return true
            default: return false
            }
        }
    }

    enum KeyPhase: String, CaseIterable, Codable, Hashable, Sendable {
        case down
        case up
    }

    enum MusicDuckMode: String, CaseIterable, Codable, Identifiable, Sendable {
        case off
        case duck50
        case mute

        var id: String { rawValue }

        static func sanitized(_ raw: String?) -> MusicDuckMode {
            MusicDuckMode(rawValue: raw ?? "") ?? .off
        }
    }

    enum HUDPosition: String, CaseIterable, Codable, Identifiable, Sendable {
        case bottomCenter
        case bottomLeft
        case bottomRight
        case topLeft
        case topRight

        var id: String { rawValue }

        static func sanitized(_ raw: String?) -> HUDPosition {
            HUDPosition(rawValue: raw ?? "") ?? .bottomCenter
        }
    }

    // MARK: - Physical Keyboard Row Mapping (R0..R4 for Real Multi-Row Acoustics)

    /// Maps a macOS hardware `CGKeyCode` to its physical row (`0` = Number/Fn
    /// row, `1` = QWERTY row, `2` = ASDF home row, `3` = ZXCV bottom row,
    /// `4` = Modifiers/Space row) so real per-row recordings match key acoustics.
    static func physicalRow(forKeyCode keyCode: UInt16) -> Int {
        switch Int(keyCode) {
        case kVK_Escape, kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6,
             kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12,
             kVK_ANSI_Grave, kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4,
             kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9,
             kVK_ANSI_0, kVK_ANSI_Minus, kVK_ANSI_Equal, kVK_Delete, kVK_ForwardDelete:
            return 0
        case kVK_Tab, kVK_ANSI_Q, kVK_ANSI_W, kVK_ANSI_E, kVK_ANSI_R, kVK_ANSI_T,
             kVK_ANSI_Y, kVK_ANSI_U, kVK_ANSI_I, kVK_ANSI_O, kVK_ANSI_P,
             kVK_ANSI_LeftBracket, kVK_ANSI_RightBracket, kVK_ANSI_Backslash,
             kVK_ANSI_Keypad7, kVK_ANSI_Keypad8, kVK_ANSI_Keypad9:
            return 1
        case kVK_CapsLock, kVK_ANSI_A, kVK_ANSI_S, kVK_ANSI_D, kVK_ANSI_F,
             kVK_ANSI_G, kVK_ANSI_H, kVK_ANSI_J, kVK_ANSI_K, kVK_ANSI_L,
             kVK_ANSI_Semicolon, kVK_ANSI_Quote, kVK_Return,
             kVK_ANSI_Keypad4, kVK_ANSI_Keypad5, kVK_ANSI_Keypad6:
            return 2
        case kVK_Shift, kVK_RightShift, kVK_ANSI_Z, kVK_ANSI_X, kVK_ANSI_C,
             kVK_ANSI_V, kVK_ANSI_B, kVK_ANSI_N, kVK_ANSI_M, kVK_ANSI_Comma,
             kVK_ANSI_Period, kVK_ANSI_Slash, kVK_UpArrow,
             kVK_ANSI_Keypad1, kVK_ANSI_Keypad2, kVK_ANSI_Keypad3:
            return 3
        default:
            return 4
        }
    }

    // MARK: - Finite Math & Index Helpers

    @inline(__always)
    static func clampedFinite(_ value: Float, min minValue: Float, max maxValue: Float, fallback: Float) -> Float {
        guard value.isFinite else { return fallback }
        return Swift.min(Swift.max(value, minValue), maxValue)
    }

    @inline(__always)
    static func clampedFinite(_ value: Double, min minValue: Double, max maxValue: Double, fallback: Double) -> Double {
        guard value.isFinite else { return fallback }
        return Swift.min(Swift.max(value, minValue), maxValue)
    }

    @inline(__always)
    static func variantIndex(seed: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return Int(UInt(bitPattern: seed) % UInt(count))
    }

    /// Determines whether a `flagsChanged` event represents a modifier key
    /// press (`.down`) or release (`.up`) using device-specific and generic
    /// `CGEventFlags` bit transitions.
    static func modifierPhase(keyCode: UInt16,
                              flagsRawValue: UInt64,
                              previousFlagsRawValue: UInt64) -> KeyPhase? {
        let genericBit: UInt64
        let deviceBit: UInt64
        switch Int(keyCode) {
        case kVK_Shift:
            genericBit = CGEventFlags.maskShift.rawValue
            deviceBit = 0x0000_0002
        case kVK_RightShift:
            genericBit = CGEventFlags.maskShift.rawValue
            deviceBit = 0x0000_0004
        case kVK_Control:
            genericBit = CGEventFlags.maskControl.rawValue
            deviceBit = 0x0000_0001
        case kVK_RightControl:
            genericBit = CGEventFlags.maskControl.rawValue
            deviceBit = 0x0000_2000
        case kVK_Option:
            genericBit = CGEventFlags.maskAlternate.rawValue
            deviceBit = 0x0000_0020
        case kVK_RightOption:
            genericBit = CGEventFlags.maskAlternate.rawValue
            deviceBit = 0x0000_0040
        case kVK_Command:
            genericBit = CGEventFlags.maskCommand.rawValue
            deviceBit = 0x0000_0008
        case kVK_RightCommand:
            genericBit = CGEventFlags.maskCommand.rawValue
            deviceBit = 0x0000_0010
        case kVK_Function:
            genericBit = CGEventFlags.maskSecondaryFn.rawValue
            deviceBit = 0
        case kVK_CapsLock:
            let nowOn = (flagsRawValue & CGEventFlags.maskAlphaShift.rawValue) != 0
            let wasOn = (previousFlagsRawValue & CGEventFlags.maskAlphaShift.rawValue) != 0
            return nowOn != wasOn ? .down : nil
        default:
            return nil
        }

        if deviceBit != 0 {
            let nowDev = (flagsRawValue & deviceBit) != 0
            let wasDev = (previousFlagsRawValue & deviceBit) != 0
            if nowDev != wasDev {
                return nowDev ? .down : .up
            }
        }
        let nowGen = (flagsRawValue & genericBit) != 0
        let wasGen = (previousFlagsRawValue & genericBit) != 0
        if nowGen != wasGen {
            return nowGen ? .down : .up
        }
        return nil
    }

    // MARK: - 3D Spatial Key Mapping & Constant-Power Panning

    /// Maps physical macOS `CGKeyCode`s across a realistic horizontal keyboard
    /// axis from `-1.0` (left edge) through `0.0` (center) to `+1.0` (right edge).
    static func horizontalPan(forKeyCode keyCode: UInt16) -> Float {
        switch Int(keyCode) {
        case kVK_Escape, kVK_ANSI_Grave, kVK_Tab, kVK_CapsLock, kVK_Shift, kVK_Control, kVK_Function:
            return -0.95
        case kVK_ISO_Section:
            return -0.85
        case kVK_F1, kVK_ANSI_1, kVK_ANSI_Q, kVK_ANSI_A, kVK_ANSI_Z, kVK_Option:
            return -0.78
        case kVK_F2:
            return -0.62
        case kVK_ANSI_2, kVK_ANSI_W, kVK_ANSI_S, kVK_ANSI_X:
            return -0.58
        case kVK_F3:
            return -0.46
        case kVK_ANSI_3, kVK_ANSI_E, kVK_ANSI_D, kVK_ANSI_C, kVK_Command:
            return -0.40
        case kVK_F4:
            return -0.30
        case kVK_JIS_Eisu:
            return -0.25
        case kVK_ANSI_4, kVK_ANSI_R, kVK_ANSI_F, kVK_ANSI_V:
            return -0.22
        case kVK_F5:
            return -0.14
        case kVK_ANSI_5, kVK_ANSI_T, kVK_ANSI_G, kVK_ANSI_B:
            return -0.06
        case kVK_Space:
            return 0.0
        case kVK_F6:
            return 0.02
        case kVK_ANSI_6, kVK_ANSI_Y, kVK_ANSI_H, kVK_ANSI_N:
            return 0.08
        case kVK_F7:
            return 0.18
        case kVK_JIS_Kana:
            return 0.25
        case kVK_ANSI_7, kVK_ANSI_U, kVK_ANSI_J, kVK_ANSI_M:
            return 0.26
        case kVK_F8:
            return 0.34
        case kVK_ANSI_8, kVK_ANSI_I, kVK_ANSI_K, kVK_ANSI_Comma, kVK_RightCommand:
            return 0.44
        case kVK_F9:
            return 0.50
        case kVK_ANSI_9, kVK_ANSI_O, kVK_ANSI_L, kVK_ANSI_Period, kVK_RightOption:
            return 0.62
        case kVK_F10:
            return 0.66
        case kVK_ANSI_0, kVK_ANSI_P, kVK_ANSI_Semicolon, kVK_ANSI_Slash:
            return 0.78
        case kVK_F11:
            return 0.80
        case kVK_JIS_Yen, kVK_JIS_Underscore, kVK_JIS_KeypadComma:
            return 0.85
        case kVK_F12:
            return 0.92
        case kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
             kVK_Home, kVK_End, kVK_PageUp, kVK_PageDown, kVK_Help,
             kVK_ANSI_Minus, kVK_ANSI_Equal, kVK_Delete, kVK_ForwardDelete,
             kVK_ANSI_LeftBracket, kVK_ANSI_RightBracket, kVK_ANSI_Backslash,
             kVK_ANSI_Quote, kVK_Return, kVK_RightShift, kVK_RightControl,
             kVK_LeftArrow, kVK_DownArrow, kVK_UpArrow, kVK_RightArrow,
             kVK_ANSI_Keypad0, kVK_ANSI_Keypad1, kVK_ANSI_Keypad2, kVK_ANSI_Keypad3,
             kVK_ANSI_Keypad4, kVK_ANSI_Keypad5, kVK_ANSI_Keypad6, kVK_ANSI_Keypad7,
             kVK_ANSI_Keypad8, kVK_ANSI_Keypad9, kVK_ANSI_KeypadEnter,
             kVK_ANSI_KeypadDecimal, kVK_ANSI_KeypadMultiply, kVK_ANSI_KeypadPlus,
             kVK_ANSI_KeypadClear, kVK_ANSI_KeypadDivide, kVK_ANSI_KeypadMinus,
             kVK_ANSI_KeypadEquals:
            return 0.94
        default:
            return 0.0
        }
    }

    struct ScreenSpan: Equatable, Sendable {
        let minX: Double
        let minY: Double
        let width: Double
        let height: Double

        var maxX: Double { minX + width }
        var maxY: Double { minY + height }
    }

    static func mouseHorizontalPan(cursorX: Double, screenMinX: Double, screenWidth: Double) -> Float {
        guard cursorX.isFinite, screenMinX.isFinite, screenWidth.isFinite, screenWidth > 1 else { return 0 }
        let normalized = ((cursorX - screenMinX) / screenWidth) * 2.0 - 1.0
        return Float(clampedFinite(normalized, min: -1.0, max: 1.0, fallback: 0.0)) * 0.65
    }

    static func mouseHorizontalPan(cursorX: Double, cursorY: Double, screens: [ScreenSpan]) -> Float {
        guard cursorX.isFinite, cursorY.isFinite, !screens.isEmpty else { return 0 }
        if let exact = screens.first(where: {
            $0.width > 1 && $0.height > 1
                && cursorX >= $0.minX && cursorX <= $0.maxX
                && cursorY >= $0.minY && cursorY <= $0.maxY
        }) {
            return mouseHorizontalPan(cursorX: cursorX, screenMinX: exact.minX, screenWidth: exact.width)
        }
        if let xMatch = screens.first(where: { $0.width > 1 && cursorX >= $0.minX && cursorX <= $0.maxX }) {
            return mouseHorizontalPan(cursorX: cursorX, screenMinX: xMatch.minX, screenWidth: xMatch.width)
        }
        if let nearest = screens.filter({ $0.width > 1 }).min(by: { a, b in
            let distA = abs(cursorX - (a.minX + a.width * 0.5))
            let distB = abs(cursorX - (b.minX + b.width * 0.5))
            return distA < distB
        }) {
            return mouseHorizontalPan(cursorX: cursorX, screenMinX: nearest.minX, screenWidth: nearest.width)
        }
        return 0
    }

    /// Constant-power stereo pan law (`cos/sin`) with width scaling (`0...1`)
    /// and subtle headphone crossfeed so sounds remain natural on earphones.
    static func stereoGains(pan: Float, spatialWidth: Float, crossfeed: Float = 0.14) -> (left: Float, right: Float) {
        let width = clampedFinite(spatialWidth, min: 0, max: 1, fallback: 0)
        let scaledPan = clampedFinite(pan, min: -1, max: 1, fallback: 0) * width
        let angle = (scaledPan + 1.0) * Float.pi * 0.25
        let rawL = cos(angle)
        let rawR = sin(angle)
        let cf = clampedFinite(crossfeed, min: 0, max: 0.35, fallback: 0.14)
        let left = rawL * (1.0 - cf) + rawR * cf
        let right = rawR * (1.0 - cf) + rawL * cf
        return (left, right)
    }

    // MARK: - Studio Audio Conditioning (Zero-Lag Silence Trim, Normalization & Layering)

    /// Removes MP3 encoder padding / leading silence so physical keystroke
    /// recordings trigger with < 2 ms perceived latency, applying a gentle
    /// 0.5 ms ramp to avoid DC clicks.
    static func trimLeadingSilence(_ samples: [Float],
                                   threshold: Float = 0.004,
                                   preRollFrames: Int = 32) -> [Float] {
        guard samples.count > 64 else { return samples }
        let safeThreshold = clampedFinite(threshold, min: 0.0001, max: 1.0, fallback: 0.004)
        let safePreRoll = max(0, preRollFrames)
        guard let firstAudible = samples.firstIndex(where: { $0.isFinite && abs($0) >= safeThreshold }) else {
            return samples
        }
        let start = max(0, firstAudible - safePreRoll)
        if start == 0 { return samples }
        var trimmed = Array(samples[start...])
        let fadeLen = min(24, trimmed.count)
        for i in 0..<fadeLen {
            let s = trimmed[i]
            trimmed[i] = s.isFinite ? s * (Float(i) / Float(max(1, fadeLen))) : 0
        }
        return trimmed
    }

    /// Normalizes a decoded switch sample cleanly to a studio target peak
    /// ceiling so every switch profile feels crisp, punchy and balanced.
    /// Unconditionally scrubs any non-finite (`NaN`/`inf`) samples to `0`.
    static func normalizePeak(_ samples: [Float], targetPeak: Float = 0.86) -> [Float] {
        guard !samples.isEmpty else { return samples }
        let safeTarget = clampedFinite(targetPeak, min: 0.01, max: 1.0, fallback: 0.86)
        var peak: Float = 0
        var hasNonFinite = false
        for s in samples {
            if s.isFinite {
                let a = abs(s)
                if a > peak { peak = a }
            } else {
                hasNonFinite = true
            }
        }
        guard peak > 0.001 else {
            return hasNonFinite ? samples.map { $0.isFinite ? $0 : 0 } : samples
        }
        let scale = min(4.0, safeTarget / peak)
        if abs(scale - 1.0) < 0.03 {
            return hasNonFinite ? samples.map { $0.isFinite ? $0 : 0 } : samples
        }
        return samples.map { $0.isFinite ? $0 * scale : 0 }
    }

    /// Mixes a delayed secondary sample (such as a mechanical typewriter
    /// carriage-return bell) onto a primary strike buffer with soft limiting.
    static func layerSamples(_ base: [Float],
                             overlay: [Float],
                             overlayDelayFrames: Int = 1200,
                             overlayGain: Float = 0.70) -> [Float] {
        let delay = max(0, overlayDelayFrames)
        let safeOverlayGain = clampedFinite(overlayGain, min: 0, max: 2.0, fallback: 0.70)
        let totalCount = max(base.count, delay + overlay.count)
        guard totalCount > 0 else { return [] }
        var out = [Float](repeating: 0, count: totalCount)
        for i in 0..<base.count {
            if base[i].isFinite {
                out[i] += base[i]
            }
        }
        for i in 0..<overlay.count {
            if overlay[i].isFinite {
                out[delay + i] += overlay[i] * safeOverlayGain
            }
        }
        return normalizePeak(out, targetPeak: 0.88)
    }

    // MARK: - Soft-Clipper / Peak Softening

    /// C1-continuous soft-knee peak limiter: linear for `|sample| <= 0.65`,
    /// smooth hyperbolic tangent compression asymptotically bounded at `±0.95`.
    @inline(__always)
    static func softClip(_ sample: Float) -> Float {
        if !sample.isFinite { return 0 }
        let a = abs(sample)
        if a <= 0.65 { return sample }
        return copysignf(0.65 + 0.30 * tanhf((a - 0.65) / 0.30), sample)
    }

    // MARK: - Contextual Auto-Mute State Machine

    enum PlaybackGainState: Equatable, Sendable {
        case muted
        case ducked(Float)
        case full

        var multiplier: Float {
            switch self {
            case .muted: return 0
            case .ducked(let factor): return factor
            case .full: return 1
            }
        }
    }

    static func evaluateAutoMute(
        enabled: Bool,
        autoMuteOnMic: Bool,
        microphoneInUse: Bool,
        musicMode: MusicDuckMode,
        musicPlaying: Bool,
        frontmostBundleID: String?,
        mutedAppBundleIDs: Set<String>,
        pauseInPasswords: Bool,
        secureInputActive: Bool
    ) -> PlaybackGainState {
        guard enabled else { return .muted }
        if pauseInPasswords && secureInputActive { return .muted }
        if autoMuteOnMic && microphoneInUse { return .muted }
        if let bundle = frontmostBundleID, !bundle.isEmpty, mutedAppBundleIDs.contains(bundle) {
            return .muted
        }
        if musicPlaying {
            switch musicMode {
            case .off: return .full
            case .duck50: return .ducked(0.45)
            case .mute: return .muted
            }
        }
        return .full
    }

    // MARK: - SampleBank Model & Offline Fallback Synthesizer

    struct SampleBank: Sendable {
        let id: String
        let displayName: String
        let isCustomPack: Bool
        let defaultGain: Float
        /// Group -> Phase -> Array of 48 kHz Float32 mono round-robin buffers.
        let groupBuffers: [KeyGroup: [KeyPhase: [[Float]]]]
        /// Optional per-CGKeyCode overrides from custom soundpacks.
        let keyOverrides: [UInt16: [KeyPhase: [[Float]]]]
        /// Physical keyboard row (0..4) real recordings for alpha downstrokes.
        let rowDownBuffers: [Int: [Float]]

        init(id: String,
             displayName: String,
             isCustomPack: Bool,
             defaultGain: Float,
             groupBuffers: [KeyGroup: [KeyPhase: [[Float]]]],
             keyOverrides: [UInt16: [KeyPhase: [[Float]]]],
             rowDownBuffers: [Int: [Float]] = [:]) {
            self.id = id
            self.displayName = displayName
            self.isCustomPack = isCustomPack
            self.defaultGain = defaultGain
            self.groupBuffers = groupBuffers
            self.keyOverrides = keyOverrides
            self.rowDownBuffers = rowDownBuffers
        }

        func buffer(for keyCode: UInt16?, group: KeyGroup, phase: KeyPhase, variationSeed: Int) -> [Float]? {
            if let keyCode, let custom = keyOverrides[keyCode]?[phase], !custom.isEmpty {
                return custom[TactileAudioSupport.variantIndex(seed: variationSeed, count: custom.count)]
            }
            if group == .alpha, phase == .down, let keyCode, !rowDownBuffers.isEmpty {
                let row = TactileAudioSupport.physicalRow(forKeyCode: keyCode)
                if let exactRow = rowDownBuffers[row] {
                    return exactRow
                }
            }
            if let buffers = groupBuffers[group]?[phase], !buffers.isEmpty {
                return buffers[TactileAudioSupport.variantIndex(seed: variationSeed, count: buffers.count)]
            }
            if let fallback = groupBuffers[.alpha]?[phase], !fallback.isEmpty {
                return fallback[TactileAudioSupport.variantIndex(seed: variationSeed, count: fallback.count)]
            }
            return nil
        }
    }

    private struct ProfileDSPParameters {
        let bodyFreqHz: Double
        let bodyDecaySec: Double
        let bodyGain: Double
        let transientFreqHz: Double
        let transientDecaySec: Double
        let transientGain: Double
        let clickFreqHz: Double
        let clickDelaySec: Double
        let clickGain: Double
        let noiseCutoff: Double
        let noiseDecaySec: Double
        let noiseGain: Double
        let upstrokeGainScale: Double
        let durationSec: Double
        let typewriterBellOnReturn: Bool
    }

    private static func dspParameters(for profile: BuiltInProfile) -> ProfileDSPParameters {
        switch profile {
        case .alpaca, .inkBlack, .mxBlack:
            return ProfileDSPParameters(
                bodyFreqHz: 175, bodyDecaySec: 0.028, bodyGain: 0.72,
                transientFreqHz: 620, transientDecaySec: 0.009, transientGain: 0.42,
                clickFreqHz: 1350, clickDelaySec: 0.001, clickGain: 0.08,
                noiseCutoff: 0.22, noiseDecaySec: 0.011, noiseGain: 0.34,
                upstrokeGainScale: 0.56, durationSec: 0.065, typewriterBellOnReturn: false
            )
        case .cream, .inkRed, .turquoise:
            return ProfileDSPParameters(
                bodyFreqHz: 245, bodyDecaySec: 0.023, bodyGain: 0.62,
                transientFreqHz: 940, transientDecaySec: 0.0085, transientGain: 0.50,
                clickFreqHz: 1850, clickDelaySec: 0.0012, clickGain: 0.16,
                noiseCutoff: 0.34, noiseDecaySec: 0.0095, noiseGain: 0.30,
                upstrokeGainScale: 0.60, durationSec: 0.058, typewriterBellOnReturn: false
            )
        case .holyPanda, .mxBrown:
            return ProfileDSPParameters(
                bodyFreqHz: 225, bodyDecaySec: 0.022, bodyGain: 0.58,
                transientFreqHz: 1180, transientDecaySec: 0.007, transientGain: 0.56,
                clickFreqHz: 2650, clickDelaySec: 0.0020, clickGain: 0.30,
                noiseCutoff: 0.44, noiseDecaySec: 0.008, noiseGain: 0.32,
                upstrokeGainScale: 0.58, durationSec: 0.056, typewriterBellOnReturn: false
            )
        case .mxBlue, .boxNavy, .alpsBlue, .bucklingSpring:
            return ProfileDSPParameters(
                bodyFreqHz: 270, bodyDecaySec: 0.019, bodyGain: 0.46,
                transientFreqHz: 1650, transientDecaySec: 0.006, transientGain: 0.54,
                clickFreqHz: 4200, clickDelaySec: 0.0018, clickGain: 0.68,
                noiseCutoff: 0.65, noiseDecaySec: 0.007, noiseGain: 0.38,
                upstrokeGainScale: 0.66, durationSec: 0.056, typewriterBellOnReturn: false
            )
        case .topre:
            return ProfileDSPParameters(
                bodyFreqHz: 150, bodyDecaySec: 0.030, bodyGain: 0.78,
                transientFreqHz: 480, transientDecaySec: 0.011, transientGain: 0.36,
                clickFreqHz: 920, clickDelaySec: 0.0008, clickGain: 0.12,
                noiseCutoff: 0.18, noiseDecaySec: 0.013, noiseGain: 0.28,
                upstrokeGainScale: 0.62, durationSec: 0.068, typewriterBellOnReturn: false
            )
        case .vintageTypewriter:
            return ProfileDSPParameters(
                bodyFreqHz: 210, bodyDecaySec: 0.026, bodyGain: 0.62,
                transientFreqHz: 1750, transientDecaySec: 0.009, transientGain: 0.62,
                clickFreqHz: 3550, clickDelaySec: 0.0025, clickGain: 0.54,
                noiseCutoff: 0.72, noiseDecaySec: 0.012, noiseGain: 0.46,
                upstrokeGainScale: 0.45, durationSec: 0.070, typewriterBellOnReturn: true
            )
        }
    }

    /// Fallback procedural synthesizer used ONLY if bundled studio sample files
    /// are unavailable in a headless test binary. Production runs always load
    /// real studio recordings from `Resources/TactileAudio/Packs/`.
    static func synthesizeBank(for profile: BuiltInProfile, variations: Int = 5) -> SampleBank {
        let base = dspParameters(for: profile)
        var groupBuffers: [KeyGroup: [KeyPhase: [[Float]]]] = [:]

        for (groupIdx, group) in KeyGroup.allCases.enumerated() {
            var phaseMap: [KeyPhase: [[Float]]] = [:]
            for (phaseIdx, phase) in KeyPhase.allCases.enumerated() {
                var variants: [[Float]] = []
                variants.reserveCapacity(variations)
                for v in 0..<max(1, variations) {
                    let seed = UInt64((profile.rawValue.hashValue & 0xFFFF) + 17)
                        &* 6364136223846793005
                        &+ UInt64(groupIdx * 97 + phaseIdx * 31 + v * 13 + 1)
                    variants.append(synthesizeSingle(
                        base: base,
                        group: group,
                        phase: phase,
                        variationIndex: v,
                        seed: seed
                    ))
                }
                phaseMap[phase] = variants
            }
            groupBuffers[group] = phaseMap
        }

        return SampleBank(
            id: profile.rawValue,
            displayName: profile.displayName,
            isCustomPack: false,
            defaultGain: 1.0,
            groupBuffers: groupBuffers,
            keyOverrides: [:]
        )
    }

    private static func synthesizeSingle(
        base: ProfileDSPParameters,
        group: KeyGroup,
        phase: KeyPhase,
        variationIndex: Int,
        seed: UInt64
    ) -> [Float] {
        let pitchScale: Double
        let decayScale: Double
        let gainScale: Double
        switch group {
        case .alpha:       pitchScale = 1.00; decayScale = 1.00; gainScale = 1.00
        case .space:       pitchScale = 0.72; decayScale = 1.35; gainScale = 1.15
        case .enter:       pitchScale = 0.80; decayScale = 1.25; gainScale = 1.10
        case .backspace:   pitchScale = 0.86; decayScale = 1.15; gainScale = 1.04
        case .modifier:    pitchScale = 0.90; decayScale = 1.10; gainScale = 0.95
        case .mouseLeft:   pitchScale = 2.15; decayScale = 0.35; gainScale = 0.78
        case .mouseRight:  pitchScale = 1.92; decayScale = 0.38; gainScale = 0.74
        case .mouseMiddle: pitchScale = 1.55; decayScale = 0.45; gainScale = 0.70
        }

        let isUp = (phase == .up)
        let phasePitch = isUp ? 1.32 : 1.0
        let phaseDecay = isUp ? 0.62 : 1.0
        let phaseGain = isUp ? base.upstrokeGainScale : 1.0
        let varOffset = Double(variationIndex - 2) * 0.014
        let microPitch = 1.0 + varOffset
        let includeBell = base.typewriterBellOnReturn && group == .enter && !isUp

        let duration = includeBell ? 0.24 : max(0.022, base.durationSec * decayScale * phaseDecay)
        let frameCount = max(64, Int(duration * sampleRate))
        var samples = [Float](repeating: 0, count: frameCount)

        let bodyF = base.bodyFreqHz * pitchScale * phasePitch * microPitch
        let bodyTau = max(0.002, base.bodyDecaySec * decayScale * phaseDecay)
        let transF = base.transientFreqHz * pitchScale * phasePitch * microPitch
        let transTau = max(0.001, base.transientDecaySec * decayScale * phaseDecay)
        let clickF = base.clickFreqHz * (group.isMouse ? 1.35 : 1.0) * phasePitch * microPitch
        let clickDelay = isUp ? 0.0005 : base.clickDelaySec
        let clickTau = max(0.0007, 0.0026 * (group.isMouse ? 0.55 : 1.0))
        let noiseTau = max(0.001, base.noiseDecaySec * decayScale * phaseDecay)

        var rng = seed == 0 ? 0x9E3779B97F4A7C15 : seed
        var lpState = 0.0
        let lpAlpha = min(max(base.noiseCutoff * (isUp ? 1.25 : 1.0), 0.05), 0.95)
        let twoPi = 2.0 * Double.pi

        var peak: Float = 0.0001
        for i in 0..<frameCount {
            let t = Double(i) / sampleRate
            rng ^= rng >> 12
            rng ^= rng << 25
            rng ^= rng >> 27
            let randUnit = Double((rng &* 0x2545F4914F6CDD1D) >> 11) / Double(1 << 53)
            let white = randUnit * 2.0 - 1.0
            lpState += lpAlpha * (white - lpState)

            let attack = min(1.0, t / 0.0004)
            let bodyInstantFreq = bodyF * (1.0 + 0.18 * exp(-t / 0.004))
            let body = sin(twoPi * bodyInstantFreq * t) * exp(-t / bodyTau) * base.bodyGain * (group.isMouse ? 0.35 : 1.0)
            let transient = sin(twoPi * transF * t) * exp(-t / transTau) * base.transientGain
            var click = 0.0
            if t >= clickDelay {
                let ct = t - clickDelay
                let clickAmp = group.isMouse ? max(base.clickGain, 0.55) : base.clickGain
                click = sin(twoPi * clickF * ct) * exp(-ct / clickTau) * clickAmp
            }
            let noise = lpState * exp(-t / noiseTau) * base.noiseGain
            var bell = 0.0
            if includeBell && t >= 0.012 {
                let bt = t - 0.012
                bell = (sin(twoPi * 2460.0 * bt) * 0.16 + sin(twoPi * 4935.0 * bt) * 0.08) * exp(-bt / 0.075)
            }
            let remaining = duration - t
            let tailFade = remaining < 0.004 ? max(0.0, remaining / 0.004) : 1.0

            let raw = (body + transient + click + noise + bell) * attack * tailFade * gainScale * phaseGain
            let val = Float(raw)
            samples[i] = val
            let mag = abs(val)
            if mag > peak { peak = mag }
        }

        let ceiling: Float = isUp ? 0.62 : 0.86
        if peak > ceiling {
            let norm = ceiling / peak
            for i in 0..<frameCount {
                samples[i] *= norm
            }
        }
        return samples
    }

    // MARK: - Custom SoundPack JSON Manifest & Security Validation

    struct GroupAudioFiles: Codable, Equatable, Sendable {
        var down: [String]?
        var up: [String]?
    }

    struct SoundPackManifest: Codable, Equatable, Sendable {
        var id: String
        var name: String
        var author: String?
        var version: String?
        var description: String?
        var defaultGain: Float?
        var groups: [String: GroupAudioFiles]
        var keySounds: [String: GroupAudioFiles]?
    }

    struct CommunityCatalogEntry: Codable, Equatable, Identifiable, Sendable {
        var id: String
        var name: String
        var author: String
        var description: String
        var downloadURL: String
        var sizeKB: Int?
    }

    struct CommunityCatalogManifest: Codable, Equatable, Sendable {
        var version: Int
        var packs: [CommunityCatalogEntry]
    }

    private static let allowedAudioExtensions: Set<String> = ["wav", "mp3", "m4a", "aiff", "aif", "caf"]

    /// Strictly validates soundpack IDs against `^[a-zA-Z0-9][a-zA-Z0-9._-]{0,63}$`
    /// while rejecting path-traversal sequences (`..`).
    static func isValidSoundPackID(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 64, !trimmed.contains("..") else {
            return false
        }
        let scalars = Array(trimmed.unicodeScalars)
        guard let first = scalars.first else { return false }
        let firstVal = first.value
        let firstOK = (firstVal >= 0x30 && firstVal <= 0x39)
            || (firstVal >= 0x41 && firstVal <= 0x5A)
            || (firstVal >= 0x61 && firstVal <= 0x7A)
        guard firstOK else { return false }
        for scalar in scalars.dropFirst() {
            let v = scalar.value
            let ok = (v >= 0x30 && v <= 0x39)
                || (v >= 0x41 && v <= 0x5A)
                || (v >= 0x61 && v <= 0x7A)
                || v == 0x2E || v == 0x5F || v == 0x2D // . _ -
            if !ok { return false }
        }
        return true
    }

    static func isSafeRelativeAudioPath(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.hasPrefix("/"),
              !trimmed.hasPrefix("~"),
              !trimmed.contains(".."),
              !trimmed.contains("\\"),
              !trimmed.contains("\0") else {
            return false
        }
        let components = trimmed.split(separator: "/", omittingEmptySubsequences: false)
        guard !components.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else {
            return false
        }
        let ext = (trimmed as NSString).pathExtension.lowercased()
        return allowedAudioExtensions.contains(ext)
    }

    static func parseSoundPackManifest(from data: Data) -> SoundPackManifest? {
        guard var manifest = try? JSONDecoder().decode(SoundPackManifest.self, from: data) else {
            return nil
        }
        let cleanID = manifest.id.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanName = manifest.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isValidSoundPackID(cleanID), !cleanName.isEmpty else {
            return nil
        }
        if let gain = manifest.defaultGain, !gain.isFinite {
            manifest.defaultGain = 1.0
        }
        var hasValidAudio = false
        for (_, groupFiles) in manifest.groups {
            for path in (groupFiles.down ?? []) + (groupFiles.up ?? []) {
                guard isSafeRelativeAudioPath(path) else { return nil }
                hasValidAudio = true
            }
        }
        if let keySounds = manifest.keySounds {
            for (_, files) in keySounds {
                for path in (files.down ?? []) + (files.up ?? []) {
                    guard isSafeRelativeAudioPath(path) else { return nil }
                    hasValidAudio = true
                }
            }
        }
        guard hasValidAudio else { return nil }
        manifest.id = cleanID
        manifest.name = cleanName
        return manifest
    }

    /// Parses standard open-source `config.json` multi-file soundpacks into a
    /// normalized `SoundPackManifest` so users can import community ZIP packs
    /// directly without manual conversion.
    static func parseOpenMultiFileConfigJSON(from data: Data, fallbackFolderName: String) -> SoundPackManifest? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let rawName = (obj["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = (rawName?.isEmpty == false) ? rawName! : fallbackFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }

        let rawID = (obj["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanID: String
        if let rawID, !rawID.isEmpty {
            guard isValidSoundPackID(rawID) else { return nil }
            cleanID = rawID
        } else {
            let derived = sanitizeDerivedPackID(fallbackFolderName)
            guard isValidSoundPackID(derived) else { return nil }
            cleanID = derived
        }

        // Support nested `sounds` map (`{ "key": { "down": [...], "up": [...] } }`)
        if let sounds = obj["sounds"] as? [String: Any] {
            var groups: [String: GroupAudioFiles] = [:]
            func extractList(_ dict: [String: Any], key: String) -> [String]? {
                if let arr = dict[key] as? [String] {
                    let safe = arr.filter { isSafeRelativeAudioPath($0) }
                    return safe.isEmpty ? nil : safe
                }
                if let one = dict[key] as? String, isSafeRelativeAudioPath(one) {
                    return [one]
                }
                return nil
            }
            for (k, v) in sounds {
                guard let entry = v as? [String: Any] else { continue }
                let down = extractList(entry, key: "down") ?? extractList(entry, key: "press")
                let up = extractList(entry, key: "up") ?? extractList(entry, key: "release")
                guard down != nil || up != nil else { continue }
                let mappedGroup: String
                switch k.lowercased() {
                case "space", "spacebar": mappedGroup = KeyGroup.space.rawValue
                case "enter", "return": mappedGroup = KeyGroup.enter.rawValue
                case "backspace", "delete": mappedGroup = KeyGroup.backspace.rawValue
                case "shift", "modifier", "modifiers", "tab", "caps": mappedGroup = KeyGroup.modifier.rawValue
                case "mouse_left", "left": mappedGroup = KeyGroup.mouseLeft.rawValue
                case "mouse_right", "right": mappedGroup = KeyGroup.mouseRight.rawValue
                default: mappedGroup = KeyGroup.alpha.rawValue
                }
                var existing = groups[mappedGroup] ?? GroupAudioFiles()
                if let down { existing.down = (existing.down ?? []) + down }
                if let up { existing.up = (existing.up ?? []) + up }
                groups[mappedGroup] = existing
            }
            if !groups.isEmpty {
                return SoundPackManifest(
                    id: cleanID,
                    name: name,
                    author: obj["author"] as? String,
                    version: nil,
                    description: nil,
                    defaultGain: 1.0,
                    groups: groups,
                    keySounds: nil
                )
            }
        }
        return nil
    }

    private static func sanitizeDerivedPackID(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var out = ""
        for scalar in trimmed.unicodeScalars {
            let v = scalar.value
            if (v >= 0x30 && v <= 0x39) || (v >= 0x61 && v <= 0x7A) || v == 0x5F || v == 0x2D {
                out.unicodeScalars.append(scalar)
            } else if v == 0x20 || v == 0x2E {
                if !out.isEmpty && !out.hasSuffix("-") {
                    out.append("-")
                }
            }
        }
        while out.hasPrefix("-") || out.hasPrefix("_") {
            out.removeFirst()
        }
        while out.hasSuffix("-") {
            out.removeLast()
        }
        return String(out.prefix(64))
    }

    /// Validates that a remote URL uses HTTPS and targets a public, non-loopback,
    /// non-private, non-link-local host (SSRF and downgrade protection).
    static func isSafeRemoteHTTPSURL(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed) else { return false }
        return isSafeRemoteHTTPSURL(url)
    }

    static func isSafeRemoteHTTPSURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              url.user == nil,
              url.password == nil,
              let rawHost = url.host,
              !rawHost.isEmpty else {
            return false
        }
        var host = rawHost.lowercased()
        if host.hasPrefix("[") && host.hasSuffix("]") {
            host = String(host.dropFirst().dropLast())
        }
        while host.hasSuffix(".") {
            host.removeLast()
        }
        guard !host.isEmpty else { return false }

        if host == "localhost"
            || host.hasSuffix(".localhost")
            || host.hasSuffix(".local")
            || host.hasSuffix(".internal")
            || host.hasSuffix(".home.arpa") {
            return false
        }

        // Reject single-label numeric/hex IPv4 obfuscations (e.g., 2130706433, 0x7f000001).
        if !host.contains(".") && !host.contains(":") {
            if host.allSatisfy({ $0.isNumber }) || host.hasPrefix("0x") {
                return false
            }
        }

        // Reject IPv4 literals in private/loopback/link-local/reserved ranges
        // (including dotted octal/hex forms by also rejecting any non-standard all-numeric dotted host).
        var ipv4 = in_addr()
        if inet_pton(AF_INET, host, &ipv4) == 1 {
            let addr = UInt32(bigEndian: ipv4.s_addr)
            return isPublicIPv4(addr)
        }

        // Reject IPv6 literals in loopback/link-local/unique-local/multicast/IPv4-mapped private ranges.
        var ipv6 = in6_addr()
        if inet_pton(AF_INET6, host, &ipv6) == 1 {
            return isPublicIPv6(ipv6)
        }

        // Reject dotted numeric forms that inet_pton rejected (e.g., 0177.0.0.1 or 127.1).
        let labels = host.split(separator: ".")
        if !labels.isEmpty && labels.allSatisfy({ label in
            let s = String(label)
            return s.allSatisfy({ $0.isNumber }) || (s.hasPrefix("0x") && s.dropFirst(2).allSatisfy(\.isHexDigit))
        }) {
            return false
        }

        return true
    }

    private static func isPublicIPv4(_ addr: UInt32) -> Bool {
        let a = (addr >> 24) & 0xFF
        let b = (addr >> 16) & 0xFF
        let c = (addr >> 8) & 0xFF
        if a == 0 { return false }                        // 0.0.0.0/8
        if a == 10 { return false }                       // 10.0.0.0/8 (RFC 1918)
        if a == 100 && (b & 0xC0) == 64 { return false }  // 100.64.0.0/10 (CGNAT)
        if a == 127 { return false }                      // 127.0.0.0/8 (loopback)
        if a == 169 && b == 254 { return false }          // 169.254.0.0/16 (link-local / metadata)
        if a == 172 && (b >= 16 && b <= 31) { return false } // 172.16.0.0/12 (RFC 1918)
        if a == 192 && b == 0 && (c == 0 || c == 2) { return false }
        if a == 192 && b == 168 { return false }          // 192.168.0.0/16 (RFC 1918)
        if a == 198 && (b == 18 || b == 19) { return false }
        if a >= 224 { return false }                      // multicast + reserved/broadcast
        return true
    }

    private static func isPublicIPv6(_ addr: in6_addr) -> Bool {
        var copy = addr
        let bytes: [UInt8] = withUnsafeBytes(of: &copy) { Array($0) }
        guard bytes.count == 16 else { return false }
        let allZero = bytes.allSatisfy { $0 == 0 }
        if allZero { return false } // ::
        if bytes[0..<15].allSatisfy({ $0 == 0 }) && bytes[15] == 1 { return false } // ::1
        if (bytes[0] & 0xFE) == 0xFC { return false } // fc00::/7 (unique local)
        if bytes[0] == 0xFE && (bytes[1] & 0xC0) == 0x80 { return false } // fe80::/10 (link-local)
        if bytes[0] == 0xFF { return false } // ff00::/8 (multicast)
        // IPv4-mapped IPv6 (::ffff:a.b.c.d)
        if bytes[0..<10].allSatisfy({ $0 == 0 }) && bytes[10] == 0xFF && bytes[11] == 0xFF {
            let v4 = (UInt32(bytes[12]) << 24)
                | (UInt32(bytes[13]) << 16)
                | (UInt32(bytes[14]) << 8)
                | UInt32(bytes[15])
            return isPublicIPv4(v4)
        }
        return true
    }

    /// Validates `/usr/bin/unzip -Zl` listing output before extracting an untrusted
    /// soundpack archive. Rejects path traversal (`..`), absolute/tilde paths,
    /// backslashes, symlinks/special devices, excessive entry counts, and zip bombs.
    static func validateZipListing(_ output: String,
                                   maxEntries: Int = 500,
                                   maxUncompressedBytes: UInt64 = 150 * 1024 * 1024) -> Bool {
        let lines = output.components(separatedBy: .newlines)
        var entryCount = 0
        var totalBytes: UInt64 = 0

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            if line.hasPrefix("Archive:") || line.hasPrefix("Zip file size:") { continue }
            if line == "Empty zipfile." { return false }
            if line.contains("bytes uncompressed") && (line.contains(" file,") || line.contains(" files,")) {
                continue
            }

            // Format from `unzip -Zl`:
            // <mode> <ver> <os> <uncompSize> <type> <compSize> <method> <date> <time> <path...>
            var idx = rawLine.startIndex
            var tokens: [Substring] = []
            tokens.reserveCapacity(9)
            while tokens.count < 9 && idx < rawLine.endIndex {
                while idx < rawLine.endIndex && rawLine[idx].isWhitespace {
                    idx = rawLine.index(after: idx)
                }
                guard idx < rawLine.endIndex else { break }
                let start = idx
                while idx < rawLine.endIndex && !rawLine[idx].isWhitespace {
                    idx = rawLine.index(after: idx)
                }
                tokens.append(rawLine[start..<idx])
            }
            guard tokens.count == 9 else { return false }
            while idx < rawLine.endIndex && rawLine[idx] == " " {
                idx = rawLine.index(after: idx)
            }
            let entryPath = String(rawLine[idx...])
            guard !entryPath.isEmpty else { return false }

            let mode = tokens[0]
            guard let firstModeChar = mode.first else { return false }
            // Only allow regular files ('-' or '?') and directories ('d'). Reject symlinks ('l') and special files.
            guard firstModeChar == "-" || firstModeChar == "?" || firstModeChar == "d" else {
                return false
            }

            guard let uncompressedSize = UInt64(tokens[3]) else { return false }
            let (nextTotal, overflow) = totalBytes.addingReportingOverflow(uncompressedSize)
            guard !overflow, nextTotal <= maxUncompressedBytes else { return false }
            totalBytes = nextTotal

            entryCount += 1
            guard entryCount <= maxEntries else { return false }

            guard !entryPath.hasPrefix("/"),
                  !entryPath.hasPrefix("~"),
                  !entryPath.contains("\\"),
                  !entryPath.contains("\0") else {
                return false
            }
            let components = entryPath.split(separator: "/")
            if components.contains("..") {
                return false
            }
        }

        return entryCount > 0
    }

    static func parseCommunityCatalog(from data: Data) -> [CommunityCatalogEntry] {
        guard let manifest = try? JSONDecoder().decode(CommunityCatalogManifest.self, from: data) else {
            return []
        }
        return manifest.packs.filter { entry in
            isValidSoundPackID(entry.id) && isSafeRemoteHTTPSURL(entry.downloadURL)
        }
    }

    // MARK: - Keystroke Overlay HUD Formatter

    struct HUDKeyBadge: Equatable, Sendable {
        let text: String
        let isShortcut: Bool
    }

    static func formatHUDBadge(keyCode: UInt16,
                               command: Bool,
                               option: Bool,
                               control: Bool,
                               shift: Bool,
                               shortcutsOnly: Bool) -> HUDKeyBadge? {
        let hasShortcutMod = command || option || control
        if shortcutsOnly && !hasShortcutMod {
            return nil
        }
        guard let keyLabel = keyGlyph(for: keyCode) else { return nil }
        var parts: [String] = []
        if control { parts.append("⌃") }
        if option { parts.append("⌥") }
        if shift { parts.append("⇧") }
        if command { parts.append("⌘") }
        parts.append(keyLabel)
        return HUDKeyBadge(text: parts.joined(separator: " "), isShortcut: hasShortcutMod)
    }

    static func keyGlyph(for keyCode: UInt16) -> String? {
        switch Int(keyCode) {
        case kVK_Space: return "Space"
        case kVK_Return, kVK_ANSI_KeypadEnter: return "⏎"
        case kVK_Delete: return "⌫"
        case kVK_ForwardDelete: return "⌦"
        case kVK_Tab: return "⇥"
        case kVK_Escape: return "Esc"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        case kVK_ANSI_A: return "A"
        case kVK_ANSI_B: return "B"
        case kVK_ANSI_C: return "C"
        case kVK_ANSI_D: return "D"
        case kVK_ANSI_E: return "E"
        case kVK_ANSI_F: return "F"
        case kVK_ANSI_G: return "G"
        case kVK_ANSI_H: return "H"
        case kVK_ANSI_I: return "I"
        case kVK_ANSI_J: return "J"
        case kVK_ANSI_K: return "K"
        case kVK_ANSI_L: return "L"
        case kVK_ANSI_M: return "M"
        case kVK_ANSI_N: return "N"
        case kVK_ANSI_O: return "O"
        case kVK_ANSI_P: return "P"
        case kVK_ANSI_Q: return "Q"
        case kVK_ANSI_R: return "R"
        case kVK_ANSI_S: return "S"
        case kVK_ANSI_T: return "T"
        case kVK_ANSI_U: return "U"
        case kVK_ANSI_V: return "V"
        case kVK_ANSI_W: return "W"
        case kVK_ANSI_X: return "X"
        case kVK_ANSI_Y: return "Y"
        case kVK_ANSI_Z: return "Z"
        case kVK_ANSI_0: return "0"
        case kVK_ANSI_1: return "1"
        case kVK_ANSI_2: return "2"
        case kVK_ANSI_3: return "3"
        case kVK_ANSI_4: return "4"
        case kVK_ANSI_5: return "5"
        case kVK_ANSI_6: return "6"
        case kVK_ANSI_7: return "7"
        case kVK_ANSI_8: return "8"
        case kVK_ANSI_9: return "9"
        case kVK_ANSI_Minus: return "-"
        case kVK_ANSI_Equal: return "="
        case kVK_ANSI_LeftBracket: return "["
        case kVK_ANSI_RightBracket: return "]"
        case kVK_ANSI_Backslash: return "\\"
        case kVK_ANSI_Semicolon: return ";"
        case kVK_ANSI_Quote: return "'"
        case kVK_ANSI_Comma: return ","
        case kVK_ANSI_Period: return "."
        case kVK_ANSI_Slash: return "/"
        case kVK_ANSI_Grave: return "`"
        case kVK_F1: return "F1"
        case kVK_F2: return "F2"
        case kVK_F3: return "F3"
        case kVK_F4: return "F4"
        case kVK_F5: return "F5"
        case kVK_F6: return "F6"
        case kVK_F7: return "F7"
        case kVK_F8: return "F8"
        case kVK_F9: return "F9"
        case kVK_F10: return "F10"
        case kVK_F11: return "F11"
        case kVK_F12: return "F12"
        case kVK_F13: return "F13"
        case kVK_F14: return "F14"
        case kVK_F15: return "F15"
        case kVK_F16: return "F16"
        case kVK_F17: return "F17"
        case kVK_F18: return "F18"
        case kVK_F19: return "F19"
        case kVK_F20: return "F20"
        case kVK_Home: return "Home"
        case kVK_End: return "End"
        case kVK_PageUp: return "PgUp"
        case kVK_PageDown: return "PgDn"
        case kVK_Help: return "Help"
        case kVK_ANSI_Keypad0: return "0"
        case kVK_ANSI_Keypad1: return "1"
        case kVK_ANSI_Keypad2: return "2"
        case kVK_ANSI_Keypad3: return "3"
        case kVK_ANSI_Keypad4: return "4"
        case kVK_ANSI_Keypad5: return "5"
        case kVK_ANSI_Keypad6: return "6"
        case kVK_ANSI_Keypad7: return "7"
        case kVK_ANSI_Keypad8: return "8"
        case kVK_ANSI_Keypad9: return "9"
        case kVK_ANSI_KeypadDecimal: return "."
        case kVK_ANSI_KeypadMultiply: return "*"
        case kVK_ANSI_KeypadPlus: return "+"
        case kVK_ANSI_KeypadClear: return "⌧"
        case kVK_ANSI_KeypadDivide: return "/"
        case kVK_ANSI_KeypadMinus: return "-"
        case kVK_ANSI_KeypadEquals: return "="
        case kVK_ISO_Section: return "§"
        case kVK_JIS_Yen: return "¥"
        case kVK_JIS_Underscore: return "_"
        case kVK_JIS_KeypadComma: return ","
        case kVK_JIS_Eisu: return "英数"
        case kVK_JIS_Kana: return "かな"
        default: return nil
        }
    }
}
