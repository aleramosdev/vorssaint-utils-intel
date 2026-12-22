// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Carbon.HIToolbox
import Foundation

enum KeyRemapperTests {
    static func run(_ suite: TestSuite) {
        // 1. HID rules + Windows mode external swap + SuperKey conflict protection
        let customRule = KeyRemapperSupport.HIDRemapRule(
            source: .capsLock,
            destination: .escape,
            scope: .allKeyboards,
            enabled: true
        )
        let specificRule = KeyRemapperSupport.HIDRemapRule(
            source: .rightOption,
            destination: .rightControl,
            scope: .specific(vendorID: 0x3434, productID: 0x0261, name: "Keychron Q1"),
            enabled: true
        )
        let winConfig = KeyRemapperSupport.WindowsModeConfig(
            enabled: true,
            swapWinAltOnExternal: true,
            homeEndLineNavigation: true,
            ctrlCopyPasteOutsideTerminals: true
        )

        let groupsNoProtection = KeyRemapperSupport.effectiveHIDPairsByScope(
            rules: [customRule, specificRule],
            windowsMode: winConfig,
            protectedSuperKeyUsage: nil
        )
        suite.expect(groupsNoProtection.count == 3,
                     "HID grouping separates external Windows swap, allKeyboards and specific VID/PID scopes")
        let allGroup = groupsNoProtection.first(where: { $0.scope == .allKeyboards })
        suite.expect(allGroup?.pairs.contains(where: {
            $0.src == KeyRemapperSupport.HIDKey.capsLock.hidUsage && $0.dst == KeyRemapperSupport.HIDKey.escape.hidUsage
        }) == true, "Caps Lock -> Escape rule emitted in allKeyboards scope")

        let protectedGroups = KeyRemapperSupport.effectiveHIDPairsByScope(
            rules: [customRule],
            windowsMode: KeyRemapperSupport.WindowsModeConfig(enabled: false),
            protectedSuperKeyUsage: KeyRemapperSupport.HIDKey.capsLock.hidUsage
        )
        suite.expect(protectedGroups.isEmpty,
                     "HID grouping skips source key owned by active SuperKey to avoid conflicts")

        let extScope = KeyRemapperSupport.DeviceScope.externalOnly
        suite.expect(extScope.hidutilMatchingArgument.contains("\"Built-In\":false"),
                     "externalOnly scope generates Built-In:false hidutil filter")
        let vidPidScope = KeyRemapperSupport.DeviceScope.specific(vendorID: 0x1234, productID: 0x5678, name: "Test")
        suite.expect(vidPidScope.hidutilMatchingArgument == "{\"VendorID\":4660,\"ProductID\":22136}",
                     "specific VID/PID scope generates exact hidutil matching JSON")

        let hidArg = KeyRemapperSupport.hidutilSetArgument(pairs: [
            (src: KeyRemapperSupport.HIDKey.capsLock.hidUsage, dst: KeyRemapperSupport.HIDKey.escape.hidUsage),
        ])
        suite.expect(hidArg.contains("HIDKeyboardModifierMappingSrc") && hidArg.contains("HIDKeyboardModifierMappingDst"),
                     "hidutilSetArgument formats valid UserKeyMapping JSON")

        // 2. Dual-Role Tap vs Hold state machine
        let dualRules = [
            KeyRemapperSupport.DualRoleRule(preset: .leftControlTapEscape, maxTapDurationMs: 220, enabled: true),
            KeyRemapperSupport.DualRoleRule(preset: .leftShiftTapOpenParen, maxTapDurationMs: 220, enabled: true),
        ]
        var machine = KeyRemapperSupport.DualRoleStateMachine()
        let ctrlCode = Int64(kVK_Control)
        suite.expect(machine.handleModifierChange(keyCode: ctrlCode, isDown: true, now: 10.0, rules: dualRules) == nil,
                     "Dual-Role press arms state machine without firing")
        suite.expect(machine.handleModifierChange(keyCode: ctrlCode, isDown: false, now: 10.12, rules: dualRules) == .leftControlTapEscape,
                     "Solo tap within threshold emits Escape")

        // Interrupted hold must NOT fire tap action
        _ = machine.handleModifierChange(keyCode: ctrlCode, isDown: true, now: 20.0, rules: dualRules)
        machine.handleNonModifierKeyEvent()
        suite.expect(machine.handleModifierChange(keyCode: ctrlCode, isDown: false, now: 20.08, rules: dualRules) == nil,
                     "Modifier chord interrupted by another key never fires solo tap")

        // Long hold past threshold must NOT fire tap action
        _ = machine.handleModifierChange(keyCode: ctrlCode, isDown: true, now: 30.0, rules: dualRules)
        suite.expect(machine.handleModifierChange(keyCode: ctrlCode, isDown: false, now: 30.5, rules: dualRules) == nil,
                     "Long modifier hold past maxTapDurationMs never fires solo tap")

        // 3. Windows Keyboard Mode (Home/End + Ctrl->Cmd excluding terminals)
        let homeRepl = KeyRemapperSupport.windowsModeReplacement(
            keyCode: Int64(kVK_Home),
            modifiers: [],
            frontmostBundleID: "com.apple.Safari",
            config: winConfig
        )
        suite.expect(homeRepl?.keyCode == Int64(kVK_LeftArrow) && homeRepl?.modifiers == [.command],
                     "Windows Mode maps Home to Cmd+Left")
        let shiftEndRepl = KeyRemapperSupport.windowsModeReplacement(
            keyCode: Int64(kVK_End),
            modifiers: [.shift],
            frontmostBundleID: "com.apple.Safari",
            config: winConfig
        )
        suite.expect(shiftEndRepl?.keyCode == Int64(kVK_RightArrow) && shiftEndRepl?.modifiers == [.command, .shift],
                     "Windows Mode preserves Shift selection on End -> Cmd+Shift+Right")
        let ctrlHomeRepl = KeyRemapperSupport.windowsModeReplacement(
            keyCode: Int64(kVK_Home),
            modifiers: [.control],
            frontmostBundleID: "com.apple.Safari",
            config: winConfig
        )
        suite.expect(ctrlHomeRepl?.keyCode == Int64(kVK_UpArrow) && ctrlHomeRepl?.modifiers == [.command],
                     "Windows Mode maps Ctrl+Home to document start (Cmd+Up)")

        let ctrlCSafari = KeyRemapperSupport.windowsModeReplacement(
            keyCode: Int64(kVK_ANSI_C),
            modifiers: [.control],
            frontmostBundleID: "com.apple.Safari",
            config: winConfig
        )
        suite.expect(ctrlCSafari?.keyCode == Int64(kVK_ANSI_C) && ctrlCSafari?.modifiers == [.command],
                     "Windows Mode maps Ctrl+C to Cmd+C in Safari")
        let ctrlCTerminal = KeyRemapperSupport.windowsModeReplacement(
            keyCode: Int64(kVK_ANSI_C),
            modifiers: [.control],
            frontmostBundleID: "com.apple.Terminal",
            config: winConfig
        )
        suite.expect(ctrlCTerminal == nil,
                     "Windows Mode never overrides Ctrl+C inside Terminal")

        // 4. Per-app action rule priority over global rule + Panic Reset chord
        let globalRule = KeyRemapperSupport.KeyActionRule(
            name: "Global F13",
            triggerKeyCode: Int64(kVK_F13),
            triggerModifiers: [],
            targetAppBundleID: nil,
            action: .toggleKeepAwake
        )
        let appRule = KeyRemapperSupport.KeyActionRule(
            name: "Safari F13",
            triggerKeyCode: Int64(kVK_F13),
            triggerModifiers: [],
            targetAppBundleID: "com.apple.Safari",
            action: .mediaPlayPause
        )
        let matchedSafari = KeyRemapperSupport.matchingActionRule(
            keyCode: Int64(kVK_F13),
            modifiers: [],
            frontmostBundleID: "com.apple.Safari",
            in: [globalRule, appRule]
        )
        suite.expect(matchedSafari?.action == .mediaPlayPause,
                     "Per-app shortcut rule takes priority over global rule for matching bundle ID")
        let matchedNotes = KeyRemapperSupport.matchingActionRule(
            keyCode: Int64(kVK_F13),
            modifiers: [],
            frontmostBundleID: "com.apple.Notes",
            in: [globalRule, appRule]
        )
        suite.expect(matchedNotes?.action == .toggleKeepAwake,
                     "Global shortcut rule matches when frontmost app has no specific override")

        suite.expect(KeyRemapperSupport.isPanicResetChord(
            keyCode: Int64(kVK_Escape),
            modifiers: [.control, .option, .command]
        ), "Panic Reset chord detects Ctrl+Opt+Cmd+Esc")
        suite.expect(!KeyRemapperSupport.isPanicResetChord(
            keyCode: Int64(kVK_Escape),
            modifiers: [.command]
        ), "Plain Cmd+Esc never triggers Panic Reset")

        // 5. Visual keyboard layouts (ANSI / ISO / ABNT2) & JSON roundtrip
        for layout in KeyRemapperSupport.KeyboardLayoutKind.allCases {
            let rows = KeyRemapperSupport.visualRows(for: layout)
            suite.expect(rows.count == 6 && rows.allSatisfy { !$0.isEmpty },
                         "Visual keyboard layout \(layout.rawValue) has 6 populated rows")
        }
        let abnt2Labels = KeyRemapperSupport.visualRows(for: .abnt2).flatMap { $0 }.map(\.label)
        suite.expect(abnt2Labels.contains("Ç") && abnt2Labels.contains("AltGr"),
                     "ABNT2 layout includes Brazilian Ç and AltGr keys")

        let persisted = KeyRemapperSupport.PersistedState(
            hidRules: [customRule, specificRule],
            dualRoleRules: dualRules,
            actionRules: [globalRule, appRule],
            windowsMode: winConfig,
            preferredLayout: .abnt2
        )
        let decoded = KeyRemapperSupport.decodeState(from: KeyRemapperSupport.encodeState(persisted))
        suite.expect(decoded == persisted, "KeyRemapperSupport PersistedState JSON roundtrip matches exactly")

        // 6. All 15 languages cover KeyRemapperStrings cleanly without em-dashes
        for lang in AppLanguage.allCases {
            let s = FeatureStrings.keyRemapper(lang)
            let fields = [
                s.tabSuperKey, s.tabRemapper, s.enableToggle, s.enableCaption,
                s.panicResetButton, s.panicResetHint, s.visualMapSection,
                s.windowsModeSection, s.windowsModeToggle, s.hidRulesSection,
                s.dualRoleSection, s.perAppSection, s.scopeAllKeyboards,
                s.scopeBuiltInOnly, s.scopeExternalOnly, s.activeBadge,
            ]
            suite.expect(fields.allSatisfy { !$0.isEmpty && !$0.contains("\u{2014}") },
                         "KeyRemapperStrings populated cleanly for \(lang.rawValue)")
        }
    }
}
