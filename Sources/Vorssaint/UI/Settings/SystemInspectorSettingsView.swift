// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// Native macOS Phase 7 Deep System Inspector view:
/// 1. Mac Hardware, CPU, GPUs, DIMM memory & USB-C PD Charger
/// 2. Wi-Fi & Network Inspector (RSSI/Noise/SNR, Channel/Band/PHY, Ping/Jitter, DNS Presets, Opt-in Public IP)
/// 3. APFS Storage Breakdown, NVMe SMART Health, Time Machine Local Snapshots & Smart Eject / Disk Unlocker
/// 4. USB & Thunderbolt Device Tree with USB 2.0 Bottleneck Detection
struct SystemInspectorSettingsView: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var inspector = SystemInspectorService.shared
    @ObservedObject private var smartSampler = ThermalThrottleSampler.shared

    @State private var revealSerial = false

    private var strings: SystemInspectorStrings { FeatureStrings.systemInspector(l10n.language) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Spacer()
                Button {
                    inspector.refreshAll()
                } label: {
                    Label(strings.refreshAllButton, systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(inspector.isRefreshingHardware || inspector.isRefreshingNetwork || inspector.isRefreshingStorage || inspector.isRefreshingUSB)
            }

            hardwareCard
            networkCard
            storageCard
            usbCard
        }
        .onAppear {
            if inspector.hardware == nil {
                inspector.refreshAll()
            } else {
                inspector.refreshNetwork()
                inspector.refreshStorage()
            }
        }
    }

    // MARK: - 1. Hardware, GPUs, Memory Modules & USB-C PD

    private var hardwareCard: some View {
        SettingsCard(title: strings.hardwareSection) {
            if let hw = inspector.hardware {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        NativeSettingsIconBadge(symbol: "desktopcomputer", color: .indigo, size: 32, iconSize: 16, cornerRadius: 8)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(hw.modelName)
                                .font(.headline)
                            Text("\(hw.modelIdentifier) • \(hw.architecture) • macOS \(hw.macOSVersion) (\(hw.macOSBuild))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(strings.uptimeLabel)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(SystemInspectorSupport.formatUptime(hw.uptimeSeconds))
                                .font(.caption.weight(.semibold).monospacedDigit())
                        }
                    }

                    Divider()

                    // Serial Number (masked by default with reveal & copy)
                    SettingsRow(symbol: "barcode", title: strings.serialNumberLabel) {
                        HStack(spacing: 6) {
                            Text(revealSerial ? (hw.serialNumber ?? "--") : SystemInspectorSupport.maskSerialNumber(hw.serialNumber))
                                .font(.system(.callout, design: .monospaced))
                                .textSelection(.enabled)
                            if let serial = hw.serialNumber, !serial.isEmpty {
                                Button(revealSerial ? strings.hideSerialButton : strings.revealSerialButton) {
                                    revealSerial.toggle()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)

                                Button(strings.copySerialButton) {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(serial, forType: .string)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                        }
                    }

                    // Processor & Caches
                    VStack(alignment: .leading, spacing: 4) {
                        Label(strings.cpuLabel, systemImage: "cpu")
                            .font(.subheadline.weight(.semibold))
                        Text(hw.cpuBrand)
                            .font(.callout)
                        HStack(spacing: 8) {
                            specPill("\(hw.physicalCores)C / \(hw.logicalCores)T")
                            if let p = hw.performanceCores, let e = hw.efficiencyCores {
                                specPill("\(p)P + \(e)E")
                            }
                            if let l2 = hw.l2CacheKB {
                                specPill(l2 >= 1024 ? "L2 \(l2 / 1024) MB" : "L2 \(l2) KB")
                            }
                            if let l3 = hw.l3CacheKB {
                                specPill(l3 >= 1024 ? "L3 \(l3 / 1024) MB" : "L3 \(l3) KB")
                            }
                            if let rom = hw.bootROM, !rom.isEmpty {
                                specPill("Boot \(rom)")
                            }
                        }
                    }

                    // GPUs
                    if !hw.gpus.isEmpty {
                        Divider()
                        VStack(alignment: .leading, spacing: 6) {
                            Label(strings.gpuLabel, systemImage: "display")
                                .font(.subheadline.weight(.semibold))
                            ForEach(hw.gpus) { gpu in
                                HStack {
                                    Text(gpu.name)
                                        .font(.callout)
                                    Spacer()
                                    if let vram = gpu.vramLabel {
                                        specPill(vram)
                                    }
                                    if let metal = gpu.metalFamily {
                                        specPill(metal)
                                    }
                                }
                            }
                        }
                    }

                    // Memory Modules / Unified Memory
                    if !hw.memoryModules.isEmpty {
                        Divider()
                        VStack(alignment: .leading, spacing: 6) {
                            Label("\(strings.memoryModulesLabel) (\(Int(hw.totalMemoryGB.rounded())) GB)", systemImage: "memorychip")
                                .font(.subheadline.weight(.semibold))
                            ForEach(hw.memoryModules) { mod in
                                HStack {
                                    Text(mod.slot)
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.secondary)
                                    Text(mod.sizeLabel)
                                        .font(.callout.weight(.medium))
                                    Spacer()
                                    if !mod.typeLabel.isEmpty {
                                        specPill(mod.typeLabel)
                                    }
                                    if !mod.speedLabel.isEmpty {
                                        specPill(mod.speedLabel)
                                    }
                                }
                            }
                        }
                    }

                    // USB-C PD Adapter
                    if let pd = hw.adapterPD {
                        Divider()
                        HStack {
                            Label(strings.adapterPDLabel, systemImage: "powerplug.fill")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            specPill("\(pd.watts) W", tint: .green)
                            if let v = pd.voltageV, let a = pd.amperageA {
                                Text(String(format: "%.1f V × %.2f A", v, a))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(strings.refreshAllButton)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
            }
        }
    }

    // MARK: - 2. Wi-Fi & Network Inspector

    private var networkCard: some View {
        SettingsCard(title: strings.networkSection) {
            VStack(alignment: .leading, spacing: 12) {
                if let wifi = inspector.wifi {
                    HStack(alignment: .center, spacing: 10) {
                        NativeSettingsIconBadge(symbol: "wifi", color: .teal, size: 30, iconSize: 15, cornerRadius: 8)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(wifi.ssid ?? wifi.networkServiceName ?? wifi.interfaceName)
                                    .font(.headline)
                                if let quality = wifi.quality {
                                    let qColor = signalColor(quality)
                                    Text(signalLabel(quality))
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(qColor.opacity(0.16)))
                                        .foregroundStyle(qColor)
                                }
                            }
                            Text(networkSummarySubtitle(wifi))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let tx = wifi.txRateMbps {
                            specPill(String(format: "%.0f Mbps", tx), tint: .blue)
                        }
                    }

                    // RSSI / Noise / SNR & Local IP / Gateway / DNS pills
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], alignment: .leading, spacing: 8) {
                        if let rssi = wifi.rssi {
                            metricBox("RSSI", value: "\(rssi) dBm")
                        }
                        if let noise = wifi.noise {
                            metricBox("Noise", value: "\(noise) dBm")
                        }
                        if let snr = wifi.snr {
                            metricBox("SNR", value: "\(snr) dB")
                        }
                        if let ip = wifi.localIPv4 {
                            metricBox("IPv4 (\(wifi.interfaceName))", value: ip)
                        }
                        if let gw = wifi.gatewayIP {
                            metricBox(strings.gatewayLabel, value: gw)
                        }
                        if !wifi.dnsServers.isEmpty {
                            metricBox("DNS", value: wifi.dnsServers.prefix(2).joined(separator: ", "))
                        }
                    }

                    Divider()

                    // On-demand Ping & Jitter check
                    HStack(spacing: 10) {
                        Button {
                            inspector.runLatencyCheck()
                        } label: {
                            Label(inspector.isRunningPing ? strings.runningLatencyLabel : strings.runLatencyButton,
                                  systemImage: "waveform.path.ecg")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(inspector.isRunningPing)

                        if let gwPing = inspector.gatewayPing {
                            pingPill(title: strings.gatewayLabel, summary: gwPing)
                        }
                        if let netPing = inspector.internetPing {
                            pingPill(title: strings.internetLabel, summary: netPing)
                        }
                        Spacer()
                    }

                    Divider()

                    // Quick DNS Presets + Flush DNS Cache
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(strings.dnsPresetsLabel)
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            if let status = inspector.networkActionStatus {
                                Text(status)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(Color.green)
                            }
                            Button(strings.flushDNSButton) {
                                inspector.flushDNSCache(prompt: strings.adminPromptFlushDNS,
                                                        doneLabel: strings.dnsFlushedLabel)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                        HStack(spacing: 6) {
                            ForEach(SystemInspectorSupport.DNSPreset.allCases) { preset in
                                Button(preset.title) {
                                    inspector.applyDNSPreset(preset, prompt: strings.adminPromptDNS)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(wifi.networkServiceName == nil)
                            }
                        }
                    }

                    Divider()

                    // Opt-in Public IP Lookup
                    SettingsRow(symbol: "globe", title: strings.publicIPLabel, caption: strings.publicIPPrivacyNote) {
                        HStack(spacing: 8) {
                            if let ip = inspector.publicIP {
                                Text(ip)
                                    .font(.system(.callout, design: .monospaced))
                                    .textSelection(.enabled)
                            }
                            Button {
                                inspector.fetchPublicIPOnDemand()
                            } label: {
                                if inspector.isFetchingPublicIP {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Text(strings.lookupPublicIPButton)
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(inspector.isFetchingPublicIP)
                        }
                    }
                } else {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(strings.refreshAllButton)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                }
            }
        }
    }

    // MARK: - 3. APFS Storage, NVMe SMART, Local Snapshots & Smart Eject

    private var storageCard: some View {
        SettingsCard(title: strings.storageSection) {
            VStack(alignment: .leading, spacing: 14) {
                let externalCount = inspector.volumes.filter { !$0.isInternal && $0.isEjectable }.count
                if externalCount > 0 || inspector.ejectStatusMessage != nil {
                    HStack {
                        if let status = inspector.ejectStatusMessage {
                            Text(status)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(inspector.lockingProcessesByVolume.isEmpty ? Color.green : Color.orange)
                        }
                        Spacer()
                        if externalCount > 0 {
                            Button {
                                inspector.ejectAllExternalVolumes(
                                    successFormat: strings.ejectedCountFormat,
                                    busyLabel: strings.ejectBusyLabel
                                )
                            } label: {
                                Label(strings.ejectAllButton, systemImage: "eject.fill")
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(inspector.isEjecting)
                        }
                    }
                }

                // Mounted APFS / External Volumes
                ForEach(inspector.volumes) { vol in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Image(systemName: vol.isInternal ? "internaldrive.fill" : "externaldrive.fill")
                                .foregroundStyle(vol.isInternal ? Color.accentColor : Color.orange)
                            Text(vol.name)
                                .font(.subheadline.weight(.semibold))
                            Text(vol.mountPath)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Spacer()
                            Text(String(format: "%.1f / %.0f GB", vol.usedGB, vol.totalGB))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                            if !vol.isInternal && vol.isEjectable {
                                Button(strings.ejectVolumeButton) {
                                    inspector.ejectVolume(vol,
                                                          successLabel: strings.ejectSuccessLabel,
                                                          busyLabel: strings.ejectBusyLabel)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                                .disabled(inspector.isEjecting)
                            }
                        }

                        storageBar(vol)

                        HStack(spacing: 12) {
                            Text("\(strings.realFreeLabel): \(String(format: "%.1f GB", vol.realFreeGB))")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                            if vol.purgeableGB >= 0.05 {
                                Text("\(strings.purgeableLabel): \(String(format: "%.1f GB", vol.purgeableGB))")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(Color.purple)
                            }
                        }

                        // Disk Unlocker (Locking Processes) if eject failed
                        if let lockers = inspector.lockingProcessesByVolume[vol.mountPath], !lockers.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(strings.lockingProcessesTitle)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.orange)
                                ForEach(lockers) { proc in
                                    HStack {
                                        Text("\(proc.command) (PID \(proc.pid))")
                                            .font(.caption.monospacedDigit())
                                        if let path = proc.samplePath {
                                            Text(path)
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                        }
                                        Spacer()
                                        Button(strings.quitLockingProcessButton) {
                                            inspector.terminateLockingProcess(proc, mountPath: vol.mountPath)
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.mini)
                                    }
                                }
                            }
                            .padding(8)
                            .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                }

                // NVMe / SSD SMART Health
                if !smartSampler.nvmeHealth.isEmpty {
                    Divider()
                    VStack(alignment: .leading, spacing: 8) {
                        Label(strings.nvmeSmartTitle, systemImage: "heart.text.square")
                            .font(.subheadline.weight(.semibold))
                        ForEach(smartSampler.nvmeHealth) { drive in
                            HStack(spacing: 8) {
                                Text(drive.deviceName)
                                    .font(.callout.weight(.medium))
                                    .lineLimit(1)
                                Spacer()
                                if let health = drive.healthRemainingPercent {
                                    specPill("\(health)%")
                                }
                                if let temp = drive.temperatureCelsius {
                                    specPill(String(format: "%.0f °C", temp))
                                }
                                if let bytes = drive.totalWrittenBytes, bytes > 0 {
                                    let tbw = Double(bytes) / 1_000_000_000_000.0
                                    specPill(String(format: "%.1f TBW", tbw))
                                }
                                if let hours = drive.powerOnHours {
                                    specPill("\(hours)h")
                                }
                                let badgeColor: Color = drive.isHealthy ? Color.green : Color.red
                                Text(drive.isHealthy ? strings.smartHealthyBadge : strings.smartWarningBadge)
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(badgeColor.opacity(0.16)))
                                    .foregroundStyle(badgeColor)
                            }
                        }
                    }
                }

                // Time Machine Local Snapshots
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Label("\(strings.snapshotsTitle) (\(inspector.localSnapshots.count))", systemImage: "clock.arrow.circlepath")
                        .font(.subheadline.weight(.semibold))
                    if inspector.localSnapshots.isEmpty {
                        Text(strings.noSnapshotsLabel)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(inspector.localSnapshots.prefix(8)) { snap in
                            HStack {
                                Text(snap.dateStamp)
                                    .font(.system(.caption, design: .monospaced))
                                Spacer()
                                Button(strings.deleteSnapshotButton) {
                                    inspector.deleteSnapshot(snap, prompt: strings.adminPromptSnapshot)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                                .disabled(inspector.deletingSnapshotStamp != nil)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - 4. USB & Thunderbolt Device Tree

    private var usbCard: some View {
        SettingsCard(title: strings.usbSection) {
            if inspector.usbDevices.isEmpty {
                Text(strings.noUSBDevicesLabel)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(inspector.usbDevices) { dev in
                        HStack(spacing: 8) {
                            Image(systemName: dev.isUSB2Bottleneck ? "exclamationmark.triangle.fill" : "cable.connector")
                                .foregroundStyle(dev.isUSB2Bottleneck ? Color.orange : Color.accentColor)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(dev.name)
                                    .font(.callout.weight(.medium))
                                    .lineLimit(1)
                                HStack(spacing: 6) {
                                    if let mfr = dev.manufacturer, !mfr.isEmpty {
                                        Text(mfr)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    if let vid = dev.vendorID, let pid = dev.productID {
                                        Text("\(vid):\(pid)")
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            Spacer()
                            if dev.isUSB2Bottleneck {
                                Text(strings.usbBottleneckBadge)
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color.orange.opacity(0.18)))
                                    .foregroundStyle(Color.orange)
                            }
                            if let ma = dev.currentMA, ma > 0 {
                                specPill("\(ma) mA")
                            }
                            specPill(dev.speedLabel, tint: dev.speedMbps >= 5000 ? .green : .secondary)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Shared Helpers

    private func storageBar(_ vol: SystemInspectorSupport.StorageVolumeDetail) -> some View {
        let total = max(0.01, vol.totalGB)
        let usedRatio = min(1.0, max(0.0, vol.usedGB / total))
        let purgeRatio = min(1.0 - usedRatio, max(0.0, vol.purgeableGB / total))
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color.secondary.opacity(0.16))
                HStack(spacing: 1) {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(vol.usedPercent >= 90 ? Color.red : Color.accentColor)
                        .frame(width: max(0, geo.size.width * usedRatio))
                    if purgeRatio > 0.005 {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(Color.purple.opacity(0.75))
                            .frame(width: max(0, geo.size.width * purgeRatio))
                    }
                }
            }
        }
        .frame(height: 8)
    }

    private func specPill(_ text: String, tint: Color = .secondary) -> some View {
        Text(text)
            .font(.caption2.weight(.medium).monospacedDigit())
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Capsule().fill(tint.opacity(0.13)))
            .foregroundStyle(tint == .secondary ? Color.primary : tint)
    }

    private func metricBox(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.weight(.semibold).monospacedDigit())
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func pingPill(title: String, summary: SystemInspectorSupport.PingSummary) -> some View {
        let color: Color = summary.packetLossPercent > 0 ? Color.red : (summary.avgMs < 25 ? Color.green : Color.orange)
        return HStack(spacing: 4) {
            Text(title)
                .font(.caption2.weight(.semibold))
            Text(String(format: "%.1f ms • ±%.1f ms", summary.avgMs, summary.jitterMs))
                .font(.caption2.monospacedDigit())
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(color.opacity(0.14)))
        .foregroundStyle(color)
    }

    private func networkSummarySubtitle(_ wifi: SystemInspectorSupport.WiFiDiagnostics) -> String {
        var parts: [String] = []
        if let phy = wifi.phyMode { parts.append(phy) }
        if let band = wifi.band { parts.append(band) }
        if let ch = wifi.channel {
            if let width = wifi.channelWidthMHz {
                parts.append("Ch \(ch) (\(width) MHz)")
            } else {
                parts.append("Ch \(ch)")
            }
        }
        if let sec = wifi.security { parts.append(sec) }
        if parts.isEmpty { parts.append(wifi.interfaceName) }
        return parts.joined(separator: " • ")
    }

    private func signalLabel(_ quality: SystemInspectorSupport.SignalQuality) -> String {
        switch quality {
        case .excellent: return strings.signalExcellent
        case .good: return strings.signalGood
        case .fair: return strings.signalFair
        case .weak: return strings.signalWeak
        }
    }

    private func signalColor(_ quality: SystemInspectorSupport.SignalQuality) -> Color {
        switch quality {
        case .excellent: return Color.green
        case .good: return Color.teal
        case .fair: return Color.orange
        case .weak: return Color.red
        }
    }
}
