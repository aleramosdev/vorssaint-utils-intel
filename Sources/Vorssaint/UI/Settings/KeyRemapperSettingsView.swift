// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Native macOS Key Remapper Pro settings view featuring:
/// - Master enable toggle + Emergency Panic Reset (`⌃⌥⌘Esc`)
/// - Interactive visual ANSI / ISO / ABNT2 keyboard map highlighting remapped keys
/// - 1-Click Windows Keyboard Mode (external Win/Alt swap, Home/End, Ctrl→Cmd)
/// - Per-keyboard kernel HID 1-to-1 remap rules (All, Built-In, External, VID/PID)
/// - Dual-Role Tap vs Hold modifier keys
/// - Per-app & global function-key quick action rules
struct KeyRemapperSettingsView: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var remapper = KeyRemapperService.shared
    @AppStorage(DefaultsKey.keyRemapperEnabled) private var enabled = false

    @State private var selectedSource: KeyRemapperSupport.HIDKey = .capsLock
    @State private var selectedDestination: KeyRemapperSupport.HIDKey = .escape
    @State private var selectedScopeKey: String = "all"

    // Quick Action Rule composer
    @State private var actionTriggerKey: KeyRemapperSupport.HIDKey = .f13
    @State private var selectedActionPreset: ActionPreset = .toggleKeepAwake
    @State private var actionAppBundleID: String = ""
    @State private var actionAppName: String = ""

    private enum ActionPreset: String, CaseIterable, Identifiable {
        case toggleKeepAwake
        case cycleDisplayProfile
        case cycleWorkspaceProfile
        case openCommandBar
        case mediaPlayPause
        case mediaNext
        case mediaPrevious
        case toggleMute

        var id: String { rawValue }

        var title: String {
            switch self {
            case .toggleKeepAwake: return "Keep Awake"
            case .cycleDisplayProfile: return "Display Profile"
            case .cycleWorkspaceProfile: return "Workspace Profile"
            case .openCommandBar: return "Command Bar"
            case .mediaPlayPause: return "Play / Pause"
            case .mediaNext: return "Next Track"
            case .mediaPrevious: return "Previous Track"
            case .toggleMute: return "Mute Audio"
            }
        }

        var ruleAction: KeyRemapperSupport.RuleAction {
            switch self {
            case .toggleKeepAwake: return .toggleKeepAwake
            case .cycleDisplayProfile: return .cycleDisplayProfile
            case .cycleWorkspaceProfile: return .cycleWorkspaceProfile
            case .openCommandBar: return .openCommandBar
            case .mediaPlayPause: return .mediaPlayPause
            case .mediaNext: return .mediaNext
            case .mediaPrevious: return .mediaPrevious
            case .toggleMute: return .toggleMute
            }
        }
    }

    private var strings: KeyRemapperStrings { FeatureStrings.keyRemapper(l10n.language) }

    private var activeRemappedSources: Set<KeyRemapperSupport.HIDKey> {
        var set = Set(remapper.state.hidRules.filter(\.enabled).map(\.source))
        if remapper.state.windowsMode.enabled && remapper.state.windowsMode.swapWinAltOnExternal {
            set.insert(.leftOption)
            set.insert(.leftCommand)
            set.insert(.rightOption)
        }
        for rule in remapper.state.dualRoleRules where rule.enabled {
            set.insert(rule.preset.modifierKey)
        }
        return set
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                masterCard
                visualKeyboardCard
                windowsModeCard
                hidRulesCard
                dualRoleCard
                perAppActionsCard

                if enabled, !permissions.accessibility {
                    SettingsCard(title: l10n.s.permissionRequired) {
                        PermissionRow(kind: .accessibility)
                    }
                }
            }
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .padding(.horizontal, 18)
        }
        .toggleStyle(.switch)
        .onAppear {
            remapper.refreshDetectedKeyboards()
        }
    }

    // MARK: - Master Control & Emergency Panic Reset

    private var masterCard: some View {
        SettingsCard {
            VStack(alignment: .leading, spacing: 12) {
                SettingsRow(symbol: "keyboard.badge.ellipsis",
                            title: strings.enableToggle,
                            badge: remapper.isRunning ? strings.activeBadge : nil,
                            caption: strings.enableCaption,
                            iconTint: .purple) {
                    Toggle(strings.enableToggle, isOn: $enabled)
                        .labelsHidden()
                        .onChange(of: enabled) { _, value in
                            remapper.syncWithPreferences()
                            if value && !permissions.accessibility {
                                permissions.requestAccessibility()
                            }
                        }
                }

                Divider()

                HStack(spacing: 10) {
                    Image(systemName: "shield.lefthalf.filled.badge.checkmark")
                        .foregroundStyle(.secondary)
                    Text(strings.panicResetHint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(role: .destructive) {
                        remapper.triggerPanicReset()
                    } label: {
                        Label(strings.panicResetButton, systemImage: "exclamationmark.octagon")
                    }
                    .controlSize(.small)
                    .disabled(!enabled && !remapper.isRunning)
                }

                if let err = remapper.lastHIDError, enabled {
                    Label(err, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        }
    }

    // MARK: - Interactive Visual Keyboard Map (ANSI / ISO / ABNT2)

    private var visualKeyboardCard: some View {
        let layout = remapper.state.preferredLayout
        let rows = KeyRemapperSupport.visualRows(for: layout)
        let remapped = activeRemappedSources

        return SettingsCard(title: strings.visualMapSection) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Text(strings.visualMapHint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker(strings.layoutLabel, selection: Binding(
                        get: { remapper.state.preferredLayout },
                        set: { remapper.setPreferredLayout($0) }
                    )) {
                        ForEach(KeyRemapperSupport.KeyboardLayoutKind.allCases) { kind in
                            Text(kind.label).tag(kind)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 240)
                }

                VStack(spacing: 5) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        HStack(spacing: 4) {
                            ForEach(row) { cap in
                                visualKeyButton(cap: cap, remapped: remapped)
                            }
                        }
                    }
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.04))
                )
            }
        }
    }

    private func visualKeyButton(cap: KeyRemapperSupport.VisualKeyCap,
                                 remapped: Set<KeyRemapperSupport.HIDKey>) -> some View {
        let isRemappable = cap.hidKey != nil
        let isSelected = cap.hidKey == selectedSource
        let isMapped = cap.hidKey.map { remapped.contains($0) } ?? false
        let mappedRule = cap.hidKey.flatMap { key in
            remapper.state.hidRules.first { $0.enabled && $0.source == key }
        }

        return Button {
            if let key = cap.hidKey {
                selectedSource = key
            }
        } label: {
            VStack(spacing: 1) {
                Text(cap.label)
                    .font(.system(size: 10, weight: isSelected || isMapped ? .bold : .medium, design: .rounded))
                    .foregroundStyle(isSelected ? Color.white : (isMapped ? Color.purple : (isRemappable ? Color.primary : Color.secondary)))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                if let mappedRule {
                    Text("→\(mappedRule.destination.shortCapLabel)")
                        .font(.system(size: 7.5, weight: .bold, design: .rounded))
                        .foregroundStyle(isSelected ? .white.opacity(0.9) : .purple)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 30)
            .frame(minWidth: CGFloat(cap.widthUnits * 26))
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(
                        isSelected ? Color.accentColor :
                        isMapped ? Color.purple.opacity(0.18) :
                        isRemappable ? Color.primary.opacity(0.08) : Color.primary.opacity(0.03)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(
                        isSelected ? Color.accentColor :
                        isMapped ? Color.purple.opacity(0.6) :
                        Color.primary.opacity(isRemappable ? 0.14 : 0.06),
                        lineWidth: isSelected || isMapped ? 1.2 : 0.5
                    )
            )
        }
        .buttonStyle(.plain)
        .disabled(!isRemappable)
    }

    // MARK: - 1-Click Windows Keyboard Mode

    private var windowsModeCard: some View {
        let win = remapper.state.windowsMode
        return SettingsCard(title: strings.windowsModeSection) {
            VStack(alignment: .leading, spacing: 10) {
                SettingsRow(symbol: "desktopcomputer",
                            title: strings.windowsModeToggle,
                            caption: strings.windowsModeCaption,
                            iconTint: .blue) {
                    Toggle(strings.windowsModeToggle, isOn: Binding(
                        get: { win.enabled },
                        set: { val in remapper.updateState { $0.windowsMode.enabled = val } }
                    ))
                    .labelsHidden()
                }

                if win.enabled {
                    Divider()
                    Toggle(strings.swapWinAltToggle, isOn: Binding(
                        get: { win.swapWinAltOnExternal },
                        set: { val in remapper.updateState { $0.windowsMode.swapWinAltOnExternal = val } }
                    ))
                    .font(.callout)
                    Toggle(strings.homeEndNavToggle, isOn: Binding(
                        get: { win.homeEndLineNavigation },
                        set: { val in remapper.updateState { $0.windowsMode.homeEndLineNavigation = val } }
                    ))
                    .font(.callout)
                    Toggle(strings.ctrlCopyPasteToggle, isOn: Binding(
                        get: { win.ctrlCopyPasteOutsideTerminals },
                        set: { val in remapper.updateState { $0.windowsMode.ctrlCopyPasteOutsideTerminals = val } }
                    ))
                    .font(.callout)
                }
            }
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.55)
    }

    // MARK: - Layer 1: Kernel HID 1-to-1 Rules per Physical Keyboard

    private var hidRulesCard: some View {
        SettingsCard(title: strings.hidRulesSection) {
            VStack(alignment: .leading, spacing: 12) {
                Text(strings.hidRulesCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                // Detected keyboards strip
                HStack(spacing: 8) {
                    Text(strings.detectedKeyboardsLabel)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        remapper.refreshDetectedKeyboards()
                    } label: {
                        Label(strings.refreshKeyboardsButton, systemImage: "arrow.clockwise")
                    }
                    .controlSize(.mini)
                }

                if !remapper.detectedKeyboards.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(remapper.detectedKeyboards) { kb in
                                HStack(spacing: 5) {
                                    Image(systemName: kb.isBuiltIn ? "laptopcomputer" : "keyboard")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(kb.isBuiltIn ? Color.secondary : Color.purple)
                                    Text(kb.productName)
                                        .font(.caption2.weight(.medium))
                                    Text(kb.hexIDLabel)
                                        .font(.system(size: 9.5, design: .monospaced))
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(Color.primary.opacity(0.06)))
                            }
                        }
                    }
                }

                Divider()

                // Composer row
                HStack(spacing: 8) {
                    Picker(strings.sourceKeyLabel, selection: $selectedSource) {
                        ForEach(KeyRemapperSupport.HIDKey.allCases) { key in
                            Text(key.displayName).tag(key)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)

                    Image(systemName: "arrow.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    Picker(strings.destinationKeyLabel, selection: $selectedDestination) {
                        ForEach(KeyRemapperSupport.HIDKey.allCases) { key in
                            Text(key.displayName).tag(key)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)

                    Picker(strings.deviceScopeLabel, selection: $selectedScopeKey) {
                        Text(strings.scopeAllKeyboards).tag("all")
                        Text(strings.scopeBuiltInOnly).tag("builtin")
                        Text(strings.scopeExternalOnly).tag("external")
                        ForEach(remapper.detectedKeyboards) { kb in
                            Text(kb.productName).tag("vid:\(kb.vendorID):pid:\(kb.productID)")
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(maxWidth: 180)

                    Button(strings.addRuleButton) {
                        remapper.addOrReplaceHIDRule(
                            source: selectedSource,
                            destination: selectedDestination,
                            scope: resolvedScope(for: selectedScopeKey)
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(selectedSource == selectedDestination)
                }

                if remapper.state.hidRules.isEmpty {
                    Text(strings.noRulesYet)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                } else {
                    VStack(spacing: 6) {
                        ForEach(remapper.state.hidRules) { rule in
                            HStack(spacing: 8) {
                                Toggle("", isOn: Binding(
                                    get: { rule.enabled },
                                    set: { _ in remapper.toggleHIDRule(id: rule.id) }
                                ))
                                .labelsHidden()
                                .controlSize(.small)

                                Text(rule.source.displayName)
                                    .font(.callout.weight(.medium))
                                Image(systemName: "arrow.right")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text(rule.destination.displayName)
                                    .font(.callout.weight(.semibold))
                                    .foregroundStyle(.purple)

                                Spacer()

                                Text(scopeLabel(rule.scope))
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color.primary.opacity(0.07)))

                                Button(role: .destructive) {
                                    remapper.removeHIDRule(id: rule.id)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.55)
    }

    // MARK: - Layer 2: Dual-Role Keys (Tap vs Hold)

    private var dualRoleCard: some View {
        SettingsCard(title: strings.dualRoleSection) {
            VStack(alignment: .leading, spacing: 10) {
                Text(strings.dualRoleCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(KeyRemapperSupport.DualRolePreset.allCases) { preset in
                        let isOn = remapper.isDualRolePresetEnabled(preset)
                        Button {
                            remapper.toggleDualRolePreset(preset)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(isOn ? Color.purple : Color.secondary)
                                Text(preset.badgeText)
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.primary)
                                Spacer()
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(isOn ? Color.purple.opacity(0.14) : Color.primary.opacity(0.05))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(isOn ? Color.purple.opacity(0.5) : Color.primary.opacity(0.08), lineWidth: 0.75)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.55)
    }

    // MARK: - Layer 2: Quick Actions & Per-App Shortcuts

    private var perAppActionsCard: some View {
        let functionTriggerKeys: [KeyRemapperSupport.HIDKey] = [
            .f13, .f14, .f15, .f16, .f17, .f18, .f19, .insertHelp, .sectionISO,
        ]
        let runningApps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }

        return SettingsCard(title: strings.perAppSection) {
            VStack(alignment: .leading, spacing: 10) {
                Text(strings.perAppCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: 8) {
                    Picker(strings.sourceKeyLabel, selection: $actionTriggerKey) {
                        ForEach(functionTriggerKeys) { key in
                            Text(key.displayName).tag(key)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 118)

                    Image(systemName: "arrow.right")
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    Picker(strings.actionLabel, selection: $selectedActionPreset) {
                        ForEach(ActionPreset.allCases) { preset in
                            Text(preset.title).tag(preset)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)

                    Picker("", selection: $actionAppBundleID) {
                        Text(strings.appScopeAll).tag("")
                        ForEach(runningApps, id: \.processIdentifier) { app in
                            if let bid = app.bundleIdentifier {
                                Text(app.localizedName ?? bid).tag(bid)
                            }
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(maxWidth: 160)
                    .onChange(of: actionAppBundleID) { _, bid in
                        actionAppName = runningApps.first(where: { $0.bundleIdentifier == bid })?.localizedName ?? ""
                    }

                    Button(strings.addActionRuleButton) {
                        guard let keyCode = actionTriggerKey.cgKeyCode else { return }
                        let rule = KeyRemapperSupport.KeyActionRule(
                            name: "\(actionTriggerKey.shortCapLabel) → \(selectedActionPreset.title)",
                            triggerKeyCode: keyCode,
                            triggerModifiers: [],
                            targetAppBundleID: actionAppBundleID.isEmpty ? nil : actionAppBundleID,
                            targetAppName: actionAppBundleID.isEmpty ? nil : actionAppName,
                            action: selectedActionPreset.ruleAction,
                            enabled: true
                        )
                        remapper.addActionRule(rule)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                if !remapper.state.actionRules.isEmpty {
                    Divider()
                    VStack(spacing: 6) {
                        ForEach(remapper.state.actionRules) { rule in
                            HStack(spacing: 8) {
                                Toggle("", isOn: Binding(
                                    get: { rule.enabled },
                                    set: { _ in remapper.toggleActionRule(id: rule.id) }
                                ))
                                .labelsHidden()
                                .controlSize(.small)

                                Text(rule.name)
                                    .font(.callout.weight(.medium))

                                Spacer()

                                Text(rule.targetAppName ?? strings.appScopeAll)
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color.primary.opacity(0.07)))

                                Button(role: .destructive) {
                                    remapper.removeActionRule(id: rule.id)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.55)
    }

    // MARK: - Helpers

    private func resolvedScope(for key: String) -> KeyRemapperSupport.DeviceScope {
        switch key {
        case "all": return .allKeyboards
        case "builtin": return .builtInOnly
        case "external": return .externalOnly
        default:
            if let kb = remapper.detectedKeyboards.first(where: { "vid:\($0.vendorID):pid:\($0.productID)" == key }) {
                return .specific(vendorID: kb.vendorID, productID: kb.productID, name: kb.productName)
            }
            return .allKeyboards
        }
    }

    private func scopeLabel(_ scope: KeyRemapperSupport.DeviceScope) -> String {
        switch scope {
        case .allKeyboards: return strings.scopeAllKeyboards
        case .builtInOnly: return strings.scopeBuiltInOnly
        case .externalOnly: return strings.scopeExternalOnly
        case .specific(_, _, let name): return name
        }
    }
}
