// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Darwin
import Foundation
import OSLog
import ServiceManagement

/// Deep local Memory Studio engine:
/// - Live kernel VM breakdown (`host_statistics64`, `vm.swapusage`, `kern.memorystatus_vm_pressure_level`)
/// - True Physical Footprint (`proc_pid_rusage` -> `ri_phys_footprint`) ranking + leak trend detection
/// - Honest Memory Purge via the signed privileged helper (`/usr/sbin/purge`), reporting real MB reclaimed
/// - Process Freezer (`SIGSTOP` / `SIGCONT`) with automatic thaw on app activation, quit and crash recovery
/// - Process Background QoS / E-Core throttling (`taskpolicy -b -p <pid>`)
final class MemoryStudioService: ObservableObject {
    static let shared = MemoryStudioService()

    @Published private(set) var breakdown: MemoryStudioSupport.MemoryBreakdown?
    @Published private(set) var topProcesses: [MemoryStudioSupport.ProcessMemoryRow] = []
    @Published private(set) var frozenProcesses: [MemoryStudioSupport.FrozenProcessRecord] = []
    @Published private(set) var backgroundThrottledPIDs: Set<Int32> = []
    @Published private(set) var isPurging = false
    @Published private(set) var lastPurgeFreedMB: Double?
    @Published private(set) var lastPurgeDate: Date?
    @Published private(set) var lastPurgeStatus: String?

    private static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "dev.aleramos.vorssaint-utils-intel",
        category: "memory-studio"
    )

    private let samplingQueue = DispatchQueue(label: "dev.aleramos.vorssaint-utils-intel.memory-studio", qos: .utility)
    private var leakDetector = MemoryStudioSupport.LeakTrendDetector()
    private var refreshTimer: Timer?
    private var autoObserverTimer: Timer?
    private var appActivationObserver: NSObjectProtocol?
    private var lastAutoPurgeAt: TimeInterval = -999
    private var activeClients = 0

    private init() {
        recoverFrozenProcessesFromJournal()
        installAppActivationThawObserver()
    }

    // MARK: - Lifecycle & Refresh

    func beginLiveMonitoring() {
        activeClients += 1
        refreshNow()
        guard refreshTimer == nil else { return }
        let t = Timer(timeInterval: 3.0, repeats: true) { [weak self] _ in
            self?.refreshNow()
        }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        refreshTimer = t
    }

    func endLiveMonitoring() {
        activeClients = max(0, activeClients - 1)
        if activeClients == 0 {
            refreshTimer?.invalidate()
            refreshTimer = nil
        }
    }

    func syncAutoOptimizeProfile() {
        let profile = MemoryStudioSupport.AutoOptimizeProfile.sanitized(
            UserDefaults.standard.string(forKey: DefaultsKey.memoryAutoOptimizeProfile)
        )
        if profile == .off {
            autoObserverTimer?.invalidate()
            autoObserverTimer = nil
        } else if autoObserverTimer == nil {
            let t = Timer(timeInterval: 30.0, repeats: true) { [weak self] _ in
                self?.evaluateAutoOptimize()
            }
            t.tolerance = 5.0
            RunLoop.main.add(t, forMode: .common)
            autoObserverTimer = t
        }
    }

    /// Called on app termination / uninstall so no process is ever left frozen.
    func suspend() {
        refreshTimer?.invalidate()
        refreshTimer = nil
        autoObserverTimer?.invalidate()
        autoObserverTimer = nil
        unfreezeAll()
    }

    func refreshNow() {
        let frozenIDs = Set(frozenProcesses.map(\.pid))
        let throttledIDs = backgroundThrottledPIDs
        samplingQueue.async { [weak self] in
            guard let self else { return }
            let vm = Self.sampleKernelBreakdown()
            let procs = Self.sampleTopProcesses(
                frozenIDs: frozenIDs,
                throttledIDs: throttledIDs,
                leakDetector: &self.leakDetector
            )
            DispatchQueue.main.async {
                self.breakdown = vm
                self.topProcesses = procs
                // Drop any frozen records whose process exited externally
                let aliveFrozen = self.frozenProcesses.filter { kill($0.pid, 0) == 0 }
                if aliveFrozen.count != self.frozenProcesses.count {
                    self.frozenProcesses = aliveFrozen
                    self.persistFrozenJournal()
                }
            }
        }
    }

    // MARK: - Honest Kernel Memory Purge (Signed Privileged Helper XPC)

    func purgeMemoryNow() {
        guard !isPurging else { return }
        let beforeAvailableGB = (breakdown ?? Self.sampleKernelBreakdown())?.availableGB ?? 0
        isPurging = true
        lastPurgeStatus = nil

        let finishWithResult: (Bool, String?) -> Void = { [weak self] ok, errorNote in
            guard let self else { return }
            self.samplingQueue.asyncAfter(deadline: .now() + 0.6) {
                let after = Self.sampleKernelBreakdown()
                let afterAvailableGB = after?.availableGB ?? beforeAvailableGB
                let freedMB = max(0, (afterAvailableGB - beforeAvailableGB) * 1024.0)
                DispatchQueue.main.async {
                    self.isPurging = false
                    if let after { self.breakdown = after }
                    if ok {
                        self.lastPurgeFreedMB = freedMB
                        self.lastPurgeDate = Date()
                        self.lastAutoPurgeAt = ProcessInfo.processInfo.systemUptime
                        self.lastPurgeStatus = nil
                    } else {
                        self.lastPurgeStatus = errorNote ?? "helper-required"
                    }
                    self.refreshNow()
                }
            }
        }

        let daemon = SMAppService.daemon(plistName: FanControlIdentifiers.plistName)
        guard daemon.status == .enabled else {
            finishWithResult(false, "helper-required")
            return
        }

        let conn = NSXPCConnection(machServiceName: FanControlIdentifiers.helperID, options: .privileged)
        conn.remoteObjectInterface = NSXPCInterface(with: FanControlXPCProtocol.self)
        conn.setCodeSigningRequirement(FanControlIdentifiers.helperCodeRequirement)
        conn.activate()

        let replyLock = NSLock()
        var replied = false
        let completeOnce: (Bool, String?) -> Void = { ok, err in
            replyLock.lock()
            let shouldFinish = !replied
            replied = true
            replyLock.unlock()
            guard shouldFinish else { return }
            conn.invalidate()
            finishWithResult(ok, err)
        }

        guard let proxy = conn.remoteObjectProxyWithErrorHandler({ _ in
            completeOnce(false, "helper-unavailable")
        }) as? FanControlXPCProtocol else {
            completeOnce(false, "helper-unavailable")
            return
        }

        proxy.purgeMemory { ok in
            completeOnce(ok, ok ? nil : "cooldown-or-failed")
        }
    }

    private func evaluateAutoOptimize() {
        let profile = MemoryStudioSupport.AutoOptimizeProfile.sanitized(
            UserDefaults.standard.string(forKey: DefaultsKey.memoryAutoOptimizeProfile)
        )
        guard profile != .off, !isPurging else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = now - lastAutoPurgeAt
        let isRecording = ScreenRecorderService.shared.hasActiveCapture
        samplingQueue.async { [weak self] in
            guard let self, let vm = Self.sampleKernelBreakdown() else { return }
            if MemoryStudioSupport.shouldTriggerAutoPurge(
                profile: profile,
                breakdown: vm,
                secondsSinceLastPurge: elapsed,
                inFullscreenOrRecording: isRecording
            ) {
                DispatchQueue.main.async { [weak self] in
                    self?.purgeMemoryNow()
                }
            }
        }
    }

    // MARK: - Process Freezer (SIGSTOP / SIGCONT) & Background E-Core QoS

    @discardableResult
    func freezeProcess(_ row: MemoryStudioSupport.ProcessMemoryRow) -> Bool {
        guard MemoryStudioSupport.canSafelyFreeze(
            pid: row.pid,
            ownPID: getpid(),
            name: row.name,
            bundleID: row.bundleID
        ) else { return false }
        guard kill(row.pid, SIGSTOP) == 0 else { return false }
        if !frozenProcesses.contains(where: { $0.pid == row.pid }) {
            frozenProcesses.append(MemoryStudioSupport.FrozenProcessRecord(
                pid: row.pid,
                name: row.name,
                bundleID: row.bundleID,
                frozenAt: Date()
            ))
            persistFrozenJournal()
        }
        refreshNow()
        return true
    }

    @discardableResult
    func unfreezeProcess(pid: Int32) -> Bool {
        _ = kill(pid, SIGCONT)
        frozenProcesses.removeAll { $0.pid == pid }
        persistFrozenJournal()
        refreshNow()
        return true
    }

    func unfreezeAll() {
        for rec in frozenProcesses {
            _ = kill(rec.pid, SIGCONT)
        }
        frozenProcesses.removeAll()
        persistFrozenJournal()
    }

    /// Moves a heavy background process to Efficiency cores / Background QoS
    /// (`taskpolicy -b -p <pid>`) or restores normal QoS (`taskpolicy -B -p <pid>`).
    @discardableResult
    func toggleBackgroundThrottle(for row: MemoryStudioSupport.ProcessMemoryRow) -> Bool {
        guard MemoryStudioSupport.canSafelyFreeze(
            pid: row.pid,
            ownPID: getpid(),
            name: row.name,
            bundleID: row.bundleID
        ) else { return false }

        let currentlyThrottled = backgroundThrottledPIDs.contains(row.pid)
        let flag = currentlyThrottled ? "-B" : "-b"
        let res = BoundedProcessRunner.run(
            "/usr/sbin/taskpolicy",
            [flag, "-p", "\(row.pid)"],
            timeout: 3,
            maxOutputBytes: 4096
        )
        guard res.status == 0 else { return false }
        if currentlyThrottled {
            backgroundThrottledPIDs.remove(row.pid)
        } else {
            backgroundThrottledPIDs.insert(row.pid)
        }
        refreshNow()
        return true
    }

    private func installAppActivationThawObserver() {
        appActivationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self,
                  let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                return
            }
            let pid = app.processIdentifier
            let bundleID = app.bundleIdentifier
            let matches = self.frozenProcesses.filter {
                $0.pid == pid || (bundleID != nil && $0.bundleID == bundleID)
            }
            for match in matches {
                _ = self.unfreezeProcess(pid: match.pid)
            }
        }
    }

    private func recoverFrozenProcessesFromJournal() {
        let saved = MemoryStudioSupport.decodeFrozenJournal(
            from: UserDefaults.standard.data(forKey: DefaultsKey.memoryFrozenProcessesJournal)
        )
        guard !saved.isEmpty else { return }
        for rec in saved {
            _ = kill(rec.pid, SIGCONT)
        }
        UserDefaults.standard.removeObject(forKey: DefaultsKey.memoryFrozenProcessesJournal)
        Self.log.notice("Recovered \(saved.count) previously frozen process(es) via SIGCONT")
    }

    private func persistFrozenJournal() {
        if frozenProcesses.isEmpty {
            UserDefaults.standard.removeObject(forKey: DefaultsKey.memoryFrozenProcessesJournal)
        } else if let data = MemoryStudioSupport.encodeFrozenJournal(frozenProcesses) {
            UserDefaults.standard.set(data, forKey: DefaultsKey.memoryFrozenProcessesJournal)
        }
    }

    // MARK: - Kernel Telemetry Samplers

    static func sampleKernelBreakdown() -> MemoryStudioSupport.MemoryBreakdown? {
        let totalBytes = Double(ProcessInfo.processInfo.physicalMemory)
        guard totalBytes > 0 else { return nil }
        let gb = 1024.0 * 1024.0 * 1024.0

        var vmStat = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let kr = withUnsafeMutablePointer(to: &vmStat) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }

        let pageSize = Double(vm_kernel_page_size)
        let internalBytes = Double(vmStat.internal_page_count) * pageSize
        let purgeableBytes = Double(vmStat.purgeable_count) * pageSize
        let appBytes = max(0, internalBytes - purgeableBytes)
        let wiredBytes = Double(vmStat.wire_count) * pageSize
        let compressedBytes = Double(vmStat.compressor_page_count) * pageSize
        let cachedBytes = (Double(vmStat.external_page_count) + Double(vmStat.purgeable_count)) * pageSize
        let freeBytes = Double(vmStat.free_count) * pageSize

        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.size
        let swapOK = sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0
        let swapUsedGB = swapOK ? Double(swap.xsu_used) / gb : 0
        let swapTotalGB = swapOK ? Double(swap.xsu_total) / gb : 0

        var pressureRaw: Int32 = 1
        var pressureSize = MemoryLayout<Int32>.size
        _ = sysctlbyname("kern.memorystatus_vm_pressure_level", &pressureRaw, &pressureSize, nil, 0)

        return MemoryStudioSupport.MemoryBreakdown(
            totalGB: totalBytes / gb,
            appGB: appBytes / gb,
            wiredGB: wiredBytes / gb,
            compressedGB: compressedBytes / gb,
            cachedGB: cachedBytes / gb,
            freeGB: freeBytes / gb,
            swapUsedGB: swapUsedGB,
            swapTotalGB: swapTotalGB,
            pressure: .fromKernelLevel(pressureRaw)
        )
    }

    private static func sampleTopProcesses(
        frozenIDs: Set<Int32>,
        throttledIDs: Set<Int32>,
        leakDetector: inout MemoryStudioSupport.LeakTrendDetector
    ) -> [MemoryStudioSupport.ProcessMemoryRow] {
        let apps = NSWorkspace.shared.runningApplications
            .filter { $0.processIdentifier > 1 && !$0.isTerminated }

        var rawSamples: [(pid: Int32, name: String, bundleID: String?, mb: Double)] = []
        for app in apps {
            let pid = app.processIdentifier
            var rusage = rusage_info_v4()
            let ok = withUnsafeMutablePointer(to: &rusage) { ptr in
                ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rPtr in
                    proc_pid_rusage(pid, RUSAGE_INFO_V4, rPtr)
                }
            }
            guard ok == 0, rusage.ri_phys_footprint > 0 else { continue }
            let mb = Double(rusage.ri_phys_footprint) / (1024.0 * 1024.0)
            let name = app.localizedName ?? app.bundleIdentifier ?? "PID \(pid)"
            rawSamples.append((pid, name, app.bundleIdentifier, mb))
        }

        let now = ProcessInfo.processInfo.systemUptime
        leakDetector.record(samples: rawSamples.map { ($0.pid, $0.mb) }, at: now)

        return rawSamples
            .sorted { $0.mb > $1.mb }
            .prefix(12)
            .map { item in
                MemoryStudioSupport.ProcessMemoryRow(
                    pid: item.pid,
                    name: item.name,
                    bundleID: item.bundleID,
                    megabytes: item.mb,
                    isFrozen: frozenIDs.contains(item.pid),
                    isBackgroundThrottled: throttledIDs.contains(item.pid),
                    leakGrowthMB: leakDetector.suspectedLeakGrowthMB(for: item.pid)
                )
            }
    }
}
