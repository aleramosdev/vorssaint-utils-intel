// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Per-component charge reading for multi-cell accessories such as AirPods or
/// Beats (left bud, right bud and charging case).
struct BatteryComponentReading: Codable, Equatable, Hashable {
    let label: String
    let percent: Int
    var isCharging: Bool = false

    init(label: String, percent: Int, isCharging: Bool = false) {
        self.label = label
        self.percent = percent
        self.isCharging = isCharging
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        label = try container.decodeIfPresent(String.self, forKey: .label) ?? ""
        percent = try container.decodeIfPresent(Int.self, forKey: .percent) ?? 0
        isCharging = try container.decodeIfPresent(Bool.self, forKey: .isCharging) ?? false
    }
}

/// High-level device category shared by the host battery hub and native
/// macOS desktop widgets.
enum BatteryDeviceCategory: String, Codable, Equatable, Comparable {
    case mac
    case iphone
    case ipad
    case watch
    case ups
    case audio
    case keyboard
    case mouse
    case trackpad
    case gamepad
    case stylus
    case device

    var defaultSymbolName: String {
        switch self {
        case .mac: return "laptopcomputer"
        case .iphone: return "iphone"
        case .ipad: return "ipad"
        case .watch: return "applewatch"
        case .ups: return "bolt.batteryblock.fill"
        case .audio: return "headphones"
        case .keyboard: return "keyboard"
        case .mouse: return "computermouse"
        case .trackpad: return "rectangle.and.hand.point.up.left"
        case .gamepad: return "gamecontroller.fill"
        case .stylus: return "applepencil"
        case .device: return "battery.100"
        }
    }

    var sortPriority: Int {
        switch self {
        case .mac: return 0
        case .iphone: return 1
        case .ipad: return 2
        case .watch: return 3
        case .ups: return 4
        case .audio: return 5
        case .keyboard: return 6
        case .mouse: return 7
        case .trackpad: return 8
        case .gamepad: return 9
        case .stylus: return 10
        case .device: return 11
        }
    }

    static func < (lhs: BatteryDeviceCategory, rhs: BatteryDeviceCategory) -> Bool {
        lhs.sortPriority < rhs.sortPriority
    }
}

/// Visual layout style for the Batteries desktop widget.
enum WidgetBatteryStyle: String, Codable, Equatable, CaseIterable {
    case rings
    case bars
}

/// Color accent theme for Vorssaint desktop widgets.
enum WidgetColorTheme: String, Codable, Equatable, CaseIterable {
    case automatic
    case accent
    case monochrome
}

/// Time window displayed by the AI Usage desktop widget.
enum WidgetAIPeriod: String, Codable, Equatable, CaseIterable {
    case today
    case week
    case month
}

/// Default customization preferences pushed from Settings > Widgets to the
/// sandboxed extension. Individual widgets can also override these via native
/// right-click "Edit Widget".
struct WidgetPreferencesSnapshot: Codable, Equatable {
    var batteryStyle: WidgetBatteryStyle = .rings
    var colorTheme: WidgetColorTheme = .automatic
    var showDeviceNames: Bool = true
    var showAirPodsComponents: Bool = true
    var showTimeRemaining: Bool = true
    var showOfflineRecentDevices: Bool = true
    var showSystemGPUTemp: Bool = true
    var showSystemDiskFree: Bool = true
    var showSystemSSDHealth: Bool = true
    var aiPeriod: WidgetAIPeriod = .today
    var aiShowCost: Bool = true

    init(batteryStyle: WidgetBatteryStyle = .rings,
         colorTheme: WidgetColorTheme = .automatic,
         showDeviceNames: Bool = true,
         showAirPodsComponents: Bool = true,
         showTimeRemaining: Bool = true,
         showOfflineRecentDevices: Bool = true,
         showSystemGPUTemp: Bool = true,
         showSystemDiskFree: Bool = true,
         showSystemSSDHealth: Bool = true,
         aiPeriod: WidgetAIPeriod = .today,
         aiShowCost: Bool = true) {
        self.batteryStyle = batteryStyle
        self.colorTheme = colorTheme
        self.showDeviceNames = showDeviceNames
        self.showAirPodsComponents = showAirPodsComponents
        self.showTimeRemaining = showTimeRemaining
        self.showOfflineRecentDevices = showOfflineRecentDevices
        self.showSystemGPUTemp = showSystemGPUTemp
        self.showSystemDiskFree = showSystemDiskFree
        self.showSystemSSDHealth = showSystemSSDHealth
        self.aiPeriod = aiPeriod
        self.aiShowCost = aiShowCost
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        batteryStyle = try container.decodeIfPresent(WidgetBatteryStyle.self, forKey: .batteryStyle) ?? .rings
        colorTheme = try container.decodeIfPresent(WidgetColorTheme.self, forKey: .colorTheme) ?? .automatic
        showDeviceNames = try container.decodeIfPresent(Bool.self, forKey: .showDeviceNames) ?? true
        showAirPodsComponents = try container.decodeIfPresent(Bool.self, forKey: .showAirPodsComponents) ?? true
        showTimeRemaining = try container.decodeIfPresent(Bool.self, forKey: .showTimeRemaining) ?? true
        showOfflineRecentDevices = try container.decodeIfPresent(Bool.self, forKey: .showOfflineRecentDevices) ?? true
        showSystemGPUTemp = try container.decodeIfPresent(Bool.self, forKey: .showSystemGPUTemp) ?? true
        showSystemDiskFree = try container.decodeIfPresent(Bool.self, forKey: .showSystemDiskFree) ?? true
        showSystemSSDHealth = try container.decodeIfPresent(Bool.self, forKey: .showSystemSSDHealth) ?? true
        aiPeriod = try container.decodeIfPresent(WidgetAIPeriod.self, forKey: .aiPeriod) ?? .today
        aiShowCost = try container.decodeIfPresent(Bool.self, forKey: .aiShowCost) ?? true
    }
}

/// One device row shown in the Batteries desktop widget.
struct BatteryHubDevice: Codable, Equatable, Identifiable {
    /// Sentinel value indicating no charge reading has been observed yet
    /// (e.g. a newly pinned Bluetooth device before it reports a battery level).
    static let unknownPercent = -1

    let id: String
    let name: String
    let category: BatteryDeviceCategory
    let symbolName: String
    let percent: Int
    var isCharging: Bool = false
    var externalPower: Bool = false
    var timeRemainingMinutes: Int? = nil
    var components: [BatteryComponentReading] = []
    var lastUpdated: Date = Date()
    var isConnected: Bool = true
    var transport: String? = nil

    var hasKnownPercent: Bool { percent >= 0 }
    var displayPercentText: String { hasKnownPercent ? "\(percent)%" : "--" }

    init(id: String,
         name: String,
         category: BatteryDeviceCategory,
         symbolName: String,
         percent: Int,
         isCharging: Bool = false,
         externalPower: Bool = false,
         timeRemainingMinutes: Int? = nil,
         components: [BatteryComponentReading] = [],
         lastUpdated: Date = Date(),
         isConnected: Bool = true,
         transport: String? = nil) {
        self.id = id
        self.name = name
        self.category = category
        self.symbolName = symbolName
        self.percent = percent
        self.isCharging = isCharging
        self.externalPower = externalPower
        self.timeRemainingMinutes = timeRemainingMinutes
        self.components = components
        self.lastUpdated = lastUpdated
        self.isConnected = isConnected
        self.transport = transport
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedCategory = try container.decodeIfPresent(BatteryDeviceCategory.self, forKey: .category) ?? .device
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? ""
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        category = decodedCategory
        symbolName = try container.decodeIfPresent(String.self, forKey: .symbolName) ?? decodedCategory.defaultSymbolName
        percent = try container.decodeIfPresent(Int.self, forKey: .percent) ?? Self.unknownPercent
        isCharging = try container.decodeIfPresent(Bool.self, forKey: .isCharging) ?? false
        externalPower = try container.decodeIfPresent(Bool.self, forKey: .externalPower) ?? false
        timeRemainingMinutes = try container.decodeIfPresent(Int.self, forKey: .timeRemainingMinutes)
        components = try container.decodeIfPresent([BatteryComponentReading].self, forKey: .components) ?? []
        lastUpdated = try container.decodeIfPresent(Date.self, forKey: .lastUpdated) ?? .distantPast
        isConnected = try container.decodeIfPresent(Bool.self, forKey: .isConnected) ?? true
        transport = try container.decodeIfPresent(String.self, forKey: .transport)
    }
}

/// Compact system telemetry snapshot shown in the System Monitor desktop widget.
struct WidgetSystemMetrics: Codable, Equatable {
    var cpuPercent: Int?
    var ramPercent: Int?
    var ramUsedGB: Double?
    var ramTotalGB: Double?
    var cpuTempC: Double?
    var gpuTempC: Double?
    var diskFreeGB: Double?
    var diskTotalGB: Double?
    var temperatureUnit: String = "C"
    var cpuSpeedLimitPercent: Int? = nil
    var ssdHealthPercent: Int? = nil
    var ssdTempC: Double? = nil

    init(cpuPercent: Int? = nil,
         ramPercent: Int? = nil,
         ramUsedGB: Double? = nil,
         ramTotalGB: Double? = nil,
         cpuTempC: Double? = nil,
         gpuTempC: Double? = nil,
         diskFreeGB: Double? = nil,
         diskTotalGB: Double? = nil,
         temperatureUnit: String = "C",
         cpuSpeedLimitPercent: Int? = nil,
         ssdHealthPercent: Int? = nil,
         ssdTempC: Double? = nil) {
        self.cpuPercent = cpuPercent
        self.ramPercent = ramPercent
        self.ramUsedGB = ramUsedGB
        self.ramTotalGB = ramTotalGB
        self.cpuTempC = cpuTempC
        self.gpuTempC = gpuTempC
        self.diskFreeGB = diskFreeGB
        self.diskTotalGB = diskTotalGB
        self.temperatureUnit = temperatureUnit
        self.cpuSpeedLimitPercent = cpuSpeedLimitPercent
        self.ssdHealthPercent = ssdHealthPercent
        self.ssdTempC = ssdTempC
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        cpuPercent = try container.decodeIfPresent(Int.self, forKey: .cpuPercent)
        ramPercent = try container.decodeIfPresent(Int.self, forKey: .ramPercent)
        ramUsedGB = try container.decodeIfPresent(Double.self, forKey: .ramUsedGB)
        ramTotalGB = try container.decodeIfPresent(Double.self, forKey: .ramTotalGB)
        cpuTempC = try container.decodeIfPresent(Double.self, forKey: .cpuTempC)
        gpuTempC = try container.decodeIfPresent(Double.self, forKey: .gpuTempC)
        diskFreeGB = try container.decodeIfPresent(Double.self, forKey: .diskFreeGB)
        diskTotalGB = try container.decodeIfPresent(Double.self, forKey: .diskTotalGB)
        temperatureUnit = try container.decodeIfPresent(String.self, forKey: .temperatureUnit) ?? "C"
        cpuSpeedLimitPercent = try container.decodeIfPresent(Int.self, forKey: .cpuSpeedLimitPercent)
        ssdHealthPercent = try container.decodeIfPresent(Int.self, forKey: .ssdHealthPercent)
        ssdTempC = try container.decodeIfPresent(Double.self, forKey: .ssdTempC)
    }
}

/// Per-provider usage summary shown in the AI Usage desktop widget.
struct WidgetAIProviderEntry: Codable, Equatable, Identifiable {
    let id: String
    let name: String
    let todayTokens: Int
    let todayCostUSD: Double

    init(id: String, name: String, todayTokens: Int, todayCostUSD: Double) {
        self.id = id
        self.name = name
        self.todayTokens = todayTokens
        self.todayCostUSD = todayCostUSD
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? ""
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        todayTokens = try container.decodeIfPresent(Int.self, forKey: .todayTokens) ?? 0
        todayCostUSD = try container.decodeIfPresent(Double.self, forKey: .todayCostUSD) ?? 0
    }
}

/// Compact AI usage summary shown in the AI Usage desktop widget across today,
/// 7 days and 30 days.
struct WidgetAIUsageSummary: Codable, Equatable {
    var todayTokens: Int = 0
    var todayCostUSD: Double = 0
    var todayRequests: Int = 0
    var activeProviderName: String? = nil
    var activeModel: String? = nil
    var topProviders: [WidgetAIProviderEntry] = []

    var weekTokens: Int? = nil
    var weekCostUSD: Double? = nil
    var weekRequests: Int? = nil
    var weekTopProviders: [WidgetAIProviderEntry]? = nil

    var monthTokens: Int? = nil
    var monthCostUSD: Double? = nil
    var monthRequests: Int? = nil
    var monthTopProviders: [WidgetAIProviderEntry]? = nil

    init(todayTokens: Int = 0,
         todayCostUSD: Double = 0,
         todayRequests: Int = 0,
         activeProviderName: String? = nil,
         activeModel: String? = nil,
         topProviders: [WidgetAIProviderEntry] = [],
         weekTokens: Int? = nil,
         weekCostUSD: Double? = nil,
         weekRequests: Int? = nil,
         weekTopProviders: [WidgetAIProviderEntry]? = nil,
         monthTokens: Int? = nil,
         monthCostUSD: Double? = nil,
         monthRequests: Int? = nil,
         monthTopProviders: [WidgetAIProviderEntry]? = nil) {
        self.todayTokens = todayTokens
        self.todayCostUSD = todayCostUSD
        self.todayRequests = todayRequests
        self.activeProviderName = activeProviderName
        self.activeModel = activeModel
        self.topProviders = topProviders
        self.weekTokens = weekTokens
        self.weekCostUSD = weekCostUSD
        self.weekRequests = weekRequests
        self.weekTopProviders = weekTopProviders
        self.monthTokens = monthTokens
        self.monthCostUSD = monthCostUSD
        self.monthRequests = monthRequests
        self.monthTopProviders = monthTopProviders
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        todayTokens = try container.decodeIfPresent(Int.self, forKey: .todayTokens) ?? 0
        todayCostUSD = try container.decodeIfPresent(Double.self, forKey: .todayCostUSD) ?? 0
        todayRequests = try container.decodeIfPresent(Int.self, forKey: .todayRequests) ?? 0
        activeProviderName = try container.decodeIfPresent(String.self, forKey: .activeProviderName)
        activeModel = try container.decodeIfPresent(String.self, forKey: .activeModel)
        topProviders = try container.decodeIfPresent([WidgetAIProviderEntry].self, forKey: .topProviders) ?? []
        weekTokens = try container.decodeIfPresent(Int.self, forKey: .weekTokens)
        weekCostUSD = try container.decodeIfPresent(Double.self, forKey: .weekCostUSD)
        weekRequests = try container.decodeIfPresent(Int.self, forKey: .weekRequests)
        weekTopProviders = try container.decodeIfPresent([WidgetAIProviderEntry].self, forKey: .weekTopProviders)
        monthTokens = try container.decodeIfPresent(Int.self, forKey: .monthTokens)
        monthCostUSD = try container.decodeIfPresent(Double.self, forKey: .monthCostUSD)
        monthRequests = try container.decodeIfPresent(Int.self, forKey: .monthRequests)
        monthTopProviders = try container.decodeIfPresent([WidgetAIProviderEntry].self, forKey: .monthTopProviders)
    }

    func metrics(for period: WidgetAIPeriod) -> (tokens: Int, cost: Double, requests: Int, providers: [WidgetAIProviderEntry]) {
        switch period {
        case .today:
            return (todayTokens, todayCostUSD, todayRequests, topProviders)
        case .week:
            return (weekTokens ?? todayTokens,
                    weekCostUSD ?? todayCostUSD,
                    weekRequests ?? todayRequests,
                    weekTopProviders ?? topProviders)
        case .month:
            return (monthTokens ?? weekTokens ?? todayTokens,
                    monthCostUSD ?? weekCostUSD ?? todayCostUSD,
                    monthRequests ?? weekRequests ?? todayRequests,
                    monthTopProviders ?? weekTopProviders ?? topProviders)
        }
    }
}

/// Live toggle state surfaced inside the interactive Quick Controls Desktop Widget.
struct WidgetQuickControlsState: Codable, Equatable {
    var keepAwakeActive: Bool = false
    var tactileAudioActive: Bool = false
    var activeDisplayProfileName: String? = nil
    var activeWorkspaceProfileName: String? = nil
    var displayProfilesCount: Int = 0
    var workspaceProfilesCount: Int = 0

    init(keepAwakeActive: Bool = false,
         tactileAudioActive: Bool = false,
         activeDisplayProfileName: String? = nil,
         activeWorkspaceProfileName: String? = nil,
         displayProfilesCount: Int = 0,
         workspaceProfilesCount: Int = 0) {
        self.keepAwakeActive = keepAwakeActive
        self.tactileAudioActive = tactileAudioActive
        self.activeDisplayProfileName = activeDisplayProfileName
        self.activeWorkspaceProfileName = activeWorkspaceProfileName
        self.displayProfilesCount = displayProfilesCount
        self.workspaceProfilesCount = workspaceProfilesCount
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        keepAwakeActive = try container.decodeIfPresent(Bool.self, forKey: .keepAwakeActive) ?? false
        tactileAudioActive = try container.decodeIfPresent(Bool.self, forKey: .tactileAudioActive) ?? false
        activeDisplayProfileName = try container.decodeIfPresent(String.self, forKey: .activeDisplayProfileName)
        activeWorkspaceProfileName = try container.decodeIfPresent(String.self, forKey: .activeWorkspaceProfileName)
        displayProfilesCount = try container.decodeIfPresent(Int.self, forKey: .displayProfilesCount) ?? 0
        workspaceProfilesCount = try container.decodeIfPresent(Int.self, forKey: .workspaceProfilesCount) ?? 0
    }
}

/// One top-memory app row shown inside the Memory desktop widget.
struct WidgetProcessMemoryEntry: Codable, Equatable, Identifiable {
    let id: String
    let name: String
    let megabytes: Int

    init(id: String, name: String, megabytes: Int) {
        self.id = id
        self.name = name
        self.megabytes = megabytes
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? ""
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        megabytes = try container.decodeIfPresent(Int.self, forKey: .megabytes) ?? 0
    }
}

/// Compact memory breakdown shown in the Memory desktop widget.
struct WidgetMemoryMetrics: Codable, Equatable {
    var usedPercent: Int
    var usedGB: Double
    var totalGB: Double
    var appGB: Double
    var wiredGB: Double
    var compressedGB: Double
    var cachedGB: Double
    var swapUsedGB: Double? = nil
    var pressureLevel: String = "normal"
    var topProcesses: [WidgetProcessMemoryEntry] = []

    init(usedPercent: Int = 0,
         usedGB: Double = 0,
         totalGB: Double = 0,
         appGB: Double = 0,
         wiredGB: Double = 0,
         compressedGB: Double = 0,
         cachedGB: Double = 0,
         swapUsedGB: Double? = nil,
         pressureLevel: String = "normal",
         topProcesses: [WidgetProcessMemoryEntry] = []) {
        self.usedPercent = usedPercent
        self.usedGB = usedGB
        self.totalGB = totalGB
        self.appGB = appGB
        self.wiredGB = wiredGB
        self.compressedGB = compressedGB
        self.cachedGB = cachedGB
        self.swapUsedGB = swapUsedGB
        self.pressureLevel = pressureLevel
        self.topProcesses = topProcesses
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        usedPercent = try container.decodeIfPresent(Int.self, forKey: .usedPercent) ?? 0
        usedGB = try container.decodeIfPresent(Double.self, forKey: .usedGB) ?? 0
        totalGB = try container.decodeIfPresent(Double.self, forKey: .totalGB) ?? 0
        appGB = try container.decodeIfPresent(Double.self, forKey: .appGB) ?? 0
        wiredGB = try container.decodeIfPresent(Double.self, forKey: .wiredGB) ?? 0
        compressedGB = try container.decodeIfPresent(Double.self, forKey: .compressedGB) ?? 0
        cachedGB = try container.decodeIfPresent(Double.self, forKey: .cachedGB) ?? 0
        swapUsedGB = try container.decodeIfPresent(Double.self, forKey: .swapUsedGB)
        pressureLevel = try container.decodeIfPresent(String.self, forKey: .pressureLevel) ?? "normal"
        topProcesses = try container.decodeIfPresent([WidgetProcessMemoryEntry].self, forKey: .topProcesses) ?? []
    }
}

/// Compact Wi-Fi / Ethernet link and throughput telemetry for the Network widget.
struct WidgetNetworkMetrics: Codable, Equatable {
    var isConnected: Bool
    var isWiFi: Bool
    var interfaceName: String? = nil
    var ssid: String? = nil
    var band: String? = nil
    var rssi: Int? = nil
    var noise: Int? = nil
    var txRateMbps: Double? = nil
    var downBytesPerSec: Double? = nil
    var upBytesPerSec: Double? = nil
    var localIP: String? = nil

    init(isConnected: Bool = false,
         isWiFi: Bool = false,
         interfaceName: String? = nil,
         ssid: String? = nil,
         band: String? = nil,
         rssi: Int? = nil,
         noise: Int? = nil,
         txRateMbps: Double? = nil,
         downBytesPerSec: Double? = nil,
         upBytesPerSec: Double? = nil,
         localIP: String? = nil) {
        self.isConnected = isConnected
        self.isWiFi = isWiFi
        self.interfaceName = interfaceName
        self.ssid = ssid
        self.band = band
        self.rssi = rssi
        self.noise = noise
        self.txRateMbps = txRateMbps
        self.downBytesPerSec = downBytesPerSec
        self.upBytesPerSec = upBytesPerSec
        self.localIP = localIP
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        isConnected = try container.decodeIfPresent(Bool.self, forKey: .isConnected) ?? false
        isWiFi = try container.decodeIfPresent(Bool.self, forKey: .isWiFi) ?? false
        interfaceName = try container.decodeIfPresent(String.self, forKey: .interfaceName)
        ssid = try container.decodeIfPresent(String.self, forKey: .ssid)
        band = try container.decodeIfPresent(String.self, forKey: .band)
        rssi = try container.decodeIfPresent(Int.self, forKey: .rssi)
        noise = try container.decodeIfPresent(Int.self, forKey: .noise)
        txRateMbps = try container.decodeIfPresent(Double.self, forKey: .txRateMbps)
        downBytesPerSec = try container.decodeIfPresent(Double.self, forKey: .downBytesPerSec)
        upBytesPerSec = try container.decodeIfPresent(Double.self, forKey: .upBytesPerSec)
        localIP = try container.decodeIfPresent(String.self, forKey: .localIP)
    }
}

/// One mounted volume row shown inside the Storage desktop widget.
struct WidgetVolumeEntry: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var freeGB: Double
    var totalGB: Double
    var isInternal: Bool = true

    var usedGB: Double { max(0, totalGB - freeGB) }
    var usedPercent: Int {
        guard totalGB > 0 else { return 0 }
        return min(100, max(0, Int((usedGB / totalGB * 100.0).rounded())))
    }

    init(id: String,
         name: String,
         freeGB: Double,
         totalGB: Double,
         isInternal: Bool = true) {
        self.id = id
        self.name = name
        self.freeGB = freeGB
        self.totalGB = totalGB
        self.isInternal = isInternal
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? ""
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        freeGB = try container.decodeIfPresent(Double.self, forKey: .freeGB) ?? 0
        totalGB = try container.decodeIfPresent(Double.self, forKey: .totalGB) ?? 0
        isInternal = try container.decodeIfPresent(Bool.self, forKey: .isInternal) ?? true
    }
}

/// Compact storage capacity, purgeable space, snapshots and SSD health telemetry.
struct WidgetStorageMetrics: Codable, Equatable {
    var volumes: [WidgetVolumeEntry] = []
    var purgeableGB: Double? = nil
    var localSnapshotsCount: Int? = nil
    var ssdHealthPercent: Int? = nil
    var ssdTempC: Double? = nil
    var ssdCriticalWarning: Bool = false

    init(volumes: [WidgetVolumeEntry] = [],
         purgeableGB: Double? = nil,
         localSnapshotsCount: Int? = nil,
         ssdHealthPercent: Int? = nil,
         ssdTempC: Double? = nil,
         ssdCriticalWarning: Bool = false) {
        self.volumes = volumes
        self.purgeableGB = purgeableGB
        self.localSnapshotsCount = localSnapshotsCount
        self.ssdHealthPercent = ssdHealthPercent
        self.ssdTempC = ssdTempC
        self.ssdCriticalWarning = ssdCriticalWarning
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        volumes = try container.decodeIfPresent([WidgetVolumeEntry].self, forKey: .volumes) ?? []
        purgeableGB = try container.decodeIfPresent(Double.self, forKey: .purgeableGB)
        localSnapshotsCount = try container.decodeIfPresent(Int.self, forKey: .localSnapshotsCount)
        ssdHealthPercent = try container.decodeIfPresent(Int.self, forKey: .ssdHealthPercent)
        ssdTempC = try container.decodeIfPresent(Double.self, forKey: .ssdTempC)
        ssdCriticalWarning = try container.decodeIfPresent(Bool.self, forKey: .ssdCriticalWarning) ?? false
    }
}

/// Compact thermal, fan RPM, system power draw and throttling telemetry.
struct WidgetThermalsMetrics: Codable, Equatable {
    var macModel: String? = nil
    var cpuTempC: Double? = nil
    var gpuTempC: Double? = nil
    var ssdTempC: Double? = nil
    var batteryTempC: Double? = nil
    var fanRPMs: [Int] = []
    var fanMaxPercent: Int? = nil
    var systemWatts: Double? = nil
    var cpuSpeedLimitPercent: Int? = nil
    var temperatureUnit: String = "C"

    init(macModel: String? = nil,
         cpuTempC: Double? = nil,
         gpuTempC: Double? = nil,
         ssdTempC: Double? = nil,
         batteryTempC: Double? = nil,
         fanRPMs: [Int] = [],
         fanMaxPercent: Int? = nil,
         systemWatts: Double? = nil,
         cpuSpeedLimitPercent: Int? = nil,
         temperatureUnit: String = "C") {
        self.macModel = macModel
        self.cpuTempC = cpuTempC
        self.gpuTempC = gpuTempC
        self.ssdTempC = ssdTempC
        self.batteryTempC = batteryTempC
        self.fanRPMs = fanRPMs
        self.fanMaxPercent = fanMaxPercent
        self.systemWatts = systemWatts
        self.cpuSpeedLimitPercent = cpuSpeedLimitPercent
        self.temperatureUnit = temperatureUnit
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        macModel = try container.decodeIfPresent(String.self, forKey: .macModel)
        cpuTempC = try container.decodeIfPresent(Double.self, forKey: .cpuTempC)
        gpuTempC = try container.decodeIfPresent(Double.self, forKey: .gpuTempC)
        ssdTempC = try container.decodeIfPresent(Double.self, forKey: .ssdTempC)
        batteryTempC = try container.decodeIfPresent(Double.self, forKey: .batteryTempC)
        fanRPMs = try container.decodeIfPresent([Int].self, forKey: .fanRPMs) ?? []
        fanMaxPercent = try container.decodeIfPresent(Int.self, forKey: .fanMaxPercent)
        systemWatts = try container.decodeIfPresent(Double.self, forKey: .systemWatts)
        cpuSpeedLimitPercent = try container.decodeIfPresent(Int.self, forKey: .cpuSpeedLimitPercent)
        temperatureUnit = try container.decodeIfPresent(String.self, forKey: .temperatureUnit) ?? "C"
    }
}

/// Compact display geometry, brightness, profiles and blackout state.
struct WidgetDisplayMetrics: Codable, Equatable {
    var primaryDisplayName: String
    var logicalWidth: Int
    var logicalHeight: Int
    var refreshHz: Int? = nil
    var isHiDPI: Bool = false
    var brightnessPercent: Int? = nil
    var displayCount: Int = 1
    var activeDisplayProfileName: String? = nil
    var displayProfilesCount: Int = 0
    var activeWorkspaceProfileName: String? = nil
    var workspaceProfilesCount: Int = 0
    var blackoutActive: Bool = false

    init(primaryDisplayName: String = "",
         logicalWidth: Int = 0,
         logicalHeight: Int = 0,
         refreshHz: Int? = nil,
         isHiDPI: Bool = false,
         brightnessPercent: Int? = nil,
         displayCount: Int = 1,
         activeDisplayProfileName: String? = nil,
         displayProfilesCount: Int = 0,
         activeWorkspaceProfileName: String? = nil,
         workspaceProfilesCount: Int = 0,
         blackoutActive: Bool = false) {
        self.primaryDisplayName = primaryDisplayName
        self.logicalWidth = logicalWidth
        self.logicalHeight = logicalHeight
        self.refreshHz = refreshHz
        self.isHiDPI = isHiDPI
        self.brightnessPercent = brightnessPercent
        self.displayCount = displayCount
        self.activeDisplayProfileName = activeDisplayProfileName
        self.displayProfilesCount = displayProfilesCount
        self.activeWorkspaceProfileName = activeWorkspaceProfileName
        self.workspaceProfilesCount = workspaceProfilesCount
        self.blackoutActive = blackoutActive
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        primaryDisplayName = try container.decodeIfPresent(String.self, forKey: .primaryDisplayName) ?? ""
        logicalWidth = try container.decodeIfPresent(Int.self, forKey: .logicalWidth) ?? 0
        logicalHeight = try container.decodeIfPresent(Int.self, forKey: .logicalHeight) ?? 0
        refreshHz = try container.decodeIfPresent(Int.self, forKey: .refreshHz)
        isHiDPI = try container.decodeIfPresent(Bool.self, forKey: .isHiDPI) ?? false
        brightnessPercent = try container.decodeIfPresent(Int.self, forKey: .brightnessPercent)
        displayCount = try container.decodeIfPresent(Int.self, forKey: .displayCount) ?? 1
        activeDisplayProfileName = try container.decodeIfPresent(String.self, forKey: .activeDisplayProfileName)
        displayProfilesCount = try container.decodeIfPresent(Int.self, forKey: .displayProfilesCount) ?? 0
        activeWorkspaceProfileName = try container.decodeIfPresent(String.self, forKey: .activeWorkspaceProfileName)
        workspaceProfilesCount = try container.decodeIfPresent(Int.self, forKey: .workspaceProfilesCount) ?? 0
        blackoutActive = try container.decodeIfPresent(Bool.self, forKey: .blackoutActive) ?? false
    }
}

/// Compact battery health, adapter rating, wattage and charge-limit state.
struct WidgetPowerMetrics: Codable, Equatable {
    var hasBattery: Bool
    var percent: Int? = nil
    var isCharging: Bool = false
    var externalPower: Bool = false
    var timeRemainingMinutes: Int? = nil
    var healthPercent: Int? = nil
    var cycleCount: Int? = nil
    var batteryWatts: Double? = nil
    var adapterWatts: Int? = nil
    var chargeLimitEnabled: Bool = false
    var chargeLimitPercent: Int? = nil
    var topUpActive: Bool = false

    init(hasBattery: Bool = false,
         percent: Int? = nil,
         isCharging: Bool = false,
         externalPower: Bool = false,
         timeRemainingMinutes: Int? = nil,
         healthPercent: Int? = nil,
         cycleCount: Int? = nil,
         batteryWatts: Double? = nil,
         adapterWatts: Int? = nil,
         chargeLimitEnabled: Bool = false,
         chargeLimitPercent: Int? = nil,
         topUpActive: Bool = false) {
        self.hasBattery = hasBattery
        self.percent = percent
        self.isCharging = isCharging
        self.externalPower = externalPower
        self.timeRemainingMinutes = timeRemainingMinutes
        self.healthPercent = healthPercent
        self.cycleCount = cycleCount
        self.batteryWatts = batteryWatts
        self.adapterWatts = adapterWatts
        self.chargeLimitEnabled = chargeLimitEnabled
        self.chargeLimitPercent = chargeLimitPercent
        self.topUpActive = topUpActive
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        hasBattery = try container.decodeIfPresent(Bool.self, forKey: .hasBattery) ?? false
        percent = try container.decodeIfPresent(Int.self, forKey: .percent)
        isCharging = try container.decodeIfPresent(Bool.self, forKey: .isCharging) ?? false
        externalPower = try container.decodeIfPresent(Bool.self, forKey: .externalPower) ?? false
        timeRemainingMinutes = try container.decodeIfPresent(Int.self, forKey: .timeRemainingMinutes)
        healthPercent = try container.decodeIfPresent(Int.self, forKey: .healthPercent)
        cycleCount = try container.decodeIfPresent(Int.self, forKey: .cycleCount)
        batteryWatts = try container.decodeIfPresent(Double.self, forKey: .batteryWatts)
        adapterWatts = try container.decodeIfPresent(Int.self, forKey: .adapterWatts)
        chargeLimitEnabled = try container.decodeIfPresent(Bool.self, forKey: .chargeLimitEnabled) ?? false
        chargeLimitPercent = try container.decodeIfPresent(Int.self, forKey: .chargeLimitPercent)
        topUpActive = try container.decodeIfPresent(Bool.self, forKey: .topUpActive) ?? false
    }
}

/// Bounded JSON payload published by the unsandboxed Vorssaint host into
/// CFPreferences and read read-only by the sandboxed WidgetKit extension.
struct VorssaintWidgetSnapshot: Codable, Equatable {
    static let currentSchema = 1

    var schema: Int = VorssaintWidgetSnapshot.currentSchema
    var generatedAt: Date
    var language: String
    var batteries: [BatteryHubDevice]
    var system: WidgetSystemMetrics?
    var ai: WidgetAIUsageSummary?
    var preferences: WidgetPreferencesSnapshot? = nil
    var quickControls: WidgetQuickControlsState? = nil
    var controlsUpdatedAt: Date? = nil
    var memory: WidgetMemoryMetrics? = nil
    var network: WidgetNetworkMetrics? = nil
    var storage: WidgetStorageMetrics? = nil
    var thermals: WidgetThermalsMetrics? = nil
    var display: WidgetDisplayMetrics? = nil
    var power: WidgetPowerMetrics? = nil

    var effectivePreferences: WidgetPreferencesSnapshot {
        preferences ?? WidgetPreferencesSnapshot()
    }

    init(schema: Int = VorssaintWidgetSnapshot.currentSchema,
         generatedAt: Date,
         language: String,
         batteries: [BatteryHubDevice],
         system: WidgetSystemMetrics?,
         ai: WidgetAIUsageSummary?,
         preferences: WidgetPreferencesSnapshot? = nil,
         quickControls: WidgetQuickControlsState? = nil,
         controlsUpdatedAt: Date? = nil,
         memory: WidgetMemoryMetrics? = nil,
         network: WidgetNetworkMetrics? = nil,
         storage: WidgetStorageMetrics? = nil,
         thermals: WidgetThermalsMetrics? = nil,
         display: WidgetDisplayMetrics? = nil,
         power: WidgetPowerMetrics? = nil) {
        self.schema = schema
        self.generatedAt = generatedAt
        self.language = language
        self.batteries = batteries
        self.system = system
        self.ai = ai
        self.preferences = preferences
        self.quickControls = quickControls
        self.controlsUpdatedAt = controlsUpdatedAt
        self.memory = memory
        self.network = network
        self.storage = storage
        self.thermals = thermals
        self.display = display
        self.power = power
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schema = try container.decodeIfPresent(Int.self, forKey: .schema) ?? VorssaintWidgetSnapshot.currentSchema
        generatedAt = try container.decodeIfPresent(Date.self, forKey: .generatedAt) ?? .distantPast
        language = try container.decodeIfPresent(String.self, forKey: .language) ?? "en-US"
        batteries = try container.decodeIfPresent([BatteryHubDevice].self, forKey: .batteries) ?? []
        system = try container.decodeIfPresent(WidgetSystemMetrics.self, forKey: .system)
        ai = try container.decodeIfPresent(WidgetAIUsageSummary.self, forKey: .ai)
        preferences = try container.decodeIfPresent(WidgetPreferencesSnapshot.self, forKey: .preferences)
        quickControls = try container.decodeIfPresent(WidgetQuickControlsState.self, forKey: .quickControls)
        controlsUpdatedAt = try container.decodeIfPresent(Date.self, forKey: .controlsUpdatedAt)
        memory = try container.decodeIfPresent(WidgetMemoryMetrics.self, forKey: .memory)
        network = try container.decodeIfPresent(WidgetNetworkMetrics.self, forKey: .network)
        storage = try container.decodeIfPresent(WidgetStorageMetrics.self, forKey: .storage)
        thermals = try container.decodeIfPresent(WidgetThermalsMetrics.self, forKey: .thermals)
        display = try container.decodeIfPresent(WidgetDisplayMetrics.self, forKey: .display)
        power = try container.decodeIfPresent(WidgetPowerMetrics.self, forKey: .power)
    }
}
