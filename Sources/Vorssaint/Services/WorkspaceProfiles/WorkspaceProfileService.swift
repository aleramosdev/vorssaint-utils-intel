// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreAudio
import Foundation

/// Captures and applies Unified Workspace Profiles across Display Studio,
/// Audio Output, Tactile Audio, Keep Awake and Menu Bar Organizer.
@MainActor
final class WorkspaceProfileService: ObservableObject {
    static let shared = WorkspaceProfileService()

    @Published private(set) var profiles: [WorkspaceProfileSupport.WorkspaceProfile] = []
    @Published private(set) var activeProfileID: UUID?

    private var started = false

    private init() {
        load()
    }

    var activeProfile: WorkspaceProfileSupport.WorkspaceProfile? {
        guard let activeProfileID else { return nil }
        return profiles.first(where: { $0.id == activeProfileID })
    }

    func start() {
        guard !started else { return }
        started = true
        WidgetSnapshotPublisher.shared.onCycleWorkspaceProfile = { [weak self] in
            if Thread.isMainThread {
                MainActor.assumeIsolated { self?.cycleNextProfile() }
            } else {
                DispatchQueue.main.async { self?.cycleNextProfile() }
            }
        }
        WidgetSnapshotPublisher.shared.activeWorkspaceProfileNameProvider = { [weak self] in
            let read: @MainActor () -> (String?, Int) = {
                guard let self else { return (nil, 0) }
                return (self.activeProfile?.name, self.profiles.count)
            }
            if Thread.isMainThread {
                return MainActor.assumeIsolated(read)
            } else {
                return DispatchQueue.main.sync { MainActor.assumeIsolated(read) }
            }
        }
    }

    @discardableResult
    func captureCurrentAsProfile(name: String, symbolName: String = "square.stack.3d.up.fill") -> WorkspaceProfileSupport.WorkspaceProfile? {
        let fallback = "Workspace \(profiles.count + 1)"
        let cleanName = WorkspaceProfileSupport.sanitizedName(name, fallback: fallback)
        let cleanSymbol = WorkspaceProfileSupport.sanitizedSymbol(symbolName)

        let displayService = DisplayStudioService.shared
        let matchedDisplayProfile = displayService.lastAppliedProfileName.flatMap { activeName in
            displayService.profiles.first(where: { $0.name == activeName })
        }

        let mixer = AppVolumeMixer.shared
        let currentAudioUID: String?
        let currentAudioName: String?
        if let mixerUID = mixer.currentOutputDeviceUID, !mixerUID.isEmpty {
            currentAudioUID = mixerUID
            currentAudioName = mixer.outputDevices.first(where: { $0.uid == mixerUID })?.name
                ?? Self.deviceNameDirect(forUID: mixerUID)
        } else if let direct = Self.currentDefaultOutputDeviceDirect() {
            currentAudioUID = direct.uid
            currentAudioName = direct.name
        } else {
            currentAudioUID = nil
            currentAudioName = nil
        }

        let tactileEnabled = UserDefaults.standard.bool(forKey: DefaultsKey.tactileAudioEnabled)
        let tactileProfileID = UserDefaults.standard.string(forKey: DefaultsKey.tactileAudioProfileID)
        let keepAwake = KeepAwakeManager.shared.isActive
        let menuBarCollapsed: Bool? = MenuBarOrganizerService.shared.isActive
            ? MenuBarOrganizerService.shared.isCollapsed
            : nil

        let candidate = WorkspaceProfileSupport.WorkspaceProfile(
            name: cleanName,
            symbolName: cleanSymbol,
            displayProfileID: matchedDisplayProfile?.id,
            displayProfileName: matchedDisplayProfile?.name,
            audioOutputUID: currentAudioUID,
            audioOutputName: currentAudioName,
            tactileAudioEnabled: AppFeature.tactileAudio.isAvailable ? tactileEnabled : nil,
            tactileAudioProfileID: AppFeature.tactileAudio.isAvailable ? tactileProfileID : nil,
            keepAwakeActive: AppFeature.keepAwake.isAvailable ? keepAwake : nil,
            menuBarCollapsed: menuBarCollapsed
        )

        let result = WorkspaceProfileSupport.upsert(candidate, into: profiles, currentActiveID: activeProfileID)
        guard !result.reachedLimit, let saved = result.savedProfile else {
            return nil
        }
        profiles = result.profiles
        activeProfileID = result.activeProfileID
        persist()
        WidgetSnapshotPublisher.shared.refreshQuickControls()
        return saved
    }

    func apply(_ profile: WorkspaceProfileSupport.WorkspaceProfile) {
        if AppFeature.displayStudio.isAvailable,
           let displayID = profile.displayProfileID,
           let displayProfile = DisplayStudioService.shared.profiles.first(where: { $0.id == displayID }) {
            DisplayStudioService.shared.applyProfile(displayProfile)
        }

        if let audioUID = profile.audioOutputUID, !audioUID.isEmpty {
            let mixer = AppVolumeMixer.shared
            if mixer.outputDevices.contains(where: { $0.uid == audioUID && $0.canBeDefaultOutput }) {
                _ = mixer.setUniversalOutputDeviceUID(audioUID)
            } else if mixer.outputDevices.isEmpty {
                // Direct Core Audio HAL fallback when AppVolumeMixer is inactive.
                _ = Self.setDefaultOutputDeviceDirect(uid: audioUID)
            }
            // When mixer.outputDevices is populated and does not contain audioUID,
            // the device is disconnected: skip silently to avoid polluting
            // AppVolumeMixer.shared.outputSwitchError.
        }

        if AppFeature.tactileAudio.isAvailable {
            if let soundID = profile.tactileAudioProfileID, !soundID.isEmpty {
                TactileAudioService.shared.selectProfile(soundID)
            }
            if let tactileOn = profile.tactileAudioEnabled {
                UserDefaults.standard.set(tactileOn, forKey: DefaultsKey.tactileAudioEnabled)
                TactileAudioService.shared.syncWithPreferences()
            }
        }

        if AppFeature.keepAwake.isAvailable, let keepAwake = profile.keepAwakeActive {
            if keepAwake != KeepAwakeManager.shared.isActive {
                KeepAwakeManager.shared.toggle()
            }
        }

        if let collapsed = profile.menuBarCollapsed, MenuBarOrganizerService.shared.isActive {
            MenuBarOrganizerService.shared.setCollapsed(collapsed)
        }

        activeProfileID = profile.id
        persist()
        QuickToolHUD.show(icon: profile.symbolName, message: profile.name)
        WidgetSnapshotPublisher.shared.refreshQuickControls()
    }

    func cycleNextProfile() {
        guard let next = WorkspaceProfileSupport.nextProfile(after: activeProfileID, in: profiles) else {
            return
        }
        apply(next)
    }

    func delete(id: UUID) {
        profiles.removeAll { $0.id == id }
        if activeProfileID == id {
            activeProfileID = nil
        }
        persist()
        WidgetSnapshotPublisher.shared.refreshQuickControls()
    }

    private func load() {
        let defaults = UserDefaults.standard
        profiles = WorkspaceProfileSupport.decode(defaults.data(forKey: DefaultsKey.workspaceProfiles))
        if let rawID = defaults.string(forKey: DefaultsKey.workspaceActiveProfileID),
           let uuid = UUID(uuidString: rawID),
           profiles.contains(where: { $0.id == uuid }) {
            activeProfileID = uuid
        } else {
            activeProfileID = nil
        }
    }

    private func persist() {
        let defaults = UserDefaults.standard
        if let encoded = WorkspaceProfileSupport.encode(profiles) {
            defaults.set(encoded, forKey: DefaultsKey.workspaceProfiles)
        }
        if let activeProfileID {
            defaults.set(activeProfileID.uuidString, forKey: DefaultsKey.workspaceActiveProfileID)
        } else {
            defaults.removeObject(forKey: DefaultsKey.workspaceActiveProfileID)
        }
    }

    // MARK: - Direct Core Audio HAL Fallback

    private static func readStringProperty(_ deviceID: AudioObjectID,
                                           selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &value)
        guard status == noErr, let str = value?.takeRetainedValue() as String? else {
            return nil
        }
        return str
    }

    private static func hasOutputStreams(_ deviceID: AudioObjectID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr && size > 0
    }

    private static func allAudioDevices() -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr,
              size > 0 else {
            return []
        }
        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        var devices = [AudioObjectID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &devices) == noErr else {
            return []
        }
        return devices
    }

    private static func currentDefaultOutputDeviceDirect() -> (uid: String, name: String)? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var deviceID = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID) == noErr,
              deviceID != AudioObjectID(kAudioObjectUnknown),
              let uid = readStringProperty(deviceID, selector: kAudioDevicePropertyDeviceUID),
              !uid.isEmpty else {
            return nil
        }
        let name = readStringProperty(deviceID, selector: kAudioObjectPropertyName) ?? uid
        return (uid, name)
    }

    private static func deviceNameDirect(forUID uid: String) -> String? {
        for deviceID in allAudioDevices() {
            if readStringProperty(deviceID, selector: kAudioDevicePropertyDeviceUID) == uid {
                return readStringProperty(deviceID, selector: kAudioObjectPropertyName)
            }
        }
        return nil
    }

    private static func setDefaultOutputDeviceDirect(uid: String) -> Bool {
        guard let targetID = allAudioDevices().first(where: {
            hasOutputStreams($0)
                && readStringProperty($0, selector: kAudioDevicePropertyDeviceUID) == uid
        }) else {
            return false
        }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var mutableID = targetID
        let status = AudioObjectSetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            UInt32(MemoryLayout<AudioObjectID>.size),
            &mutableID
        )
        return status == noErr
    }
}
