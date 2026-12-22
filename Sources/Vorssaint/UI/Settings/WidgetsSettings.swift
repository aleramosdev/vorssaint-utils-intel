// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// Native Settings page for Desktop Widgets customization, Bluetooth device
/// discovery & management, and iPhone/iPad USB + Wi-Fi battery monitoring.
struct WidgetsSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var store = WidgetCustomizationStore.shared
    @ObservedObject private var publisher = WidgetSnapshotPublisher.shared
    @StateObject private var btScanner = BluetoothDeviceScanner()
    @State private var iosAvailable = IOSDeviceBatterySampler.isLibimobiledeviceAvailable
    @State private var wifiIOSCount = 0
    @State private var checkingIOS = false

    private var s: WidgetSettingsStrings { FeatureStrings.widgetSettings(l10n.language) }
    private var ws: WidgetStrings { WidgetStrings.localized(l10n.language.rawValue) }

    private struct WidgetGalleryItem: Identifiable {
        let id: String
        let title: String
        let description: String
        let symbol: String
        let tint: Color
        let sizes: String
    }

    private var galleryItems: [WidgetGalleryItem] {
        [
            WidgetGalleryItem(
                id: VorssaintWidgetKind.batteries,
                title: ws.batteriesTitle,
                description: ws.batteriesDescription,
                symbol: "battery.100.bolt",
                tint: .green,
                sizes: "S · M · L"
            ),
            WidgetGalleryItem(
                id: VorssaintWidgetKind.system,
                title: ws.systemTitle,
                description: ws.systemDescription,
                symbol: "cpu",
                tint: .blue,
                sizes: "S · M · L"
            ),
            WidgetGalleryItem(
                id: VorssaintWidgetKind.ai,
                title: ws.aiTitle,
                description: ws.aiDescription,
                symbol: "sparkles",
                tint: .purple,
                sizes: "S · M · L"
            ),
            WidgetGalleryItem(
                id: VorssaintWidgetKind.controls,
                title: ws.controlsTitle,
                description: ws.controlsDescription,
                symbol: "switch.2",
                tint: .orange,
                sizes: "S · M"
            ),
            WidgetGalleryItem(
                id: VorssaintWidgetKind.memory,
                title: ws.memoryTitle,
                description: ws.memoryDescription,
                symbol: "memorychip",
                tint: .cyan,
                sizes: "S · M · L"
            ),
            WidgetGalleryItem(
                id: VorssaintWidgetKind.network,
                title: ws.networkTitle,
                description: ws.networkDescription,
                symbol: "wifi",
                tint: .indigo,
                sizes: "S · M"
            ),
            WidgetGalleryItem(
                id: VorssaintWidgetKind.storage,
                title: ws.storageTitle,
                description: ws.storageDescription,
                symbol: "internaldrive",
                tint: .teal,
                sizes: "S · M · L"
            ),
            WidgetGalleryItem(
                id: VorssaintWidgetKind.thermals,
                title: ws.thermalsTitle,
                description: ws.thermalsDescription,
                symbol: "thermometer.medium",
                tint: .red,
                sizes: "S · M"
            ),
            WidgetGalleryItem(
                id: VorssaintWidgetKind.display,
                title: ws.displayTitle,
                description: ws.displayDescription,
                symbol: "display",
                tint: .mint,
                sizes: "S · M"
            ),
            WidgetGalleryItem(
                id: VorssaintWidgetKind.power,
                title: ws.powerTitle,
                description: ws.powerDescription,
                symbol: "bolt.fill",
                tint: .yellow,
                sizes: "S · M"
            ),
        ]
    }

    var body: some View {
        Form {
            Section {
                Text(s.pageSubtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Button {
                        WidgetSnapshotPublisher.shared.refreshNow()
                        refreshIOSStatus()
                    } label: {
                        Label(s.refreshNow, systemImage: "arrow.clockwise")
                    }
                    .controlSize(.small)
                    Spacer()
                }
                Text(s.rightClickTip)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            } header: {
                Text(s.pageTitle)
            }

            // MARK: - 0. Native Widget Gallery (10 Desktop Widgets)
            Section {
                Text(s.galleryCardCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(minimum: 200), spacing: 10),
                        GridItem(.flexible(minimum: 200), spacing: 10),
                    ],
                    spacing: 8
                ) {
                    ForEach(galleryItems) { item in
                        galleryRow(item)
                    }
                }
                .padding(.vertical, 2)
            } header: {
                Text(s.galleryCardTitle)
            }

            // MARK: - 1. Devices currently tracked in Batteries Widget
            Section {
                if store.allKnownDevices.isEmpty {
                    Text(s.devicesEmpty)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(store.allKnownDevices.enumerated()), id: \.element.id) { index, device in
                        deviceRow(device, index: index, total: store.allKnownDevices.count)
                    }
                }
            } header: {
                Text(s.devicesCardTitle)
            }

            // MARK: - 2. Add & Connect Bluetooth Devices
            Section {
                Text(s.bluetoothCardCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Button {
                        if btScanner.isScanning {
                            btScanner.stopScan()
                        } else {
                            btScanner.startScan()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if btScanner.isScanning {
                                ProgressView().controlSize(.mini)
                            } else {
                                Image(systemName: "dot.radiowaves.left.and.right")
                            }
                            Text(btScanner.isScanning ? s.scanningBluetooth : s.scanBluetooth)
                        }
                    }
                    .controlSize(.small)

                    Button {
                        BluetoothDeviceScanner.openSystemBluetoothSettings()
                    } label: {
                        Label(s.openBluetoothSettings, systemImage: "gear")
                    }
                    .controlSize(.small)
                }

                if btScanner.discovered.isEmpty {
                    Text(s.bluetoothNoFound)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                } else {
                    ForEach(btScanner.discovered) { item in
                        discoveredBluetoothRow(item)
                    }
                }
            } header: {
                Text(s.bluetoothCardTitle)
            }

            // MARK: - 3. iPhone & iPad (USB & Wi-Fi)
            Section {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: iosAvailable ? "checkmark.circle.fill" : "iphone.radiowaves.left.and.right")
                        .foregroundStyle(iosAvailable ? Color.green : Color.accentColor)
                        .font(.system(size: 16))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(iosAvailable ? s.iosAvailableStatus : s.iosMissingStatus)
                            .font(.caption)
                        if wifiIOSCount > 0 {
                            Text(String(format: s.iosWiFiDetectedFormat, locale: Locale.autoupdatingCurrent, wifiIOSCount))
                                .font(.caption)
                                .foregroundStyle(.green)
                        }
                        Text(s.iosSetupHint)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                if !iosAvailable, let installCmd = IOSDeviceBatterySampler.preferredInstallCommand() {
                    HStack(spacing: 8) {
                        Button {
                            launchInstallCommand(installCmd)
                        } label: {
                            Label(s.iosInstallButton, systemImage: "arrow.down.circle")
                        }
                        .controlSize(.small)
                        Text(installCmd)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
            } header: {
                Text(s.iosCardTitle)
            }

            // MARK: - 4. Default Widget Appearance & Customization
            Section {
                Picker(s.batteryStyleRow, selection: $store.preferences.batteryStyle) {
                    Text(s.styleRings).tag(WidgetBatteryStyle.rings)
                    Text(s.styleBars).tag(WidgetBatteryStyle.bars)
                }
                .pickerStyle(.segmented)

                Picker(s.colorThemeRow, selection: $store.preferences.colorTheme) {
                    Text(s.themeAutomatic).tag(WidgetColorTheme.automatic)
                    Text(s.themeAccent).tag(WidgetColorTheme.accent)
                    Text(s.themeMonochrome).tag(WidgetColorTheme.monochrome)
                }
                .pickerStyle(.segmented)

                Toggle(s.showNamesRow, isOn: $store.preferences.showDeviceNames)
                Toggle(s.showAirPodsPartsRow, isOn: $store.preferences.showAirPodsComponents)
                Toggle(s.showTimeRemainingRow, isOn: $store.preferences.showTimeRemaining)
                Toggle(s.showOfflineRecentRow, isOn: $store.preferences.showOfflineRecentDevices)
                Toggle(s.showGPUTempRow, isOn: $store.preferences.showSystemGPUTemp)
                Toggle(s.showDiskFreeRow, isOn: $store.preferences.showSystemDiskFree)
                Toggle(s.showSSDHealthRow, isOn: $store.preferences.showSystemSSDHealth)

                Picker(s.aiPeriodRow, selection: $store.preferences.aiPeriod) {
                    Text(s.periodToday).tag(WidgetAIPeriod.today)
                    Text(s.periodWeek).tag(WidgetAIPeriod.week)
                    Text(s.periodMonth).tag(WidgetAIPeriod.month)
                }
                .pickerStyle(.segmented)

                Toggle(s.aiShowCostRow, isOn: $store.preferences.aiShowCost)
            } header: {
                Text(s.styleCardTitle)
            }
        }
        .formStyle(.grouped)
        .onAppear {
            WidgetSnapshotPublisher.shared.setSettingsPageVisible(true)
            refreshIOSStatus()
        }
        .onDisappear {
            btScanner.stopScan()
            WidgetSnapshotPublisher.shared.setSettingsPageVisible(false)
        }
    }

    @ViewBuilder
    private func galleryRow(_ item: WidgetGalleryItem) -> some View {
        let isActive = publisher.installedWidgetKinds.contains(item.id)
        HStack(alignment: .top, spacing: 9) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(item.tint.gradient.opacity(0.2))
                Image(systemName: item.symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(item.tint)
            }
            .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(item.title)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if isActive {
                        HStack(spacing: 3) {
                            Circle()
                                .fill(Color.green)
                                .frame(width: 5, height: 5)
                            Text(s.galleryActiveBadge)
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(.green)
                        }
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Color.green.opacity(0.12), in: Capsule())
                    } else {
                        Text(item.sizes)
                            .font(.system(size: 9.5, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Color.primary.opacity(0.06), in: Capsule())
                    }
                }
                Text(item.description)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(isActive ? 0.045 : 0.025))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(isActive ? Color.green.opacity(0.3) : Color.primary.opacity(0.06), lineWidth: 1)
        )
    }

    @ViewBuilder
    private func deviceRow(_ device: BatteryHubDevice, index: Int, total: Int) -> some View {
        let visible = Binding<Bool>(
            get: { store.isVisible(device.id) },
            set: { store.setVisible($0, for: device.id) }
        )
        HStack(spacing: 10) {
            Toggle("", isOn: visible)
                .labelsHidden()
                .toggleStyle(.checkbox)

            Image(systemName: device.symbolName)
                .frame(width: 18)
                .foregroundStyle(device.isConnected ? .primary : .secondary)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(device.name)
                        .font(.system(size: 12.5, weight: .medium))
                        .lineLimit(1)
                    if device.isConnected && device.isCharging {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(.green)
                    }
                }
                HStack(spacing: 6) {
                    Text(device.isConnected ? s.connectedBadge : s.lastSeenBadge)
                        .font(.caption2)
                        .foregroundStyle(device.isConnected ? Color.green : Color.secondary)
                    if let transport = device.transport, !transport.isEmpty {
                        Text(transport)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    if !device.components.isEmpty {
                        Text(device.components.map { "\($0.label) \($0.percent)%" }.joined(separator: " · "))
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer(minLength: 8)

            Text(device.displayPercentText)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(device.isConnected ? .primary : .secondary)

            HStack(spacing: 2) {
                Button {
                    store.moveDevice(id: device.id, offset: -1)
                } label: {
                    Image(systemName: "chevron.up")
                }
                .buttonStyle(.borderless)
                .disabled(index == 0)

                Button {
                    store.moveDevice(id: device.id, offset: 1)
                } label: {
                    Image(systemName: "chevron.down")
                }
                .buttonStyle(.borderless)
                .disabled(index == total - 1)

                if device.category != .mac && (store.isPinned(device.id) || !device.isConnected) {
                    Button {
                        store.removePinnedOrCachedDevice(device.id)
                    } label: {
                        Image(systemName: "trash")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
    }

    @ViewBuilder
    private func discoveredBluetoothRow(_ item: DiscoveredBluetoothDevice) -> some View {
        let alreadyAdded = store.isPinned(item.id) || store.allKnownDevices.contains(where: { $0.id == item.id && store.isVisible($0.id) })
        HStack(spacing: 10) {
            Image(systemName: item.symbolName)
                .frame(width: 18)
                .foregroundStyle(item.isConnected ? .primary : .secondary)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(item.source)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    if let percent = item.percent {
                        Text("\(percent)%")
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(.green)
                    }
                    if let rssi = item.rssi {
                        Text("\(rssi) dBm")
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(.tertiary)
                    }
                }
            }

            Spacer(minLength: 8)

            if btScanner.connectingID == item.id {
                ProgressView().controlSize(.mini)
            } else if alreadyAdded && item.isConnected {
                Label(s.bluetoothAdded, systemImage: "checkmark")
                    .font(.caption)
                    .foregroundStyle(.green)
            } else if item.isPaired && !item.isConnected && item.address != nil {
                Button(s.bluetoothConnectAndAdd) {
                    btScanner.connectPairedDevice(item) { connected in
                        var updated = item
                        updated.isConnected = connected
                        store.pinBluetoothDevice(updated)
                        WidgetSnapshotPublisher.shared.refreshNow()
                    }
                }
                .controlSize(.small)
            } else {
                Button(alreadyAdded ? s.bluetoothAdded : s.bluetoothAdd) {
                    store.pinBluetoothDevice(item)
                    WidgetSnapshotPublisher.shared.refreshNow()
                }
                .controlSize(.small)
                .disabled(alreadyAdded)
            }
        }
    }

    private func refreshIOSStatus() {
        iosAvailable = IOSDeviceBatterySampler.isLibimobiledeviceAvailable
        guard !checkingIOS else { return }
        checkingIOS = true
        DispatchQueue.global(qos: .utility).async {
            let count = IOSDeviceBatterySampler.countLocalWiFiDevices(timeout: 0.9)
            let available = IOSDeviceBatterySampler.isLibimobiledeviceAvailable
            DispatchQueue.main.async {
                self.wifiIOSCount = count
                self.iosAvailable = available
                self.checkingIOS = false
            }
        }
    }

    private func launchInstallCommand(_ command: String) {
        let wrapped = "\(command); echo ''; echo 'Done! Return to Vorssaint and click Refresh widgets.'"
        if let scriptURL = try? HomebrewTerminalScript.write(command: wrapped) {
            NSWorkspace.shared.open(scriptURL)
        }
    }
}
