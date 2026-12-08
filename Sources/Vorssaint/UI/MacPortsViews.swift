// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

enum PackageManagerBackend: String, CaseIterable, Identifiable {
    case homebrew
    case macports

    var id: String { rawValue }
}

struct MacPortsSettingsContent: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var macports = MacPortsManager.shared
    @State private var query = ""

    private var text: MacPortsStrings { MacPortsStrings.localized(l10n.language) }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
                .padding([.horizontal, .top], 16)
                .padding(.bottom, 12)
            Divider()
            HStack(spacing: 0) {
                packageList
                    .frame(width: 232)
                    .frame(maxHeight: .infinity)
                Divider()
                detailPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            if macports.installed.isEmpty {
                macports.refreshInstalled()
            }
        }
    }

    private var toolbar: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                TextField(text.searchPlaceholder, text: $query)
                    .textFieldStyle(.roundedBorder)
                    .frame(minWidth: 160)
                    .onSubmit { search() }
                Button {
                    search()
                } label: {
                    Label(text.searchButton, systemImage: "magnifyingglass")
                }
                .fixedSize()
                .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || macports.isBusy)
                Button {
                    macports.refreshInstalled()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .fixedSize()
                .help(text.refresh)
                .disabled(macports.isBusy)
                Button {
                    macports.runSelfupdateInTerminal()
                } label: {
                    Label(text.selfupdate, systemImage: "arrow.triangle.2.circlepath")
                }
                .fixedSize()
            }

            HStack(spacing: 8) {
                Label("\(text.installedTitle): \(macports.installed.count)", systemImage: "shippingbox")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if macports.isLoadingOutdated {
                    ProgressView().controlSize(.mini)
                    Text(text.updates).font(.caption).foregroundStyle(.secondary)
                } else if macports.outdatedCount > 0 {
                    Label("\(text.updates) \(macports.outdatedCount)", systemImage: "arrow.up.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Button {
                        macports.runUpgradeOutdatedInTerminal()
                    } label: {
                        Label(text.upgradeAll, systemImage: "arrow.up.circle")
                    }
                    .controlSize(.small)
                }
                Spacer(minLength: 0)
            }

            if let cmd = macports.lastTerminalCommand {
                Label(String(format: text.terminalOpenedFormat, cmd), systemImage: "terminal")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if let error = macports.errorMessage, !error.isEmpty {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .lineLimit(2)
            }
        }
    }

    private var packageList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                if macports.isSearching {
                    section(text.searchResultsTitle) {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.mini)
                            Text(text.loading).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } else if !macports.searchResults.isEmpty {
                    section(text.searchResultsTitle, count: macports.searchResults.count) {
                        ForEach(macports.searchResults) { pkg in
                            row(pkg)
                        }
                    }
                } else if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    section(text.searchResultsTitle, count: 0) {
                        Text(text.searchEmpty).font(.caption).foregroundStyle(.secondary)
                    }
                }

                let ordered = MacPortsParser.updatesFirst(macports.installed)
                section(text.installedTitle, count: ordered.count) {
                    if macports.isLoadingInstalled {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.mini)
                            Text(text.loading).font(.caption).foregroundStyle(.secondary)
                        }
                    } else if ordered.isEmpty {
                        Text(text.noPackages).font(.caption).foregroundStyle(.secondary)
                    } else {
                        ForEach(ordered) { pkg in
                            row(pkg)
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 12)
        }
    }

    private func section<Content: View>(_ title: String, count: Int? = nil,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                if let count {
                    Text("\(count)")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.tertiary)
                }
            }
            content()
        }
    }

    private func row(_ package: MacPortsPackage) -> some View {
        let selected = macports.selectedPackage?.id == package.id
        return Button {
            macports.select(package)
        } label: {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(package.name)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                    if let update = package.update {
                        Text(update.versionSummary)
                            .font(.system(size: 10))
                            .foregroundStyle(.orange)
                            .lineLimit(1)
                    } else if let version = package.versionText {
                        Text(version)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if package.hasUpdateAvailable {
                    Circle().fill(.orange).frame(width: 6, height: 6)
                } else if package.isInstalled {
                    Circle().fill(.green.opacity(0.75)).frame(width: 6, height: 6)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(selected ? Color.accentColor.opacity(0.16) : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
    }

    private var detailPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let package = macports.selectedPackage {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(package.name)
                            .font(.system(size: 18, weight: .semibold))
                            .textSelection(.enabled)
                        statusBadge(package)
                        Spacer()
                        if macports.isLoadingDetails {
                            ProgressView().controlSize(.small)
                        }
                    }

                    if let desc = package.desc, !desc.isEmpty {
                        Text(desc)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        if let update = package.update {
                            detailRow(text.versionLabel, update.versionSummary)
                        } else if let version = package.versionText {
                            detailRow(text.versionLabel, version)
                        }
                        if let variants = package.variants, !variants.isEmpty {
                            detailRow(text.variantsLabel, variants)
                        }
                        if let categories = package.categories, !categories.isEmpty {
                            detailRow(text.categoriesLabel, categories)
                        }
                        if let license = package.license, !license.isEmpty {
                            detailRow(text.licenseLabel, license)
                        }
                    }
                    .font(.callout)

                    HStack(spacing: 8) {
                        if package.isInstalled {
                            if package.hasUpdateAvailable {
                                Button {
                                    macports.runUpgradeInTerminal(package)
                                } label: {
                                    Label(text.upgrade, systemImage: "arrow.up.circle")
                                }
                                .buttonStyle(.borderedProminent)
                            }
                            Button(role: .destructive) {
                                macports.runUninstallInTerminal(package)
                            } label: {
                                Label(text.uninstall, systemImage: "trash")
                            }
                        } else {
                            Button {
                                macports.runInstallInTerminal(package)
                            } label: {
                                Label(text.install, systemImage: "arrow.down.circle")
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        if let homepage = package.homepage, let url = URL(string: homepage) {
                            Button {
                                NSWorkspace.shared.open(url)
                            } label: {
                                Label(text.homepageAction, systemImage: "safari")
                            }
                        }
                    }

                    Text(text.terminalNotice)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(text.detailsTitle, systemImage: "shippingbox")
                            .font(.system(size: 18, weight: .semibold))
                        Text(text.noSelection)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func detailRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).multilineTextAlignment(.trailing).textSelection(.enabled)
        }
    }

    private func statusBadge(_ package: MacPortsPackage) -> some View {
        let title = package.hasUpdateAvailable ? text.updateAvailableBadge
            : (package.isActive ? text.activeBadge
               : (package.isInstalled ? text.installedBadge : text.notInstalledBadge))
        let color: Color = package.hasUpdateAvailable ? .orange : (package.isInstalled ? .green : .secondary)
        return Text(title)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.12)))
    }

    private func search() {
        macports.clearSelection()
        macports.search(query: query)
    }
}

struct PanelMacPortsView: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var macports = MacPortsManager.shared
    @State private var query = ""
    @State private var showInstalled = true

    private var text: MacPortsStrings { MacPortsStrings.localized(l10n.language) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("", selection: $showInstalled) {
                Text(text.searchButton).tag(false)
                Text("\(text.installedTitle) \(macports.installed.count)").tag(true)
            }
            .labelsHidden()
            .pickerStyle(.segmented)

            if !showInstalled {
                HStack(spacing: 6) {
                    TextField(text.searchPlaceholder, text: $query)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { macports.search(query: query) }
                    Button {
                        macports.search(query: query)
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || macports.isBusy)
                }
                .panelCard()
                listCard(macports.searchResults, emptyText: text.searchEmpty, isLoading: macports.isSearching)
            } else {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 7) {
                        Button {
                            macports.refreshInstalled()
                        } label: {
                            Label(text.refresh, systemImage: "arrow.clockwise")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(macports.isBusy)
                        Button {
                            macports.runSelfupdateInTerminal()
                        } label: {
                            Label(text.selfupdate, systemImage: "arrow.triangle.2.circlepath")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        Spacer(minLength: 0)
                    }
                    if macports.outdatedCount > 0 {
                        HStack {
                            Label("\(text.updates) \(macports.outdatedCount)", systemImage: "arrow.up.circle.fill")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.orange)
                            Spacer()
                            Button {
                                macports.runUpgradeOutdatedInTerminal()
                            } label: {
                                Label(text.upgradeAll, systemImage: "arrow.up.circle")
                                    .font(.system(size: 10, weight: .medium))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
                .panelCard()
                listCard(MacPortsParser.updatesFirst(macports.installed),
                         emptyText: text.noPackages,
                         isLoading: macports.isLoadingInstalled)
            }

            if let pkg = macports.selectedPackage {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(pkg.name).font(.system(size: 12, weight: .semibold))
                        Spacer()
                        if let v = pkg.update?.versionSummary ?? pkg.versionText {
                            Text(v).font(.system(size: 10)).foregroundStyle(.secondary)
                        }
                    }
                    if let desc = pkg.desc, !desc.isEmpty {
                        Text(desc)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    HStack(spacing: 6) {
                        if pkg.isInstalled {
                            if pkg.hasUpdateAvailable {
                                Button(text.upgrade) { macports.runUpgradeInTerminal(pkg) }
                                    .buttonStyle(.borderedProminent).controlSize(.small)
                            }
                            Button(text.uninstall, role: .destructive) { macports.runUninstallInTerminal(pkg) }
                                .buttonStyle(.bordered).controlSize(.small)
                        } else {
                            Button(text.install) { macports.runInstallInTerminal(pkg) }
                                .buttonStyle(.borderedProminent).controlSize(.small)
                        }
                    }
                }
                .panelCard()
            }
        }
        .onAppear {
            if macports.installed.isEmpty {
                macports.refreshInstalled()
            }
        }
    }

    private func listCard(_ packages: [MacPortsPackage], emptyText: String, isLoading: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if isLoading {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text(text.loading).font(.system(size: 10.5)).foregroundStyle(.secondary)
                }
            } else if packages.isEmpty {
                Text(emptyText).font(.system(size: 10.5)).foregroundStyle(.secondary)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        ForEach(packages.prefix(120)) { pkg in
                            Button {
                                macports.select(pkg)
                            } label: {
                                HStack {
                                    Text(pkg.name).font(.system(size: 11, weight: .medium)).lineLimit(1)
                                    Spacer()
                                    Text(pkg.update?.versionSummary ?? pkg.versionText ?? "")
                                        .font(.system(size: 9.5))
                                        .foregroundStyle(pkg.hasUpdateAvailable ? .orange : .secondary)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 4)
                                .background(
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(macports.selectedPackage?.id == pkg.id ? Color.accentColor.opacity(0.16) : Color.clear)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 190)
            }
        }
        .panelCard()
    }
}
