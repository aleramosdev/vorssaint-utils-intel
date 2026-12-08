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
    @State private var localFilterText = ""
    @State private var filter: MacPortsFilter = .requested
    @State private var pendingAction: MacPortsPendingAction?
    @State private var copiedFeedback = false

    private var text: MacPortsStrings { MacPortsStrings.localized(l10n.language) }

    private var filteredInstalled: [MacPortsPackage] {
        MacPortsParser.filtered(macports.installed, filter: filter, localQuery: localFilterText)
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
                .padding([.horizontal, .top], 16)
                .padding(.bottom, 12)
            if !macports.isShellConfigured {
                Divider()
                shellSetupBanner
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
            }
            Divider()
            HStack(spacing: 0) {
                packageList
                    .frame(width: 256)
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
            } else {
                macports.refreshShellConfigurationStatus()
            }
        }
        .confirmationDialog(confirmationTitle,
                            isPresented: confirmationPresented,
                            titleVisibility: .visible) {
            if let action = pendingAction {
                Button(actionTitle(for: action), role: isDestructive(action) ? .destructive : nil) {
                    macports.performInTerminal(action)
                    pendingAction = nil
                }
            }
            Button(l10n.s.uninstallerCancel, role: .cancel) {
                pendingAction = nil
            }
        } message: {
            if let action = pendingAction, let cmd = macports.commandText(for: action) {
                Text(String(format: text.confirmActionBodyFormat, cmd))
            }
        }
    }

    private var toolbar: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    TextField(text.searchPlaceholder, text: $query)
                        .textFieldStyle(.roundedBorder)
                        .frame(minWidth: 160)
                        .onSubmit { search() }
                    if !query.isEmpty {
                        Button {
                            query = ""
                            macports.clearSearchResults()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                if macports.isSearching {
                    Button {
                        macports.cancelSearch()
                    } label: {
                        Label(text.cancelSearch, systemImage: "xmark")
                    }
                    .fixedSize()
                } else {
                    Button {
                        search()
                    } label: {
                        Label(text.searchButton, systemImage: "magnifyingglass")
                    }
                    .fixedSize()
                    .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || macports.isLoadingInstalled)
                }
                Button {
                    macports.refreshInstalled()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .fixedSize()
                .help(text.refresh)
                .disabled(macports.isLoadingInstalled)
                Button {
                    pendingAction = MacPortsPendingAction(action: .selfupdate)
                } label: {
                    Label(text.selfupdate, systemImage: "arrow.triangle.2.circlepath")
                }
                .fixedSize()
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    filterPicker
                    Spacer(minLength: 0)
                    statusSummary
                }
                VStack(alignment: .leading, spacing: 6) {
                    filterPicker
                    statusSummary
                }
            }

            if filter == .cleanup && macports.cleanupCount > 0 {
                HStack(spacing: 8) {
                    if macports.inactiveCount > 0 {
                        Button {
                            pendingAction = MacPortsPendingAction(action: .uninstallInactive)
                        } label: {
                            Label("\(text.uninstallInactive) (\(macports.inactiveCount))", systemImage: "trash")
                        }
                        .controlSize(.small)
                    }
                    if macports.leavesCount > 0 {
                        Button {
                            pendingAction = MacPortsPendingAction(action: .uninstallLeaves)
                        } label: {
                            Label("\(text.uninstallLeaves) (\(macports.leavesCount))", systemImage: "leaf")
                        }
                        .controlSize(.small)
                    }
                    Button {
                        pendingAction = MacPortsPendingAction(action: .reclaim)
                    } label: {
                        Label(text.reclaim, systemImage: "sparkles")
                    }
                    .controlSize(.small)
                    Spacer(minLength: 0)
                }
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

    private var filterPicker: some View {
        Picker("", selection: $filter) {
            Text("\(text.filterRequested) \(macports.requestedCount > 0 ? macports.requestedCount : macports.installed.count)")
                .tag(MacPortsFilter.requested)
            Text("\(text.filterAll) \(macports.installed.count)")
                .tag(MacPortsFilter.all)
            Text("\(text.filterOutdated) \(macports.outdatedCount)")
                .tag(MacPortsFilter.outdated)
            Text("\(text.filterCleanup) \(macports.cleanupCount)")
                .tag(MacPortsFilter.cleanup)
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .frame(maxWidth: 420)
    }

    @ViewBuilder
    private var statusSummary: some View {
        HStack(spacing: 8) {
            if macports.isLoadingOutdated {
                ProgressView().controlSize(.mini)
                Text(text.updates).font(.caption).foregroundStyle(.secondary)
            } else if macports.outdatedCount > 0 {
                Label("\(text.updates) \(macports.outdatedCount)", systemImage: "arrow.up.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                Button {
                    pendingAction = MacPortsPendingAction(action: .upgradeAll)
                } label: {
                    Label(text.upgradeAll, systemImage: "arrow.up.circle")
                }
                .controlSize(.small)
            } else if macports.cleanupCount > 0 && filter != .cleanup {
                Button {
                    pendingAction = MacPortsPendingAction(action: .reclaim)
                } label: {
                    Label(text.reclaim, systemImage: "sparkles")
                }
                .controlSize(.small)
            }
        }
    }

    private var shellSetupBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "terminal")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 4) {
                Text(text.shellSetupTitle)
                    .font(.system(size: 12, weight: .semibold))
                Text(macports.didOpenShellConfig ? text.shellSetupOpened : text.shellSetupBody)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button {
                macports.openShellConfiguration()
            } label: {
                Label(text.shellSetupButton, systemImage: "wrench.and.screwdriver")
            }
            .controlSize(.small)
            .buttonStyle(.borderedProminent)
            Button {
                macports.refreshShellConfigurationStatus()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .controlSize(.small)
            .help(text.refresh)
        }
    }

    private var packageList: some View {
        VStack(spacing: 0) {
            HStack(spacing: 5) {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                TextField(text.filterInstalledPlaceholder, text: $localFilterText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
                if !localFilterText.isEmpty {
                    Button {
                        localFilterText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            Divider()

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
                            ForEach(macports.searchResults.prefix(150)) { pkg in
                                row(pkg)
                            }
                        }
                    } else if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        section(text.searchResultsTitle, count: 0) {
                            Text(text.searchEmpty).font(.caption).foregroundStyle(.secondary)
                        }
                    }

                    let list = filteredInstalled
                    section(sectionTitleForFilter, count: list.count) {
                        if macports.isLoadingInstalled {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.mini)
                                Text(text.loading).font(.caption).foregroundStyle(.secondary)
                            }
                        } else if list.isEmpty {
                            Text(emptyMessageForFilter).font(.caption).foregroundStyle(.secondary)
                        } else {
                            ForEach(list) { pkg in
                                row(pkg)
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 12)
            }
        }
    }

    private var sectionTitleForFilter: String {
        switch filter {
        case .requested: return text.filterRequested
        case .all: return text.installedTitle
        case .outdated: return text.filterOutdated
        case .cleanup: return text.filterCleanup
        }
    }

    private var emptyMessageForFilter: String {
        switch filter {
        case .outdated: return text.noOutdated
        case .cleanup: return text.noCleanupNeeded
        case .requested, .all: return text.noPackages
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
            copiedFeedback = false
            macports.select(package)
        } label: {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(package.name)
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                        if package.isLeaf {
                            Text(text.leafBadge)
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.secondary.opacity(0.14)))
                        }
                    }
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
                } else if !package.isActive && package.isInstalled {
                    Circle().fill(.secondary.opacity(0.6)).frame(width: 6, height: 6)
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
                        if package.isInstalled {
                            roleBadge(package)
                        }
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
                        if !package.availableVariants.isEmpty {
                            detailRow(text.availableVariantsLabel, package.availableVariants.joined(separator: ", "))
                        }
                        if let categories = package.categories, !categories.isEmpty {
                            detailRow(text.categoriesLabel, categories)
                        }
                        if let license = package.license, !license.isEmpty {
                            detailRow(text.licenseLabel, license)
                        }
                    }
                    .font(.callout)

                    if !package.allDependencies.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("\(text.dependenciesLabel) (\(package.allDependencies.count))")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 6)], alignment: .leading, spacing: 6) {
                                ForEach(package.allDependencies, id: \.self) { dep in
                                    Button {
                                        copiedFeedback = false
                                        macports.selectByName(dep)
                                    } label: {
                                        Text(dep)
                                            .font(.system(size: 10.5, weight: .medium))
                                            .lineLimit(1)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(Capsule().fill(Color.secondary.opacity(0.12)))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    HStack(spacing: 8) {
                        if package.isInstalled {
                            if package.hasUpdateAvailable {
                                Button {
                                    pendingAction = MacPortsPendingAction(action: .upgrade, package: package)
                                } label: {
                                    Label(text.upgrade, systemImage: "arrow.up.circle")
                                }
                                .buttonStyle(.borderedProminent)
                            }
                            Button(role: .destructive) {
                                pendingAction = MacPortsPendingAction(action: .uninstall, package: package)
                            } label: {
                                Label(text.uninstall, systemImage: "trash")
                            }
                        } else {
                            Button {
                                pendingAction = MacPortsPendingAction(action: .install, package: package)
                            } label: {
                                Label(text.install, systemImage: "arrow.down.circle")
                            }
                            .buttonStyle(.borderedProminent)
                        }

                        if let copyCmd = primaryCommand(for: package) {
                            Button {
                                macports.copyCommand(copyCmd)
                                copiedFeedback = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                    copiedFeedback = false
                                }
                            } label: {
                                Label(copiedFeedback ? text.copiedCommand : text.copyCommand,
                                      systemImage: copiedFeedback ? "checkmark" : "doc.on.doc")
                            }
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

    private func primaryCommand(for package: MacPortsPackage) -> String? {
        let action: MacPortsPendingAction
        if package.isInstalled {
            action = MacPortsPendingAction(action: package.hasUpdateAvailable ? .upgrade : .uninstall,
                                           package: package)
        } else {
            action = MacPortsPendingAction(action: .install, package: package)
        }
        return macports.commandText(for: action)
    }

    private func detailRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).multilineTextAlignment(.trailing).textSelection(.enabled)
        }
    }

    private func statusBadge(_ package: MacPortsPackage) -> some View {
        let title: String
        if package.hasUpdateAvailable {
            let advice = MacPortsUpdateAdvice.isRecommended(portName: package.name)
                ? text.updateRecommendedBadge : text.updateOptionalBadge
            title = "\(text.updateAvailableBadge) · \(advice)"
        } else if package.isActive {
            title = text.activeBadge
        } else if package.isInstalled {
            title = text.inactiveBadge
        } else {
            title = text.notInstalledBadge
        }
        let color: Color = package.hasUpdateAvailable ? .orange : (package.isActive ? .green : .secondary)
        return Text(title)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.12)))
    }

    private func roleBadge(_ package: MacPortsPackage) -> some View {
        let title = package.isRequested ? text.requestedBadge
            : (package.isLeaf ? text.leafBadge : text.dependencyBadge)
        let color: Color = package.isRequested ? .accentColor : .secondary
        return Text(title)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.12)))
    }

    private var confirmationPresented: Binding<Bool> {
        Binding {
            pendingAction != nil
        } set: { shown in
            if !shown { pendingAction = nil }
        }
    }

    private var confirmationTitle: String {
        guard let pendingAction else { return "" }
        switch pendingAction.action {
        case .install: return text.confirmInstallTitle
        case .uninstall: return text.confirmUninstallTitle
        case .upgrade: return text.confirmUpgradeTitle
        case .upgradeAll: return text.confirmUpgradeAllTitle
        case .selfupdate: return text.confirmSelfupdateTitle
        case .reclaim, .uninstallInactive, .uninstallLeaves: return text.confirmReclaimTitle
        }
    }

    private func actionTitle(for action: MacPortsPendingAction) -> String {
        switch action.action {
        case .install: return text.install
        case .uninstall: return text.uninstall
        case .upgrade: return text.upgrade
        case .upgradeAll: return text.upgradeAll
        case .selfupdate: return text.selfupdate
        case .reclaim: return text.reclaim
        case .uninstallInactive: return text.uninstallInactive
        case .uninstallLeaves: return text.uninstallLeaves
        }
    }

    private func isDestructive(_ action: MacPortsPendingAction) -> Bool {
        switch action.action {
        case .uninstall, .uninstallInactive, .uninstallLeaves, .reclaim: return true
        default: return false
        }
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
    @State private var filter: MacPortsFilter = .requested
    @State private var copiedFeedback = false

    private var text: MacPortsStrings { MacPortsStrings.localized(l10n.language) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("", selection: $showInstalled) {
                Text(text.searchButton).tag(false)
                Text("\(text.installedTitle) \(macports.installed.count)").tag(true)
            }
            .labelsHidden()
            .pickerStyle(.segmented)

            if !macports.isShellConfigured {
                VStack(alignment: .leading, spacing: 6) {
                    Label(text.shellSetupTitle, systemImage: "terminal")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text(macports.didOpenShellConfig ? text.shellSetupOpened : text.shellSetupBody)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button {
                        macports.openShellConfiguration()
                    } label: {
                        Label(text.shellSetupButton, systemImage: "wrench.and.screwdriver")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .panelCard()
            }

            if !showInstalled {
                HStack(spacing: 6) {
                    TextField(text.searchPlaceholder, text: $query)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { macports.search(query: query) }
                    if !query.isEmpty {
                        Button {
                            query = ""
                            macports.clearSearchResults()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    if macports.isSearching {
                        Button {
                            macports.cancelSearch()
                        } label: {
                            Image(systemName: "xmark")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    } else {
                        Button {
                            macports.search(query: query)
                        } label: {
                            Image(systemName: "magnifyingglass")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || macports.isLoadingInstalled)
                    }
                }
                .panelCard()
                listCard(macports.searchResults, emptyText: text.searchEmpty, isLoading: macports.isSearching)
            } else {
                VStack(alignment: .leading, spacing: 7) {
                    Picker("", selection: $filter) {
                        Text("\(text.filterRequested) \(macports.requestedCount > 0 ? macports.requestedCount : macports.installed.count)")
                            .tag(MacPortsFilter.requested)
                        Text("\(text.filterAll) \(macports.installed.count)")
                            .tag(MacPortsFilter.all)
                        Text("\(text.filterCleanup) \(macports.cleanupCount)")
                            .tag(MacPortsFilter.cleanup)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)

                    HStack(spacing: 6) {
                        Button {
                            macports.refreshInstalled()
                        } label: {
                            Label(text.refresh, systemImage: "arrow.clockwise")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(macports.isLoadingInstalled)
                        Button {
                            macports.performInTerminal(MacPortsPendingAction(action: .selfupdate))
                        } label: {
                            Label(text.selfupdate, systemImage: "arrow.triangle.2.circlepath")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        if macports.cleanupCount > 0 {
                            Button {
                                macports.performInTerminal(MacPortsPendingAction(action: .reclaim))
                            } label: {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 10.5, weight: .medium))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .help(text.reclaim)
                        }
                        Spacer(minLength: 0)
                    }
                    if macports.outdatedCount > 0 {
                        HStack {
                            Label("\(text.updates) \(macports.outdatedCount)", systemImage: "arrow.up.circle.fill")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.orange)
                            Spacer()
                            Button {
                                macports.performInTerminal(MacPortsPendingAction(action: .upgradeAll))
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
                let list = MacPortsParser.filtered(macports.installed, filter: filter)
                listCard(list,
                         emptyText: filter == .cleanup ? text.noCleanupNeeded : text.noPackages,
                         isLoading: macports.isLoadingInstalled)
            }

            if let pkg = macports.selectedPackage {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(pkg.name).font(.system(size: 12, weight: .semibold))
                        Spacer()
                        if let v = pkg.update?.versionSummary ?? pkg.versionText {
                            Text(v).font(.system(size: 10))
                                .foregroundStyle(pkg.hasUpdateAvailable ? .orange : .secondary)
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
                                Button(text.upgrade) {
                                    macports.performInTerminal(MacPortsPendingAction(action: .upgrade, package: pkg))
                                }
                                .buttonStyle(.borderedProminent).controlSize(.small)
                            }
                            Button(text.uninstall, role: .destructive) {
                                macports.performInTerminal(MacPortsPendingAction(action: .uninstall, package: pkg))
                            }
                            .buttonStyle(.bordered).controlSize(.small)
                        } else {
                            Button(text.install) {
                                macports.performInTerminal(MacPortsPendingAction(action: .install, package: pkg))
                            }
                            .buttonStyle(.borderedProminent).controlSize(.small)
                        }
                        if let cmd = macports.commandText(for: MacPortsPendingAction(
                            action: pkg.isInstalled ? (pkg.hasUpdateAvailable ? .upgrade : .uninstall) : .install,
                            package: pkg
                        )) {
                            Button {
                                macports.copyCommand(cmd)
                                copiedFeedback = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                    copiedFeedback = false
                                }
                            } label: {
                                Image(systemName: copiedFeedback ? "checkmark" : "doc.on.doc")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .help(copiedFeedback ? text.copiedCommand : text.copyCommand)
                        }
                        if let homepage = pkg.homepage, let url = URL(string: homepage) {
                            Button {
                                NSWorkspace.shared.open(url)
                            } label: {
                                Image(systemName: "safari")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .help(text.homepageAction)
                        }
                    }
                }
                .panelCard()
            }
        }
        .onAppear {
            if macports.installed.isEmpty {
                macports.refreshInstalled()
            } else {
                macports.refreshShellConfigurationStatus()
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
                                copiedFeedback = false
                                macports.select(pkg)
                            } label: {
                                HStack {
                                    Text(pkg.name).font(.system(size: 11, weight: .medium)).lineLimit(1)
                                    if pkg.isLeaf {
                                        Text(text.leafBadge)
                                            .font(.system(size: 8, weight: .semibold))
                                            .foregroundStyle(.secondary)
                                            .padding(.horizontal, 4)
                                            .padding(.vertical, 1)
                                            .background(Capsule().fill(Color.secondary.opacity(0.14)))
                                    }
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
