// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Semantic Apple System Settings squircle colors keyed by page or SF Symbol.
enum NativeSettingsPalette {
    static func color(for page: SettingsPage, feature: AppFeature? = nil) -> Color {
        if let feature {
            switch feature.group {
            case .sound: return .pink
            case .energyDisplay:
                return feature == .displayStudio || feature == .brightness || feature == .extraBrightness
                    ? .cyan : .green
            case .windowsDock: return .blue
            case .mouseKeyboard: return .purple
            case .clipboardFiles: return .orange
            case .dynamicIsland: return .indigo
            case .monitor: return .indigo
            case .tools:
                switch feature {
                case .screenshot, .screenRecorder, .cameraPreview, .mediaTools: return .red
                case .cleaner, .uninstaller, .homebrew, .appUpdates, .diskImageInstaller: return .orange
                default: return .teal
                }
            }
        }
        switch page {
        case .general: return Color(nsColor: .systemGray)
        case .features: return .indigo
        case .widgets: return .blue
        case .monitor, .performanceStudio: return .indigo
        case .hardwareInspector: return .teal
        case .swissArmy: return .orange
        case .displayStudio: return .cyan
        case .energy: return .green
        case .notch, .notchMascot: return .indigo
        case .mouse, .magicMousePro, .keyRemapper, .keyDebounce, .superKey, .shortcuts, .textSnippets: return .purple
        case .tactileAudio: return .pink
        case .switcher, .dock, .windowLayout, .autoQuit, .quitProtection: return .blue
        case .clipboard, .cutPaste, .shelf, .cleaner, .uninstaller, .homebrew, .appUpdates: return .orange
        case .screenshot, .media: return .red
        case .radialMenu, .commandBar, .quickTools, .urlCleaner, .killProcess, .portManager: return .teal
        case .releaseNotes, .support: return .blue
        case .advanced, .about: return Color(nsColor: .systemGray)
        }
    }

    static func color(forSymbol symbol: String) -> Color {
        NativeSettingsIconBadge.symbolColor(for: symbol)
    }
}

/// Native macOS System Settings squircle icon badge (SF Symbol in white over a
/// subtle top-lit semantic color gradient with crisp hairline edge).
struct NativeSettingsIconBadge: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 20
    var iconSize: CGFloat = 10.5
    var cornerRadius: CGFloat = 5.5

    static func symbolColor(for symbol: String) -> Color {
        let s = symbol.lowercased()
        if s.contains("battery") || s.contains("bolt") || s.contains("cup.and.saucer") || s.contains("leaf") {
            return .green
        }
        if s.contains("display") || s.contains("sun") || s.contains("tv") || s.contains("pip") {
            return .cyan
        }
        if s.contains("speaker") || s.contains("waveform") || s.contains("music") || s.contains("mic") || s.contains("headphones") {
            return .pink
        }
        if s.contains("keyboard") || s.contains("mouse") || s.contains("command") || s.contains("cursorarrow") || s.contains("hand") {
            return .purple
        }
        if s.contains("trash") || s.contains("folder") || s.contains("doc") || s.contains("archivebox") || s.contains("shippingbox") || s.contains("clipboard") {
            return .orange
        }
        if s.contains("camera") || s.contains("video") || s.contains("record") || s.contains("photo") {
            return .red
        }
        if s.contains("cpu") || s.contains("memory") || s.contains("thermometer") || s.contains("fan") || s.contains("gauge") || s.contains("sparkles") {
            return .indigo
        }
        if s.contains("wifi") || s.contains("network") || s.contains("antenna") {
            return .teal
        }
        return .accentColor
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [color.opacity(0.88), color],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5)
            Image(systemName: symbol)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(.white)
                .symbolRenderingMode(.hierarchical)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// One rounded group of related controls on a redesigned Settings page, with
/// an optional heading. Styled to match native macOS grouped Settings panels.
struct SettingsCard<Content: View>: View {
    let title: String?
    let content: Content
    @Environment(\.colorScheme) private var colorScheme

    init(title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(colorScheme == .dark ? 0.52 : 0.88))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08), lineWidth: 0.5)
        )
    }
}

/// Where a row's text column starts, so follow-up controls can line up with it.
let settingsRowTextInset: CGFloat = 26 + 12

/// Icon, title, one line of explanation and the control on the right. A nil
/// symbol shows the app's own menu bar glyph, for rows about that icon.
struct SettingsRow<Accessory: View>: View {
    let symbol: String?
    let title: String
    let badge: String?
    let caption: String?
    let iconTint: Color?
    let accessory: Accessory

    init(symbol: String?, title: String, badge: String? = nil, caption: String? = nil,
         iconTint: Color? = nil,
         @ViewBuilder accessory: () -> Accessory) {
        self.symbol = symbol
        self.title = title
        self.badge = badge
        self.caption = caption
        self.iconTint = iconTint
        self.accessory = accessory()
    }

    var body: some View {
        HStack(spacing: 12) {
            iconTile
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 13, weight: .regular))
                    if let badge {
                        Text(badge)
                            .font(.system(size: 9, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(Color.accentColor))
                            .accessibilityHidden(true)
                    }
                }
                if let caption {
                    Text(caption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            accessory
        }
    }

    @ViewBuilder
    private var iconTile: some View {
        if let symbol {
            NativeSettingsIconBadge(
                symbol: symbol,
                color: iconTint ?? NativeSettingsIconBadge.symbolColor(for: symbol),
                size: 26,
                iconSize: 12.5,
                cornerRadius: 6.5
            )
        } else {
            // The menu bar draws the glyph white on a dark bar; the badge keeps
            // that pairing so it reads as the same icon in both appearances.
            MenuBarGlyph()
                .frame(width: 17, height: 13)
                .frame(width: 26, height: 26)
                .background(Color.black.opacity(0.84),
                            in: RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5)
                )
        }
    }
}

/// A switch for an option that needs another feature. While it cannot be
/// used, its feature uninstalled or something else ruling it out, the option
/// reads greyed and off, since a disabled switch looks like one that is just
/// off, and a readable line under it says why.
struct SettingsFeatureSwitchRow: View {
    let symbol: String
    let title: String
    var caption: String? = nil
    @Binding var isOn: Bool
    let feature: AppFeature
    /// False while something else rules the option out, as the caption says.
    var enabled = true
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var features = FeatureRuntime.shared

    var body: some View {
        let installed = features.isAvailable(feature)
        let usable = installed && enabled
        VStack(alignment: .leading, spacing: 6) {
            SettingsRow(symbol: symbol, title: title, caption: usable ? caption : nil) {
                Toggle(title, isOn: usable ? $isOn : .constant(false)).labelsHidden().toggleStyle(.switch)
            }
            .disabled(!usable)
            .saturation(usable ? 1 : 0)
            .opacity(usable ? 1 : 0.45)
            if !installed {
                HStack(spacing: 10) {
                    Text(feature.enableReason(l10n))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(FeatureStrings.notchEditor(l10n.language).openFeatures) { feature.showInFeatures() }
                        .controlSize(.small)
                }
                .padding(.leading, settingsRowTextInset)
            } else if !usable, let caption {
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, settingsRowTextInset)
            }
        }
    }
}

/// A row that picks one of a few options: segments beside the title while the
/// row fits on one line, under the title otherwise, and a menu there when the
/// segments don't fit either. A row wider than its column would center the page
/// and cut it on both sides.
struct SettingsChoiceRow<Value: Hashable, Options: View>: View {
    let symbol: String?
    let title: String
    @Binding var selection: Value
    let options: Options

    init(symbol: String?, title: String, selection: Binding<Value>, @ViewBuilder options: () -> Options) {
        self.symbol = symbol
        self.title = title
        _selection = selection
        self.options = options()
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            SettingsRow(symbol: symbol, title: title) {
                picker.pickerStyle(.segmented).fixedSize()
            }
            VStack(alignment: .leading, spacing: 8) {
                SettingsRow(symbol: symbol, title: title) { EmptyView() }
                ViewThatFits(in: .horizontal) {
                    picker.pickerStyle(.segmented).fixedSize()
                    picker.pickerStyle(.menu).fixedSize()
                }
                .padding(.leading, settingsRowTextInset)
            }
        }
    }

    private var picker: some View {
        Picker(title, selection: $selection) { options }.labelsHidden()
    }
}

/// A row whose choice is a menu: beside the title while the row fits on one
/// line, under the title otherwise, lined up with its text, or with its icon
/// when the menu is wider than the text leaves room for. A menu kept beside a
/// title that has to wrap squeezes the title letter by letter, and a row
/// wider than its column would center the page and cut it on both sides.
struct SettingsMenuRow<Value: Hashable, Options: View>: View {
    let symbol: String?
    let title: String
    @Binding var selection: Value
    let options: Options

    init(symbol: String?, title: String, selection: Binding<Value>, @ViewBuilder options: () -> Options) {
        self.symbol = symbol
        self.title = title
        _selection = selection
        self.options = options()
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            SettingsRow(symbol: symbol, title: title) { menu }
            VStack(alignment: .leading, spacing: 8) {
                SettingsRow(symbol: symbol, title: title) { EmptyView() }
                // Only the menu's width decides here: a title too long for one
                // line wraps above it either way.
                ViewThatFits(in: .horizontal) {
                    menu.padding(.leading, settingsRowTextInset)
                    menu
                }
            }
        }
    }

    private var menu: some View {
        Picker(title, selection: $selection) { options }.pickerStyle(.menu).labelsHidden().fixedSize()
    }
}

/// A switch pushed to the trailing edge with its label at the leading one,
/// so a shared control that carries its own label lines up with the rows
/// around it on a redesigned page.
struct TrailingSwitchToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.label
            Spacer(minLength: 12)
            Toggle(isOn: configuration.$isOn) { EmptyView() }
                .labelsHidden()
                .toggleStyle(.switch)
        }
    }
}
