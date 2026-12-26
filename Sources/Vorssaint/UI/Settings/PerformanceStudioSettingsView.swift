// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Native macOS Performance, Memory, Fan Calibration & Thermal Benchmark Studio.
struct PerformanceStudioSettingsView: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var memory = MemoryStudioService.shared
    @ObservedObject private var thermal = ThermalTuningService.shared
    @ObservedObject private var fans = FanControlService.shared

    @AppStorage(DefaultsKey.memoryAutoOptimizeProfile) private var autoProfileRaw = "off"
    @AppStorage(DefaultsKey.thermalWatchdogEnabled) private var watchdogEnabled = true
    @AppStorage(DefaultsKey.thermalWatchdogCriticalC) private var watchdogCriticalC = 92

    @State private var benchmarkMode: ThermalTuningSupport.BenchmarkMode = .multiCore
    @State private var benchmarkDuration: ThermalTuningSupport.BenchmarkDuration = .seconds30

    private var strings: PerformanceStudioStrings { FeatureStrings.performanceStudio(l10n.language) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            memoryStudioCard
            topProcessesCard
            fanCalibrationCard
            benchmarkCard
        }
        .onAppear {
            memory.beginLiveMonitoring()
            thermal.refreshSystemPowerMode()
            fans.refresh()
        }
        .onDisappear {
            memory.endLiveMonitoring()
        }
    }

    // MARK: - 1. Memory Studio & Kernel Purge

    private var memoryStudioCard: some View {
        SettingsCard(title: strings.memoryStudioSection) {
            VStack(alignment: .leading, spacing: 12) {
                if let vm = memory.breakdown {
                    let pressureColor: Color = {
                        switch vm.pressure {
                        case .critical: return .red
                        case .warning: return .orange
                        case .normal: return .green
                        }
                    }()
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(vm.usedPercent)%")
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        Text(String(format: "%.1f / %.0f GB", locale: Locale.autoupdatingCurrent, vm.usedGB, vm.totalGB))
                            .font(.callout.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(vm.pressure.rawValue.capitalized)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(pressureColor.opacity(0.16)))
                            .foregroundStyle(pressureColor)
                    }

                    memorySegmentedBar(vm)

                    HStack(spacing: 14) {
                        legendItem(color: .blue, label: "App", gb: vm.appGB)
                        legendItem(color: .orange, label: "Wired", gb: vm.wiredGB)
                        legendItem(color: .purple, label: "Compressed", gb: vm.compressedGB)
                        legendItem(color: .teal, label: "Cached", gb: vm.cachedGB)
                        Spacer()
                        if vm.swapUsedGB > 0.01 {
                            Text(String(format: "Swap %.1f GB", locale: Locale.autoupdatingCurrent, vm.swapUsedGB))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(vm.swapUsedGB > 1.0 ? Color.orange : Color.secondary)
                        }
                    }
                }

                Divider()

                HStack(spacing: 10) {
                    Button {
                        memory.purgeMemoryNow()
                    } label: {
                        Label(memory.isPurging ? strings.purgingLabel : strings.purgeMemoryButton,
                              systemImage: "memorychip")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(memory.isPurging)

                    if let freed = memory.lastPurgeFreedMB {
                        Text(String(format: strings.purgeFreedFormat, freed))
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.green)
                    } else if memory.lastPurgeStatus != nil {
                        Text(strings.purgeHelperNote)
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }

                    Spacer()

                    Picker(strings.autoOptimizeLabel, selection: Binding(
                        get: { MemoryStudioSupport.AutoOptimizeProfile.sanitized(autoProfileRaw) },
                        set: { next in
                            autoProfileRaw = next.rawValue
                            memory.syncAutoOptimizeProfile()
                        }
                    )) {
                        Text(strings.autoProfileOff).tag(MemoryStudioSupport.AutoOptimizeProfile.off)
                        Text(strings.autoProfileConservative).tag(MemoryStudioSupport.AutoOptimizeProfile.conservative)
                        Text(strings.autoProfileBalanced).tag(MemoryStudioSupport.AutoOptimizeProfile.balanced)
                        Text(strings.autoProfileTight).tag(MemoryStudioSupport.AutoOptimizeProfile.tight8GB16GB)
                    }
                    .controlSize(.small)
                    .frame(width: 210)
                }
            }
        }
    }

    private func memorySegmentedBar(_ vm: MemoryStudioSupport.MemoryBreakdown) -> some View {
        let total = max(0.1, vm.totalGB)
        let segs: [(Double, Color)] = [
            (vm.appGB / total, .blue),
            (vm.wiredGB / total, .orange),
            (vm.compressedGB / total, .purple),
            (vm.cachedGB / total, .teal.opacity(0.65)),
        ]
        return GeometryReader { geo in
            let sum = segs.reduce(0.0) { $0 + max(0, $1.0) }
            let scale = sum > 1.0 ? (1.0 / sum) : 1.0
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.1))
                HStack(spacing: 1.5) {
                    ForEach(Array(segs.enumerated()), id: \.offset) { _, seg in
                        let w = geo.size.width * CGFloat(max(0, seg.0) * scale)
                        if w > 0.5 {
                            Rectangle().fill(seg.1).frame(width: w)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .clipShape(Capsule())
            }
        }
        .frame(height: 10)
    }

    private func legendItem(color: Color, label: String, gb: Double) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(String(format: "%.1fG", locale: Locale.autoupdatingCurrent, gb))
                .font(.caption2.weight(.semibold).monospacedDigit())
        }
    }

    // MARK: - 2. Top Memory Processes, Leak Detector, Freezer & E-Core QoS

    private var topProcessesCard: some View {
        SettingsCard(title: strings.topProcessesTitle) {
            VStack(spacing: 6) {
                ForEach(memory.topProcesses.prefix(8)) { row in
                    let canControl = MemoryStudioSupport.canSafelyFreeze(
                        pid: row.pid, ownPID: getpid(), name: row.name, bundleID: row.bundleID
                    )
                    HStack(spacing: 8) {
                        Text(row.name)
                            .font(.callout.weight(.medium))
                            .lineLimit(1)
                        if row.isSuspectedLeak {
                            Text(strings.leakBadge)
                                .font(.system(size: 9.5, weight: .bold))
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(Color.red.opacity(0.18)))
                                .foregroundStyle(.red)
                        }
                        if row.isFrozen {
                            Text(strings.frozenBadge)
                                .font(.system(size: 9.5, weight: .bold))
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(Color.cyan.opacity(0.18)))
                                .foregroundStyle(.cyan)
                        }
                        Spacer()
                        Text(row.megabytes >= 1024
                             ? String(format: "%.2f GB", locale: Locale.autoupdatingCurrent, row.megabytes / 1024.0)
                             : String(format: "%.0f MB", locale: Locale.autoupdatingCurrent, row.megabytes))
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 68, alignment: .trailing)

                        if canControl {
                            Button(strings.eCoreQoSButton) {
                                _ = memory.toggleBackgroundThrottle(for: row)
                            }
                            .controlSize(.mini)
                            .tint(row.isBackgroundThrottled ? .green : nil)

                            Button(row.isFrozen ? strings.unfreezeButton : strings.freezeButton) {
                                if row.isFrozen {
                                    _ = memory.unfreezeProcess(pid: row.pid)
                                } else {
                                    _ = memory.freezeProcess(row)
                                }
                            }
                            .controlSize(.mini)
                            .tint(row.isFrozen ? .cyan : nil)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    // MARK: - 3. Fan Calibration, Presets & Emergency Watchdog

    private var fanCalibrationCard: some View {
        SettingsCard(title: strings.fanCalibrationSection) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    Text(strings.thermalPresetsLabel)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    ForEach(ThermalTuningSupport.ThermalPreset.allCases) { preset in
                        let selected = thermal.activePreset == preset
                        Button(presetTitle(preset)) {
                            thermal.applyPreset(preset)
                        }
                        .controlSize(.mini)
                        .buttonStyle(.bordered)
                        .tint(selected ? .accentColor : nil)
                    }
                }

                Divider()

                HStack(spacing: 10) {
                    if thermal.isCalibratingFans {
                        Button(role: .destructive) {
                            thermal.stopFanCalibration(restoreAuto: true)
                        } label: {
                            Label(strings.stopCalibrationButton, systemImage: "stop.circle.fill")
                        }
                        .controlSize(.small)
                        ProgressView(value: Double(thermal.calibrationStepIndex),
                                     total: Double(ThermalTuningSupport.calibrationStepLevels.count))
                            .frame(width: 120)
                        Text("\(thermal.calibrationCurrentLevel)%")
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.secondary)
                    } else {
                        Button {
                            thermal.startFanCalibration()
                        } label: {
                            Label(strings.startCalibrationButton, systemImage: "fan.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }

                    Spacer()

                    if let report = thermal.lastCalibrationReport {
                        let warn = report.hasObstructionWarning
                        Text(warn ? strings.calibrationWarningBadge : strings.calibrationHealthyBadge)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill((warn ? Color.orange : Color.green).opacity(0.16)))
                            .foregroundStyle(warn ? Color.orange : Color.green)
                    }
                }

                if let report = thermal.lastCalibrationReport, !report.fanIndices.isEmpty {
                    HStack(spacing: 10) {
                        ForEach(report.fanIndices, id: \.self) { fanIdx in
                            let minRPM = Int((report.minMeasuredRPM(forFan: fanIdx) ?? 0).rounded())
                            let maxRPM = Int((report.maxMeasuredRPM(forFan: fanIdx) ?? 0).rounded())
                            Text("Fan \(fanIdx): \(minRPM)–\(maxRPM) RPM")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.05)))
                        }
                    }
                }

                Divider()

                SettingsRow(symbol: "flame.fill",
                            title: strings.thermalWatchdogToggle,
                            caption: strings.thermalWatchdogCaption,
                            iconTint: .orange) {
                    HStack(spacing: 8) {
                        if watchdogEnabled {
                            Stepper("\(watchdogCriticalC) °C", value: $watchdogCriticalC, in: 85...100)
                                .controlSize(.small)
                                .font(.caption.monospacedDigit())
                        }
                        Toggle(strings.thermalWatchdogToggle, isOn: $watchdogEnabled)
                            .labelsHidden()
                            .onChange(of: watchdogEnabled) { _, _ in
                                thermal.syncWatchdog()
                            }
                    }
                }
            }
        }
    }

    // MARK: - 4. Controlled CPU & Thermal Stress Benchmark

    private var benchmarkCard: some View {
        SettingsCard(title: strings.benchmarkSection) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(strings.benchmarkCaption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(strings.safetyCutoffBadge)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.orange.opacity(0.16)))
                        .foregroundStyle(.orange)
                }

                HStack(spacing: 10) {
                    Picker("", selection: $benchmarkMode) {
                        Text(strings.singleCoreLabel).tag(ThermalTuningSupport.BenchmarkMode.singleCore)
                        Text(strings.multiCoreLabel).tag(ThermalTuningSupport.BenchmarkMode.multiCore)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 190)
                    .disabled(thermal.isBenchmarkRunning)

                    Picker("", selection: $benchmarkDuration) {
                        Text("30s").tag(ThermalTuningSupport.BenchmarkDuration.seconds30)
                        Text("60s").tag(ThermalTuningSupport.BenchmarkDuration.seconds60)
                        Text("120s").tag(ThermalTuningSupport.BenchmarkDuration.seconds120)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 150)
                    .disabled(thermal.isBenchmarkRunning)

                    Spacer()

                    if thermal.isBenchmarkRunning {
                        Button(role: .destructive) {
                            thermal.stopBenchmark()
                        } label: {
                            Label(strings.stopBenchmarkButton, systemImage: "stop.fill")
                        }
                        .controlSize(.small)
                    } else {
                        Button {
                            thermal.startBenchmark(mode: benchmarkMode, duration: benchmarkDuration)
                        } label: {
                            Label(strings.startBenchmarkButton, systemImage: "bolt.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }

                if thermal.isBenchmarkRunning {
                    VStack(alignment: .leading, spacing: 6) {
                        ProgressView(value: Double(thermal.benchmarkElapsedSeconds),
                                     total: Double(max(1, thermal.benchmarkTotalSeconds)))
                        HStack(spacing: 14) {
                            Text("\(thermal.benchmarkElapsedSeconds)s / \(thermal.benchmarkTotalSeconds)s")
                                .font(.caption.monospacedDigit())
                            if let temp = thermal.benchmarkLiveTempC {
                                Text(String(format: "%.0f °C", temp))
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(temp >= 88 ? Color.red : Color.orange)
                            }
                            if let rpm = thermal.benchmarkLiveFanRPM {
                                Text("\(Int(rpm.rounded())) RPM")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } else if let rep = thermal.lastBenchmarkReport {
                    HStack(spacing: 12) {
                        reportPill(label: "Score", value: "\(rep.operationsScore)")
                        if let peak = rep.peakTempC {
                            reportPill(label: "Peak", value: String(format: "%.0f °C", peak))
                        }
                        if let limit = rep.minCPUSpeedLimitPercent {
                            reportPill(label: "Speed Limit", value: "\(limit)%")
                        }
                        if let rpm = rep.peakFanRPM {
                            reportPill(label: "Peak Fan", value: "\(Int(rpm.rounded())) RPM")
                        }
                        Spacer()
                    }
                }
            }
        }
    }

    private func reportPill(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.callout.weight(.bold).monospacedDigit())
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.05)))
    }

    private func presetTitle(_ preset: ThermalTuningSupport.ThermalPreset) -> String {
        switch preset {
        case .systemAuto: return strings.presetAuto
        case .silent: return strings.presetSilent
        case .balancedPro: return strings.presetBalanced
        case .maxRender: return strings.presetMaxRender
        case .turboCool: return strings.presetTurboCool
        }
    }
}
