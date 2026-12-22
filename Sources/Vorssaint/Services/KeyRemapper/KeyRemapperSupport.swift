// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Carbon.HIToolbox
import Foundation

/// Pure models, HID usage tables, Windows-keyboard transformation rules,
/// Dual-Role Tap/Hold state machine, per-app shortcut remapping, Panic Reset
/// detection and interactive ANSI/ISO/ABNT2 keyboard layout definitions.
/// Zero AppKit/IOKit calls so every rule is covered directly by unit tests.
enum KeyRemapperSupport {
    // MARK: - HID Key Catalog (USB HID Usage Page 0x07 & Apple Vendor 0xFF)

    enum HIDKey: String, CaseIterable, Codable, Identifiable, Hashable, Sendable {
        case capsLock
        case escape
        case leftControl
        case rightControl
        case leftOption
        case rightOption
        case leftCommand
        case rightCommand
        case leftShift
        case rightShift
        case fnGlobe
        case returnKey
        case tab
        case deleteBack
        case forwardDelete
        case home
        case end
        case pageUp
        case pageDown
        case insertHelp
        case sectionISO
        case graveTilde
        case backslash
        case space
        case f13, f14, f15, f16, f17, f18, f19

        var id: String { rawValue }

        /// 64-bit HID usage identifier consumed by `hidutil` (`0x700000000 | usage`).
        var hidUsage: UInt64 {
            switch self {
            case .capsLock:      return 0x700000039
            case .escape:        return 0x700000029
            case .leftControl:   return 0x7000000E0
            case .leftShift:     return 0x7000000E1
            case .leftOption:    return 0x7000000E2
            case .leftCommand:   return 0x7000000E3
            case .rightControl:  return 0x7000000E4
            case .rightShift:    return 0x7000000E5
            case .rightOption:   return 0x7000000E6
            case .rightCommand:  return 0x7000000E7
            case .fnGlobe:       return 0xFF00000003
            case .returnKey:     return 0x700000028
            case .tab:           return 0x70000002B
            case .deleteBack:    return 0x70000002A
            case .forwardDelete: return 0x70000004C
            case .home:          return 0x70000004A
            case .end:           return 0x70000004D
            case .pageUp:        return 0x70000004B
            case .pageDown:      return 0x70000004E
            case .insertHelp:    return 0x700000049
            case .sectionISO:    return 0x700000064
            case .graveTilde:    return 0x700000035
            case .backslash:     return 0x700000031
            case .space:         return 0x70000002C
            case .f13:           return 0x700000068
            case .f14:           return 0x700000069
            case .f15:           return 0x70000006A
            case .f16:           return 0x70000006B
            case .f17:           return 0x70000006C
            case .f18:           return 0x70000006D
            case .f19:           return 0x70000006E
            }
        }

        var cgKeyCode: Int64? {
            switch self {
            case .capsLock:      return Int64(kVK_CapsLock)
            case .escape:        return Int64(kVK_Escape)
            case .leftControl:   return Int64(kVK_Control)
            case .rightControl:  return Int64(kVK_RightControl)
            case .leftOption:    return Int64(kVK_Option)
            case .rightOption:   return Int64(kVK_RightOption)
            case .leftCommand:   return Int64(kVK_Command)
            case .rightCommand:  return Int64(kVK_RightCommand)
            case .leftShift:     return Int64(kVK_Shift)
            case .rightShift:    return Int64(kVK_RightShift)
            case .fnGlobe:       return Int64(kVK_Function)
            case .returnKey:     return Int64(kVK_Return)
            case .tab:           return Int64(kVK_Tab)
            case .deleteBack:    return Int64(kVK_Delete)
            case .forwardDelete: return Int64(kVK_ForwardDelete)
            case .home:          return Int64(kVK_Home)
            case .end:           return Int64(kVK_End)
            case .pageUp:        return Int64(kVK_PageUp)
            case .pageDown:      return Int64(kVK_PageDown)
            case .insertHelp:    return Int64(kVK_Help)
            case .sectionISO:    return Int64(kVK_ISO_Section)
            case .graveTilde:    return Int64(kVK_ANSI_Grave)
            case .backslash:     return Int64(kVK_ANSI_Backslash)
            case .space:         return Int64(kVK_Space)
            case .f13:           return Int64(kVK_F13)
            case .f14:           return Int64(kVK_F14)
            case .f15:           return Int64(kVK_F15)
            case .f16:           return Int64(kVK_F16)
            case .f17:           return Int64(kVK_F17)
            case .f18:           return Int64(kVK_F18)
            case .f19:           return Int64(kVK_F19)
            }
        }

        var displayName: String {
            switch self {
            case .capsLock:      return "Caps Lock ⇪"
            case .escape:        return "Escape ⎋"
            case .leftControl:   return "Left Control ⌃"
            case .rightControl:  return "Right Control ⌃"
            case .leftOption:    return "Left Option ⌥"
            case .rightOption:   return "Right Option ⌥"
            case .leftCommand:   return "Left Command ⌘"
            case .rightCommand:  return "Right Command ⌘"
            case .leftShift:     return "Left Shift ⇧"
            case .rightShift:    return "Right Shift ⇧"
            case .fnGlobe:       return "Fn / Globe 🌐"
            case .returnKey:     return "Return ↩"
            case .tab:           return "Tab ⇥"
            case .deleteBack:    return "Delete ⌫"
            case .forwardDelete: return "Forward Delete ⌦"
            case .home:          return "Home ↖"
            case .end:           return "End ↘"
            case .pageUp:        return "Page Up ⇞"
            case .pageDown:      return "Page Down ⇟"
            case .insertHelp:    return "Insert / Help"
            case .sectionISO:    return "ISO § / ±"
            case .graveTilde:    return "` / ~"
            case .backslash:     return "\\"
            case .space:         return "Space ␣"
            case .f13:           return "F13"
            case .f14:           return "F14"
            case .f15:           return "F15"
            case .f16:           return "F16"
            case .f17:           return "F17"
            case .f18:           return "F18"
            case .f19:           return "F19"
            }
        }

        var shortCapLabel: String {
            switch self {
            case .capsLock:      return "⇪"
            case .escape:        return "esc"
            case .leftControl, .rightControl: return "⌃"
            case .leftOption, .rightOption:   return "⌥"
            case .leftCommand, .rightCommand: return "⌘"
            case .leftShift, .rightShift:     return "⇧"
            case .fnGlobe:       return "fn"
            case .returnKey:     return "↩"
            case .tab:           return "⇥"
            case .deleteBack:    return "⌫"
            case .forwardDelete: return "⌦"
            case .home:          return "home"
            case .end:           return "end"
            case .pageUp:        return "pg↑"
            case .pageDown:      return "pg↓"
            case .insertHelp:    return "ins"
            case .sectionISO:    return "§"
            case .graveTilde:    return "`"
            case .backslash:     return "\\"
            case .space:         return "space"
            case .f13:           return "F13"
            case .f14:           return "F14"
            case .f15:           return "F15"
            case .f16:           return "F16"
            case .f17:           return "F17"
            case .f18:           return "F18"
            case .f19:           return "F19"
            }
        }
    }

    // MARK: - Physical Keyboard Identity & Device Scope

    struct DetectedKeyboard: Identifiable, Equatable, Hashable, Codable, Sendable {
        let vendorID: Int
        let productID: Int
        let productName: String
        let isBuiltIn: Bool

        var id: String { "\(vendorID):\(productID)" }

        var hexIDLabel: String {
            String(format: "0x%04X:0x%04X", vendorID, productID)
        }
    }

    enum DeviceScope: Equatable, Hashable, Codable, Sendable {
        case allKeyboards
        case builtInOnly
        case externalOnly
        case specific(vendorID: Int, productID: Int, name: String)

        var matchingKey: String {
            switch self {
            case .allKeyboards: return "all"
            case .builtInOnly: return "builtin"
            case .externalOnly: return "external"
            case .specific(let v, let p, _): return "vid:\(v):pid:\(p)"
            }
        }

        /// Returns the `hidutil --matching` JSON argument for this scope.
        var hidutilMatchingArgument: String {
            switch self {
            case .allKeyboards:
                return "keyboard"
            case .builtInOnly:
                return "{\"Built-In\":true,\"PrimaryUsagePage\":1,\"PrimaryUsage\":6}"
            case .externalOnly:
                return "{\"Built-In\":false,\"PrimaryUsagePage\":1,\"PrimaryUsage\":6}"
            case .specific(let vendorID, let productID, _):
                return "{\"VendorID\":\(vendorID),\"ProductID\":\(productID)}"
            }
        }
    }

    // MARK: - Layer 1: Kernel HID 1-to-1 Remap Rules

    struct HIDRemapRule: Identifiable, Equatable, Codable, Sendable {
        var id: UUID
        var source: HIDKey
        var destination: HIDKey
        var scope: DeviceScope
        var enabled: Bool

        init(id: UUID = UUID(),
             source: HIDKey,
             destination: HIDKey,
             scope: DeviceScope = .allKeyboards,
             enabled: Bool = true) {
            self.id = id
            self.source = source
            self.destination = destination
            self.scope = scope
            self.enabled = enabled
        }
    }

    /// Windows keyboard mode configuration (1-click preset).
    struct WindowsModeConfig: Equatable, Codable, Sendable {
        var enabled: Bool = false
        /// Swap Left Option ↔ Left Command & Right Option → Right Command on
        /// external keyboards at kernel HID level (zero latency, works in passwords).
        var swapWinAltOnExternal: Bool = true
        /// Map Home / End to beginning / end of line (⌘← / ⌘→), preserving Shift
        /// selection and Ctrl+Home/End document jumps.
        var homeEndLineNavigation: Bool = true
        /// Map Ctrl+C/V/X/Z/A/F/S/T/W to Cmd+... outside terminal/IDE apps.
        var ctrlCopyPasteOutsideTerminals: Bool = false

        static let defaultExcludedTerminalBundleIDs: Set<String> = [
            "com.apple.Terminal",
            "com.googlecode.iterm2",
            "dev.warp.Warp-Stable",
            "com.mitchellh.ghostty",
            "net.kovidgoyal.kitty",
            "org.alacritty",
            "com.github.wez.wezterm",
            "co.zeit.hyper",
        ]
    }

    /// Combines user HID rules + Windows Mode external Win/Alt swap, filtering
    /// out any source key owned by an active `SuperKey` so both engines coexist.
    static func effectiveHIDPairsByScope(
        rules: [HIDRemapRule],
        windowsMode: WindowsModeConfig,
        protectedSuperKeyUsage: UInt64? = nil
    ) -> [(scope: DeviceScope, pairs: [(src: UInt64, dst: UInt64)])] {
        var scopeOrder: [DeviceScope] = []
        var grouped: [String: (scope: DeviceScope, pairs: [(src: UInt64, dst: UInt64)])] = [:]

        func append(scope: DeviceScope, src: UInt64, dst: UInt64) {
            guard src != dst else { return }
            if let protected = protectedSuperKeyUsage, src == protected { return }
            let key = scope.matchingKey
            if grouped[key] == nil {
                scopeOrder.append(scope)
                grouped[key] = (scope, [])
            }
            // Last rule for the same source in the same scope wins.
            grouped[key]?.pairs.removeAll { $0.src == src }
            grouped[key]?.pairs.append((src, dst))
        }

        if windowsMode.enabled && windowsMode.swapWinAltOnExternal {
            append(scope: .externalOnly, src: HIDKey.leftOption.hidUsage, dst: HIDKey.leftCommand.hidUsage)
            append(scope: .externalOnly, src: HIDKey.leftCommand.hidUsage, dst: HIDKey.leftOption.hidUsage)
            append(scope: .externalOnly, src: HIDKey.rightOption.hidUsage, dst: HIDKey.rightCommand.hidUsage)
        }

        for rule in rules where rule.enabled {
            append(scope: rule.scope, src: rule.source.hidUsage, dst: rule.destination.hidUsage)
        }

        return scopeOrder.compactMap { grouped[$0.matchingKey] }.filter { !$0.pairs.isEmpty }
    }

    static func hidutilSetArgument(pairs: [(src: UInt64, dst: UInt64)]) -> String {
        let entries = pairs.map {
            "{\"HIDKeyboardModifierMappingSrc\":\($0.src),\"HIDKeyboardModifierMappingDst\":\($0.dst)}"
        }
        return "{\"UserKeyMapping\":[\(entries.joined(separator: ","))]}"
    }

    // MARK: - Layer 2: Dual-Role Keys (Tap vs Hold)

    enum DualRolePreset: String, CaseIterable, Identifiable, Codable, Sendable {
        case leftControlTapEscape
        case leftShiftTapOpenParen
        case rightShiftTapCloseParen
        case rightOptionTapEscape

        var id: String { rawValue }

        var modifierKey: HIDKey {
            switch self {
            case .leftControlTapEscape: return .leftControl
            case .leftShiftTapOpenParen: return .leftShift
            case .rightShiftTapCloseParen: return .rightShift
            case .rightOptionTapEscape: return .rightOption
            }
        }

        /// Output keyCode and optional shift modifier emitted when tapped alone.
        var tapOutput: (keyCode: Int64, needsShift: Bool) {
            switch self {
            case .leftControlTapEscape: return (Int64(kVK_Escape), false)
            case .leftShiftTapOpenParen: return (Int64(kVK_ANSI_9), true)
            case .rightShiftTapCloseParen: return (Int64(kVK_ANSI_0), true)
            case .rightOptionTapEscape: return (Int64(kVK_Escape), false)
            }
        }

        var badgeText: String {
            switch self {
            case .leftControlTapEscape: return "⌃ → Esc"
            case .leftShiftTapOpenParen: return "L⇧ → ("
            case .rightShiftTapCloseParen: return "R⇧ → )"
            case .rightOptionTapEscape: return "R⌥ → Esc"
            }
        }
    }

    struct DualRoleRule: Identifiable, Equatable, Codable, Sendable {
        var id: UUID
        var preset: DualRolePreset
        var maxTapDurationMs: Int
        var enabled: Bool

        init(id: UUID = UUID(),
             preset: DualRolePreset,
             maxTapDurationMs: Int = 220,
             enabled: Bool = true) {
            self.id = id
            self.preset = preset
            self.maxTapDurationMs = min(max(maxTapDurationMs, 80), 600)
            self.enabled = enabled
        }
    }

    /// Pure state machine tracking solo modifier taps vs modifier holds.
    struct DualRoleStateMachine: Equatable, Sendable {
        private var activeKeyCode: Int64?
        private var pressedAt: TimeInterval = 0
        private var interruptedByOtherKey = false

        mutating func handleModifierChange(keyCode: Int64,
                                           isDown: Bool,
                                           now: TimeInterval,
                                           rules: [DualRoleRule]) -> DualRolePreset? {
            let matching = rules.first { $0.enabled && $0.preset.modifierKey.cgKeyCode == keyCode }
            if isDown {
                if matching != nil {
                    activeKeyCode = keyCode
                    pressedAt = now
                    interruptedByOtherKey = false
                } else {
                    interruptedByOtherKey = true
                }
                return nil
            } else {
                defer {
                    if activeKeyCode == keyCode {
                        activeKeyCode = nil
                        interruptedByOtherKey = false
                    }
                }
                guard activeKeyCode == keyCode,
                      !interruptedByOtherKey,
                      let rule = matching else {
                    return nil
                }
                let elapsedMs = (now - pressedAt) * 1000.0
                guard elapsedMs >= 0, elapsedMs <= Double(rule.maxTapDurationMs) else {
                    return nil
                }
                return rule.preset
            }
        }

        mutating func handleNonModifierKeyEvent() {
            if activeKeyCode != nil {
                interruptedByOtherKey = true
            }
        }

        mutating func reset() {
            activeKeyCode = nil
            pressedAt = 0
            interruptedByOtherKey = false
        }
    }

    // MARK: - Layer 2: Per-App Shortcut & Action Rules

    struct ModifierMask: OptionSet, Codable, Hashable, Sendable {
        let rawValue: UInt8

        static let control = ModifierMask(rawValue: 1 << 0)
        static let option  = ModifierMask(rawValue: 1 << 1)
        static let shift   = ModifierMask(rawValue: 1 << 2)
        static let command = ModifierMask(rawValue: 1 << 3)

        var symbols: String {
            var out = ""
            if contains(.control) { out += "⌃" }
            if contains(.option)  { out += "⌥" }
            if contains(.shift)   { out += "⇧" }
            if contains(.command) { out += "⌘" }
            return out
        }
    }

    enum RuleAction: Equatable, Hashable, Codable, Sendable {
        case sendKey(keyCode: Int64, modifiers: ModifierMask)
        case toggleKeepAwake
        case cycleDisplayProfile
        case cycleWorkspaceProfile
        case openCommandBar
        case mediaPlayPause
        case mediaNext
        case mediaPrevious
        case toggleMute
    }

    struct KeyActionRule: Identifiable, Equatable, Codable, Sendable {
        var id: UUID
        var name: String
        var triggerKeyCode: Int64
        var triggerModifiers: ModifierMask
        /// Optional bundle ID restricting the rule to one frontmost application.
        var targetAppBundleID: String?
        var targetAppName: String?
        var action: RuleAction
        var enabled: Bool

        init(id: UUID = UUID(),
             name: String,
             triggerKeyCode: Int64,
             triggerModifiers: ModifierMask,
             targetAppBundleID: String? = nil,
             targetAppName: String? = nil,
             action: RuleAction,
             enabled: Bool = true) {
            self.id = id
            self.name = name
            self.triggerKeyCode = triggerKeyCode
            self.triggerModifiers = triggerModifiers
            self.targetAppBundleID = targetAppBundleID
            self.targetAppName = targetAppName
            self.action = action
            self.enabled = enabled
        }
    }

    /// Emergency Panic Reset chord: `⌃⌥⌘Esc` immediately disables all remaps.
    static func isPanicResetChord(keyCode: Int64, modifiers: ModifierMask) -> Bool {
        keyCode == Int64(kVK_Escape)
            && modifiers.contains(.control)
            && modifiers.contains(.option)
            && modifiers.contains(.command)
    }

    /// Evaluates Windows-mode navigation & Ctrl→Cmd rewriting for a keyDown.
    static func windowsModeReplacement(
        keyCode: Int64,
        modifiers: ModifierMask,
        frontmostBundleID: String?,
        config: WindowsModeConfig
    ) -> (keyCode: Int64, modifiers: ModifierMask)? {
        guard config.enabled else { return nil }

        if config.homeEndLineNavigation {
            if keyCode == Int64(kVK_Home) {
                if modifiers.contains(.control) {
                    var outMods: ModifierMask = [.command]
                    if modifiers.contains(.shift) { outMods.insert(.shift) }
                    return (Int64(kVK_UpArrow), outMods)
                }
                if !modifiers.contains(.command) && !modifiers.contains(.option) {
                    var outMods: ModifierMask = [.command]
                    if modifiers.contains(.shift) { outMods.insert(.shift) }
                    return (Int64(kVK_LeftArrow), outMods)
                }
            }
            if keyCode == Int64(kVK_End) {
                if modifiers.contains(.control) {
                    var outMods: ModifierMask = [.command]
                    if modifiers.contains(.shift) { outMods.insert(.shift) }
                    return (Int64(kVK_DownArrow), outMods)
                }
                if !modifiers.contains(.command) && !modifiers.contains(.option) {
                    var outMods: ModifierMask = [.command]
                    if modifiers.contains(.shift) { outMods.insert(.shift) }
                    return (Int64(kVK_RightArrow), outMods)
                }
            }
        }

        if config.ctrlCopyPasteOutsideTerminals {
            if let bundleID = frontmostBundleID,
               WindowsModeConfig.defaultExcludedTerminalBundleIDs.contains(bundleID) {
                return nil
            }
            let commonCtrlKeys: Set<Int64> = [
                Int64(kVK_ANSI_C), Int64(kVK_ANSI_V), Int64(kVK_ANSI_X),
                Int64(kVK_ANSI_Z), Int64(kVK_ANSI_A), Int64(kVK_ANSI_F),
                Int64(kVK_ANSI_S), Int64(kVK_ANSI_T), Int64(kVK_ANSI_W),
                Int64(kVK_ANSI_N), Int64(kVK_ANSI_R), Int64(kVK_ANSI_L),
            ]
            if modifiers.contains(.control),
               !modifiers.contains(.command),
               !modifiers.contains(.option),
               commonCtrlKeys.contains(keyCode) {
                var outMods = modifiers
                outMods.remove(.control)
                outMods.insert(.command)
                return (keyCode, outMods)
            }
        }

        return nil
    }

    static func matchingActionRule(
        keyCode: Int64,
        modifiers: ModifierMask,
        frontmostBundleID: String?,
        in rules: [KeyActionRule]
    ) -> KeyActionRule? {
        // Prefer app-specific match over global match.
        if let bundleID = frontmostBundleID,
           let appMatch = rules.first(where: {
               $0.enabled
                   && $0.targetAppBundleID == bundleID
                   && $0.triggerKeyCode == keyCode
                   && $0.triggerModifiers == modifiers
           }) {
            return appMatch
        }
        return rules.first {
            $0.enabled
                && ($0.targetAppBundleID == nil || $0.targetAppBundleID?.isEmpty == true)
                && $0.triggerKeyCode == keyCode
                && $0.triggerModifiers == modifiers
        }
    }

    // MARK: - Interactive Visual Keyboard Layouts (ANSI / ISO / ABNT2)

    enum KeyboardLayoutKind: String, CaseIterable, Identifiable, Codable, Sendable {
        case ansi
        case iso
        case abnt2

        var id: String { rawValue }

        var label: String {
            switch self {
            case .ansi: return "ANSI (US)"
            case .iso: return "ISO (EU)"
            case .abnt2: return "ABNT2 (BR)"
            }
        }
    }

    struct VisualKeyCap: Identifiable, Equatable, Sendable {
        let id: String
        let label: String
        let widthUnits: Double
        let hidKey: HIDKey?

        init(_ label: String, width: Double = 1.0, key: HIDKey? = nil, id: String? = nil) {
            self.id = id ?? "\(label)-\(key?.rawValue ?? "static")"
            self.label = label
            self.widthUnits = width
            self.hidKey = key
        }
    }

    static func visualRows(for layout: KeyboardLayoutKind) -> [[VisualKeyCap]] {
        let row0: [VisualKeyCap] = [
            VisualKeyCap("esc", width: 1.35, key: .escape),
            VisualKeyCap("F13", width: 1.0, key: .f13),
            VisualKeyCap("F14", width: 1.0, key: .f14),
            VisualKeyCap("F15", width: 1.0, key: .f15),
            VisualKeyCap("F16", width: 1.0, key: .f16),
            VisualKeyCap("F17", width: 1.0, key: .f17),
            VisualKeyCap("F18", width: 1.0, key: .f18),
            VisualKeyCap("F19", width: 1.0, key: .f19),
            VisualKeyCap("ins", width: 1.0, key: .insertHelp),
            VisualKeyCap("home", width: 1.05, key: .home),
            VisualKeyCap("end", width: 1.0, key: .end),
            VisualKeyCap("pg↑", width: 1.0, key: .pageUp),
            VisualKeyCap("pg↓", width: 1.0, key: .pageDown),
            VisualKeyCap("⌦", width: 1.1, key: .forwardDelete),
        ]

        let firstCharKey: VisualKeyCap = {
            switch layout {
            case .ansi: return VisualKeyCap("`", key: .graveTilde)
            case .iso: return VisualKeyCap("§", key: .sectionISO)
            case .abnt2: return VisualKeyCap("'", key: .graveTilde)
            }
        }()

        let row1: [VisualKeyCap] = [
            firstCharKey,
            VisualKeyCap("1"), VisualKeyCap("2"), VisualKeyCap("3"), VisualKeyCap("4"),
            VisualKeyCap("5"), VisualKeyCap("6"), VisualKeyCap("7"), VisualKeyCap("8"),
            VisualKeyCap("9"), VisualKeyCap("0"), VisualKeyCap("-"), VisualKeyCap("="),
            VisualKeyCap("⌫", width: 1.5, key: .deleteBack),
        ]

        let row2: [VisualKeyCap] = [
            VisualKeyCap("⇥", width: 1.45, key: .tab),
            VisualKeyCap("Q"), VisualKeyCap("W"), VisualKeyCap("E"), VisualKeyCap("R"),
            VisualKeyCap("T"), VisualKeyCap("Y"), VisualKeyCap("U"), VisualKeyCap("I"),
            VisualKeyCap("O"), VisualKeyCap("P"),
            VisualKeyCap(layout == .abnt2 ? "´" : "["),
            VisualKeyCap(layout == .abnt2 ? "[" : "]"),
            VisualKeyCap(layout == .ansi ? "\\" : "↩", width: 1.05, key: layout == .ansi ? .backslash : .returnKey),
        ]

        let row3: [VisualKeyCap] = [
            VisualKeyCap("⇪", width: 1.75, key: .capsLock),
            VisualKeyCap("A"), VisualKeyCap("S"), VisualKeyCap("D"), VisualKeyCap("F"),
            VisualKeyCap("G"), VisualKeyCap("H"), VisualKeyCap("J"), VisualKeyCap("K"),
            VisualKeyCap("L"),
            VisualKeyCap(layout == .abnt2 ? "Ç" : ";"),
            VisualKeyCap(layout == .abnt2 ? "~" : "'"),
            VisualKeyCap("↩", width: 1.75, key: .returnKey, id: "return-row3"),
        ]

        var row4: [VisualKeyCap] = [
            VisualKeyCap("⇧", width: layout == .ansi ? 2.2 : 1.25, key: .leftShift, id: "lshift"),
        ]
        if layout == .iso || layout == .abnt2 {
            row4.append(VisualKeyCap(layout == .abnt2 ? "\\" : "`", width: 1.0, key: .backslash))
        }
        row4.append(contentsOf: [
            VisualKeyCap("Z"), VisualKeyCap("X"), VisualKeyCap("C"), VisualKeyCap("V"),
            VisualKeyCap("B"), VisualKeyCap("N"), VisualKeyCap("M"),
            VisualKeyCap(","), VisualKeyCap("."),
            VisualKeyCap(layout == .abnt2 ? ";" : "/"),
        ])
        if layout == .abnt2 {
            row4.append(VisualKeyCap("/", width: 1.0, id: "abnt2-slash"))
        }
        row4.append(VisualKeyCap("⇧", width: layout == .abnt2 ? 1.3 : 2.3, key: .rightShift, id: "rshift"))

        let row5: [VisualKeyCap] = [
            VisualKeyCap("fn", width: 1.05, key: .fnGlobe),
            VisualKeyCap("⌃", width: 1.15, key: .leftControl, id: "lctrl"),
            VisualKeyCap("⌥", width: 1.15, key: .leftOption, id: "lopt"),
            VisualKeyCap("⌘", width: 1.4, key: .leftCommand, id: "lcmd"),
            VisualKeyCap("space", width: 4.8, key: .space),
            VisualKeyCap("⌘", width: 1.4, key: .rightCommand, id: "rcmd"),
            VisualKeyCap(layout == .abnt2 ? "AltGr" : "⌥", width: 1.15, key: .rightOption, id: "ropt"),
            VisualKeyCap("⌃", width: 1.15, key: .rightControl, id: "rctrl"),
        ]

        return [row0, row1, row2, row3, row4, row5]
    }

    // MARK: - Persistence Helpers

    struct PersistedState: Codable, Equatable, Sendable {
        var hidRules: [HIDRemapRule] = []
        var dualRoleRules: [DualRoleRule] = []
        var actionRules: [KeyActionRule] = []
        var windowsMode: WindowsModeConfig = WindowsModeConfig()
        var preferredLayout: KeyboardLayoutKind = .ansi
    }

    static func encodeState(_ state: PersistedState) -> Data? {
        try? JSONEncoder().encode(state)
    }

    static func decodeState(from data: Data?) -> PersistedState {
        guard let data, !data.isEmpty else { return PersistedState() }
        return (try? JSONDecoder().decode(PersistedState.self, from: data)) ?? PersistedState()
    }
}
