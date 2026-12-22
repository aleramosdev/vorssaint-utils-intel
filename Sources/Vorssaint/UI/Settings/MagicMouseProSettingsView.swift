// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Native macOS Magic Mouse & Pointer Pro settings interface:
/// - Connected Pointer Devices (Magic Mouse, External Mice, Trackpad) with VID/PID
/// - Magic Mouse Multi-Touch Pro (3-Finger Tap, TipTap Left/Right, 2/3-Finger Swipes, Edge/Palm Guard)
/// - Live Visual Acceleration Curve & Sensitivity Editor (Linear Gamer, Windows-like, Classic, Precision)
/// - Side-Button Click-and-Drag Window & Spaces Gestures
struct MagicMouseProSettingsView: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var service = MagicMouseProService.shared

    private var strings: MagicMouseStrings { FeatureStrings.magicMouse(l10n.language) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            devicesCard
            magicMouseCard
            accelerationCurveCard
            dragGesturesCard

            if anyFeatureEnabled && !permissions.accessibility {
                SettingsCard(title: l10n.s.permissionRequired) {
                    PermissionRow(kind: .accessibility)
                }
            }
        }
        .onAppear {
            service.refreshDetectedDevices()
        }
    }

    private var anyFeatureEnabled: Bool {
        service.state.magicMouseEnabled
            || service.state.customCurveEnabled
            || service.state.dragGestures.enabled
    }

    // MARK: - Connected Pointer Devices (VID/PID)

    private var devicesCard: some View {
        SettingsCard(title: strings.detectedDevicesTitle) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    if service.detectedDevices.isEmpty {
                        Text(strings.noExternalMouseNote)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(service.detectedDevices) { dev in
                                    deviceBadge(dev)
                                }
                            }
                        }
                    }
                    Spacer(minLength: 8)
                    Button {
                        service.refreshDetectedDevices()
                    } label: {
                        Label(strings.refreshDevicesButton, systemImage: "arrow.clockwise")
                    }
                    .controlSize(.small)
                }
            }
        }
    }

    private func deviceBadge(_ device: MagicMouseSupport.DetectedPointerDevice) -> some View {
        let symbol: String = {
            switch device.kind {
            case .magicMouse: return "magicmouse.fill"
            case .magicTrackpad, .builtInTrackpad: return "trackpad"
            case .externalMouse: return "computermouse.fill"
            }
        }()
        let tint: Color = device.kind == .magicMouse ? .purple : (device.isBuiltIn ? .secondary : .blue)

        return HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 0.5) {
                Text(device.productName)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                Text(device.hexIDLabel)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.05)))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(tint.opacity(0.25), lineWidth: 0.5)
        )
    }

    // MARK: - Magic Mouse Multi-Touch Pro

    private var magicMouseCard: some View {
        let st = service.state
        return SettingsCard(title: strings.magicMouseSection) {
            VStack(alignment: .leading, spacing: 12) {
                SettingsRow(symbol: "magicmouse.fill",
                            title: strings.magicMouseToggle,
                            badge: (st.magicMouseEnabled && service.isRunning) ? strings.activeBadge : nil,
                            caption: strings.magicMouseCaption,
                            iconTint: .purple) {
                    Toggle(strings.magicMouseToggle, isOn: Binding(
                        get: { st.magicMouseEnabled },
                        set: { val in
                            service.updateState { $0.magicMouseEnabled = val }
                            if val && !permissions.accessibility { permissions.requestAccessibility() }
                        }
                    ))
                    .labelsHidden()
                }

                if st.magicMouseEnabled {
                    Divider()

                    SettingsRow(symbol: "hand.raised.fingers.spread",
                                title: strings.edgeGuardToggle,
                                caption: strings.edgeGuardCaption,
                                iconTint: .orange) {
                        Toggle(strings.edgeGuardToggle, isOn: Binding(
                            get: { st.edgeGuardEnabled },
                            set: { val in service.updateState { $0.edgeGuardEnabled = val } }
                        ))
                        .labelsHidden()
                    }

                    if st.edgeGuardEnabled {
                        HStack(spacing: 12) {
                            Text(strings.edgeGuardMarginLabel)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(width: 90, alignment: .leading)
                            Slider(
                                value: Binding(
                                    get: { Double(st.edgeGuardMarginPercent) },
                                    set: { val in service.updateState { $0.edgeGuardMarginPercent = Int(val.rounded()) } }
                                ),
                                in: 4...22,
                                step: 1
                            )
                            .controlSize(.small)
                            Text("\(st.edgeGuardMarginPercent)%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 36, alignment: .trailing)
                        }
                        .padding(.leading, settingsRowTextInset)
                    }

                    Divider()

                    VStack(spacing: 8) {
                        gesturePickerRow(.threeFingerTap, label: strings.gestureThreeFingerTap, symbol: "hand.tap")
                        gesturePickerRow(.tipTapLeft, label: strings.gestureTipTapLeft, symbol: "hand.point.up.left")
                        gesturePickerRow(.tipTapRight, label: strings.gestureTipTapRight, symbol: "hand.point.up")
                        gesturePickerRow(.twoFingerSwipeUp, label: strings.gestureTwoFingerUp, symbol: "arrow.up.circle")
                        gesturePickerRow(.twoFingerSwipeDown, label: strings.gestureTwoFingerDown, symbol: "arrow.down.circle")
                        gesturePickerRow(.threeFingerSwipeLeft, label: strings.gestureThreeFingerLeft, symbol: "arrow.left.circle")
                        gesturePickerRow(.threeFingerSwipeRight, label: strings.gestureThreeFingerRight, symbol: "arrow.right.circle")
                    }
                }
            }
        }
    }

    private func gesturePickerRow(_ gesture: MagicMouseSupport.GestureKind,
                                  label: String,
                                  symbol: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.purple)
                .frame(width: 18)
            Text(label)
                .font(.callout)
            Spacer()
            Picker(label, selection: Binding(
                get: { service.state.action(for: gesture) },
                set: { service.setAction($0, for: gesture) }
            )) {
                ForEach(MagicMouseSupport.GestureAction.allCases) { act in
                    Text(actionDisplayName(act)).tag(act)
                }
            }
            .labelsHidden()
            .controlSize(.small)
            .frame(width: 175)
        }
    }

    // MARK: - Visual Acceleration Curve & Sensitivity Editor

    private var accelerationCurveCard: some View {
        let st = service.state
        return SettingsCard(title: strings.curveSection) {
            VStack(alignment: .leading, spacing: 12) {
                SettingsRow(symbol: "chart.xyaxis.line",
                            title: strings.curveToggle,
                            badge: (st.customCurveEnabled && service.isRunning) ? strings.activeBadge : nil,
                            caption: strings.curveCaption,
                            iconTint: .blue) {
                    Toggle(strings.curveToggle, isOn: Binding(
                        get: { st.customCurveEnabled },
                        set: { val in
                            service.updateState { $0.customCurveEnabled = val }
                            if val && !permissions.accessibility { permissions.requestAccessibility() }
                        }
                    ))
                    .labelsHidden()
                }

                if st.customCurveEnabled {
                    Divider()

                    HStack(spacing: 8) {
                        ForEach(MagicMouseSupport.MouseCurvePreset.allCases) { preset in
                            let selected = st.activeCurvePreset == preset
                            Button {
                                service.updateState { $0.activeCurvePreset = preset }
                            } label: {
                                Text(curvePresetName(preset))
                                    .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                    .foregroundStyle(selected ? Color.white : Color.primary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                    .background(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(selected ? Color.accentColor : Color.primary.opacity(0.06))
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    AccelerationCurvePreviewChart(
                        preset: st.activeCurvePreset,
                        sensitivity: st.sensitivity
                    )
                    .frame(height: 92)

                    HStack(spacing: 12) {
                        Text(strings.sensitivityLabel)
                            .font(.callout)
                            .frame(width: 92, alignment: .leading)
                        Slider(
                            value: Binding(
                                get: { st.sensitivity },
                                set: { val in service.updateState { $0.sensitivity = val } }
                            ),
                            in: 0.35...2.5,
                            step: 0.05
                        )
                        .controlSize(.small)
                        Text(String(format: "%.2f×", locale: Locale(identifier: "en_US_POSIX"), st.sensitivity))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 44, alignment: .trailing)
                    }
                }
            }
        }
    }

    // MARK: - Side-Button Click-and-Drag Window Gestures

    private var dragGesturesCard: some View {
        let drag = service.state.dragGestures
        return SettingsCard(title: strings.dragSection) {
            VStack(alignment: .leading, spacing: 12) {
                SettingsRow(symbol: "arrow.up.and.down.and.arrow.left.and.right",
                            title: strings.dragToggle,
                            badge: (drag.enabled && service.isRunning) ? strings.activeBadge : nil,
                            caption: strings.dragCaption,
                            iconTint: .teal) {
                    Toggle(strings.dragToggle, isOn: Binding(
                        get: { drag.enabled },
                        set: { val in
                            service.updateState { $0.dragGestures.enabled = val }
                            if val && !permissions.accessibility { permissions.requestAccessibility() }
                        }
                    ))
                    .labelsHidden()
                }

                if drag.enabled {
                    Divider()

                    HStack {
                        Text(strings.dragButtonLabel)
                            .font(.callout)
                        Spacer()
                        Picker(strings.dragButtonLabel, selection: Binding(
                            get: { drag.buttonNumber },
                            set: { val in service.updateState { $0.dragGestures.buttonNumber = val } }
                        )) {
                            Text("Button 4 (Back)").tag(Int64(3))
                            Text("Button 5 (Forward)").tag(Int64(4))
                            Text("Middle Click (Button 3)").tag(Int64(2))
                        }
                        .labelsHidden()
                        .controlSize(.small)
                        .frame(width: 190)
                    }

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 8) {
                        dragDirectionPicker(label: strings.dragUpLabel, symbol: "arrow.up",
                                            selection: Binding(
                                                get: { drag.upAction },
                                                set: { val in service.updateState { $0.dragGestures.upAction = val } }
                                            ))
                        dragDirectionPicker(label: strings.dragDownLabel, symbol: "arrow.down",
                                            selection: Binding(
                                                get: { drag.downAction },
                                                set: { val in service.updateState { $0.dragGestures.downAction = val } }
                                            ))
                        dragDirectionPicker(label: strings.dragLeftLabel, symbol: "arrow.left",
                                            selection: Binding(
                                                get: { drag.leftAction },
                                                set: { val in service.updateState { $0.dragGestures.leftAction = val } }
                                            ))
                        dragDirectionPicker(label: strings.dragRightLabel, symbol: "arrow.right",
                                            selection: Binding(
                                                get: { drag.rightAction },
                                                set: { val in service.updateState { $0.dragGestures.rightAction = val } }
                                            ))
                    }
                }
            }
        }
    }

    private func dragDirectionPicker(label: String,
                                     symbol: String,
                                     selection: Binding<MagicMouseSupport.DragWindowAction>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(label, systemImage: symbol)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Picker(label, selection: selection) {
                ForEach(MagicMouseSupport.DragWindowAction.allCases) { action in
                    Text(dragActionDisplayName(action)).tag(action)
                }
            }
            .labelsHidden()
            .controlSize(.small)
            .frame(maxWidth: .infinity)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.04)))
    }

    // MARK: - Labels

    private func curvePresetName(_ preset: MagicMouseSupport.MouseCurvePreset) -> String {
        switch preset {
        case .linearGamer: return strings.presetLinearGamer
        case .windowsLike: return strings.presetWindowsLike
        case .macClassic: return strings.presetMacClassic
        case .precision: return strings.presetPrecision
        }
    }

    private func actionDisplayName(_ action: MagicMouseSupport.GestureAction) -> String {
        switch action {
        case .none: return "—"
        case .middleClick: return "Middle Click"
        case .previousTab: return "Previous Tab (⌃⇧Tab)"
        case .nextTab: return "Next Tab (⌃Tab)"
        case .navigateBack: return "Back (⌘[)"
        case .navigateForward: return "Forward (⌘])"
        case .missionControl: return "Mission Control"
        case .appExpose: return "App Exposé"
        case .spaceLeft: return "Space Left"
        case .spaceRight: return "Space Right"
        case .mediaPlayPause: return "Play / Pause"
        case .volumeUp: return "Volume Up"
        case .volumeDown: return "Volume Down"
        }
    }

    private func dragActionDisplayName(_ action: MagicMouseSupport.DragWindowAction) -> String {
        switch action {
        case .none: return "—"
        case .maximizeWindow: return "Maximize Window"
        case .centerWindow: return "Center Window"
        case .leftHalfWindow: return "Left Half"
        case .rightHalfWindow: return "Right Half"
        case .missionControl: return "Mission Control"
        case .spaceLeft: return "Space Left"
        case .spaceRight: return "Space Right"
        }
    }
}

/// Live vector response curve visualization showing input hand speed (X) vs
/// output pointer speed (Y) with a subtle reference 1:1 linear diagonal.
private struct AccelerationCurvePreviewChart: View {
    let preset: MagicMouseSupport.MouseCurvePreset
    let sensitivity: Double

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let maxY = 2.6

            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.primary.opacity(0.04))

                // Subtle grid & 1:1 reference line
                Path { path in
                    for frac in [0.25, 0.5, 0.75] {
                        let y = h * CGFloat(1.0 - frac)
                        path.move(to: CGPoint(x: 8, y: y))
                        path.addLine(to: CGPoint(x: w - 8, y: y))
                    }
                }
                .stroke(Color.primary.opacity(0.06), lineWidth: 0.5)

                Path { path in
                    path.move(to: CGPoint(x: 8, y: h - 8))
                    path.addLine(to: CGPoint(x: w - 8, y: h - 8 - (h - 16) * CGFloat(1.0 / maxY)))
                }
                .stroke(Color.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))

                // Active curve
                Path { path in
                    let steps = 40
                    for i in 0...steps {
                        let t = Double(i) / Double(steps)
                        let outSpeed = min(maxY, t * preset.gain(forNormalizedSpeed: t) * sensitivity)
                        let px = 8 + (w - 16) * CGFloat(t)
                        let py = (h - 8) - (h - 16) * CGFloat(outSpeed / maxY)
                        if i == 0 {
                            path.move(to: CGPoint(x: px, y: py))
                        } else {
                            path.addLine(to: CGPoint(x: px, y: py))
                        }
                    }
                }
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            }
        }
    }
}
