// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Native Tactile Audio settings page: acoustic profile selector with instant
/// preview, 3D spatial & mix sliders, smart contextual auto-mute, floating
/// keystroke HUD and local/community custom soundpack manager.
struct TactileAudioSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = TactileAudioService.shared
    @ObservedObject private var permissions = Permissions.shared

    @AppStorage(DefaultsKey.tactileAudioEnabled) private var enabled = false
    @AppStorage(DefaultsKey.tactileAudioKeyboardVolume) private var keyboardVolume = 0.72
    @AppStorage(DefaultsKey.tactileAudioMouseEnabled) private var mouseEnabled = false
    @AppStorage(DefaultsKey.tactileAudioMouseVolume) private var mouseVolume = 0.55
    @AppStorage(DefaultsKey.tactileAudioSpecialKeysGain) private var specialKeysGain = 1.05
    @AppStorage(DefaultsKey.tactileAudioUpstrokeEnabled) private var upstrokeEnabled = true
    @AppStorage(DefaultsKey.tactileAudioUpstrokeGain) private var upstrokeGain = 0.65
    @AppStorage(DefaultsKey.tactileAudioSpatialWidth) private var spatialWidth = 0.75
    @AppStorage(DefaultsKey.tactileAudioPitchVariation) private var pitchVariation = 0.035
    @AppStorage(DefaultsKey.tactileAudioAutoMuteMic) private var autoMuteMic = true
    @AppStorage(DefaultsKey.tactileAudioAutoMuteMusic) private var autoMuteMusic = TactileAudioSupport.MusicDuckMode.duck50.rawValue
    @AppStorage(DefaultsKey.tactileAudioPauseInPasswords) private var pauseInPasswords = true
    @AppStorage(DefaultsKey.tactileAudioHUDEnabled) private var hudEnabled = false
    @AppStorage(DefaultsKey.tactileAudioHUDShortcutsOnly) private var hudShortcutsOnly = true
    @AppStorage(DefaultsKey.tactileAudioHUDPosition) private var hudPosition = TactileAudioSupport.HUDPosition.bottomCenter.rawValue
    @AppStorage(DefaultsKey.tactileAudioCommunityCatalogEnabled) private var catalogEnabled = false
    @AppStorage(DefaultsKey.tactileAudioCommunityCatalogURL) private var catalogURL = TactileAudioSupport.defaultCommunityCatalogURL

    @State private var newMutedApp = ""
    @State private var mutedAppsList: [String] = []
    @State private var checkedCatalogOnce = false
    @State private var isImportingPack = false
    @State private var importError: String?

    private var strings: TactileAudioStrings { FeatureStrings.tactileAudio(l10n.language) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(strings.pageTitle).font(.title2.bold())
                    Text(strings.pageSubtitle)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                masterCard
                profilesCard
                mixingCard
                smartMuteCard
                hudCard
                customPacksCard
            }
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
            .padding(22)
        }
        .toggleStyle(.switch)
        .onAppear {
            mutedAppsList = UserDefaults.standard.stringArray(forKey: DefaultsKey.tactileAudioMutedApps) ?? []
            service.refreshInstalledPacks()
            service.syncWithPreferences()
        }
    }

    private var masterCard: some View {
        SettingsCard {
            SettingsRow(symbol: "waveform", title: strings.enableToggle, caption: strings.enableCaption) {
                Toggle(strings.enableToggle, isOn: $enabled)
                    .labelsHidden()
                    .onChange(of: enabled) { _, isOn in
                        if isOn && !permissions.accessibility {
                            permissions.requestAccessibility()
                        }
                        service.syncWithPreferences()
                    }
            }
            if (enabled || hudEnabled) && !permissions.accessibility {
                PermissionRow(kind: .accessibility)
            }
            Text(strings.privacyNote)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var profilesCard: some View {
        SettingsCard(title: strings.profilesCardTitle) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 8)], spacing: 8) {
                ForEach(service.allProfileChoices) { choice in
                    let selected = service.activeProfileID == choice.id
                    Button {
                        service.selectProfile(choice.id)
                        service.playPreview(profileID: choice.id)
                    } label: {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(switchAccentColor(for: choice))
                                .frame(width: 9, height: 9)
                                .overlay {
                                    if selected {
                                        Circle().strokeBorder(Color.white.opacity(0.9), lineWidth: 1.5)
                                    }
                                }
                            VStack(alignment: .leading, spacing: 1) {
                                Text(choice.name)
                                    .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                    .lineLimit(1)
                                Text(choice.isCustomPack ? strings.customPackBadge : choice.subtitle)
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 2)
                            Image(systemName: selected ? "checkmark.circle.fill" : "play.circle")
                                .font(.system(size: 12))
                                .foregroundStyle(selected ? Color.accentColor : .secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(selected ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.06),
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(selected ? Color.accentColor.opacity(0.75) : .clear, lineWidth: 1)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack {
                Spacer()
                Button {
                    service.playPreview()
                } label: {
                    Label(strings.previewButton, systemImage: "play.fill")
                }
                .controlSize(.small)
            }
        }
    }

    private func switchAccentColor(for choice: TactileAudioService.ProfileChoice) -> Color {
        if choice.isCustomPack { return .purple }
        switch choice.id {
        case "holy-panda": return .orange
        case "alpaca": return .pink
        case "cream": return Color(red: 0.90, green: 0.80, blue: 0.62)
        case "ink-black", "mx-black": return Color(white: 0.25)
        case "ink-red": return .red
        case "turquoise": return .teal
        case "mx-blue", "alps-blue": return .blue
        case "mx-brown": return .brown
        case "box-navy": return .indigo
        case "buckling-spring", "vintage-typewriter": return .yellow
        case "topre": return .mint
        default: return .accentColor
        }
    }

    private var mixingCard: some View {
        SettingsCard(title: strings.mixCardTitle) {
            sliderRow(
                label: strings.keyboardVolumeLabel,
                valueText: "\(Int((keyboardVolume * 100).rounded()))%",
                value: $keyboardVolume,
                range: 0...1
            )
            sliderRow(
                label: strings.specialKeysGainLabel,
                valueText: "\(Int((specialKeysGain * 100).rounded()))%",
                value: $specialKeysGain,
                range: 0.5...1.5
            )
            Divider()
            SettingsRow(symbol: "arrow.up.circle", title: strings.upstrokeToggle) {
                Toggle(strings.upstrokeToggle, isOn: $upstrokeEnabled)
                    .labelsHidden()
            }
            if upstrokeEnabled {
                sliderRow(
                    label: strings.upstrokeGainLabel,
                    valueText: "\(Int((upstrokeGain * 100).rounded()))%",
                    value: $upstrokeGain,
                    range: 0...1
                )
            }
            Divider()
            SettingsRow(symbol: "computermouse", title: strings.mouseSoundsToggle) {
                Toggle(strings.mouseSoundsToggle, isOn: $mouseEnabled)
                    .labelsHidden()
            }
            if mouseEnabled {
                sliderRow(
                    label: strings.mouseVolumeLabel,
                    valueText: "\(Int((mouseVolume * 100).rounded()))%",
                    value: $mouseVolume,
                    range: 0...1
                )
            }
            Divider()
            sliderRow(
                label: strings.spatialWidthLabel,
                valueText: "\(Int((spatialWidth * 100).rounded()))%",
                value: $spatialWidth,
                range: 0...1
            )
            sliderRow(
                label: strings.pitchVariationLabel,
                valueText: "±\(Int((pitchVariation * 100).rounded()))%",
                value: $pitchVariation,
                range: 0...0.08
            )
        }
    }

    private var smartMuteCard: some View {
        SettingsCard(title: strings.smartMuteCardTitle) {
            SettingsRow(symbol: "mic.slash", title: strings.autoMuteMicToggle, caption: strings.autoMuteMicCaption) {
                Toggle(strings.autoMuteMicToggle, isOn: $autoMuteMic)
                    .labelsHidden()
            }
            SettingsRow(symbol: "music.note", title: strings.autoMuteMusicLabel) {
                Picker(strings.autoMuteMusicLabel, selection: $autoMuteMusic) {
                    Text(strings.musicOff).tag(TactileAudioSupport.MusicDuckMode.off.rawValue)
                    Text(strings.musicDuck).tag(TactileAudioSupport.MusicDuckMode.duck50.rawValue)
                    Text(strings.musicMute).tag(TactileAudioSupport.MusicDuckMode.mute.rawValue)
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 190)
            }
            SettingsRow(symbol: "lock.shield", title: strings.pauseInPasswordsToggle, caption: strings.pauseInPasswordsCaption) {
                Toggle(strings.pauseInPasswordsToggle, isOn: $pauseInPasswords)
                    .labelsHidden()
            }
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                Text(strings.mutedAppsLabel)
                    .font(.caption.weight(.medium))
                HStack(spacing: 8) {
                    TextField(strings.addMutedAppPlaceholder, text: $newMutedApp)
                        .textFieldStyle(.roundedBorder)
                    Button(strings.addButton) {
                        service.addMutedApp(bundleID: newMutedApp)
                        mutedAppsList = UserDefaults.standard.stringArray(forKey: DefaultsKey.tactileAudioMutedApps) ?? []
                        newMutedApp = ""
                    }
                    .controlSize(.small)
                    .disabled(newMutedApp.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if !mutedAppsList.isEmpty {
                    ForEach(mutedAppsList, id: \.self) { bundleID in
                        HStack {
                            Text(bundleID)
                                .font(.caption.monospaced())
                            Spacer()
                            Button(role: .destructive) {
                                service.removeMutedApp(bundleID: bundleID)
                                mutedAppsList = UserDefaults.standard.stringArray(forKey: DefaultsKey.tactileAudioMutedApps) ?? []
                            } label: {
                                Image(systemName: "xmark.circle")
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private var hudCard: some View {
        SettingsCard(title: strings.hudCardTitle) {
            SettingsRow(symbol: "keyboard", title: strings.hudEnableToggle, caption: strings.hudEnableCaption) {
                Toggle(strings.hudEnableToggle, isOn: $hudEnabled)
                    .labelsHidden()
                    .onChange(of: hudEnabled) { _, isOn in
                        if isOn && !permissions.accessibility {
                            permissions.requestAccessibility()
                        }
                        service.syncWithPreferences()
                    }
            }
            if hudEnabled {
                SettingsRow(symbol: "command", title: strings.hudShortcutsOnlyToggle) {
                    Toggle(strings.hudShortcutsOnlyToggle, isOn: $hudShortcutsOnly)
                        .labelsHidden()
                }
                SettingsRow(symbol: "macwindow", title: strings.hudPositionLabel) {
                    Picker(strings.hudPositionLabel, selection: $hudPosition) {
                        Text(strings.posBottomCenter).tag(TactileAudioSupport.HUDPosition.bottomCenter.rawValue)
                        Text(strings.posBottomLeft).tag(TactileAudioSupport.HUDPosition.bottomLeft.rawValue)
                        Text(strings.posBottomRight).tag(TactileAudioSupport.HUDPosition.bottomRight.rawValue)
                        Text(strings.posTopLeft).tag(TactileAudioSupport.HUDPosition.topLeft.rawValue)
                        Text(strings.posTopRight).tag(TactileAudioSupport.HUDPosition.topRight.rawValue)
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 170)
                }
            }
        }
    }

    private var customPacksCard: some View {
        SettingsCard(title: strings.packsCardTitle) {
            HStack(spacing: 10) {
                Button {
                    openImportPanel()
                } label: {
                    Label(strings.importPackButton, systemImage: "square.and.arrow.down")
                }
                .controlSize(.small)
                .disabled(isImportingPack)

                if isImportingPack {
                    ProgressView().controlSize(.small)
                }

                Button {
                    SoundPackLoader.revealSoundPacksFolder()
                } label: {
                    Label(strings.openPacksFolderButton, systemImage: "folder")
                }
                .controlSize(.small)
                Spacer()
            }

            if let importError {
                Text(importError)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if service.customPacks.isEmpty {
                Text(strings.noCustomPacks)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(service.customPacks) { pack in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(pack.name).font(.callout.weight(.medium))
                            if !pack.author.isEmpty || !pack.description.isEmpty {
                                Text([pack.author, pack.description].filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button(strings.previewButton) {
                            service.playPreview(profileID: pack.id)
                        }
                        .controlSize(.mini)
                        Button(role: .destructive) {
                            service.deleteCustomPack(pack)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider()

            SettingsRow(symbol: "globe", title: strings.communityCatalogToggle, caption: strings.communityCatalogCaption) {
                Toggle(strings.communityCatalogToggle, isOn: $catalogEnabled)
                    .labelsHidden()
            }

            if catalogEnabled {
                HStack(spacing: 8) {
                    TextField(TactileAudioSupport.defaultCommunityCatalogURL, text: $catalogURL)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption.monospaced())
                    Button(strings.checkCatalogButton) {
                        checkedCatalogOnce = true
                        service.refreshCommunityCatalog()
                    }
                    .controlSize(.small)
                    .disabled(service.isLoadingCatalog)
                }

                if checkedCatalogOnce && !service.isLoadingCatalog && service.communityCatalog.isEmpty {
                    Text(strings.catalogEmptyNote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                ForEach(service.communityCatalog) { entry in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.name).font(.callout.weight(.medium))
                            Text("\(entry.author) · \(entry.description)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(strings.installPackButton) {
                            service.installCommunityPack(entry)
                        }
                        .controlSize(.small)
                        .disabled(service.downloadingPackIDs.contains(entry.id))
                    }
                }
            }
        }
    }

    private func sliderRow(label: String, valueText: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 190, alignment: .leading)
            Slider(value: value, in: range)
                .controlSize(.small)
            Text(valueText)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 46, alignment: .trailing)
        }
    }

    private func openImportPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.zip, .folder]
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            importError = nil
            isImportingPack = true
            service.importSoundPackAsync(from: url) { succeeded in
                isImportingPack = false
                if !succeeded {
                    importError = "Could not import “\(url.lastPathComponent)”. Make sure it is a valid soundpack folder or .zip containing pack.json or config.json and supported audio files."
                }
            }
        }
    }
}
