// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// Native macOS Phase 8 Swiss Army & Smart Automations settings view:
/// 1. Smart Automations ("When X -> Do Y")
/// 2. Offline Dev Toolbox & Screen Ruler
/// 3. Wake-on-LAN & `/etc/hosts` Profile Switcher
/// 4. Startup Items Manager (LaunchAgents & LaunchDaemons)
struct SwissArmySettingsView: View {
    private enum TriggerKind: String, CaseIterable, Identifiable {
        case displayConnect
        case displayDisconnect
        case powerBattery
        case powerAC
        case wifi
        case appLaunch
        case appQuit
        var id: String { rawValue }
    }

    private enum ActionKind: String, CaseIterable, Identifiable {
        case keepAwakeOn
        case keepAwakeOff
        case tactileOn
        case tactileOff
        case darkModeOn
        case darkModeOff
        case thermalSilent
        case thermalMax
        case workspaceProfile
        var id: String { rawValue }
    }

    private enum StartupFilter: String, CaseIterable, Identifiable {
        case all
        case userAgent
        case globalAgent
        case globalDaemon
        var id: String { rawValue }
    }

    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var automations = AutomationRulesService.shared
    @ObservedObject private var workspaces = WorkspaceProfileService.shared
    @ObservedObject private var wol = WakeOnLANService.shared
    @ObservedObject private var startup = StartupItemsService.shared
    @ObservedObject private var ruler = ScreenRulerService.shared

    @AppStorage(DefaultsKey.automationRulesEnabled) private var automationsEnabled = true

    // Automation rule draft state
    @State private var draftTriggerKind: TriggerKind = .displayConnect
    @State private var draftTriggerArg = ""
    @State private var draftActionKind: ActionKind = .keepAwakeOn
    @State private var draftWorkspaceID: UUID?

    // Offline Dev Toolbox scratchpad state
    @State private var devInput = ""
    @State private var devOutput = ""
    @State private var devStatus = ""

    // Wake-on-LAN draft state
    @State private var wolName = ""
    @State private var wolMAC = ""
    @State private var wolBroadcast = "255.255.255.255"

    // Hosts profile draft state
    @State private var hostsName = ""
    @State private var hostsEntries = "127.0.0.1 local.dev"

    // Startup items filter
    @State private var startupFilter: StartupFilter = .all

    private var strings: SwissArmyStrings { FeatureStrings.swissArmy(l10n.language) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            automationsCard
            devToolboxAndRulerCard
            wolAndHostsCard
            startupItemsCard
        }
        .onAppear {
            if draftWorkspaceID == nil {
                draftWorkspaceID = workspaces.profiles.first?.id
            }
            if startup.items.isEmpty {
                startup.refresh()
            }
            wol.refreshActiveHostsProfile()
        }
    }

    // MARK: - 1. Smart Automations

    private var automationsCard: some View {
        SettingsCard(title: strings.automationsSection) {
            VStack(alignment: .leading, spacing: 12) {
                SettingsRow(symbol: "bolt.badge.automatic",
                            title: strings.automationsEnableToggle,
                            caption: strings.automationsCaption) {
                    Toggle(strings.automationsEnableToggle, isOn: $automationsEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }

                Divider()

                // Compact Rule Builder
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text(strings.triggerLabel)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Picker("", selection: $draftTriggerKind) {
                            Text(strings.triggerDisplayConnect).tag(TriggerKind.displayConnect)
                            Text(strings.triggerDisplayDisconnect).tag(TriggerKind.displayDisconnect)
                            Text(strings.triggerPowerBattery).tag(TriggerKind.powerBattery)
                            Text(strings.triggerPowerAC).tag(TriggerKind.powerAC)
                            Text(strings.triggerWiFi).tag(TriggerKind.wifi)
                            Text(strings.triggerAppLaunch).tag(TriggerKind.appLaunch)
                            Text(strings.triggerAppQuit).tag(TriggerKind.appQuit)
                        }
                        .labelsHidden()

                        if draftTriggerKind == .wifi || draftTriggerKind == .appLaunch || draftTriggerKind == .appQuit {
                            TextField(draftTriggerKind == .wifi ? "SSID" : "com.apple.Safari", text: $draftTriggerArg)
                                .textFieldStyle(.roundedBorder)
                                .frame(maxWidth: 180)
                        }
                    }

                    HStack(spacing: 8) {
                        Text(strings.actionLabel)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Picker("", selection: $draftActionKind) {
                            Text(strings.actionKeepAwakeOn).tag(ActionKind.keepAwakeOn)
                            Text(strings.actionKeepAwakeOff).tag(ActionKind.keepAwakeOff)
                            Text(strings.actionTactileOn).tag(ActionKind.tactileOn)
                            Text(strings.actionTactileOff).tag(ActionKind.tactileOff)
                            Text(strings.actionDarkModeOn).tag(ActionKind.darkModeOn)
                            Text(strings.actionDarkModeOff).tag(ActionKind.darkModeOff)
                            Text(strings.actionThermalSilent).tag(ActionKind.thermalSilent)
                            Text(strings.actionThermalMax).tag(ActionKind.thermalMax)
                            if !workspaces.profiles.isEmpty {
                                Text(strings.actionWorkspaceProfile).tag(ActionKind.workspaceProfile)
                            }
                        }
                        .labelsHidden()

                        if draftActionKind == .workspaceProfile, !workspaces.profiles.isEmpty {
                            Picker("", selection: Binding(
                                get: { draftWorkspaceID ?? workspaces.profiles.first?.id ?? UUID() },
                                set: { draftWorkspaceID = $0 }
                            )) {
                                ForEach(workspaces.profiles) { profile in
                                    Text(profile.name).tag(profile.id)
                                }
                            }
                            .labelsHidden()
                        }

                        Spacer()
                        Button(strings.addRuleButton) {
                            addDraftRule()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }

                Divider()

                if automations.rules.isEmpty {
                    Text(strings.noRulesLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(automations.rules) { rule in
                            HStack(spacing: 8) {
                                Toggle("", isOn: Binding(
                                    get: { rule.isEnabled },
                                    set: { _ in automations.toggleRule(rule.id) }
                                ))
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.mini)

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(rule.name)
                                        .font(.callout.weight(.medium))
                                        .lineLimit(1)
                                    if let last = rule.lastTriggeredAt {
                                        Text(last.formatted(date: .omitted, time: .shortened))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Button(strings.testRuleButton) {
                                    automations.testRunRule(rule)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)

                                Button(role: .destructive) {
                                    automations.deleteRule(rule.id)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - 2. Offline Dev Toolbox & Screen Ruler

    private var devToolboxAndRulerCard: some View {
        SettingsCard(title: strings.devToolboxSection) {
            VStack(alignment: .leading, spacing: 12) {
                SettingsRow(symbol: "ruler",
                            title: strings.screenRulerTitle,
                            caption: strings.screenRulerCaption) {
                    Button {
                        ruler.toggle()
                    } label: {
                        Label(strings.screenRulerButton, systemImage: "ruler")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                Divider()

                Text(strings.devToolboxCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                // Quick Offline Generators
                HStack(spacing: 6) {
                    Button("UUID v4") {
                        setDevResult(SwissArmySupport.generateUUID(), status: "UUID v4")
                    }
                    Button("ULID") {
                        setDevResult(SwissArmySupport.generateULID(), status: "ULID")
                    }
                    Button("Password (24)") {
                        setDevResult(SwissArmySupport.generatePassword(length: 24), status: "24 chars")
                    }
                    Button("Unix Now") {
                        setDevResult("\(Int64(Date().timeIntervalSince1970))", status: SwissArmySupport.formatISO8601(Date()))
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                // Offline Transform Input -> Output
                TextField("JSON, JWT, Base64, Unix Timestamp or text...", text: $devInput)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.callout, design: .monospaced))

                HStack(spacing: 6) {
                    Button("JSON Format") {
                        if let out = SwissArmySupport.formatJSON(devInput) {
                            setDevResult(out, status: "Valid JSON")
                        } else {
                            devStatus = "Invalid JSON"
                        }
                    }
                    Button("JWT Decode") {
                        if let jwt = SwissArmySupport.decodeJWT(devInput) {
                            let flag = jwt.isExpired == true ? "EXPIRED" : "JWT"
                            setDevResult(jwt.payloadPretty, status: flag)
                        } else {
                            devStatus = "Invalid JWT"
                        }
                    }
                    Button("Base64 Enc") {
                        setDevResult(SwissArmySupport.encodeBase64(devInput), status: "Base64")
                    }
                    Button("Base64 Dec") {
                        if let out = SwissArmySupport.decodeBase64(devInput) {
                            setDevResult(out, status: "Decoded")
                        } else {
                            devStatus = "Invalid Base64"
                        }
                    }
                    Button("SHA-256") {
                        setDevResult(SwissArmySupport.sha256Hex(devInput), status: "SHA-256")
                    }
                    Button("Timestamp") {
                        if let ts = SwissArmySupport.convertUnixTimestamp(devInput) {
                            setDevResult("\(ts.isoUTC) (\(ts.localDisplay))", status: "Epoch")
                        } else {
                            devStatus = "Invalid epoch"
                        }
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)

                if !devOutput.isEmpty || !devStatus.isEmpty {
                    HStack(alignment: .top, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            if !devStatus.isEmpty {
                                Text(devStatus)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                            if !devOutput.isEmpty {
                                Text(devOutput)
                                    .font(.system(.caption, design: .monospaced))
                                    .textSelection(.enabled)
                                    .lineLimit(6)
                            }
                        }
                        Spacer()
                        if !devOutput.isEmpty {
                            Button {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(devOutput, forType: .string)
                            } label: {
                                Image(systemName: "doc.on.doc")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                    }
                    .padding(8)
                    .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
        }
    }

    // MARK: - 3. Wake-on-LAN & `/etc/hosts` Profiles

    private var wolAndHostsCard: some View {
        SettingsCard(title: strings.wolSection) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    TextField("NAS / Desktop", text: $wolName)
                        .textFieldStyle(.roundedBorder)
                    TextField("AA:BB:CC:DD:EE:FF", text: $wolMAC)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.callout, design: .monospaced))
                    TextField("255.255.255.255", text: $wolBroadcast)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 130)
                        .font(.system(.callout, design: .monospaced))
                    Button(strings.wolAddHostButton) {
                        if wol.addHost(name: wolName, macAddress: wolMAC, broadcastIP: wolBroadcast) {
                            wolName = ""
                            wolMAC = ""
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                if let status = wol.lastWOLStatus {
                    Text(status)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.green)
                }

                if wol.hosts.isEmpty {
                    Text(strings.wolNoHostsLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(wol.hosts) { host in
                        HStack {
                            Image(systemName: "desktopcomputer")
                                .foregroundStyle(Color.accentColor)
                            Text(host.name)
                                .font(.callout.weight(.medium))
                            Text(host.macAddress)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button(strings.wolWakeButton) {
                                wol.sendWakePacket(to: host,
                                                   successLabel: strings.wolSentLabel,
                                                   failureLabel: strings.wolFailedLabel)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.mini)

                            Button(role: .destructive) {
                                wol.deleteHost(host.id)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                    }
                }

                Divider()

                // `/etc/hosts` Profile Switcher
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label(strings.hostsSection, systemImage: "network.badge.shield.half.filled")
                            .font(.subheadline.weight(.semibold))
                        if let active = wol.activeHostsProfileName {
                            Text("\(strings.hostsActiveLabel): \(active)")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.green.opacity(0.16)))
                                .foregroundStyle(Color.green)
                        }
                        Spacer()
                        Button(strings.hostsResetButton) {
                            wol.applyHostsProfile(nil,
                                                  adminPrompt: strings.adminPromptHosts,
                                                  doneLabel: strings.hostsAppliedLabel)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }

                    HStack(spacing: 6) {
                        TextField("Staging / Dev", text: $hostsName)
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 160)
                        TextField("127.0.0.1 api.local", text: $hostsEntries)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(.callout, design: .monospaced))
                        Button(strings.hostsAddProfileButton) {
                            if wol.addHostsProfile(name: hostsName, entries: hostsEntries) {
                                hostsName = ""
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    if let status = wol.lastHostsStatus {
                        Text(status)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.green)
                    }

                    ForEach(wol.hostsProfiles) { profile in
                        HStack {
                            Text(profile.name)
                                .font(.callout.weight(.medium))
                            Text(profile.entries.replacingOccurrences(of: "\n", with: " ; "))
                                .font(.system(.caption2, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Spacer()
                            Button(strings.hostsApplyButton) {
                                wol.applyHostsProfile(profile,
                                                      adminPrompt: strings.adminPromptHosts,
                                                      doneLabel: strings.hostsAppliedLabel)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            Button(role: .destructive) {
                                wol.deleteHostsProfile(profile.id)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 4. Startup Items Manager (LaunchAgents & LaunchDaemons)

    private var startupItemsCard: some View {
        SettingsCard(title: strings.startupSection) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(strings.startupCaption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button {
                        startup.refresh()
                    } label: {
                        Label(strings.startupRefreshButton, systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .disabled(startup.isScanning)
                }

                Picker("", selection: $startupFilter) {
                    Text(strings.startupAllFilter).tag(StartupFilter.all)
                    Text(strings.startupUserAgents).tag(StartupFilter.userAgent)
                    Text(strings.startupSystemAgents).tag(StartupFilter.globalAgent)
                    Text(strings.startupSystemDaemons).tag(StartupFilter.globalDaemon)
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                let visibleItems = filteredStartupItems
                ForEach(visibleItems.prefix(25)) { item in
                    HStack(spacing: 8) {
                        Toggle("", isOn: Binding(
                            get: { !item.isDisabled },
                            set: { enabled in
                                startup.setEnabled(enabled, item: item, adminPrompt: strings.adminPromptStartup)
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .disabled(item.isAppleSystem || startup.busyItemID != nil)

                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.label)
                                .font(.callout.weight(.medium))
                                .lineLimit(1)
                            Text(item.program)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer()
                        Text(scopeLabel(item.scope))
                            .font(.caption2)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.secondary.opacity(0.12)))
                            .foregroundStyle(.secondary)

                        Button(strings.startupRevealButton) {
                            startup.revealInFinder(item)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private var filteredStartupItems: [SwissArmySupport.StartupItem] {
        startup.items.filter { item in
            switch startupFilter {
            case .all: return true
            case .userAgent: return item.scope == .userAgent
            case .globalAgent: return item.scope == .globalAgent
            case .globalDaemon: return item.scope == .globalDaemon
            }
        }
    }

    private func scopeLabel(_ scope: SwissArmySupport.StartupScope) -> String {
        switch scope {
        case .userAgent: return strings.startupUserAgents
        case .globalAgent: return strings.startupSystemAgents
        case .globalDaemon: return strings.startupSystemDaemons
        }
    }

    private func setDevResult(_ output: String, status: String) {
        devOutput = output
        devStatus = status
    }

    private func addDraftRule() {
        let arg = draftTriggerArg.trimmingCharacters(in: .whitespacesAndNewlines)
        let trigger: SwissArmySupport.AutomationTrigger
        let triggerText: String
        switch draftTriggerKind {
        case .displayConnect:
            trigger = .externalDisplayConnected
            triggerText = strings.triggerDisplayConnect
        case .displayDisconnect:
            trigger = .externalDisplayDisconnected
            triggerText = strings.triggerDisplayDisconnect
        case .powerBattery:
            trigger = .powerSourceBattery
            triggerText = strings.triggerPowerBattery
        case .powerAC:
            trigger = .powerSourceAC
            triggerText = strings.triggerPowerAC
        case .wifi:
            guard !arg.isEmpty else { return }
            trigger = .wifiConnected(ssid: arg)
            triggerText = "Wi-Fi: \(arg)"
        case .appLaunch:
            guard !arg.isEmpty else { return }
            trigger = .appLaunched(bundleID: arg)
            triggerText = "Launch: \(arg)"
        case .appQuit:
            guard !arg.isEmpty else { return }
            trigger = .appTerminated(bundleID: arg)
            triggerText = "Quit: \(arg)"
        }

        let action: SwissArmySupport.AutomationAction
        let actionText: String
        switch draftActionKind {
        case .keepAwakeOn:
            action = .setKeepAwake(enabled: true)
            actionText = strings.actionKeepAwakeOn
        case .keepAwakeOff:
            action = .setKeepAwake(enabled: false)
            actionText = strings.actionKeepAwakeOff
        case .tactileOn:
            action = .setTactileAudio(enabled: true)
            actionText = strings.actionTactileOn
        case .tactileOff:
            action = .setTactileAudio(enabled: false)
            actionText = strings.actionTactileOff
        case .darkModeOn:
            action = .setDarkMode(enabled: true)
            actionText = strings.actionDarkModeOn
        case .darkModeOff:
            action = .setDarkMode(enabled: false)
            actionText = strings.actionDarkModeOff
        case .thermalSilent:
            action = .setThermalPreset(preset: ThermalTuningSupport.ThermalPreset.silent.rawValue)
            actionText = strings.actionThermalSilent
        case .thermalMax:
            action = .setThermalPreset(preset: ThermalTuningSupport.ThermalPreset.maxRender.rawValue)
            actionText = strings.actionThermalMax
        case .workspaceProfile:
            let profile = workspaces.profiles.first(where: { $0.id == draftWorkspaceID }) ?? workspaces.profiles.first
            guard let profile else { return }
            action = .applyWorkspaceProfile(profileID: profile.id, profileName: profile.name)
            actionText = profile.name
        }

        let rule = SwissArmySupport.AutomationRule(
            name: "\(triggerText) -> \(actionText)",
            trigger: trigger,
            action: action
        )
        automations.addRule(rule)
        draftTriggerArg = ""
    }
}
