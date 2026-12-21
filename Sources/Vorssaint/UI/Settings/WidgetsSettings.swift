// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// Native Settings page for Desktop Widgets customization, Bluetooth device
/// discovery & management, and iPhone/iPad USB + Wi-Fi battery monitoring.
struct WidgetsSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var store = WidgetCustomizationStore.shared
    @StateObject private var btScanner = BluetoothDeviceScanner()
    @State private var iosAvailable = IOSDeviceBatterySampler.isLibimobiledeviceAvailable
    @State private var wifiIOSCount = 0
    @State private var checkingIOS = false

    private var s: WidgetSettingsStrings { FeatureStrings.widgetSettings(l10n.language) }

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
