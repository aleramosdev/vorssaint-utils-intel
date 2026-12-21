// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Panel section with one brightness slider per adjustable display. Values
/// refresh whenever the section appears, so changes made with the keyboard,
/// in System Settings or on the monitor itself are picked up.
struct BrightnessSection: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = BrightnessService.shared
    @ObservedObject private var permissions = Permissions.shared
    @AppStorage(DefaultsKey.brightnessOSDEnabled) private var brightnessOSDEnabled = false
    @AppStorage(DefaultsKey.brightnessKeysEnabled) private var brightnessKeysEnabled = false
    @State private var optionsExpanded = false
    var collapsible = true

    private var strings: BrightnessFeatureStrings { FeatureStrings.brightness(l10n.language) }

    var body: some View {
        PanelSection(.brightness, title: strings.pageTitle, collapsible: collapsible) {
            VStack(alignment: .leading, spacing: 10) {
                if service.displays.isEmpty {
                    Text(strings.noDisplays)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(service.displays) { display in
                        row(display)
                    }
                }
                if let failure = service.displayControlFailure {
                    Text(displayControlFailureText(failure, strings: strings))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.red)
                }
                if service.keyboardLightEnabled != nil {
                    Divider()
                    keyboardLightRow
                }
                if service.brightnessOSDSupported {
                    Divider()
                    Toggle(strings.osdToggle, isOn: $brightnessOSDEnabled)
                        .font(.system(size: 10.5, weight: .medium))
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .help(strings.osdCaption)
                        .onChange(of: brightnessOSDEnabled) { _, isOn in
                            if isOn { permissions.requestAccessibility() }
                            service.syncWithPreferences()
                        }
                }
                if AppFeature.extraBrightness.isAvailable {
                    Divider()
                    ExtraBrightnessPanelToggle()
                }
                if AppFeature.displayStudio.isAvailable {
                    Divider()
                    DisplayStudioPanelQuickRow()
                }
                Divider()
                optionsDisclosure
            }
            .panelCard()
            .onAppear {
                service.refresh()
                service.refreshKeyboardLight()
            }
        }
    }

    private var optionsDisclosure: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                optionsExpanded.toggle()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 12)
                        .rotationEffect(.degrees(optionsExpanded ? 90 : 0))
                    Text(l10n.s.keepAwakeOptions)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if optionsExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle(strings.keysToggle, isOn: $brightnessKeysEnabled)
                        .onChange(of: brightnessKeysEnabled) { _, isOn in
                            if isOn { permissions.requestAccessibility() }
                            service.syncWithPreferences()
                        }
                    Text(strings.keysCaption)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if brightnessKeysEnabled, !permissions.accessibility {
                        Button {
                            permissions.openAccessibilitySettings()
                        } label: {
                            Label(l10n.s.permissionOpenSettings, systemImage: "hand.raised")
                        }
                        .buttonStyle(.link)
                    }
                    DisplayBrightnessShortcutControls()
                }
                .font(.system(size: 11.5, weight: .medium))
                .toggleStyle(.checkbox)
                .controlSize(.small)
                .padding(.leading, 19)
            }
        }
    }

    private func row(_ display: BrightnessDisplay) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: display.isBuiltIn ? "laptopcomputer" : "display")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                Text(display.label)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                if display.isActive, display.method != nil {
                    Text("\(Int((display.brightness * 100).rounded()))%")
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                } else if !display.isActive {
                    Text(strings.displayOff)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                DisplayPowerButton(display: display, compact: true)
            }
            if display.isActive, display.method != nil {
                Slider(value: brightnessBinding(display), in: 0...1)
                    .controlSize(.small)
                    .disabled(service.isDisplayPending(display.id))
                    .accessibilityLabel(display.label)
            }
            SoftwareDimmingButton(display: display, compact: true)
            if display.isActive, let audio = display.audio {
                MonitorSpeakerVolumeRow(displayName: display.label, audio: audio, strings: strings, compact: true)
            }
        }
    }

    /// Sits with the display sliders because it is the same control. The
    /// Quick toggles switch stays the place to flip it off and back on, and
    /// the slider reaches 0, so the row carries no switch of its own.
    private var keyboardLightRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "keyboard")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                Text(strings.keyboardLight)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("\(Int(((service.keyboardLightLevel ?? 0) * 100).rounded()))%")
                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Slider(value: keyboardLightBinding, in: 0...1,
                   onEditingChanged: service.keyboardLightDragChanged)
                .controlSize(.small)
                .accessibilityLabel(strings.keyboardLight)
        }
    }

    private var keyboardLightBinding: Binding<Double> {
        Binding(get: { Double(service.keyboardLightLevel ?? 0) },
                set: { service.setKeyboardLightLevel(Float($0)) })
    }

    private func brightnessBinding(_ display: BrightnessDisplay) -> Binding<Double> {
        Binding(get: { display.brightness },
                set: { service.setBrightness($0, for: display.id,
                                             showOSD: brightnessOSDEnabled) })
    }
}

struct MonitorSpeakerVolumeRow: View {
    let displayName: String
    let audio: BrightnessDisplay.Audio
    let strings: BrightnessFeatureStrings
    let compact: Bool
    @State private var feedback = SpeakerSliderFeedback { BrightnessService.shared.sliderFeedbackOutput }

    var body: some View {
        HStack(spacing: compact ? 6 : 12) {
            if let muted = audio.muted {
                Button {
                    BrightnessService.shared.requestSpeakers(.set(volume: nil, muted: !muted), target: audio.target)
                } label: {
                    Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: compact ? 10 : 12, weight: .semibold))
                        .foregroundStyle(muted ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                        .frame(width: 16)
                }
                .buttonStyle(.plain)
                .disabled(!audio.canToggleMute)
                .help(muted ? strings.unmute : strings.mute)
                .accessibilityLabel("\(displayName): \(muted ? strings.unmute : strings.mute)")
            } else {
                Image(systemName: "speaker.wave.2.fill")
                    .font(.system(size: compact ? 10 : 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
            }
            Slider(value: Binding(get: { audio.volume }, set: { volume in
                let request = feedback.request()
                BrightnessService.shared.requestSpeakers(.set(volume: volume, muted: nil),
                                                         target: audio.target, sliderFeedback: request)
            }), in: 0...1, onEditingChanged: feedback.editingChanged)
                .controlSize(compact ? .small : .regular)
                .accessibilityLabel("\(displayName) \(strings.volumeLabel)")
            Text("\(Int((audio.volume * 100).rounded()))%")
                .font(compact ? .system(size: 10, weight: .semibold).monospacedDigit() : .body.monospacedDigit())
                .foregroundStyle(.secondary)
                .fixedSize()
                .frame(minWidth: compact ? 30 : 52, alignment: .trailing)
        }
        .onChange(of: audio.target) { _, _ in feedback.cancel() }
        .onDisappear { feedback.cancel() }
    }
}

private struct ExtraBrightnessPanelToggle: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = ExtraBrightnessService.shared
    @AppStorage(DefaultsKey.extraBrightnessEnabled) private var enabled = false

    var body: some View {
        Toggle(l10n.s.extraBrightnessName, isOn: $enabled)
            .font(.system(size: 10.5, weight: .medium))
            .toggleStyle(.switch)
            .controlSize(.mini)
            .disabled(!service.supported && !enabled)
            .help(service.supported ? l10n.s.extraBrightnessCaption : l10n.s.extraBrightnessUnsupported)
            .onChange(of: enabled) { _, _ in service.syncWithPreferences() }
            .onAppear { service.syncWithPreferences() }
    }
}

private struct DisplayStudioPanelQuickRow: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var studio = DisplayStudioService.shared
    @ObservedObject private var virtualDisplays = VirtualDisplayManager.shared
    @ObservedObject private var imageEngine = DisplayImageEngine.shared
    @ObservedObject private var pip = DisplayPiPService.shared
    @State private var expanded = false
    @State private var draggingResolutionStopByID: [CGDirectDisplayID: Double] = [:]

    private var strings: DisplayStudioStrings { FeatureStrings.displayStudio(l10n.language) }
    private var pro: DisplayStudioProStrings { FeatureStrings.displayStudioPro(l10n.language) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Button {
                    expanded.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(expanded ? 90 : 0))
                        Image(systemName: "display.2")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text(strings.pageTitle)
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer(minLength: 4)

                if !studio.profiles.isEmpty {
                    Menu {
                        ForEach(studio.profiles) { profile in
                            Button(profile.name) {
                                studio.applyProfile(profile)
                            }
                        }
                    } label: {
                        Image(systemName: "rectangle.3.group")
                            .font(.system(size: 10.5))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help(strings.profilesSection)
                }

                Button {
                    SettingsRouter.shared.request(FeatureSettingsDestination(.displayStudio))
                    appDelegate()?.openSettingsWindow()
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 10.5))
                }
                .buttonStyle(.plain)
                .help(strings.pageTitle)
            }

            if let pending = studio.pendingModeConfirmation {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.orange)
                        Text(String(
                            format: strings.confirmModeBannerFormat,
                            pending.appliedMode.resolutionLabel,
                            pending.displayName,
                            pending.secondsRemaining
                        ))
                        .font(.system(size: 9.5, weight: .medium))
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(spacing: 6) {
                        Button(strings.revertResolutionButton) {
                            studio.revertPendingMode()
                        }
                        .controlSize(.mini)
                        Spacer(minLength: 4)
                        Button(strings.keepResolutionButton) {
                            studio.confirmPendingMode()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.mini)
                    }
                }
                .padding(7)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 7))
            }

            if expanded {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(studio.displays) { display in
                        menuDisplayQuickCard(display)
                    }

                    if !studio.disconnectedDisplays.isEmpty {
                        ForEach(studio.disconnectedDisplays) { record in
                            HStack(spacing: 6) {
                                Image(systemName: "display.trianglebadge.exclamationmark")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.orange)
                                Text(record.name)
                                    .font(.system(size: 10))
                                    .lineLimit(1)
                                Spacer()
                                Button(pro.reconnectDisplayButton) {
                                    studio.reconnectDisplay(record.id)
                                }
                                .controlSize(.mini)
                            }
                        }
                    }

                    if !virtualDisplays.savedSpecs.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(strings.tabVirtual)
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                            ForEach(virtualDisplays.savedSpecs) { spec in
                                let connected = virtualDisplays.isConnected(specID: spec.id)
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(connected ? Color.purple : Color.secondary.opacity(0.4))
                                        .frame(width: 6, height: 6)
                                    Text(spec.name)
                                        .font(.system(size: 10))
                                        .lineLimit(1)
                                    Spacer()
                                    Button(connected ? pro.disconnectButton : pro.connectButton) {
                                        if connected {
                                            virtualDisplays.disconnect(id: spec.id, removeSavedSpec: false)
                                        } else {
                                            virtualDisplays.connectSavedSpec(spec)
                                        }
                                    }
                                    .controlSize(.mini)
                                }
                            }
                        }
                    }
                }
                .padding(.top, 2)
            }
        }
        .onAppear {
            studio.start()
            if studio.displays.isEmpty { studio.refresh(probeDDC: false) }
        }
    }

    private func menuDisplayQuickCard(_ display: DisplayStudioService.ManagedDisplay) -> some View {
        let stops = display.info.sliderStops
        let instantActive = virtualDisplays.activeVirtualMirroring(physicalDisplayID: display.id) != nil
        let blackoutOn = imageEngine.adjustment(for: display.info.fingerprint).filterMode == .blackout

        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: display.info.isBuiltIn ? "laptopcomputer" : (display.info.isVirtual ? "rectangle.dashed" : "display"))
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(display.info.isVirtual ? .purple : .secondary)
                Text(display.info.name)
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let cur = display.info.currentMode {
                    Menu {
                        ForEach(display.info.allGroupedResolutions) { option in
                            Button {
                                studio.applyMode(option.bestMode, to: display.id)
                            } label: {
                                Text("\(option.width)×\(option.height)\(option.isHiDPI ? " HiDPI" : " 1x") · \(option.bestMode.refreshLabel)")
                            }
                        }
                    } label: {
                        Text("\(cur.width)×\(cur.height)\(cur.isHiDPI ? " HiDPI" : "")")
                            .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
            }

            if stops.count >= 2 {
                let currentIdx = DisplayStudioSupport.sliderIndex(for: display.info.currentMode, in: stops)
                let previewVal = draggingResolutionStopByID[display.id]
                let previewIdx = min(max(Int((previewVal ?? Double(currentIdx)).rounded()), 0), stops.count - 1)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Image(systemName: "textformat.size.larger")
                            .font(.system(size: 8.5))
                            .foregroundStyle(.secondary)
                        Slider(
                            value: Binding(
                                get: { draggingResolutionStopByID[display.id] ?? Double(currentIdx) },
                                set: { draggingResolutionStopByID[display.id] = $0 }
                            ),
                            in: 0...Double(stops.count - 1),
                            step: 1,
                            onEditingChanged: { editing in
                                guard !editing else { return }
                                let finalVal = draggingResolutionStopByID.removeValue(forKey: display.id) ?? Double(currentIdx)
                                let idx = min(max(Int(finalVal.rounded()), 0), stops.count - 1)
                                guard idx != currentIdx else { return }
                                studio.applyMode(stops[idx].bestMode, to: display.id)
                            }
                        )
                        .controlSize(.mini)
                        Image(systemName: "textformat.size.smaller")
                            .font(.system(size: 8.5))
                            .foregroundStyle(.secondary)
                    }
                    if previewVal != nil {
                        let stop = stops[previewIdx]
                        Text("\(stop.width)×\(stop.height)\(stop.isHiDPI ? " HiDPI" : " 1x")")
                            .font(.system(size: 8.5).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if display.ddc.isSupported {
                HStack(spacing: 6) {
                    Image(systemName: "circle.lefthalf.filled")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                    Slider(
                        value: Binding(
                            get: { display.ddc.contrast ?? 0.5 },
                            set: { studio.setContrast($0, for: display.id) }
                        ),
                        in: 0...1
                    )
                    .controlSize(.mini)
                    Text("\(Int(((display.ddc.contrast ?? 0.5) * 100).rounded()))%")
                        .font(.system(size: 9).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 26, alignment: .trailing)
                }
            }

            HStack(spacing: 6) {
                if !display.info.isVirtual && virtualDisplays.isSupported {
                    Button {
                        virtualDisplays.toggleInstantHiDPI(for: display.info)
                    } label: {
                        Image(systemName: instantActive ? "sparkles.rectangle.stack.fill" : "sparkles.rectangle.stack")
                            .font(.system(size: 10))
                            .foregroundStyle(instantActive ? Color.purple : .secondary)
                    }
                    .buttonStyle(.plain)
                    .help(pro.instantHiDPIButton)
                }

                Button {
                    pip.openDisplayPiP(displayID: display.id, displayName: display.info.name, isVirtual: display.info.isVirtual)
                } label: {
                    Image(systemName: "pip.enter")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(strings.pipOpenDisplayButton)

                Button {
                    imageEngine.toggleBlackout(displayID: display.id, fingerprint: display.info.fingerprint)
                } label: {
                    Image(systemName: blackoutOn ? "moon.fill" : "moon")
                        .font(.system(size: 10))
                        .foregroundStyle(blackoutOn ? Color.orange : .secondary)
                }
                .buttonStyle(.plain)
                .help(strings.filterBlackout)

                Button {
                    let nextRot: DisplayStudioSupport.Rotation
                    switch display.info.rotation {
                    case .deg0: nextRot = .deg90
                    case .deg90: nextRot = .deg180
                    case .deg180: nextRot = .deg270
                    case .deg270: nextRot = .deg0
                    }
                    studio.setRotation(nextRot, for: display.id)
                } label: {
                    Image(systemName: "rotate.right")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(strings.rotationLabel)

                if display.ddc.isSupported {
                    Menu {
                        ForEach(DisplayStudioSupport.InputSource.allCases) { source in
                            Button(studio.labelForInput(source.rawValue, on: display.info.fingerprint)) {
                                studio.setInputSource(source.rawValue, for: display.id)
                            }
                        }
                    } label: {
                        Image(systemName: "cable.connector")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help(strings.inputSourceLabel)
                }

                Spacer(minLength: 2)

                if !display.info.isVirtual && studio.displays.count > 1 && DisplayModeEngine.isSoftDisconnectSupported {
                    Button {
                        studio.softDisconnectDisplay(display.id)
                    } label: {
                        Image(systemName: "power")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(pro.disconnectDisplayButton)
                }
            }
        }
        .padding(7)
        .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 7))
    }
}

/// Shared routing choice, on every surface that shows the display rows: the
/// slider is just as dead on the Energy page as in the panel, so the way out
/// has to be there too.
///
/// On readable DDC displays, the choice extends the slider below the panel's
/// hardware minimum and is offered in Settings. On write-only DDC paths, it
/// keeps the existing fallback to software control on both surfaces (issue
/// #1589). Either choice stays visible until cleared.
///
/// A readable DDC display can also be moved to software control by hand in
/// Settings. Some monitors answer reads but black out on brightness writes,
/// and the only way to stop sending them is to leave DDC (issue #3621).
struct SoftwareDimmingButton: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = BrightnessService.shared
    let display: BrightnessDisplay
    var compact = false

    private var strings: BrightnessFeatureStrings { FeatureStrings.brightness(l10n.language) }
    private var extendedChosen: Bool { service.extendedDimmingPreferred.contains(display.id) }
    private var softwareChosen: Bool { service.softwareDimmingPreferred.contains(display.id) }
    private var chosen: Bool { extendedChosen || softwareChosen }
    private var usesExtendedDimming: Bool {
        !softwareChosen && (extendedChosen || (display.method == .ddc && display.readable))
    }

    private var offered: Bool {
        guard display.isActive, !display.isBuiltIn, display.canChooseDimming else { return false }
        if chosen { return true }
        guard display.method == .ddc else { return false }
        // The panel keeps only the write-only way out; extra dimming is
        // offered in Settings and joins the panel once it is on.
        return !(compact && display.readable)
    }

    /// The opt-out from DDC for a readable monitor. Settings only, and only
    /// while no other choice is on: once chosen, the main button carries it.
    private var pictureDimmingOffered: Bool {
        guard !compact, !chosen, display.isActive, !display.isBuiltIn,
              display.canChooseDimming else { return false }
        return display.method == .ddc && display.readable
    }

    var body: some View {
        if offered {
            choice(usesExtendedDimming ? strings.extendedDimming : strings.softwareDimming,
                   chosen: chosen) {
                if usesExtendedDimming {
                    service.setExtendedDimmingPreferred(!extendedChosen, for: display.id)
                } else {
                    service.setSoftwareDimmingPreferred(!softwareChosen, for: display.id)
                }
            }
        }
        if pictureDimmingOffered {
            choice(strings.softwareDimming, chosen: false) {
                service.setSoftwareDimmingPreferred(true, for: display.id)
            }
        }
    }

    private func choice(_ title: String, chosen: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: compact ? 4 : 5) {
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle.lefthalf.filled")
                    .font(.system(size: compact ? 9.5 : 11, weight: .semibold))
                Text(title)
                    .font(.system(size: compact ? 10 : 12, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(chosen ? Color.accentColor : Color.secondary)
        }
        .buttonStyle(.plain)
        .disabled(service.isDisplayPending(display.id))
        .accessibilityLabel("\(display.label): \(title)")
    }
}

/// Shared power affordance used by Settings and the menu bar panel. It stays
/// icon-only in the row, with a localized tooltip and accessibility label.
struct DisplayPowerButton: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = BrightnessService.shared
    let display: BrightnessDisplay
    var compact = false

    private var strings: BrightnessFeatureStrings { FeatureStrings.brightness(l10n.language) }
    private var pending: Bool { service.isDisplayPending(display.id) }
    private var enabled: Bool { service.canToggleDisplay(display) }

    private var label: String {
        if !service.displaySwitchingAvailable { return strings.switchUnavailable }
        if display.isActive, !enabled { return strings.lastDisplayCaption }
        return display.isActive ? strings.turnOffDisplay : strings.turnOnDisplay
    }

    var body: some View {
        Group {
            if pending {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: compact ? 16 : 20, height: 18)
                    .accessibilityLabel(label)
            } else {
                Button {
                    service.toggleDisplay(display)
                } label: {
                    Image(systemName: display.isActive ? "power" : "power.circle.fill")
                        .font(.system(size: compact ? 10.5 : 12, weight: .semibold))
                        .foregroundStyle(display.isActive ? AnyShapeStyle(.secondary)
                                                         : AnyShapeStyle(.green))
                        .frame(width: compact ? 16 : 20, height: 18)
                }
                .buttonStyle(.plain)
                .disabled(!enabled)
                .help(label)
                .accessibilityLabel(label)
            }
        }
    }
}

func displayControlFailureText(_ failure: BrightnessService.DisplayControlFailure,
                               strings: BrightnessFeatureStrings) -> String {
    switch failure {
    case .unavailable: return strings.switchUnavailable
    case .lastActive: return strings.lastDisplayCaption
    case .failed: return strings.switchFailed
    case .closedLid: return strings.openLidToEnable
    }
}
