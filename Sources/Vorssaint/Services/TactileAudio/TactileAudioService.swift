// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import Combine
import CoreGraphics
import Foundation
import OSLog

/// Real-time mechanical keyboard & mouse sound engine with passive `.listenOnly`
/// input observation on a dedicated high-priority thread, 3D spatial panning,
/// 14 studio-recorded switch profiles, custom local soundpacks, contextual auto-mute
/// (microphone, music, per-app, password Secure Input) and optional Keystroke HUD.
final class TactileAudioService: ObservableObject {
    static let shared = TactileAudioService()

    struct ProfileChoice: Identifiable, Equatable {
        let id: String
        let name: String
        let subtitle: String
        let category: TactileAudioSupport.SwitchCategory?
        let isCustomPack: Bool
        let customPack: SoundPackLoader.InstalledCustomPack?
    }

    private enum TapState {
        case stopped
        case starting
        case running
        case stopping
    }

    private struct RuntimeConfig {
        var enabled = false
        var keyboardVolume: Float = 0.72
        var mouseEnabled = false
        var mouseVolume: Float = 0.55
        var specialKeysGain: Float = 1.05
        var upstrokeEnabled = true
        var upstrokeGain: Float = 0.65
        var spatialWidth: Float = 0.75
        var pitchVariation: Float = 0.035
        var autoMuteMic = true
        var musicMode: TactileAudioSupport.MusicDuckMode = .duck50
        var pauseInPasswords = true
        var mutedApps: Set<String> = []
        var hudEnabled = false
        var hudShortcutsOnly = true
        var hudPosition: TactileAudioSupport.HUDPosition = .bottomCenter
        var microphoneInUse = false
        var musicPlaying = false
        var frontmostBundleID: String?
        var screens: [TactileAudioSupport.ScreenSpan] = [
            TactileAudioSupport.ScreenSpan(minX: 0, minY: 0, width: 1440, height: 900)
        ]
    }

    @Published private(set) var isRunning = false
    @Published private(set) var activeProfileID: String = TactileAudioSupport.BuiltInProfile.holyPanda.rawValue
    @Published private(set) var customPacks: [SoundPackLoader.InstalledCustomPack] = []
    @Published private(set) var communityCatalog: [TactileAudioSupport.CommunityCatalogEntry] = []
    @Published private(set) var isLoadingCatalog = false
    @Published private(set) var downloadingPackIDs: Set<String> = []

    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "dev.aleramos.vorssaint-utils-intel",
                                    category: "tactile-audio")
    private static let consumerID = "tactile-audio"

    private let mixer = TactileAudioMixer()
    private let configLock = NSLock()
    private var config = RuntimeConfig()
    private let bankLoadQueue = DispatchQueue(label: "dev.aleramos.vorssaint-utils-intel.tactile-bank-load",
                                              qos: .userInitiated)
    private var bankCache: [TactileAudioSupport.BuiltInProfile: TactileAudioSupport.SampleBank] = [:]
    private let bankGenLock = NSLock()
    private var bankLoadGeneration: UInt64 = 0

    private let tapLock = NSLock()
    private var tapState: TapState = .stopped
    private var pendingRestart = false
    private var tapThread: Thread?
    private var tapRunLoop: CFRunLoop?
    private var eventTap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private var tapExitSemaphore: DispatchSemaphore?
    private var suspended = false
    private var lastModifierFlags: UInt64 = 0

    private var cancellables = Set<AnyCancellable>()
    private var workspaceObserver: NSObjectProtocol?
    private var screenObserver: NSObjectProtocol?
    private var defaultsObserver: NSObjectProtocol?
    private var defaultsReloadWork: DispatchWorkItem?

    private init() {
        refreshInstalledPacks()
        let saved = UserDefaults.standard.string(forKey: DefaultsKey.tactileAudioProfileID)
        if let saved, customPacks.contains(where: { $0.id == saved }) {
            activeProfileID = saved
        } else {
            activeProfileID = TactileAudioSupport.BuiltInProfile.resolved(saved).rawValue
        }
        reloadConfigSnapshot()
        loadSelectedProfileBank()
        SessionActivity.shared.onChange { [weak self] active in
            guard let self else { return }
            if active {
                self.syncWithPreferences()
            } else {
                self.stopEventTap()
                self.mixer.stop()
                if KeystrokeHUDController.shared.isVisible {
                    KeystrokeHUDController.shared.hideImmediately()
                }
            }
        }
    }

    var allProfileChoices: [ProfileChoice] {
        let builtIn = TactileAudioSupport.BuiltInProfile.allCases.map {
            ProfileChoice(id: $0.rawValue,
                          name: $0.displayName,
                          subtitle: $0.subtitleTag,
                          category: $0.category,
                          isCustomPack: false,
                          customPack: nil)
        }
        let custom = customPacks.map {
            ProfileChoice(id: $0.id,
                          name: $0.name,
                          subtitle: $0.author.isEmpty ? "Custom" : $0.author,
                          category: nil,
                          isCustomPack: true,
                          customPack: $0)
        }
        return builtIn + custom
    }

    // MARK: - Lifecycle

    func syncWithPreferences() {
        tapLock.withLock { suspended = false }
        reloadConfigSnapshot()
        let available = AppFeature.tactileAudio.isAvailable
        let audioOn = UserDefaults.standard.bool(forKey: DefaultsKey.tactileAudioEnabled)
        let hudOn = UserDefaults.standard.bool(forKey: DefaultsKey.tactileAudioHUDEnabled)
        let shouldRun = available && (audioOn || hudOn)
            && Permissions.shared.accessibility
            && SessionActivity.shared.isActive

        if shouldRun {
            startObserversIfNeeded()
            syncAutoMuteConsumers()
            startEventTapIfNeeded()
        } else {
            stopEventTap()
            stopObservers()
            mixer.stop()
            if KeystrokeHUDController.shared.isVisible {
                KeystrokeHUDController.shared.hideImmediately()
            }
        }
    }

    /// Synchronous teardown for permission reset (`SelfUninstall`), Cleaning Mode, and app quit.
    func suspend() {
        let waitTarget: (semaphore: DispatchSemaphore, thread: Thread?)? = tapLock.withLock {
            suspended = true
            pendingRestart = false
            if tapState == .stopped {
                return nil
            }
            tapState = .stopping
            if let port = eventTap {
                CGEvent.tapEnable(tap: port, enable: false)
            }
            let rl = tapRunLoop
            let sem = tapExitSemaphore
            let thread = tapThread
            if let rl {
                CFRunLoopStop(rl)
            }
            return sem.map { ($0, thread) }
        }
        if let waitTarget, Thread.current !== waitTarget.thread {
            _ = waitTarget.semaphore.wait(timeout: .now() + 0.5)
        }
        stopObservers()
        mixer.stop()
        if KeystrokeHUDController.shared.isVisible {
            KeystrokeHUDController.shared.hideImmediately()
        }
    }

    func toggleEnabled() {
        let next = !UserDefaults.standard.bool(forKey: DefaultsKey.tactileAudioEnabled)
        UserDefaults.standard.set(next, forKey: DefaultsKey.tactileAudioEnabled)
        if next && !Permissions.shared.accessibility {
            Permissions.shared.requestAccessibility()
        }
        syncWithPreferences()
    }

    func selectProfile(_ id: String) {
        selectProfile(id, onLoaded: nil)
    }

    private func selectProfile(_ id: String, onLoaded: (() -> Void)?) {
        let resolvedID: String
        if customPacks.contains(where: { $0.id == id }) {
            resolvedID = id
        } else {
            resolvedID = TactileAudioSupport.BuiltInProfile.resolved(id).rawValue
        }
        activeProfileID = resolvedID
        UserDefaults.standard.set(resolvedID, forKey: DefaultsKey.tactileAudioProfileID)
        loadSelectedProfileBank(onLoaded: onLoaded)
    }

    func cycleNextProfile() {
        let choices = allProfileChoices
        guard !choices.isEmpty else { return }
        if let idx = choices.firstIndex(where: { $0.id == activeProfileID }) {
            let next = choices[(idx + 1) % choices.count]
            selectProfile(next.id)
        } else {
            selectProfile(choices[0].id)
        }
    }

    /// Plays a realistic 7-key preview cadence across physical rows R0..R3 +
    /// spacebar + backspace + enter so users immediately hear authentic row
    /// acoustics, stabilizer resonance, upstroke and typewriter bell.
    func playPreview(profileID: String? = nil) {
        if let profileID, profileID != activeProfileID {
            selectProfile(profileID) { [weak self] in
                self?.triggerPreviewCadence()
            }
            return
        }
        triggerPreviewCadence()
    }

    private func triggerPreviewCadence() {
        let cfg = configLock.withLock { config }
        let vol = max(TactileAudioSupport.clampedFinite(cfg.keyboardVolume, min: 0, max: 1, fallback: 0.72), 0.52)
        let sequence: [(UInt16, TactileAudioSupport.KeyGroup, Double)] = [
            (UInt16(kVK_ANSI_2), .alpha, 0.00),
            (UInt16(kVK_ANSI_Q), .alpha, 0.085),
            (UInt16(kVK_ANSI_F), .alpha, 0.165),
            (UInt16(kVK_ANSI_M), .alpha, 0.245),
            (UInt16(kVK_Space), .space, 0.34),
            (UInt16(kVK_Delete), .backspace, 0.45),
            (UInt16(kVK_Return), .enter, 0.58),
        ]
        for (code, group, delay) in sequence {
            let pan = TactileAudioSupport.horizontalPan(forKeyCode: code)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self else { return }
                let specialGain = group.isSpecialKey ? cfg.specialKeysGain : 1.0
                self.mixer.trigger(
                    keyCode: code,
                    group: group,
                    phase: .down,
                    volume: vol * specialGain,
                    pan: pan,
                    spatialWidth: cfg.spatialWidth,
                    pitchJitter: cfg.pitchVariation
                )
                if cfg.upstrokeEnabled {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.045) {
                        self.mixer.trigger(
                            keyCode: code,
                            group: group,
                            phase: .up,
                            volume: vol * specialGain * cfg.upstrokeGain,
                            pan: pan,
                            spatialWidth: cfg.spatialWidth,
                            pitchJitter: cfg.pitchVariation
                        )
                    }
                }
            }
        }
    }

    // MARK: - Custom SoundPacks & Opt-In Community Catalog

    func refreshInstalledPacks() {
        customPacks = SoundPackLoader.discoverInstalledPacks()
    }

    @discardableResult
    func importSoundPack(from url: URL) -> Bool {
        guard let installed = SoundPackLoader.importPack(from: url) else { return false }
        refreshInstalledPacks()
        selectProfile(installed.id) { [weak self] in
            self?.triggerPreviewCadence()
        }
        return true
    }

    func importSoundPackAsync(from url: URL, completion: @escaping (Bool) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let installed = SoundPackLoader.importPack(from: url)
            DispatchQueue.main.async {
                guard let self, let installed else {
                    completion(false)
                    return
                }
                self.refreshInstalledPacks()
                self.selectProfile(installed.id) { [weak self] in
                    self?.triggerPreviewCadence()
                }
                completion(true)
            }
        }
    }

    func deleteCustomPack(_ pack: SoundPackLoader.InstalledCustomPack) {
        guard SoundPackLoader.deleteInstalledPack(pack) else { return }
        if activeProfileID == pack.id {
            selectProfile(TactileAudioSupport.BuiltInProfile.holyPanda.rawValue)
        }
        refreshInstalledPacks()
    }

    func refreshCommunityCatalog() {
        guard UserDefaults.standard.bool(forKey: DefaultsKey.tactileAudioCommunityCatalogEnabled) else {
            communityCatalog = []
            return
        }
        let urlString = UserDefaults.standard.string(forKey: DefaultsKey.tactileAudioCommunityCatalogURL)
            ?? TactileAudioSupport.defaultCommunityCatalogURL
        isLoadingCatalog = true
        SoundPackLoader.fetchCommunityCatalog(urlString: urlString) { [weak self] entries, _ in
            guard let self else { return }
            self.isLoadingCatalog = false
            self.communityCatalog = entries
        }
    }

    func installCommunityPack(_ entry: TactileAudioSupport.CommunityCatalogEntry) {
        guard !downloadingPackIDs.contains(entry.id) else { return }
        downloadingPackIDs.insert(entry.id)
        SoundPackLoader.downloadAndInstallCommunityPack(entry) { [weak self] installed in
            guard let self else { return }
            self.downloadingPackIDs.remove(entry.id)
            if let installed {
                self.refreshInstalledPacks()
                self.selectProfile(installed.id) { [weak self] in
                    self?.triggerPreviewCadence()
                }
            }
        }
    }

    func addMutedApp(bundleID: String) {
        let trimmed = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var list = UserDefaults.standard.stringArray(forKey: DefaultsKey.tactileAudioMutedApps) ?? []
        if !list.contains(trimmed) {
            list.append(trimmed)
            UserDefaults.standard.set(list, forKey: DefaultsKey.tactileAudioMutedApps)
            reloadConfigSnapshot()
        }
    }

    func removeMutedApp(bundleID: String) {
        let trimmed = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var list = UserDefaults.standard.stringArray(forKey: DefaultsKey.tactileAudioMutedApps) ?? []
        if let idx = list.firstIndex(of: trimmed) {
            list.remove(at: idx)
            UserDefaults.standard.set(list, forKey: DefaultsKey.tactileAudioMutedApps)
            reloadConfigSnapshot()
        }
    }

    func toggleMutedApp(bundleID: String) {
        let trimmed = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var list = UserDefaults.standard.stringArray(forKey: DefaultsKey.tactileAudioMutedApps) ?? []
        if let idx = list.firstIndex(of: trimmed) {
            list.remove(at: idx)
        } else {
            list.append(trimmed)
        }
        UserDefaults.standard.set(list, forKey: DefaultsKey.tactileAudioMutedApps)
        reloadConfigSnapshot()
    }

    // MARK: - Background Bank Loading

    private func loadSelectedProfileBank(onLoaded: (() -> Void)? = nil) {
        let targetID = activeProfileID
        let matchingCustom = customPacks.first(where: { $0.id == targetID })
        let generation: UInt64 = bankGenLock.withLock {
            bankLoadGeneration &+= 1
            return bankLoadGeneration
        }

        bankLoadQueue.async { [weak self] in
            guard let self else { return }
            let bank: TactileAudioSupport.SampleBank
            if let custom = matchingCustom, let loaded = SoundPackLoader.loadBank(for: custom) {
                bank = loaded
            } else {
                let builtIn = TactileAudioSupport.BuiltInProfile.resolved(targetID)
                if let cached = self.bankCache[builtIn] {
                    bank = cached
                } else {
                    let loaded = SoundPackLoader.loadBundledBank(for: builtIn)
                        ?? TactileAudioSupport.synthesizeBank(for: builtIn)
                    self.bankCache[builtIn] = loaded
                    bank = loaded
                }
            }

            let isCurrent = self.bankGenLock.withLock { self.bankLoadGeneration == generation }
            guard isCurrent else { return }
            self.mixer.loadBank(bank)
            if let onLoaded {
                DispatchQueue.main.async(execute: onLoaded)
            }
        }
    }

    // MARK: - Context Observers (Zero Polling, Consumer Ref-Counted)

    private func syncAutoMuteConsumers() {
        let cfg = configLock.withLock { config }
        let wantMic = cfg.enabled && cfg.autoMuteMic
        let wantMusic = cfg.enabled && cfg.musicMode != .off

        if wantMic {
            NotchPrivacyMonitor.shared.addConsumer(Self.consumerID)
        } else {
            NotchPrivacyMonitor.shared.removeConsumer(Self.consumerID)
        }

        if wantMusic {
            NotchMusicService.shared.addConsumer(Self.consumerID)
        } else {
            NotchMusicService.shared.removeConsumer(Self.consumerID)
        }
    }

    private func startObserversIfNeeded() {
        guard cancellables.isEmpty else { return }

        NotchPrivacyMonitor.shared.$microphoneInUse
            .receive(on: DispatchQueue.main)
            .sink { [weak self] active in
                self?.configLock.withLock { self?.config.microphoneInUse = active }
            }
            .store(in: &cancellables)

        NotchMusicService.shared.$playback
            .receive(on: DispatchQueue.main)
            .sink { [weak self] playback in
                let playing = playback?.isPlaying == true
                self?.configLock.withLock { self?.config.musicPlaying = playing }
            }
            .store(in: &cancellables)

        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.configLock.withLock { self?.config.frontmostBundleID = app?.bundleIdentifier }
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateScreenGeometry()
        }

        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.scheduleCoalescedConfigReload()
        }

        configLock.withLock {
            config.frontmostBundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            config.microphoneInUse = NotchPrivacyMonitor.shared.microphoneInUse
            config.musicPlaying = NotchMusicService.shared.playback?.isPlaying == true
        }
        updateScreenGeometry()
    }

    private func stopObservers() {
        defaultsReloadWork?.cancel()
        defaultsReloadWork = nil
        NotchPrivacyMonitor.shared.removeConsumer(Self.consumerID)
        NotchMusicService.shared.removeConsumer(Self.consumerID)
        cancellables.removeAll()
        if let obs = workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            workspaceObserver = nil
        }
        if let obs = screenObserver {
            NotificationCenter.default.removeObserver(obs)
            screenObserver = nil
        }
        if let obs = defaultsObserver {
            NotificationCenter.default.removeObserver(obs)
            defaultsObserver = nil
        }
    }

    private func scheduleCoalescedConfigReload() {
        defaultsReloadWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.defaultsReloadWork = nil
            self.reloadConfigSnapshot()
            self.syncAutoMuteConsumers()
        }
        defaultsReloadWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: work)
    }

    private func updateScreenGeometry() {
        // Use CGDisplayBounds so cached bounds share the exact Quartz global
        // coordinate space used by `CGEvent.location` across all monitors.
        var displayCount: UInt32 = 0
        var spans: [TactileAudioSupport.ScreenSpan] = []
        if CGGetActiveDisplayList(0, nil, &displayCount) == .success, displayCount > 0 {
            var displayIDs = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
            if CGGetActiveDisplayList(displayCount, &displayIDs, &displayCount) == .success {
                spans = displayIDs.prefix(Int(displayCount)).compactMap { id in
                    let bounds = CGDisplayBounds(id)
                    guard bounds.width > 1, bounds.height > 1 else { return nil }
                    return TactileAudioSupport.ScreenSpan(
                        minX: Double(bounds.minX),
                        minY: Double(bounds.minY),
                        width: Double(bounds.width),
                        height: Double(bounds.height)
                    )
                }
            }
        }
        if spans.isEmpty {
            let fallbackFrames = NSScreen.screens.map(\.frame)
            if !fallbackFrames.isEmpty {
                spans = fallbackFrames.map {
                    TactileAudioSupport.ScreenSpan(
                        minX: Double($0.minX),
                        minY: Double($0.minY),
                        width: Double(max(1, $0.width)),
                        height: Double(max(1, $0.height))
                    )
                }
            } else {
                spans = [TactileAudioSupport.ScreenSpan(minX: 0, minY: 0, width: 1440, height: 900)]
            }
        }
        configLock.withLock {
            config.screens = spans
        }
    }

    private func reloadConfigSnapshot() {
        let d = UserDefaults.standard
        let rawProfileID = d.string(forKey: DefaultsKey.tactileAudioProfileID)
        let resolvedProfileID: String
        if let rawProfileID, customPacks.contains(where: { $0.id == rawProfileID }) {
            resolvedProfileID = rawProfileID
        } else {
            resolvedProfileID = TactileAudioSupport.BuiltInProfile.resolved(rawProfileID).rawValue
        }
        let autoMic = d.bool(forKey: DefaultsKey.tactileAudioAutoMuteMic)

        configLock.withLock {
            config.enabled = d.bool(forKey: DefaultsKey.tactileAudioEnabled)
            config.keyboardVolume = Float(d.double(forKey: DefaultsKey.tactileAudioKeyboardVolume))
            config.mouseEnabled = d.bool(forKey: DefaultsKey.tactileAudioMouseEnabled)
            config.mouseVolume = Float(d.double(forKey: DefaultsKey.tactileAudioMouseVolume))
            config.specialKeysGain = Float(d.double(forKey: DefaultsKey.tactileAudioSpecialKeysGain))
            config.upstrokeEnabled = d.bool(forKey: DefaultsKey.tactileAudioUpstrokeEnabled)
            config.upstrokeGain = Float(d.double(forKey: DefaultsKey.tactileAudioUpstrokeGain))
            config.spatialWidth = Float(d.double(forKey: DefaultsKey.tactileAudioSpatialWidth))
            config.pitchVariation = Float(d.double(forKey: DefaultsKey.tactileAudioPitchVariation))
            config.autoMuteMic = autoMic
            config.musicMode = TactileAudioSupport.MusicDuckMode.sanitized(d.string(forKey: DefaultsKey.tactileAudioAutoMuteMusic))
            config.pauseInPasswords = d.bool(forKey: DefaultsKey.tactileAudioPauseInPasswords)
            config.mutedApps = Set(d.stringArray(forKey: DefaultsKey.tactileAudioMutedApps) ?? [])
            config.hudEnabled = d.bool(forKey: DefaultsKey.tactileAudioHUDEnabled)
            config.hudShortcutsOnly = d.bool(forKey: DefaultsKey.tactileAudioHUDShortcutsOnly)
            config.hudPosition = TactileAudioSupport.HUDPosition.sanitized(d.string(forKey: DefaultsKey.tactileAudioHUDPosition))
        }

        if resolvedProfileID != activeProfileID {
            activeProfileID = resolvedProfileID
            loadSelectedProfileBank()
        }
    }

    // MARK: - Dedicated Passive .listenOnly EventTap Thread

    private func startEventTapIfNeeded() {
        let threadToStart: Thread? = tapLock.withLock {
            guard !suspended else { return nil }
            switch tapState {
            case .starting, .running:
                return nil
            case .stopping:
                pendingRestart = true
                return nil
            case .stopped:
                tapState = .starting
                pendingRestart = false
                let exitSem = DispatchSemaphore(value: 0)
                tapExitSemaphore = exitSem
                let thread = Thread { [weak self] in
                    self?.runEventTapLoop(exitSemaphore: exitSem)
                }
                thread.name = "dev.aleramos.vorssaint-utils-intel.tactile-tap"
                thread.qualityOfService = .userInteractive
                tapThread = thread
                return thread
            }
        }
        threadToStart?.start()
    }

    private func runEventTapLoop(exitSemaphore: DispatchSemaphore) {
        let canCreate: Bool = tapLock.withLock {
            !suspended && tapState == .starting
        }
        guard canCreate else {
            finishTapThreadCleanup(exitSemaphore: exitSemaphore)
            return
        }

        let mask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)
            | (1 << CGEventType.leftMouseDown.rawValue)
            | (1 << CGEventType.leftMouseUp.rawValue)
            | (1 << CGEventType.rightMouseDown.rawValue)
            | (1 << CGEventType.rightMouseUp.rawValue)
            | (1 << CGEventType.otherMouseDown.rawValue)
            | (1 << CGEventType.otherMouseUp.rawValue)

        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: Self.tapCallback,
            userInfo: refcon
        ) else {
            Self.log.error("Failed to create passive Tactile Audio event tap (check Accessibility permission)")
            finishTapThreadCleanup(exitSemaphore: exitSemaphore)
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        let runLoop = CFRunLoopGetCurrent()
        let shouldEnterLoop: Bool = tapLock.withLock {
            guard !suspended, tapState == .starting else {
                return false
            }
            eventTap = tap
            tapSource = source
            tapRunLoop = runLoop
            tapState = .running
            lastModifierFlags = 0
            return true
        }
        guard shouldEnterLoop else {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            finishTapThreadCleanup(exitSemaphore: exitSemaphore)
            return
        }

        if let source {
            CFRunLoopAddSource(runLoop, source, .commonModes)
        }
        CGEvent.tapEnable(tap: tap, enable: true)
        DispatchQueue.main.async { self.isRunning = true }

        CFRunLoopRun()

        finishTapThreadCleanup(exitSemaphore: exitSemaphore)
    }

    private func finishTapThreadCleanup(exitSemaphore: DispatchSemaphore) {
        let shouldRestart: Bool = tapLock.withLock {
            if let src = tapSource, let rl = tapRunLoop {
                CFRunLoopRemoveSource(rl, src, .commonModes)
            }
            if let port = eventTap {
                CGEvent.tapEnable(tap: port, enable: false)
                CFMachPortInvalidate(port)
            }
            eventTap = nil
            tapSource = nil
            tapRunLoop = nil
            tapThread = nil
            tapExitSemaphore = nil
            tapState = .stopped
            lastModifierFlags = 0
            let restart = pendingRestart && !suspended
            pendingRestart = false
            return restart
        }
        exitSemaphore.signal()
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isRunning = false
            if shouldRestart {
                self.syncWithPreferences()
            }
        }
    }

    private func stopEventTap() {
        let runLoopToStop: CFRunLoop? = tapLock.withLock {
            pendingRestart = false
            switch tapState {
            case .stopped:
                return nil
            case .starting:
                tapState = .stopping
                return nil
            case .running, .stopping:
                tapState = .stopping
                if let port = eventTap {
                    CGEvent.tapEnable(tap: port, enable: false)
                }
                return tapRunLoop
            }
        }
        if let rl = runLoopToStop {
            CFRunLoopStop(rl)
        }
    }

    private static let tapCallback: CGEventTapCallBack = { _, type, event, userInfo in
        guard let userInfo else { return Unmanaged.passUnretained(event) }
        let service = Unmanaged<TactileAudioService>.fromOpaque(userInfo).takeUnretainedValue()
        service.handleEvent(type: type, event: event)
        return Unmanaged.passUnretained(event)
    }

    private func handleEvent(type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            tapLock.withLock {
                if let port = eventTap,
                   tapState == .running,
                   !suspended,
                   AXIsProcessTrusted(),
                   SessionActivity.shared.isActive {
                    lastModifierFlags = 0
                    CGEvent.tapEnable(tap: port, enable: true)
                }
            }
            return
        }

        let cfg = configLock.withLock { config }
        let secureActive = IsSecureEventInputEnabled()

        // Password fields: immediately hide HUD only if currently visible.
        if secureActive && cfg.hudEnabled && KeystrokeHUDController.shared.isVisible {
            KeystrokeHUDController.shared.hideImmediately()
        }

        // Keystroke HUD (keyDown only, never during password input)
        if type == .keyDown, cfg.hudEnabled, !secureActive {
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            if !isRepeat {
                let code = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
                let flags = event.flags
                if let badge = TactileAudioSupport.formatHUDBadge(
                    keyCode: code,
                    command: flags.contains(.maskCommand),
                    option: flags.contains(.maskAlternate),
                    control: flags.contains(.maskControl),
                    shift: flags.contains(.maskShift),
                    shortcutsOnly: cfg.hudShortcutsOnly
                ) {
                    KeystrokeHUDController.shared.showBadge(badge.text, position: cfg.hudPosition)
                }
            }
        }

        // Track modifier flags even while muted so transitions stay synchronized.
        var modifierTransition: (code: UInt16, phase: TactileAudioSupport.KeyPhase)?
        if type == .flagsChanged {
            let code = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
            let newFlags = event.flags.rawValue
            let prevFlags = lastModifierFlags
            lastModifierFlags = newFlags
            if let phase = TactileAudioSupport.modifierPhase(
                keyCode: code,
                flagsRawValue: newFlags,
                previousFlagsRawValue: prevFlags
            ) {
                modifierTransition = (code, phase)
            }
        }

        // Tactile audio evaluation
        let gainState = TactileAudioSupport.evaluateAutoMute(
            enabled: cfg.enabled,
            autoMuteOnMic: cfg.autoMuteMic,
            microphoneInUse: cfg.microphoneInUse,
            musicMode: cfg.musicMode,
            musicPlaying: cfg.musicPlaying,
            frontmostBundleID: cfg.frontmostBundleID,
            mutedAppBundleIDs: cfg.mutedApps,
            pauseInPasswords: cfg.pauseInPasswords,
            secureInputActive: secureActive
        )
        let contextGain = gainState.multiplier
        guard contextGain > 0.001 else { return }

        switch type {
        case .keyDown, .keyUp:
            if type == .keyDown && event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
                return
            }
            let phase: TactileAudioSupport.KeyPhase = (type == .keyDown) ? .down : .up
            if phase == .up && !cfg.upstrokeEnabled { return }
            let code = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
            let group = TactileAudioSupport.KeyGroup.classify(keyCode: code)
            let specialScale = group.isSpecialKey ? cfg.specialKeysGain : 1.0
            let phaseScale = (phase == .up) ? cfg.upstrokeGain : 1.0
            let volume = cfg.keyboardVolume * specialScale * phaseScale * contextGain
            let pan = TactileAudioSupport.horizontalPan(forKeyCode: code)
            mixer.trigger(
                keyCode: code,
                group: group,
                phase: phase,
                volume: volume,
                pan: pan,
                spatialWidth: cfg.spatialWidth,
                pitchJitter: cfg.pitchVariation
            )

        case .flagsChanged:
            guard let transition = modifierTransition else { return }
            if transition.phase == .up && !cfg.upstrokeEnabled { return }
            let phaseScale = (transition.phase == .up) ? cfg.upstrokeGain : 1.0
            let volume = cfg.keyboardVolume * cfg.specialKeysGain * phaseScale * contextGain
            let pan = TactileAudioSupport.horizontalPan(forKeyCode: transition.code)
            mixer.trigger(
                keyCode: transition.code,
                group: .modifier,
                phase: transition.phase,
                volume: volume,
                pan: pan,
                spatialWidth: cfg.spatialWidth,
                pitchJitter: cfg.pitchVariation
            )

        case .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp:
            guard cfg.mouseEnabled else { return }
            let phase: TactileAudioSupport.KeyPhase =
                (type == .leftMouseDown || type == .rightMouseDown || type == .otherMouseDown) ? .down : .up
            if phase == .up && !cfg.upstrokeEnabled { return }
            let group: TactileAudioSupport.KeyGroup
            switch type {
            case .leftMouseDown, .leftMouseUp: group = .mouseLeft
            case .rightMouseDown, .rightMouseUp: group = .mouseRight
            default: group = .mouseMiddle
            }
            let phaseScale = (phase == .up) ? (cfg.upstrokeGain * 0.75) : 1.0
            let volume = cfg.mouseVolume * phaseScale * contextGain
            let loc = event.location
            let pan = TactileAudioSupport.mouseHorizontalPan(
                cursorX: Double(loc.x),
                cursorY: Double(loc.y),
                screens: cfg.screens
            )
            mixer.trigger(
                keyCode: nil,
                group: group,
                phase: phase,
                volume: volume,
                pan: pan,
                spatialWidth: cfg.spatialWidth,
                pitchJitter: cfg.pitchVariation
            )

        default:
            break
        }
    }
}
