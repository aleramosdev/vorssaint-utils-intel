// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreGraphics
import SwiftUI
import UniformTypeIdentifiers

/// Complete Display Studio Pro settings interface across 4 native tabs:
/// Displays (Visual Arrangement, Instant HiDPI, Intel/AS DDC + Raw VCP,
/// ColorSync ICC, Soft Disconnect, Custom HiDPI + Force RGB + EDID Inspector),
/// Virtual Displays (Custom W×H, 30–120 Hz, Connect/Disconnect, Fullscreen Stream),
/// Color & HDR (Presets, Sub-Zero Dimming, Kelvin, Gamma, LUT),
/// and Picture-in-Picture & Topology Profiles.
struct DisplayStudioSettings: View {
    enum StudioTab: String, CaseIterable, Identifiable {
        case displays, virtual, color, pipProfiles
        var id: String { rawValue }
    }

    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var studio = DisplayStudioService.shared
    @ObservedObject private var virtualDisplays = VirtualDisplayManager.shared
    @ObservedObject private var imageEngine = DisplayImageEngine.shared
    @ObservedObject private var pipService = DisplayPiPService.shared

    @AppStorage(DefaultsKey.displayStudioAutoProfileEnabled) private var autoProfileEnabled = true
    @AppStorage(DefaultsKey.displayStudioNightScheduleEnabled) private var nightScheduleEnabled = false
    @AppStorage(DefaultsKey.displayStudioNightUseSolarSchedule) private var nightUseSolarSchedule = false
    @AppStorage(DefaultsKey.displayStudioNightKelvin) private var nightKelvin = 3800.0
    @AppStorage(DefaultsKey.displayStudioNightStartHour) private var nightStartHour = 21
    @AppStorage(DefaultsKey.displayStudioNightEndHour) private var nightEndHour = 7
    @AppStorage(DefaultsKey.extraBrightnessExternalEnabled) private var extraBrightnessExternal = true
    @AppStorage(DefaultsKey.brightnessSyncAcrossDisplays) private var brightnessSyncAcrossDisplays = false

    @State private var selectedTab: StudioTab = .displays
    @State private var newProfileName = ""
    @State private var aliasEditorDisplay: DisplayStudioService.ManagedDisplay?

    // Per-display UI expansion & custom override editors
    @State private var draggingResolutionStopByID: [CGDirectDisplayID: Double] = [:]
    @State private var pendingFactoryResetDisplayID: CGDirectDisplayID?
    @State private var showAllModesByID: [CGDirectDisplayID: Bool] = [:]
    @State private var customResByID: [CGDirectDisplayID: [DisplayEDIDSupport.CustomOverrideResolution]] = [:]
    @State private var forceRGBByID: [CGDirectDisplayID: Bool] = [:]
    @State private var customWidthInputByID: [CGDirectDisplayID: String] = [:]
    @State private var customHeightInputByID: [CGDirectDisplayID: String] = [:]
    @State private var customHiDPIFlagByID: [CGDirectDisplayID: Bool] = [:]
    @State private var edidExpandedByID: [CGDirectDisplayID: Bool] = [:]
    @State private var rawVCPExpandedByID: [CGDirectDisplayID: Bool] = [:]
    @State private var rawVCPCodeByID: [CGDirectDisplayID: String] = [:]
    @State private var rawVCPValueByID: [CGDirectDisplayID: String] = [:]
    @State private var rawVCPResultByID: [CGDirectDisplayID: String] = [:]

    // Virtual display creation form state
    @State private var virtualPreset: DisplayImageSupport.VirtualDisplayPreset = .fullHD169
    @State private var virtualName = ""
    @State private var virtualCustomWidth = "1920"
    @State private var virtualCustomHeight = "1080"
    @State private var virtualHiDPI = true
    @State private var virtualRefreshHz: Double = 60
    @State private var virtualConnectOnLaunch = false
    @State private var virtualMirrorTargetID: CGDirectDisplayID = kCGNullDirectDisplay

    // PiP launch options
    @State private var pipFPS = 60

    private var strings: DisplayStudioStrings { FeatureStrings.displayStudio(l10n.language) }
    private var pro: DisplayStudioProStrings { FeatureStrings.displayStudioPro(l10n.language) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                if studio.lastStatusMessage == "reset-all-done" || studio.lastStatusMessage == "reset-display-done" {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Color.green)
                        Text(pro.resetAllDisplaysDone)
                            .font(.callout.weight(.medium))
                            .foregroundStyle(Color.green)
                        Spacer()
                    }
                    .padding(10)
                    .background(Color.green.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                if let pending = studio.pendingModeConfirmation {
                    confirmationBanner(pending)
                }
                Picker("", selection: $selectedTab) {
                    Text(strings.tabDisplays).tag(StudioTab.displays)
                    Text(strings.tabVirtual).tag(StudioTab.virtual)
                    Text(strings.tabColor).tag(StudioTab.color)
                    Text(strings.tabPiPProfiles).tag(StudioTab.pipProfiles)
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                switch selectedTab {
                case .displays:
                    displaysTab
                case .virtual:
                    virtualTab
                case .color:
                    colorTab
                case .pipProfiles:
                    pipAndProfilesTab
                }
            }
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
            .padding(22)
        }
        .toggleStyle(.switch)
        .onAppear {
            studio.start()
            studio.refresh(probeDDC: true)
        }
        .sheet(item: $aliasEditorDisplay) { display in
            inputAliasSheet(for: display)
        }
        .confirmationDialog(
            pro.factoryResetButton,
            isPresented: Binding(
                get: { pendingFactoryResetDisplayID != nil },
                set: { if !$0 { pendingFactoryResetDisplayID = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(pro.factoryResetButton, role: .destructive) {
                if let id = pendingFactoryResetDisplayID {
                    studio.resetMonitorFactoryDefaults(for: id)
                }
                pendingFactoryResetDisplayID = nil
            }
            Button(l10n.s.mediaCancel, role: .cancel) {
                pendingFactoryResetDisplayID = nil
            }
        } message: {
            Text(pro.rawVCPSection)
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(strings.pageTitle).font(.title2.bold())
                Text(strings.pageSubtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            HStack(spacing: 8) {
                Button(role: .destructive) {
                    studio.resetAllDisplaysToMacOSDefaults()
                } label: {
                    Label(pro.resetAllDisplaysButton, systemImage: "arrow.counterclockwise.circle.fill")
                }
                .buttonStyle(.bordered)
                .tint(.red)
                .controlSize(.small)

                Button {
                    studio.refresh(probeDDC: true)
                } label: {
                    Label(strings.refreshDisplays, systemImage: "arrow.clockwise")
                }
                .controlSize(.small)
                .disabled(studio.isProbingDDC)
            }
        }
    }

    private func confirmationBanner(_ pending: DisplayStudioService.PendingModeConfirmation) -> some View {
        SettingsCard {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.title3)
                Text(String(
                    format: strings.confirmModeBannerFormat,
                    pending.appliedMode.resolutionLabel,
                    pending.displayName,
                    pending.secondsRemaining
                ))
                .font(.callout.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button(strings.revertResolutionButton) {
                    studio.revertPendingMode()
                }
                .controlSize(.small)
                Button(strings.keepResolutionButton) {
                    studio.confirmPendingMode()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
    }

    // MARK: - Tab 1: Displays (Arrangement + Per-Display Pro Controls)

    @ViewBuilder
    private var displaysTab: some View {
        if studio.displays.count >= 2 {
            arrangementCard
        }

        if !studio.disconnectedDisplays.isEmpty {
            disconnectedDisplaysCard
        }

        if studio.displays.isEmpty {
            SettingsCard {
                Text(strings.noDisplays)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        } else {
            ForEach(studio.displays) { display in
                displayCard(display)
            }
        }
    }

    private var arrangementCard: some View {
        SettingsCard(title: pro.arrangementTitle) {
            VStack(alignment: .leading, spacing: 10) {
                DisplayArrangementPreview(displays: studio.displays)
                    .frame(height: 124)

                HStack(spacing: 8) {
                    Button(pro.sideBySideButton) {
                        studio.applyArrangement(.sideBySideLeftToRight)
                    }
                    .controlSize(.small)
                    Button(pro.stackedButton) {
                        studio.applyArrangement(.stackedTopToBottom)
                    }
                    .controlSize(.small)
                    Button(pro.mirrorAllButton) {
                        studio.applyArrangement(.mirrorAllToMain)
                    }
                    .controlSize(.small)
                    Button(pro.extendAllButton) {
                        studio.applyArrangement(.extendAll)
                    }
                    .controlSize(.small)
                    Spacer()
                }

                Divider()

                SettingsRow(symbol: "sun.max.fill",
                            title: pro.syncBrightnessToggle,
                            caption: pro.syncBrightnessCaption,
                            iconTint: .cyan) {
                    Toggle(pro.syncBrightnessToggle, isOn: $brightnessSyncAcrossDisplays)
                        .labelsHidden()
                }
            }
        }
    }

    private var disconnectedDisplaysCard: some View {
        SettingsCard(title: pro.disconnectedSection) {
            ForEach(studio.disconnectedDisplays) { record in
                HStack(spacing: 10) {
                    Image(systemName: record.isBuiltIn ? "laptopcomputer" : "display")
                        .foregroundStyle(.secondary)
                    Text(record.name)
                        .font(.callout.weight(.medium))
                    Spacer()
                    Button(pro.reconnectDisplayButton) {
                        studio.reconnectDisplay(record.id)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
        }
    }

    private func displayCard(_ display: DisplayStudioService.ManagedDisplay) -> some View {
        let instantHiDPIActive = virtualDisplays.activeVirtualMirroring(physicalDisplayID: display.id) != nil
            || virtualDisplays.hasPersistentInstantHiDPI(fingerprint: display.info.fingerprint)
            || (display.info.mirrorSourceID.map { virtualDisplays.activeDisplayIDs.contains($0) } ?? false)
        let alreadyNativeBuiltInRetina = display.info.isBuiltIn && display.info.modes.contains(where: \.isHiDPI)
        return SettingsCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: display.info.isBuiltIn ? "laptopcomputer" : "display")
                        .font(.title3)
                        .foregroundStyle(.tint)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Text(display.info.name)
                                .font(.headline)
                            if display.info.isBuiltIn {
                                badge(strings.builtInBadge, tint: .secondary)
                            }
                            if display.info.isVirtual {
                                badge(strings.virtualBadge, tint: .purple)
                            }
                            if display.info.isMain {
                                badge(strings.mainBadge, tint: .accentColor)
                            }
                            if display.info.isMirrored {
                                badge(strings.mirroredBadge, tint: .orange)
                            }
                            if instantHiDPIActive {
                                badge(pro.instantHiDPIActiveBadge, tint: .purple)
                            }
                            if display.ddc.isSupported {
                                badge(display.ddc.isIntelI2C ? strings.ddcIntelBadge : strings.ddcAppleBadge,
                                      tint: .green)
                            }
                        }
                        if let current = display.info.currentMode {
                            let edidSuffix: String = {
                                guard let edid = display.info.edid else { return "" }
                                var parts: [String] = []
                                if let diag = edid.diagonalInches {
                                    parts.append(String(format: "%.1f\"", locale: Locale(identifier: "en_US_POSIX"), diag))
                                }
                                if let ppi = edid.computedPPI(pixelWidth: display.info.nativePixelWidth,
                                                              pixelHeight: display.info.nativePixelHeight) {
                                    parts.append("\(ppi) PPI")
                                }
                                if let bits = edid.colorBitDepth {
                                    parts.append("\(bits)-bit")
                                }
                                return parts.isEmpty ? "" : " · " + parts.joined(separator: " · ")
                            }()
                            Text("\(current.resolutionLabel) (\(current.isHiDPI ? "HiDPI 2x" : "1x") · \(current.refreshLabel) · \(current.aspectLabel))\(edidSuffix)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 6)
                }

                // Quick action strip per monitor
                HStack(spacing: 8) {
                    if !display.info.isVirtual && virtualDisplays.isSupported && (instantHiDPIActive || !alreadyNativeBuiltInRetina) {
                        Button(role: instantHiDPIActive ? .destructive : nil) {
                            virtualDisplays.toggleInstantHiDPI(for: display.info)
                        } label: {
                            Label(instantHiDPIActive ? pro.disableInstantHiDPIButton : pro.instantHiDPIButton,
                                  systemImage: instantHiDPIActive ? "xmark.circle.fill" : "sparkles.rectangle.stack")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .tint(instantHiDPIActive ? .red : .purple)
                    }

                    Button {
                        studio.resetDisplayToMacOSDefaults(display.id)
                    } label: {
                        Label(pro.resetDisplayButton, systemImage: "arrow.counterclockwise")
                    }
                    .controlSize(.small)

                    Button {
                        pipService.openDisplayPiP(
                            displayID: display.id,
                            displayName: display.info.name,
                            isVirtual: display.info.isVirtual,
                            targetFPS: pipFPS
                        )
                    } label: {
                        Label(strings.pipOpenDisplayButton, systemImage: "pip.enter")
                    }
                    .controlSize(.small)

                    if !display.info.isMain && studio.displays.count > 1 {
                        Button(strings.makeMainButton) {
                            studio.setPrimaryDisplay(display.id)
                        }
                        .controlSize(.small)
                    }

                    Spacer()

                    if !display.info.isVirtual && studio.displays.count > 1 && DisplayModeEngine.isSoftDisconnectSupported {
                        Button(role: .destructive) {
                            studio.softDisconnectDisplay(display.id)
                        } label: {
                            Label(pro.disconnectDisplayButton, systemImage: "power")
                        }
                        .controlSize(.small)
                    }
                }

                Divider()

                resolutionControls(for: display)

                HStack(spacing: 16) {
                    refreshRatePicker(for: display)
                    rotationPicker(for: display)
                }

                if studio.displays.count > 1 {
                    mirroringRow(for: display)
                }

                if !studio.installedICCProfiles.isEmpty {
                    iccProfileRow(for: display)
                }

                if display.ddc.isSupported {
                    Divider()
                    ddcControls(for: display)
                }

                // Available for BOTH internal AND external physical displays!
                if !display.info.isVirtual && display.info.overrideFilePath != nil {
                    Divider()
                    edidOverrideSection(for: display)
                }
            }
        }
    }

    @ViewBuilder
    private func resolutionControls(for display: DisplayStudioService.ManagedDisplay) -> some View {
        // When Instant HiDPI is active on a physical display, route the visual
        // scale picker and slider directly to its mirrored Virtual HiDPI display
        // so the user controls HiDPI scale seamlessly on the physical monitor card.
        let virtualMirror = virtualDisplays.activeVirtualMirroring(physicalDisplayID: display.id)
        let targetDisplay: DisplayStudioService.ManagedDisplay = {
            if let virtualMirror,
               let managedVirtual = studio.displays.first(where: { $0.id == virtualMirror.displayID }) {
                return managedVirtual
            }
            return display
        }()
        let stops = targetDisplay.info.sliderStops
        let visualStops = DisplayStudioSupport.visualScaleStops(from: stops, currentMode: targetDisplay.info.currentMode, maxCount: 5)
        let showAll = showAllModesByID[targetDisplay.id] ?? false
        let menuOptions = showAll ? targetDisplay.info.allGroupedResolutions : targetDisplay.info.groupedResolutions

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(strings.resolutionSection)
                        .font(.subheadline.weight(.semibold))
                    if virtualMirror != nil {
                        Text(pro.instantHiDPIAutoReconnectNote)
                            .font(.caption2)
                            .foregroundStyle(.purple)
                    }
                }
                Spacer()
                if let current = targetDisplay.info.currentMode {
                    Menu {
                        ForEach(menuOptions) { option in
                            Button {
                                studio.applyMode(option.bestMode, to: targetDisplay.id)
                            } label: {
                                let hiTag = option.isHiDPI ? " HiDPI (2x)" : " 1x"
                                let backing = "\(option.bestMode.pixelWidth)×\(option.bestMode.pixelHeight)"
                                Text("\(option.width) × \(option.height)\(hiTag) · \(option.bestMode.refreshLabel) [\(backing)]")
                            }
                        }
                    } label: {
                        Text("\(current.resolutionLabel)\(current.isHiDPI ? " HiDPI" : " 1x")")
                            .font(.caption.weight(.medium))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
            }

            // Native macOS System Settings-style visual scale cards
            if visualStops.count >= 2 {
                HStack(spacing: 8) {
                    ForEach(Array(visualStops.enumerated()), id: \.element.id) { idx, option in
                        let isSelected = targetDisplay.info.currentMode?.width == option.width
                            && targetDisplay.info.currentMode?.height == option.height
                        let caption: String = {
                            if idx == 0 { return pro.largerTextLabel }
                            if idx == visualStops.count - 1 { return pro.moreSpaceLabel }
                            if idx == visualStops.count / 2 { return pro.defaultScaleLabel }
                            return ""
                        }()
                        let scaleProgress = Double(idx) / Double(max(1, visualStops.count - 1))
                        Button {
                            studio.applyMode(option.bestMode, to: targetDisplay.id)
                        } label: {
                            VStack(spacing: 5) {
                                NativeScaleThumbnail(
                                    scaleProgress: scaleProgress,
                                    isSelected: isSelected,
                                    isHiDPI: option.isHiDPI
                                )
                                Text("\(option.width) × \(option.height)")
                                    .font(.system(size: 9.5, weight: isSelected ? .semibold : .medium, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(isSelected ? .primary : .secondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                if !caption.isEmpty {
                                    Text(caption)
                                        .font(.system(size: 8.5, weight: .medium))
                                        .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                                        .lineLimit(1)
                                } else {
                                    Text(" ")
                                        .font(.system(size: 8.5))
                                }
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if stops.count >= 2 {
                let currentIndex = DisplayStudioSupport.sliderIndex(for: targetDisplay.info.currentMode, in: stops)
                let activeSliderValue = draggingResolutionStopByID[targetDisplay.id] ?? Double(currentIndex)
                let previewIdx = min(max(Int(activeSliderValue.rounded()), 0), stops.count - 1)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 10) {
                        Image(systemName: "textformat.size.larger")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Slider(
                            value: Binding(
                                get: { draggingResolutionStopByID[targetDisplay.id] ?? Double(currentIndex) },
                                set: { draggingResolutionStopByID[targetDisplay.id] = $0 }
                            ),
                            in: 0...Double(stops.count - 1),
                            step: 1,
                            onEditingChanged: { editing in
                                guard !editing else { return }
                                let finalVal = draggingResolutionStopByID.removeValue(forKey: targetDisplay.id) ?? Double(currentIndex)
                                let targetIndex = min(max(Int(finalVal.rounded()), 0), stops.count - 1)
                                guard targetIndex != currentIndex else { return }
                                studio.applyMode(stops[targetIndex].bestMode, to: targetDisplay.id)
                            }
                        )
                        .accessibilityLabel(strings.hidpiScaleSlider)
                        Image(systemName: "textformat.size.smaller")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if draggingResolutionStopByID[targetDisplay.id] != nil {
                        let preview = stops[previewIdx]
                        Text("\(preview.width) × \(preview.height)\(preview.isHiDPI ? " HiDPI" : " 1x")")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Toggle(pro.showAllModesToggle, isOn: Binding(
                get: { showAllModesByID[display.id] ?? false },
                set: { showAllModesByID[display.id] = $0 }
            ))
            .font(.caption)
            .controlSize(.mini)
        }
    }

    @ViewBuilder
    private func refreshRatePicker(for display: DisplayStudioService.ManagedDisplay) -> some View {
        let currentOption = display.info.allGroupedResolutions.first { option in
            guard let cur = display.info.currentMode else { return false }
            return option.width == cur.width && option.height == cur.height && option.isHiDPI == cur.isHiDPI
        }
        let rates = currentOption?.refreshRates ?? []
        if rates.count > 1, let current = display.info.currentMode {
            HStack(spacing: 6) {
                Text(strings.refreshRateLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker(strings.refreshRateLabel, selection: Binding(
                    get: {
                        rates.first(where: { abs($0.refreshRate - current.refreshRate) < 0.25 })?.modeID
                            ?? rates[0].modeID
                    },
                    set: { modeID in
                        if let target = rates.first(where: { $0.modeID == modeID }) {
                            studio.applyMode(target, to: display.id, requireConfirmation: true)
                        }
                    }
                )) {
                    ForEach(rates) { mode in
                        Text(mode.refreshLabel).tag(mode.modeID)
                    }
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 96)
            }
        }
    }

    private func rotationPicker(for display: DisplayStudioService.ManagedDisplay) -> some View {
        HStack(spacing: 6) {
            Text(strings.rotationLabel)
                .font(.caption)
                .foregroundStyle(.secondary)
            Picker(strings.rotationLabel, selection: Binding(
                get: { display.info.rotation },
                set: { studio.setRotation($0, for: display.id) }
            )) {
                ForEach(DisplayStudioSupport.Rotation.allCases) { rot in
                    Text(rot.label).tag(rot)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .frame(maxWidth: 210)
        }
    }

    private func mirroringRow(for display: DisplayStudioService.ManagedDisplay) -> some View {
        let otherDisplays = studio.displays.filter { $0.id != display.id }
        return HStack {
            Text(strings.mirrorLabel)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Picker(strings.mirrorLabel, selection: Binding<CGDirectDisplayID>(
                get: { display.info.mirrorSourceID ?? kCGNullDirectDisplay },
                set: { newSource in
                    studio.setMirroring(
                        displayID: display.id,
                        mirrorOf: newSource == kCGNullDirectDisplay ? nil : newSource
                    )
                }
            )) {
                Text(strings.mirrorOff).tag(CGDirectDisplayID(kCGNullDirectDisplay))
                ForEach(otherDisplays) { other in
                    Text(other.info.name).tag(other.id)
                }
            }
            .labelsHidden()
            .controlSize(.small)
            .frame(maxWidth: 240)
        }
    }

    private func iccProfileRow(for display: DisplayStudioService.ManagedDisplay) -> some View {
        let currentPath = display.info.activeICCProfileURL?.path ?? ""
        return HStack(spacing: 8) {
            Text(pro.iccProfileLabel)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Menu {
                ForEach(studio.installedICCProfiles) { profile in
                    Button {
                        studio.setICCProfile(profile.url, for: display.id)
                    } label: {
                        if profile.id == currentPath {
                            Label(profile.name, systemImage: "checkmark")
                        } else {
                            Text(profile.name)
                        }
                    }
                }
            } label: {
                Text(display.info.activeICCProfileName ?? pro.iccResetButton)
                    .font(.caption)
                    .lineLimit(1)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Button(pro.iccResetButton) {
                studio.resetICCProfile(for: display.id)
            }
            .controlSize(.mini)
        }
    }

    private func ddcControls(for display: DisplayStudioService.ManagedDisplay) -> some View {
        let rawExpanded = rawVCPExpandedByID[display.id] ?? false
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(strings.ddcSection)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button(strings.standbyButton) {
                    studio.setPowerMode(.standby, for: display.id)
                }
                .controlSize(.mini)
                Button(strings.softOffButton) {
                    studio.setPowerMode(.softOff, for: display.id)
                }
                .controlSize(.mini)
            }

            HStack(spacing: 10) {
                Text(strings.contrastLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 96, alignment: .leading)
                Slider(
                    value: Binding(
                        get: { display.ddc.contrast ?? 0.5 },
                        set: { studio.setContrast($0, for: display.id) }
                    ),
                    in: 0...1
                )
                .controlSize(.small)
                Text("\(Int(((display.ddc.contrast ?? 0.5) * 100).rounded()))%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 38, alignment: .trailing)
            }

            HStack(spacing: 8) {
                Text(strings.inputSourceLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 96, alignment: .leading)
                Picker(strings.inputSourceLabel, selection: Binding<UInt16>(
                    get: { display.ddc.inputSource ?? DisplayStudioSupport.InputSource.hdmi1.rawValue },
                    set: { studio.setInputSource($0, for: display.id) }
                )) {
                    ForEach(DisplayStudioSupport.InputSource.allCases) { source in
                        Text(studio.labelForInput(source.rawValue, on: display.info.fingerprint))
                            .tag(source.rawValue)
                    }
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(maxWidth: 190)
                Button(strings.renameInputsButton) {
                    aliasEditorDisplay = display
                }
                .controlSize(.small)
            }

            HStack(spacing: 8) {
                Text(strings.colorPresetLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 96, alignment: .leading)
                Picker(strings.colorPresetLabel, selection: Binding<UInt16>(
                    get: { display.ddc.colorPreset ?? DisplayStudioSupport.ColorPreset.neutral6500K.rawValue },
                    set: { raw in
                        if let preset = DisplayStudioSupport.ColorPreset(rawValue: raw) {
                            studio.setColorPreset(preset, for: display.id)
                        }
                    }
                )) {
                    ForEach(DisplayStudioSupport.ColorPreset.allCases) { preset in
                        Text(preset.label).tag(preset.rawValue)
                    }
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(maxWidth: 150)
            }

            if display.ddc.redGain != nil || display.ddc.greenGain != nil || display.ddc.blueGain != nil {
                VStack(alignment: .leading, spacing: 6) {
                    Text(strings.rgbGainLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    rgbRow("R", color: .red, value: display.ddc.redGain ?? 0.5) {
                        studio.setRGBGain(red: $0, for: display.id)
                    }
                    rgbRow("G", color: .green, value: display.ddc.greenGain ?? 0.5) {
                        studio.setRGBGain(green: $0, for: display.id)
                    }
                    rgbRow("B", color: .blue, value: display.ddc.blueGain ?? 0.5) {
                        studio.setRGBGain(blue: $0, for: display.id)
                    }
                }
            }

            // Advanced Raw DDC/CI VCP Read/Write + Monitor Factory/Color Reset
            Button {
                rawVCPExpandedByID[display.id] = !rawExpanded
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: rawExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                    Text(pro.rawVCPSection)
                        .font(.caption.weight(.medium))
                }
                .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)

            if rawExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        TextField("0x10", text: Binding(
                            get: { rawVCPCodeByID[display.id] ?? "0x10" },
                            set: { rawVCPCodeByID[display.id] = $0 }
                        ))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 68)
                        .font(.caption.monospaced())

                        TextField("50", text: Binding(
                            get: { rawVCPValueByID[display.id] ?? "" },
                            set: { rawVCPValueByID[display.id] = $0 }
                        ))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 72)
                        .font(.caption.monospaced())

                        Button(pro.readVCPButton) {
                            if let code = parseVCPCodeUInt8(rawVCPCodeByID[display.id] ?? "0x10") {
                                studio.readRawVCP(code: code, for: display.id) { val in
                                    if let val {
                                        rawVCPResultByID[display.id] = String(format: "0x%02X -> %d / %d", code, val.current, val.maximum)
                                    } else {
                                        rawVCPResultByID[display.id] = String(format: "0x%02X -> N/A", code)
                                    }
                                }
                            }
                        }
                        .controlSize(.small)

                        Button(pro.writeVCPButton) {
                            if let code = parseVCPCodeUInt8(rawVCPCodeByID[display.id] ?? "0x10"),
                               let val = parseHexOrDecimalUInt16(rawVCPValueByID[display.id] ?? "") {
                                studio.writeRawVCP(code: code, value: val, for: display.id) { ok in
                                    rawVCPResultByID[display.id] = ok
                                        ? String(format: "0x%02X = %d OK", code, val)
                                        : String(format: "0x%02X FAIL", code)
                                }
                            }
                        }
                        .controlSize(.small)

                        Spacer()

                        Button(pro.colorResetButton) {
                            studio.resetMonitorColorDefaults(for: display.id)
                        }
                        .controlSize(.mini)

                        Button(pro.factoryResetButton, role: .destructive) {
                            pendingFactoryResetDisplayID = display.id
                        }
                        .controlSize(.mini)
                    }
                    if let res = rawVCPResultByID[display.id] {
                        Text(res)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.leading, 14)
            }
        }
    }

    private func rgbRow(_ letter: String, color: Color, value: Double, onChange: @escaping (Double) -> Void) -> some View {
        HStack(spacing: 8) {
            Text(letter)
                .font(.caption.bold())
                .foregroundStyle(color)
                .frame(width: 16)
            Slider(value: Binding(get: { value }, set: onChange), in: 0...1)
                .controlSize(.mini)
            Text("\(Int((value * 100).rounded()))%")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 34, alignment: .trailing)
        }
    }

    private func edidOverrideSection(for display: DisplayStudioService.ManagedDisplay) -> some View {
        let activeList = resolvedCustomResolutions(for: display)
        let forceRGB = forceRGBByID[display.id] ?? (display.info.edid?.supportsYCbCr == true && !display.info.isBuiltIn)
        let edidExpanded = edidExpandedByID[display.id] ?? false

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(strings.edidOverrideSection)
                    .font(.subheadline.weight(.semibold))
                if display.info.hasInstalledOverride {
                    badge(strings.overrideInstalledBadge, tint: .green)
                }
                if let edid = display.info.edid {
                    badge(edid.supportsYCbCr ? pro.ycbcrBadge : pro.rgbOnlyBadge,
                          tint: edid.supportsYCbCr ? .orange : .green)
                }
                Spacer()
            }

            Text(strings.edidOverrideCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            // Custom Native HiDPI & LoDPI Resolution Editor (Internal + External!)
            VStack(alignment: .leading, spacing: 6) {
                Text(pro.customResolutionsLabel)
                    .font(.caption.weight(.medium))

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 122), spacing: 6)], spacing: 6) {
                    ForEach(activeList) { item in
                        HStack(spacing: 4) {
                            Text(item.label)
                                .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                                .lineLimit(1)
                            Spacer(minLength: 2)
                            Button {
                                var list = activeList
                                list.removeAll { $0.id == item.id }
                                customResByID[display.id] = list
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 6))
                    }
                }

                HStack(spacing: 6) {
                    TextField("1920", text: Binding(
                        get: { customWidthInputByID[display.id] ?? "" },
                        set: { customWidthInputByID[display.id] = $0 }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 70)
                    Text("×").foregroundStyle(.secondary)
                    TextField("1080", text: Binding(
                        get: { customHeightInputByID[display.id] ?? "" },
                        set: { customHeightInputByID[display.id] = $0 }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 70)
                    Toggle("HiDPI", isOn: Binding(
                        get: { customHiDPIFlagByID[display.id] ?? true },
                        set: { customHiDPIFlagByID[display.id] = $0 }
                    ))
                    .controlSize(.mini)
                    .font(.caption)
                    Button(pro.addCustomResButton) {
                        if let w = Int((customWidthInputByID[display.id] ?? "").trimmingCharacters(in: .whitespaces)),
                           let h = Int((customHeightInputByID[display.id] ?? "").trimmingCharacters(in: .whitespaces)),
                           w >= 640, w <= 7680, h >= 480, h <= 4320 {
                            let item = DisplayEDIDSupport.CustomOverrideResolution(
                                width: w - (w % 2),
                                height: h - (h % 2),
                                hidpi: customHiDPIFlagByID[display.id] ?? true
                            )
                            var list = activeList
                            if !list.contains(item) { list.append(item) }
                            customResByID[display.id] = list
                            customWidthInputByID[display.id] = ""
                            customHeightInputByID[display.id] = ""
                        }
                    }
                    .controlSize(.small)
                    Spacer()
                }
            }

            if !display.info.isBuiltIn {
                VStack(alignment: .leading, spacing: 2) {
                    Toggle(pro.forceRGBToggle, isOn: Binding(
                        get: { forceRGB },
                        set: { forceRGBByID[display.id] = $0 }
                    ))
                    .font(.caption.weight(.medium))
                    .controlSize(.small)
                    Text(pro.forceRGBCaption)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(spacing: 10) {
                Button(strings.installOverrideButton) {
                    studio.installNativeHiDPIOverride(
                        for: display.id,
                        customResolutions: activeList,
                        forceRGB: !display.info.isBuiltIn && forceRGB,
                        prompt: strings.overrideAdminPrompt
                    )
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(studio.overrideOperationInProgress == display.id)

                if display.info.hasInstalledOverride || display.info.hasOverrideBackup {
                    Button(strings.restoreOverrideButton) {
                        studio.restoreNativeHiDPIOverride(for: display.id, prompt: strings.overrideRestorePrompt)
                    }
                    .controlSize(.small)
                    .disabled(studio.overrideOperationInProgress == display.id)
                }

                Spacer()

                if display.info.edid != nil {
                    Button {
                        edidExpandedByID[display.id] = !edidExpanded
                    } label: {
                        Label(pro.edidInspectorButton, systemImage: edidExpanded ? "chevron.up" : "info.circle")
                    }
                    .controlSize(.small)
                }
            }

            if edidExpanded, let edid = display.info.edid {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("\(edid.manufacturerPNP) · Vendor 0x\(String(format: "%04X", display.info.vendorID)) · Product 0x\(String(format: "%04X", display.info.productID)) · EDID \(edid.edidVersion) · \(edid.manufactureDateLabel)")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(pro.exportEDIDButton) {
                            studio.exportRawEDID(for: display.id)
                        }
                        .controlSize(.mini)
                    }
                    if edid.physicalWidthCM > 0 && edid.physicalHeightCM > 0 {
                        let diagStr = edid.diagonalInches.map {
                            String(format: " (%.1f\")", locale: Locale(identifier: "en_US_POSIX"), $0)
                        } ?? ""
                        let nativeStr = (edid.nativeTimingWidth != nil && edid.nativeTimingHeight != nil)
                            ? " · DTD \(edid.nativeTimingWidth!)×\(edid.nativeTimingHeight!)" : ""
                        Text("\(edid.physicalWidthCM) × \(edid.physicalHeightCM) cm\(diagStr)\(nativeStr) · Ext: \(edid.extensionCount)")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                    }
                    ScrollView(.vertical) {
                        Text(edid.hexDump)
                            .font(.system(size: 9.5, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(height: 92)
                    .padding(6)
                    .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                }
            }

            if let displayStatus = studio.overrideStatusByDisplayID[display.id],
               displayStatus == "override-installed" || displayStatus == "override-restored" {
                Text(strings.overrideSuccessNote)
                    .font(.caption2)
                    .foregroundStyle(.green)
            }
        }
    }

    private func resolvedCustomResolutions(for display: DisplayStudioService.ManagedDisplay) -> [DisplayEDIDSupport.CustomOverrideResolution] {
        if let stored = customResByID[display.id] {
            return stored
        }
        return DisplayEDIDSupport.suggestedOverrideResolutions(
            nativeWidth: display.info.nativePixelWidth,
            nativeHeight: display.info.nativePixelHeight,
            isBuiltIn: display.info.isBuiltIn
        )
    }

    // MARK: - Tab 2: Virtual Displays (Custom W×H, 30–120 Hz, Connect/Disconnect & Fullscreen Stream)

    private var virtualTab: some View {
        let physicalDisplays = studio.displays.filter { !$0.info.isVirtual }
        return VStack(alignment: .leading, spacing: 16) {
            if virtualDisplays.isSupported {
                SettingsCard(title: pro.dummyPresetsTitle) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        dummyPresetButton(
                            symbol: "video.fill",
                            title: pro.dummyPresetRecord1080,
                            subtitle: "1920 × 1080 HiDPI · 60 Hz",
                            preset: .fullHD169
                        )
                        dummyPresetButton(
                            symbol: "desktopcomputer",
                            title: pro.dummyPresetRemote1440,
                            subtitle: "2560 × 1440 HiDPI · 60 Hz",
                            preset: .qhd169
                        )
                        dummyPresetButton(
                            symbol: "ipad.landscape",
                            title: pro.dummyPresetSidecar43,
                            subtitle: "1024 × 768 HiDPI · 60 Hz",
                            preset: .tablet43
                        )
                        dummyPresetButton(
                            symbol: "rectangle.wide.fill",
                            title: pro.dummyPresetUltrawide,
                            subtitle: "2560 × 1080 HiDPI · 60 Hz",
                            preset: .ultrawide219
                        )
                    }
                }
            }

            SettingsCard(title: strings.virtualCreateSection) {
                if !virtualDisplays.isSupported {
                    Text(strings.virtualUnsupportedNote)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            Text(strings.virtualPresetLabel)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(width: 96, alignment: .leading)
                            Picker(strings.virtualPresetLabel, selection: $virtualPreset) {
                                ForEach(DisplayImageSupport.VirtualDisplayPreset.allCases) { preset in
                                    Text(preset.title).tag(preset)
                                }
                            }
                            .labelsHidden()
                            .controlSize(.small)
                            .onChange(of: virtualPreset) { _, next in
                                if next != .custom {
                                    virtualCustomWidth = "\(next.logicalSize.width)"
                                    virtualCustomHeight = "\(next.logicalSize.height)"
                                }
                            }
                        }

                        if virtualPreset == .custom {
                            HStack(spacing: 8) {
                                Text(pro.customWidthLabel)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                TextField("1920", text: $virtualCustomWidth)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 80)
                                Text("×").foregroundStyle(.secondary)
                                Text(pro.customHeightLabel)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                TextField("1080", text: $virtualCustomHeight)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 80)
                                Spacer()
                            }
                        }

                        HStack(spacing: 16) {
                            Toggle(pro.virtualHiDPIToggle, isOn: $virtualHiDPI)
                                .font(.caption)
                                .controlSize(.small)
                            Spacer()
                            Text(pro.virtualHzLabel)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Picker(pro.virtualHzLabel, selection: $virtualRefreshHz) {
                                Text("30 Hz").tag(30.0)
                                Text("60 Hz").tag(60.0)
                                Text("90 Hz").tag(90.0)
                                Text("120 Hz").tag(120.0)
                            }
                            .labelsHidden()
                            .controlSize(.small)
                            .frame(width: 88)
                        }

                        HStack(spacing: 10) {
                            TextField(strings.virtualNamePlaceholder, text: $virtualName)
                                .textFieldStyle(.roundedBorder)
                            Button(strings.virtualCreateButton) {
                                let physical = studio.displays.first { $0.id == virtualMirrorTargetID }
                                let customW = virtualPreset == .custom ? Int(virtualCustomWidth.trimmingCharacters(in: .whitespaces)) : nil
                                let customH = virtualPreset == .custom ? Int(virtualCustomHeight.trimmingCharacters(in: .whitespaces)) : nil
                                let spec = DisplayImageSupport.VirtualDisplaySpec(
                                    name: virtualName.isEmpty ? virtualPreset.title : virtualName,
                                    preset: virtualPreset,
                                    customWidth: customW,
                                    customHeight: customH,
                                    hiDPI: virtualHiDPI,
                                    refreshRate: virtualRefreshHz,
                                    connectOnLaunch: virtualConnectOnLaunch,
                                    mirrorPhysicalFingerprint: physical?.info.fingerprint
                                )
                                _ = virtualDisplays.createDisplay(
                                    from: spec,
                                    mirrorPhysicalID: virtualMirrorTargetID == kCGNullDirectDisplay ? nil : virtualMirrorTargetID
                                )
                                virtualName = ""
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        }

                        if !physicalDisplays.isEmpty {
                            HStack(spacing: 10) {
                                Text(strings.virtualMirrorHiDPI)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Picker(strings.virtualMirrorHiDPI, selection: $virtualMirrorTargetID) {
                                    Text(strings.mirrorOff).tag(CGDirectDisplayID(kCGNullDirectDisplay))
                                    ForEach(physicalDisplays) { disp in
                                        Text(disp.info.name).tag(disp.id)
                                    }
                                }
                                .labelsHidden()
                                .controlSize(.small)
                                .frame(maxWidth: 220)
                            }
                        }

                        Toggle(strings.virtualConnectOnLaunch, isOn: $virtualConnectOnLaunch)
                            .font(.caption)
                    }
                }
            }

            SettingsCard(title: strings.virtualActiveSection) {
                if virtualDisplays.savedSpecs.isEmpty && virtualDisplays.activeDisplays.isEmpty {
                    Text(strings.virtualEmpty)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    let allSpecs: [DisplayImageSupport.VirtualDisplaySpec] = {
                        var list = virtualDisplays.savedSpecs
                        for act in virtualDisplays.activeDisplays where !list.contains(where: { $0.id == act.id }) {
                            list.append(act.spec)
                        }
                        return list
                    }()
                    ForEach(allSpecs) { spec in
                        let active = virtualDisplays.activeDisplays.first(where: { $0.id == spec.id })
                        HStack(spacing: 8) {
                            Image(systemName: active != nil ? "rectangle.dashed.badge.record" : "rectangle.dashed")
                                .foregroundStyle(active != nil ? .purple : .secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(spec.name)
                                        .font(.callout.weight(.medium))
                                    badge("\(spec.width)×\(spec.height) \(spec.hiDPI ? "HiDPI" : "1x") · \(Int(spec.refreshRate))Hz",
                                          tint: active != nil ? .purple : .secondary)
                                }
                                if active?.mirroredPhysicalID != nil {
                                    Text(strings.mirroredBadge)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()

                            if let active {
                                Button {
                                    pipService.openDisplayPiP(
                                        displayID: active.displayID,
                                        displayName: spec.name,
                                        isVirtual: true,
                                        targetFPS: pipFPS
                                    )
                                } label: {
                                    Label(strings.pipOpenDisplayButton, systemImage: "pip.enter")
                                }
                                .controlSize(.small)

                                if !physicalDisplays.isEmpty {
                                    Menu {
                                        ForEach(physicalDisplays) { target in
                                            Button(target.info.name) {
                                                pipService.openDisplayPiP(
                                                    displayID: active.displayID,
                                                    displayName: spec.name,
                                                    isVirtual: true,
                                                    targetFPS: pipFPS,
                                                    fullscreenOn: target.id
                                                )
                                            }
                                        }
                                    } label: {
                                        Image(systemName: "airplayvideo")
                                    }
                                    .menuStyle(.borderlessButton)
                                    .fixedSize()
                                    .help(pro.streamFullscreenLabel)
                                }

                                Button(pro.disconnectButton) {
                                    virtualDisplays.disconnect(id: spec.id, removeSavedSpec: false)
                                }
                                .controlSize(.small)
                            } else {
                                Button(pro.connectButton) {
                                    virtualDisplays.connectSavedSpec(spec)
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            }

                            Button {
                                virtualDisplays.toggleConnectOnLaunch(for: spec.id)
                            } label: {
                                Image(systemName: spec.connectOnLaunch ? "bolt.circle.fill" : "bolt.circle")
                            }
                            .buttonStyle(.plain)
                            .help(strings.virtualConnectOnLaunch)

                            Button(role: .destructive) {
                                virtualDisplays.disconnect(id: spec.id, removeSavedSpec: true)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.plain)
                            .help(strings.virtualRemoveButton)
                        }
                        .padding(.vertical, 3)
                    }
                }
            }
        }
    }

    // MARK: - Tab 3: Color, Sub-Zero Dimming, Filters, LUT & External HDR

    private var colorTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsCard(title: strings.colorSection) {
                SettingsRow(symbol: "moon.stars", title: strings.nightScheduleToggle,
                            caption: strings.nightScheduleCaption) {
                    Toggle(strings.nightScheduleToggle, isOn: $nightScheduleEnabled)
                        .labelsHidden()
                        .onChange(of: nightScheduleEnabled) { _, _ in
                            imageEngine.syncEveningScheduleTimer()
                        }
                }
                if nightScheduleEnabled {
                    SettingsRow(symbol: "sun.horizon.fill",
                                title: pro.solarScheduleToggle,
                                caption: "\(pro.solarScheduleCaption) (\(DisplayImageSupport.formattedSolarWindow()))",
                                iconTint: .orange) {
                        Toggle(pro.solarScheduleToggle, isOn: $nightUseSolarSchedule)
                            .labelsHidden()
                            .onChange(of: nightUseSolarSchedule) { _, _ in
                                imageEngine.reapplyAllDisplays()
                            }
                    }

                    HStack(spacing: 12) {
                        Text("\(Int(nightKelvin.rounded()))K")
                            .font(.caption.monospacedDigit())
                            .frame(width: 48, alignment: .leading)
                        Slider(value: $nightKelvin, in: 2700...5500, step: 100)
                            .controlSize(.small)
                            .onChange(of: nightKelvin) { _, _ in
                                imageEngine.reapplyAllDisplays()
                            }
                        if !nightUseSolarSchedule {
                            Picker("", selection: $nightStartHour) {
                                ForEach(0..<24, id: \.self) { h in Text("\(h):00").tag(h) }
                            }
                            .labelsHidden()
                            .controlSize(.small)
                            .frame(width: 72)
                            .onChange(of: nightStartHour) { _, _ in imageEngine.reapplyAllDisplays() }
                            Text("→").foregroundStyle(.secondary)
                            Picker("", selection: $nightEndHour) {
                                ForEach(0..<24, id: \.self) { h in Text("\(h):00").tag(h) }
                            }
                            .labelsHidden()
                            .controlSize(.small)
                            .frame(width: 72)
                            .onChange(of: nightEndHour) { _, _ in imageEngine.reapplyAllDisplays() }
                        }
                    }
                }

                Divider()

                SettingsRow(symbol: "sun.max.fill", title: strings.hdrExternalToggle,
                            caption: strings.hdrExternalCaption) {
                    Toggle(strings.hdrExternalToggle, isOn: $extraBrightnessExternal)
                        .labelsHidden()
                        .onChange(of: extraBrightnessExternal) { _, _ in
                            ExtraBrightnessService.shared.syncWithPreferences()
                        }
                }
            }

            ForEach(studio.displays) { display in
                colorCard(for: display)
            }
        }
    }

    private func colorCard(for display: DisplayStudioService.ManagedDisplay) -> some View {
        let fp = display.info.fingerprint
        let adj = imageEngine.adjustment(for: fp)
        let lut = imageEngine.loadedLUTByFingerprint[fp]

        return SettingsCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: "paintpalette")
                        .foregroundStyle(.tint)
                    Text(display.info.name)
                        .font(.headline)
                    Spacer()
                    Button(strings.resetColorButton) {
                        imageEngine.resetDisplay(displayID: display.id, fingerprint: fp)
                    }
                    .controlSize(.small)
                    .disabled(adj.isNeutral && lut == nil)
                }

                // 1-Click Color Presets
                HStack(spacing: 6) {
                    Text(pro.quickPresetsLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button(pro.presetNeutral) {
                        imageEngine.resetDisplay(displayID: display.id, fingerprint: fp)
                    }
                    .controlSize(.mini)
                    Button(pro.presetWarm) {
                        imageEngine.updateAdjustment(for: display.id, fingerprint: fp) {
                            $0 = .neutral
                            $0.colorTemperatureKelvin = 4500
                        }
                    }
                    .controlSize(.mini)
                    Button(strings.filterNightRed) {
                        imageEngine.updateAdjustment(for: display.id, fingerprint: fp) {
                            $0 = .neutral
                            $0.filterMode = .nightRed
                            $0.softwareBrightness = 0.72
                        }
                    }
                    .controlSize(.mini)
                    Button(pro.presetHighContrast) {
                        imageEngine.updateAdjustment(for: display.id, fingerprint: fp) {
                            $0 = .neutral
                            $0.contrast = 1.24
                            $0.gamma = 0.92
                        }
                    }
                    .controlSize(.mini)
                    Button(strings.filterBlackout) {
                        imageEngine.toggleBlackout(displayID: display.id, fingerprint: fp)
                    }
                    .controlSize(.mini)
                }

                colorSlider(
                    label: pro.softwareDimmingLabel,
                    valueText: "\(Int((adj.softwareBrightness * 100).rounded()))%",
                    value: Binding(
                        get: { adj.softwareBrightness },
                        set: { val in imageEngine.updateAdjustment(for: display.id, fingerprint: fp) { $0.softwareBrightness = val } }
                    ),
                    range: 0.05...1.0
                )

                colorSlider(
                    label: strings.colorTempLabel,
                    valueText: "\(Int(adj.colorTemperatureKelvin.rounded()))K",
                    value: Binding(
                        get: { adj.colorTemperatureKelvin },
                        set: { val in imageEngine.updateAdjustment(for: display.id, fingerprint: fp) { $0.colorTemperatureKelvin = val } }
                    ),
                    range: 2700...9500
                )

                colorSlider(
                    label: strings.gammaLabel,
                    valueText: String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), adj.gamma),
                    value: Binding(
                        get: { adj.gamma },
                        set: { val in imageEngine.updateAdjustment(for: display.id, fingerprint: fp) { $0.gamma = val } }
                    ),
                    range: 0.70...2.20
                )

                colorSlider(
                    label: strings.softwareContrastLabel,
                    valueText: "\(Int((adj.contrast * 100).rounded()))%",
                    value: Binding(
                        get: { adj.contrast },
                        set: { val in imageEngine.updateAdjustment(for: display.id, fingerprint: fp) { $0.contrast = val } }
                    ),
                    range: 0.50...1.60
                )

                colorSlider(
                    label: strings.blackLevelLabel,
                    valueText: "\(Int((adj.blackLevel * 100).rounded()))%",
                    value: Binding(
                        get: { adj.blackLevel },
                        set: { val in imageEngine.updateAdjustment(for: display.id, fingerprint: fp) { $0.blackLevel = val } }
                    ),
                    range: 0.0...0.30
                )

                HStack(spacing: 10) {
                    Text(strings.filterModeLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 112, alignment: .leading)
                    Picker(strings.filterModeLabel, selection: Binding(
                        get: { adj.filterMode },
                        set: { mode in imageEngine.updateAdjustment(for: display.id, fingerprint: fp) { $0.filterMode = mode } }
                    )) {
                        Text(strings.filterNone).tag(DisplayStudioSupport.ImageFilterMode.none)
                        Text(strings.filterGrayscale).tag(DisplayStudioSupport.ImageFilterMode.grayscale)
                        Text(strings.filterNightRed).tag(DisplayStudioSupport.ImageFilterMode.nightRed)
                        Text(strings.filterInvert).tag(DisplayStudioSupport.ImageFilterMode.invert)
                        Text(strings.filterBlackout).tag(DisplayStudioSupport.ImageFilterMode.blackout)
                    }
                    .labelsHidden()
                    .controlSize(.small)
                }

                Divider()

                HStack(spacing: 10) {
                    Text(strings.lutSection)
                        .font(.caption.weight(.medium))
                    if let lut {
                        badge(lut.title, tint: .accentColor)
                    }
                    Spacer()
                    Button(strings.importLutButton) {
                        openLUTPicker(for: display.id, fingerprint: fp)
                    }
                    .controlSize(.small)
                    if lut != nil {
                        Button(strings.clearLutButton) {
                            imageEngine.clearLUT(for: display.id, fingerprint: fp)
                        }
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    private func colorSlider(label: String, valueText: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 112, alignment: .leading)
            Slider(value: value, in: range)
                .controlSize(.small)
            Text(valueText)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 50, alignment: .trailing)
        }
    }

    private func openLUTPicker(for displayID: CGDirectDisplayID, fingerprint: String) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if let cubeType = UTType(filenameExtension: "cube") {
            panel.allowedContentTypes = [cubeType]
        }
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            _ = imageEngine.loadCubeLUT(from: url, for: displayID, fingerprint: fingerprint)
        }
    }

    // MARK: - Tab 4: Picture-in-Picture, Fullscreen Stream & Profiles

    private var pipAndProfilesTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsCard(title: strings.pipSection) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Text(pro.pipFPSLabel)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Picker(pro.pipFPSLabel, selection: $pipFPS) {
                            Text("30 fps").tag(30)
                            Text("60 fps").tag(60)
                            Text("120 fps").tag(120)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .controlSize(.small)
                        .frame(width: 180)
                        Spacer()
                        if !pipService.activeSessions.isEmpty {
                            Button(strings.pipCloseAllButton, role: .destructive) {
                                pipService.stopAll()
                            }
                            .controlSize(.small)
                        }
                    }

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 8)], alignment: .leading, spacing: 8) {
                        ForEach(studio.displays) { display in
                            Button {
                                pipService.openDisplayPiP(
                                    displayID: display.id,
                                    displayName: display.info.name,
                                    isVirtual: display.info.isVirtual,
                                    targetFPS: pipFPS
                                )
                            } label: {
                                Label(display.info.name, systemImage: "pip.enter")
                                    .lineLimit(1)
                            }
                            .controlSize(.small)
                        }
                    }

                    if let pipError = pipService.lastError, !pipError.isEmpty {
                        Text(pipError)
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }

                    ForEach(pipService.activeSessions) { session in
                        Divider()
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(session.displayName)
                                    .font(.callout.weight(.medium))
                                badge("\(session.targetFPS) fps", tint: .secondary)
                                Spacer()
                                Button {
                                    pipService.setFlippedHorizontally(!session.flippedHorizontally, for: session.id)
                                } label: {
                                    Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)

                                Button {
                                    pipService.setFlippedVertically(!session.flippedVertically, for: session.id)
                                } label: {
                                    Image(systemName: "arrow.up.and.down.righttriangle.up.righttriangle.down")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)

                                Toggle(strings.pipClickThrough, isOn: Binding(
                                    get: { session.clickThrough },
                                    set: { pipService.setClickThrough($0, for: session.id) }
                                ))
                                .font(.caption)
                                .controlSize(.mini)

                                if session.isVirtual {
                                    Toggle(strings.pipInteractiveVirtual, isOn: Binding(
                                        get: { session.forwardClicksToVirtual },
                                        set: { pipService.setForwardClicks($0, for: session.id) }
                                    ))
                                    .font(.caption)
                                    .controlSize(.mini)
                                }

                                Button(role: .destructive) {
                                    pipService.closeSession(id: session.id)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                }
                                .buttonStyle(.plain)
                            }
                            HStack(spacing: 12) {
                                HStack(spacing: 6) {
                                    Text(strings.pipOpacityLabel)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Slider(
                                        value: Binding(
                                            get: { session.opacity },
                                            set: { pipService.updateOpacity($0, for: session.id) }
                                        ),
                                        in: 0.30...1.0
                                    )
                                    .controlSize(.mini)
                                    Text("\(Int((session.opacity * 100).rounded()))%")
                                        .font(.caption2.monospacedDigit())
                                        .frame(width: 34, alignment: .trailing)
                                }
                                HStack(spacing: 6) {
                                    Text(pro.pipZoomLabel)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Slider(
                                        value: Binding(
                                            get: { session.zoomScale },
                                            set: { pipService.setZoomScale($0, for: session.id) }
                                        ),
                                        in: 1.0...3.0
                                    )
                                    .controlSize(.mini)
                                    Text("\(Int((session.zoomScale * 100).rounded()))%")
                                        .font(.caption2.monospacedDigit())
                                        .frame(width: 38, alignment: .trailing)
                                }
                            }
                        }
                    }
                }
            }

            SettingsCard(title: strings.profilesSection) {
                SettingsRow(symbol: "sparkles", title: strings.autoApplyProfilesToggle) {
                    Toggle(strings.autoApplyProfilesToggle, isOn: $autoProfileEnabled)
                        .labelsHidden()
                }
                Divider()
                HStack(spacing: 8) {
                    TextField(strings.profileNamePlaceholder, text: $newProfileName)
                        .textFieldStyle(.roundedBorder)
                    Button(strings.saveProfileButton) {
                        if studio.saveCurrentProfile(name: newProfileName, autoApply: true) != nil {
                            newProfileName = ""
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(newProfileName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                if studio.profiles.isEmpty {
                    Text(strings.profilesEmpty)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)
                } else {
                    Divider()
                    ForEach(studio.profiles) { profile in
                        HStack(spacing: 10) {
                            Image(systemName: "rectangle.3.group")
                                .foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(profile.name)
                                        .font(.callout.weight(.medium))
                                    if profile.autoApply {
                                        badge(strings.autoBadge, tint: .accentColor)
                                    }
                                }
                                Text(profile.entries.map { "\($0.displayName) (\($0.width)×\($0.height))" }.joined(separator: " · "))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button {
                                studio.toggleAutoApply(for: profile.id)
                            } label: {
                                Image(systemName: profile.autoApply ? "bolt.circle.fill" : "bolt.circle")
                            }
                            .buttonStyle(.plain)
                            .help(strings.autoApplyProfilesToggle)

                            Button(strings.applyProfileButton) {
                                studio.applyProfile(profile)
                            }
                            .controlSize(.small)

                            Button(role: .destructive) {
                                studio.deleteProfile(profile.id)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.vertical, 3)
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    /// MCCS VCP codes are always hexadecimal (`0x10`, `10`, `60`, `DF`).
    private func parseVCPCodeUInt8(_ raw: String) -> UInt8? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let hex = s.hasPrefix("0x") ? String(s.dropFirst(2)) : s
        guard !hex.isEmpty else { return nil }
        return UInt8(hex, radix: 16)
    }

    private func parseHexOrDecimalUInt16(_ raw: String) -> UInt16? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if s.hasPrefix("0x") { return UInt16(s.dropFirst(2), radix: 16) }
        return UInt16(s, radix: 10)
    }

    private func inputAliasSheet(for display: DisplayStudioService.ManagedDisplay) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("\(strings.renameInputsButton) · \(display.info.name)")
                .font(.headline)
            ForEach(DisplayStudioSupport.InputSource.allCases) { source in
                HStack {
                    Text(source.defaultLabel)
                        .font(.callout)
                        .frame(width: 110, alignment: .leading)
                    TextField(
                        source.defaultLabel,
                        text: Binding(
                            get: {
                                let key = DisplayStudioSupport.InputSource.aliasKey(
                                    displayFingerprint: display.info.fingerprint,
                                    code: source.rawValue
                                )
                                return studio.inputAliases[key] ?? ""
                            },
                            set: { studio.setInputAlias($0, for: display.info.fingerprint, code: source.rawValue) }
                        )
                    )
                    .textFieldStyle(.roundedBorder)
                }
            }
            HStack {
                Spacer()
                Button(l10n.s.supportIntroDoneButton) {
                    aliasEditorDisplay = nil
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 380)
    }

    private func dummyPresetButton(symbol: String,
                                   title: String,
                                   subtitle: String,
                                   preset: DisplayImageSupport.VirtualDisplayPreset) -> some View {
        Button {
            let spec = DisplayImageSupport.VirtualDisplaySpec(
                name: title,
                preset: preset,
                hiDPI: true,
                refreshRate: 60,
                connectOnLaunch: false
            )
            _ = virtualDisplays.createDisplay(from: spec, persist: true)
        } label: {
            HStack(spacing: 9) {
                NativeSettingsIconBadge(symbol: symbol, color: .purple, size: 28, iconSize: 13, cornerRadius: 7)
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 10, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.primary.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
    }

    private func badge(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(tint.opacity(0.14), in: Capsule())
    }
}

/// Native macOS System Settings-style display scale thumbnail showing a miniature
/// window whose visual density increases from Larger Text (`0.0`) to More Space (`1.0`).
private struct NativeScaleThumbnail: View {
    let scaleProgress: Double
    let isSelected: Bool
    let isHiDPI: Bool

    var body: some View {
        let clamped = min(1.0, max(0.0, scaleProgress))
        let winScale = 0.86 - clamped * 0.28 // larger window for Larger Text, smaller for More Space
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: isSelected
                            ? [Color.accentColor.opacity(0.24), Color.cyan.opacity(0.16)]
                            : [Color.primary.opacity(0.08), Color.primary.opacity(0.04)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            // Miniature desktop window preview
            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 2) {
                    Circle().fill(Color.red.opacity(0.75)).frame(width: 3, height: 3)
                    Circle().fill(Color.yellow.opacity(0.75)).frame(width: 3, height: 3)
                    Circle().fill(Color.green.opacity(0.75)).frame(width: 3, height: 3)
                    Spacer(minLength: 0)
                }
                RoundedRectangle(cornerRadius: 1)
                    .fill(Color.primary.opacity(0.32))
                    .frame(height: 2.5)
                RoundedRectangle(cornerRadius: 1)
                    .fill(Color.primary.opacity(0.18))
                    .frame(width: 24 * winScale, height: 2)
                Spacer(minLength: 0)
            }
            .padding(4)
            .frame(width: 56 * winScale, height: 34 * winScale)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color(nsColor: .windowBackgroundColor).opacity(0.92))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5)
            )
            .shadow(color: .black.opacity(0.12), radius: 2, y: 1)

            if isHiDPI {
                VStack {
                    HStack {
                        Spacer()
                        Text("2x")
                            .font(.system(size: 7.5, weight: .bold, design: .rounded))
                            .padding(.horizontal, 3.5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.cyan.opacity(0.24)))
                            .foregroundStyle(.cyan)
                    }
                    Spacer()
                }
                .padding(3.5)
            }
        }
        .frame(height: 46)
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.12),
                              lineWidth: isSelected ? 2 : 0.5)
        )
    }
}

/// Visual scaled topology preview showing all connected physical and virtual
/// displays at their live macOS desktop coordinates.
private struct DisplayArrangementPreview: View {
    let displays: [DisplayStudioService.ManagedDisplay]

    var body: some View {
        GeometryReader { geo in
            let rects: [(DisplayStudioService.ManagedDisplay, CGRect)] = displays.map { d in
                let w = CGFloat(d.info.currentMode?.width ?? 1920)
                let h = CGFloat(d.info.currentMode?.height ?? 1080)
                return (d, CGRect(x: CGFloat(d.info.originX), y: CGFloat(d.info.originY), width: w, height: h))
            }
            let union = rects.reduce(CGRect.null) { $0.union($1.1) }
            let pad: CGFloat = 12
            let availW = max(1, geo.size.width - pad * 2)
            let availH = max(1, geo.size.height - pad * 2)
            let scale = min(availW / max(1, union.width), availH / max(1, union.height))
            let offsetX = pad + (availW - union.width * scale) * 0.5 - union.minX * scale
            let offsetY = pad + (availH - union.height * scale) * 0.5 - union.minY * scale

            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.secondary.opacity(0.08))
                ForEach(rects, id: \.0.id) { item in
                    let d = item.0
                    let r = item.1
                    let w = max(44, r.width * scale)
                    let h = max(30, r.height * scale)
                    let x = r.minX * scale + offsetX
                    let y = r.minY * scale + offsetY
                    ZStack(alignment: .top) {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(d.info.isVirtual ? Color.purple.opacity(0.22) : Color.accentColor.opacity(d.info.isMain ? 0.24 : 0.14))
                            .overlay {
                                RoundedRectangle(cornerRadius: 6)
                                    .strokeBorder(d.info.isMain ? Color.accentColor : Color.secondary.opacity(0.5),
                                                  style: StrokeStyle(lineWidth: d.info.isMain ? 1.5 : 1,
                                                                     dash: d.info.isVirtual ? [4, 2] : []))
                            }
                        if d.info.isMain {
                            Rectangle()
                                .fill(Color.accentColor)
                                .frame(height: 4)
                                .clipShape(RoundedRectangle(cornerRadius: 2))
                        }
                        VStack(spacing: 1) {
                            Spacer(minLength: 4)
                            Text(d.info.name)
                                .font(.system(size: 9, weight: .semibold))
                                .lineLimit(1)
                            if let cur = d.info.currentMode {
                                Text("\(cur.width)×\(cur.height)")
                                    .font(.system(size: 8).monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 2)
                        }
                        .padding(.horizontal, 4)
                    }
                    .frame(width: w, height: h)
                    .offset(x: x, y: y)
                }
            }
        }
    }
}
