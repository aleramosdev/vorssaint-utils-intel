// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreBluetooth
import Foundation
import IOBluetooth

/// A Bluetooth or BLE device discovered via `SPBluetoothDataType`, `IOBluetooth`
/// or an active `CoreBluetooth` scan so the user can add or connect it from
/// Settings > Widgets.
struct DiscoveredBluetoothDevice: Codable, Equatable, Identifiable {
    let id: String
    let name: String
    let address: String?
    let category: BatteryDeviceCategory
    let symbolName: String
    var percent: Int?
    var isCharging: Bool = false
    var components: [BatteryComponentReading] = []
    var isConnected: Bool
    var isPaired: Bool
    var rssi: Int? = nil
    var source: String
}

/// Pure parsers for Bluetooth device discovery (compiled into unit tests).
enum BluetoothDiscoverySupport {
    /// Parses both connected AND paired-but-disconnected Bluetooth devices from
    /// `system_profiler SPBluetoothDataType -json`.
    static func devices(fromSystemProfilerJSON data: Data) -> [DiscoveredBluetoothDevice] {
        guard !data.isEmpty,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let controllers = root["SPBluetoothDataType"] as? [Any] else {
            return []
        }

        var devices: [DiscoveredBluetoothDevice] = []
        var seenIDs = Set<String>()

        func consume(list: [Any]?, connected: Bool) {
            guard let list else { return }
            for entryValue in list {
                guard let entry = entryValue as? [String: Any] else { continue }
                for (name, propertiesValue) in entry {
                    guard let properties = propertiesValue as? [String: Any] else { continue }
                    let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmedName.isEmpty else { continue }
                    let address = PeripheralBatterySupport.string(from: properties["device_address"])
                    let id = address.map { "Bluetooth:\($0)" } ?? "BluetoothName:\(trimmedName.lowercased())"
                    guard seenIDs.insert(id).inserted else { continue }

                    let minorType = PeripheralBatterySupport.string(from: properties["device_minorType"])
                    let category = classifyCategory(name: trimmedName, minorType: minorType)
                    let symbolName = symbol(for: category, name: trimmedName)
                    let components = PeripheralBatterySupport.bluetoothComponents(in: properties)
                    let percent = bluetoothPercent(in: properties, components: components)
                    let rssi = PeripheralBatterySupport.int(from: properties["device_rssi"])

                    devices.append(DiscoveredBluetoothDevice(
                        id: id,
                        name: trimmedName,
                        address: address,
                        category: category,
                        symbolName: symbolName,
                        percent: percent,
                        isCharging: false,
                        components: components,
                        isConnected: connected,
                        isPaired: true,
                        rssi: rssi,
                        source: "Bluetooth"
                    ))
                }
            }
        }

        for controllerValue in controllers {
            guard let controller = controllerValue as? [String: Any] else { continue }
            consume(list: controller["device_connected"] as? [Any], connected: true)
            consume(list: controller["device_not_connected"] as? [Any], connected: false)
        }

        return devices.sorted { lhs, rhs in
            if lhs.isConnected != rhs.isConnected { return lhs.isConnected && !rhs.isConnected }
            if (lhs.percent != nil) != (rhs.percent != nil) { return lhs.percent != nil }
            if lhs.category != rhs.category { return lhs.category < rhs.category }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    static func classifyCategory(name: String, minorType: String?) -> BatteryDeviceCategory {
        let lower = [name, minorType].compactMap { $0 }.joined(separator: " ").lowercased()
        if lower.contains("iphone") { return .iphone }
        if lower.contains("ipad") { return .ipad }
        if lower.contains("watch") { return .watch }
        let kind = PeripheralBatterySupport.kind(
            product: name, minorType: minorType,
            primaryUsagePage: nil, primaryUsage: nil, usagePairs: []
        )
        switch kind {
        case .keyboard: return .keyboard
        case .mouse: return .mouse
        case .trackpad: return .trackpad
        case .audio: return .audio
        case .gamepad: return .gamepad
        case .ups: return .ups
        case .device:
            if lower.contains("speaker") || lower.contains("echo") || lower.contains("homepod") || lower.contains("soundbar") {
                return .audio
            }
            return .device
        }
    }

    static func symbol(for category: BatteryDeviceCategory, name: String) -> String {
        let lower = name.lowercased()
        switch category {
        case .audio:
            if lower.contains("airpods max") { return "airpodsmax" }
            if lower.contains("airpods pro") { return "airpodspro" }
            if lower.contains("airpods") { return "airpods" }
            if lower.contains("echo") || lower.contains("speaker") || lower.contains("homepod") { return "hifispeaker" }
            return "headphones"
        default:
            return category.defaultSymbolName
        }
    }

    private static func bluetoothPercent(in properties: [String: Any],
                                         components: [BatteryComponentReading]) -> Int? {
        for key in ["device_batteryLevelMain", "device_batteryLevel"] {
            if let value = PeripheralBatterySupport.percent(from: properties[key]) {
                return value
            }
        }
        return components.map(\.percent).min()
    }
}

/// Interactive Bluetooth & BLE scanner used by Settings > Widgets when the user
/// clicks "Scan Bluetooth". Never runs in the background when Settings is closed.
final class BluetoothDeviceScanner: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    @Published private(set) var isScanning = false
    @Published private(set) var discovered: [DiscoveredBluetoothDevice] = []
    @Published private(set) var connectingID: String? = nil

    private static let batteryService = CBUUID(string: "180F")
    private static let batteryLevel = CBUUID(string: "2A19")

    private let queue = DispatchQueue(label: "com.vorssaint.utils.bluetooth-discovery", qos: .userInitiated)
    private let connectQueue = DispatchQueue(label: "com.vorssaint.utils.bluetooth-connect", qos: .userInitiated)
    private let generationLock = NSLock()
    private var scanGeneration: UInt64 = 0
    private var activeGeneration: UInt64 = 0
    private var central: CBCentralManager?
    private var stopWork: DispatchWorkItem?
    private var profilerCancel: BoundedProcessCancellation?
    private var byID: [String: DiscoveredBluetoothDevice] = [:]
    private var activePeripherals: [UUID: CBPeripheral] = [:]

    deinit {
        stopWork?.cancel()
        profilerCancel?.cancel()
        if let central {
            central.stopScan()
            for peripheral in activePeripherals.values {
                peripheral.delegate = nil
                central.cancelPeripheralConnection(peripheral)
            }
            central.delegate = nil
        }
        activePeripherals.removeAll()
    }

    private func nextGeneration() -> UInt64 {
        generationLock.lock()
        defer { generationLock.unlock() }
        scanGeneration &+= 1
        return scanGeneration
    }

    private func isCurrentGeneration(_ generation: UInt64) -> Bool {
        generationLock.lock()
        defer { generationLock.unlock() }
        return scanGeneration == generation
    }

    private func setProfilerCancel(_ cancel: BoundedProcessCancellation?) {
        generationLock.lock()
        profilerCancel = cancel
        generationLock.unlock()
    }

    private func takeProfilerCancel() -> BoundedProcessCancellation? {
        generationLock.lock()
        defer { generationLock.unlock() }
        let current = profilerCancel
        profilerCancel = nil
        return current
    }

    private func clearProfilerCancelIfSame(_ target: BoundedProcessCancellation) {
        generationLock.lock()
        if profilerCancel === target { profilerCancel = nil }
        generationLock.unlock()
    }

    func startScan(duration: TimeInterval = 8.0) {
        let generation = nextGeneration()
        takeProfilerCancel()?.cancel()
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isCurrentGeneration(generation) else { return }
            self.isScanning = true
        }
        queue.async { [weak self] in
            guard let self, self.isCurrentGeneration(generation) else { return }
            // Tear down any previous scan inline on `self.queue` without toggling
            // `isScanning = false` back on main after this scan started.
            self.tearDownScanOnQueue()
            self.activeGeneration = generation
            self.byID.removeAll()

            // 1. Paired + connected macOS Bluetooth devices from system_profiler
            let cancel = BoundedProcessCancellation()
            self.setProfilerCancel(cancel)
            let res = BoundedProcessRunner.run(
                "/usr/sbin/system_profiler", ["SPBluetoothDataType", "-json"],
                timeout: 3.0, maxOutputBytes: 4 * 1024 * 1024, cancellation: cancel
            )
            self.clearProfilerCancelIfSame(cancel)
            guard self.isCurrentGeneration(generation) else { return }
            if res.status == 0 {
                for dev in BluetoothDiscoverySupport.devices(fromSystemProfilerJSON: res.output) {
                    self.byID[dev.id] = dev
                }
                self.publishList(generation: generation)
            }

            // 2. Active CoreBluetooth BLE scan (Battery Service 0x180F + Apple Continuity 0x004C)
            self.central = CBCentralManager(
                delegate: self,
                queue: self.queue,
                options: [CBCentralManagerOptionShowPowerAlertKey: false]
            )
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.isCurrentGeneration(generation) else { return }
                self.finishScanOnQueue(generation: generation)
            }
            self.stopWork = work
            self.queue.asyncAfter(deadline: .now() + duration, execute: work)
        }
    }

    func stopScan() {
        let generation = nextGeneration()
        takeProfilerCancel()?.cancel()
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isCurrentGeneration(generation) else { return }
            self.isScanning = false
        }
        queue.async { [weak self] in
            guard let self, self.isCurrentGeneration(generation) else { return }
            self.tearDownScanOnQueue()
        }
    }

    private func finishScanOnQueue(generation: UInt64) {
        guard isCurrentGeneration(generation) else { return }
        tearDownScanOnQueue()
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isCurrentGeneration(generation) else { return }
            self.isScanning = false
        }
    }

    private func tearDownScanOnQueue() {
        stopWork?.cancel()
        stopWork = nil
        takeProfilerCancel()?.cancel()
        if let central {
            central.stopScan()
            for peripheral in activePeripherals.values {
                peripheral.delegate = nil
                central.cancelPeripheralConnection(peripheral)
            }
            central.delegate = nil
        }
        activePeripherals.removeAll()
        central = nil
    }

    private func releasePeripheral(_ peripheral: CBPeripheral) {
        peripheral.delegate = nil
        if let removed = activePeripherals.removeValue(forKey: peripheral.identifier) {
            central?.cancelPeripheralConnection(removed)
        } else {
            central?.cancelPeripheralConnection(peripheral)
        }
    }

    /// Attempts to wake/connect a paired Bluetooth device via IOBluetooth so
    /// macOS starts reporting its battery level immediately. Runs on its own
    /// background queue so blocking page timeouts never stall CBCentralManager.
    func connectPairedDevice(_ device: DiscoveredBluetoothDevice, completion: @escaping (Bool) -> Void) {
        guard let address = device.address, !address.isEmpty else {
            completion(false)
            return
        }
        DispatchQueue.main.async {
            self.connectingID = device.id
        }
        connectQueue.async { [weak self] in
            let normalized = address.replacingOccurrences(of: ":", with: "-")
            let btDevice = IOBluetoothDevice(addressString: normalized)
            let status = btDevice?.openConnection(nil, withPageTimeout: 6000, authenticationRequired: false) ?? kIOReturnError
            let ok = (status == kIOReturnSuccess)
            DispatchQueue.main.async {
                self?.connectingID = nil
                completion(ok)
            }
        }
    }

    static func openSystemBluetoothSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - CBCentralManagerDelegate

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central === self.central, isCurrentGeneration(activeGeneration) else { return }
        switch central.state {
        case .poweredOn:
            // First read already-connected BLE GATT Battery Service peripherals.
            let connected = central.retrieveConnectedPeripherals(withServices: [Self.batteryService])
            for peripheral in connected.prefix(8) {
                activePeripherals[peripheral.identifier] = peripheral
                peripheral.delegate = self
                central.connect(peripheral)
            }
            // Then actively scan for nearby BLE advertisers (0x180F & Apple Continuity 0x004C).
            central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        case .unauthorized, .poweredOff, .unsupported:
            finishScanOnQueue(generation: activeGeneration)
        case .unknown, .resetting:
            break
        @unknown default:
            finishScanOnQueue(generation: activeGeneration)
        }
    }

    func centralManager(_ central: CBCentralManager,
                        didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any],
                        rssi RSSI: NSNumber) {
        guard central === self.central, isCurrentGeneration(activeGeneration) else { return }
        let localName = (advertisementData[CBAdvertisementDataLocalNameKey] as? String)
            ?? peripheral.name
        let trimmedLocalName = localName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasRealName = (trimmedLocalName?.isEmpty == false)
        let mfgData = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
        let proximity = mfgData.flatMap { PeripheralBatterySupport.parseAppleProximityPacket($0) }
        let serviceUUIDs = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let advertisesBattery = serviceUUIDs.contains(Self.batteryService)

        // Only surface meaningful devices: those advertising Battery Service,
        // Apple Continuity proximity battery, or a real human-readable name.
        guard proximity != nil || advertisesBattery || hasRealName else {
            return
        }

        let name: String
        if let trimmedLocalName, !trimmedLocalName.isEmpty {
            name = trimmedLocalName
        } else if proximity != nil {
            name = "AirPods / Beats"
        } else {
            return
        }

        let id = "BluetoothGATT:\(peripheral.identifier.uuidString)"
        let category: BatteryDeviceCategory = proximity != nil
            ? .audio
            : BluetoothDiscoverySupport.classifyCategory(name: name, minorType: nil)
        let symbolName = BluetoothDiscoverySupport.symbol(for: category, name: name)
        let rssiValue = RSSI.intValue == 127 ? nil : RSSI.intValue

        // Avoid duplicating an already-known named paired device unless we have fresher
        // battery data. Keep unnamed Apple Continuity advertisers keyed strictly by
        // peripheral UUID so multiple nearby AirPods/Beats never overwrite each other.
        if hasRealName {
            let lowerName = name.lowercased()
            if let existingKey = byID.first(where: { $0.value.name.lowercased() == lowerName })?.key {
                if let proximity, let lowest = proximity.lowestPercent {
                    var updated = byID[existingKey]!
                    updated.percent = lowest
                    updated.components = proximity.components
                    updated.isCharging = proximity.leftCharging || proximity.rightCharging || proximity.caseCharging
                    updated.rssi = rssiValue ?? updated.rssi
                    byID[existingKey] = updated
                    publishList(generation: activeGeneration)
                }
                return
            }
        }

        let device = DiscoveredBluetoothDevice(
            id: id,
            name: name,
            address: nil,
            category: category,
            symbolName: symbolName,
            percent: proximity?.lowestPercent,
            isCharging: proximity.map { $0.leftCharging || $0.rightCharging || $0.caseCharging } ?? false,
            components: proximity?.components ?? [],
            isConnected: false,
            isPaired: false,
            rssi: rssiValue,
            source: proximity != nil ? "Apple Continuity" : "BLE"
        )
        byID[id] = device
        publishList(generation: activeGeneration)

        if advertisesBattery && activePeripherals[peripheral.identifier] == nil && activePeripherals.count < 8 {
            activePeripherals[peripheral.identifier] = peripheral
            peripheral.delegate = self
            central.connect(peripheral)
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard central === self.central, isCurrentGeneration(activeGeneration) else {
            releasePeripheral(peripheral)
            return
        }
        peripheral.discoverServices([Self.batteryService])
    }

    func centralManager(_ central: CBCentralManager,
                        didFailToConnect peripheral: CBPeripheral,
                        error: Error?) {
        releasePeripheral(peripheral)
    }

    func centralManager(_ central: CBCentralManager,
                        didDisconnectPeripheral peripheral: CBPeripheral,
                        error: Error?) {
        releasePeripheral(peripheral)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil,
              isCurrentGeneration(activeGeneration),
              let service = peripheral.services?.first(where: { $0.uuid == Self.batteryService }) else {
            releasePeripheral(peripheral)
            return
        }
        peripheral.discoverCharacteristics([Self.batteryLevel], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard error == nil,
              isCurrentGeneration(activeGeneration),
              let characteristic = service.characteristics?.first(where: { $0.uuid == Self.batteryLevel }) else {
            releasePeripheral(peripheral)
            return
        }
        peripheral.readValue(for: characteristic)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        defer { releasePeripheral(peripheral) }
        guard error == nil,
              isCurrentGeneration(activeGeneration),
              characteristic.uuid == Self.batteryLevel,
              let data = characteristic.value, data.count == 1 else {
            return
        }
        let pct = Int(data[data.startIndex])
        guard (0...100).contains(pct) else { return }
        let id = "BluetoothGATT:\(peripheral.identifier.uuidString)"
        if var existing = byID[id] {
            existing.percent = pct
            existing.isConnected = true
            byID[id] = existing
        } else if let name = peripheral.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            let category = BluetoothDiscoverySupport.classifyCategory(name: name, minorType: nil)
            byID[id] = DiscoveredBluetoothDevice(
                id: id,
                name: name,
                address: nil,
                category: category,
                symbolName: BluetoothDiscoverySupport.symbol(for: category, name: name),
                percent: pct,
                isCharging: false,
                components: [],
                isConnected: true,
                isPaired: false,
                rssi: nil,
                source: "BLE"
            )
        }
        publishList(generation: activeGeneration)
    }

    private func publishList(generation: UInt64) {
        let sorted = byID.values.sorted { lhs, rhs in
            if lhs.isConnected != rhs.isConnected { return lhs.isConnected && !rhs.isConnected }
            if (lhs.percent != nil) != (rhs.percent != nil) { return lhs.percent != nil }
            if lhs.isPaired != rhs.isPaired { return lhs.isPaired && !rhs.isPaired }
            if lhs.category != rhs.category { return lhs.category < rhs.category }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isCurrentGeneration(generation) else { return }
            self.discovered = sorted
        }
    }
}
