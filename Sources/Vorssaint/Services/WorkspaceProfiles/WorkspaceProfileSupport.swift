// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Pure models and persistence helpers for Unified Workspace Profiles, which
/// capture and apply Display Studio, Audio Output, Tactile Audio, Keep Awake
/// and Menu Bar Organizer state in a single click or Command Bar action.
enum WorkspaceProfileSupport {
    struct WorkspaceProfile: Codable, Identifiable, Equatable, Sendable {
        let id: UUID
        var name: String
        var symbolName: String
        var displayProfileID: UUID?
        var displayProfileName: String?
        var audioOutputUID: String?
        var audioOutputName: String?
        var tactileAudioEnabled: Bool?
        var tactileAudioProfileID: String?
        var keepAwakeActive: Bool?
        var menuBarCollapsed: Bool?
        var savedAt: Date

        init(id: UUID = UUID(),
             name: String,
             symbolName: String = "square.stack.3d.up.fill",
             displayProfileID: UUID? = nil,
             displayProfileName: String? = nil,
             audioOutputUID: String? = nil,
             audioOutputName: String? = nil,
             tactileAudioEnabled: Bool? = nil,
             tactileAudioProfileID: String? = nil,
             keepAwakeActive: Bool? = nil,
             menuBarCollapsed: Bool? = nil,
             savedAt: Date = Date()) {
            self.id = id
            self.name = name
            self.symbolName = symbolName
            self.displayProfileID = displayProfileID
            self.displayProfileName = displayProfileName
            self.audioOutputUID = audioOutputUID
            self.audioOutputName = audioOutputName
            self.tactileAudioEnabled = tactileAudioEnabled
            self.tactileAudioProfileID = tactileAudioProfileID
            self.keepAwakeActive = keepAwakeActive
            self.menuBarCollapsed = menuBarCollapsed
            self.savedAt = savedAt
        }
    }

    static let presetSymbols: [String] = [
        "square.stack.3d.up.fill",
        "laptopcomputer",
        "desktopcomputer",
        "headphones",
        "sparkles",
        "gamecontroller.fill",
        "moon.stars.fill",
        "briefcase.fill",
    ]

    static let maxProfiles = 24

    static func sanitizedName(_ raw: String, fallback: String = "Workspace") -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return fallback }
        return String(trimmed.prefix(48))
    }

    static func sanitizedSymbol(_ raw: String) -> String {
        presetSymbols.contains(raw) ? raw : presetSymbols[0]
    }

    static func symbolDisplayName(for symbol: String) -> String {
        switch symbol {
        case "square.stack.3d.up.fill": return "Workspace"
        case "laptopcomputer": return "Laptop"
        case "desktopcomputer": return "Desktop"
        case "headphones": return "Audio"
        case "sparkles": return "Creative"
        case "gamecontroller.fill": return "Gaming"
        case "moon.stars.fill": return "Focus"
        case "briefcase.fill": return "Work"
        default: return "Workspace"
        }
    }

    struct UpsertResult: Equatable, Sendable {
        let profiles: [WorkspaceProfile]
        let savedProfile: WorkspaceProfile?
        let activeProfileID: UUID?
        let reachedLimit: Bool
    }

    /// Inserts a new workspace profile or overwrites an existing one matching by
    /// case-insensitive name.
    /// - Overwriting preserves the existing profile's `id`.
    /// - Adding a brand-new profile when already at `maxProfiles` leaves the list
    ///   and `activeProfileID` unchanged rather than assigning a dropped UUID.
    static func upsert(_ incoming: WorkspaceProfile,
                       into existing: [WorkspaceProfile],
                       currentActiveID: UUID?) -> UpsertResult {
        var updated = Array(existing.prefix(maxProfiles))
        if let idx = updated.firstIndex(where: { $0.name.caseInsensitiveCompare(incoming.name) == .orderedSame }) {
            let preservedID = updated[idx].id
            let merged = WorkspaceProfile(
                id: preservedID,
                name: incoming.name,
                symbolName: incoming.symbolName,
                displayProfileID: incoming.displayProfileID,
                displayProfileName: incoming.displayProfileName,
                audioOutputUID: incoming.audioOutputUID,
                audioOutputName: incoming.audioOutputName,
                tactileAudioEnabled: incoming.tactileAudioEnabled,
                tactileAudioProfileID: incoming.tactileAudioProfileID,
                keepAwakeActive: incoming.keepAwakeActive,
                menuBarCollapsed: incoming.menuBarCollapsed,
                savedAt: incoming.savedAt
            )
            updated[idx] = merged
            return UpsertResult(
                profiles: updated,
                savedProfile: merged,
                activeProfileID: preservedID,
                reachedLimit: false
            )
        }
        guard updated.count < maxProfiles else {
            return UpsertResult(
                profiles: updated,
                savedProfile: nil,
                activeProfileID: currentActiveID,
                reachedLimit: true
            )
        }
        updated.append(incoming)
        return UpsertResult(
            profiles: updated,
            savedProfile: incoming,
            activeProfileID: incoming.id,
            reachedLimit: false
        )
    }

    static func encode(_ profiles: [WorkspaceProfile]) -> Data? {
        let bounded = Array(profiles.prefix(maxProfiles))
        return try? JSONEncoder().encode(bounded)
    }

    static func decode(_ data: Data?) -> [WorkspaceProfile] {
        guard let data,
              let decoded = try? JSONDecoder().decode([WorkspaceProfile].self, from: data) else {
            return []
        }
        return Array(decoded.prefix(maxProfiles))
    }

    static func nextProfile(after activeID: UUID?, in profiles: [WorkspaceProfile]) -> WorkspaceProfile? {
        guard !profiles.isEmpty else { return nil }
        guard let activeID,
              let idx = profiles.firstIndex(where: { $0.id == activeID }) else {
            return profiles[0]
        }
        return profiles[(idx + 1) % profiles.count]
    }

    static func summaryTags(for profile: WorkspaceProfile) -> [String] {
        var tags: [String] = []
        if let display = profile.displayProfileName, !display.isEmpty {
            tags.append(display)
        }
        if let audio = profile.audioOutputName, !audio.isEmpty {
            tags.append(audio)
        }
        if let tactile = profile.tactileAudioEnabled {
            if tactile, let soundID = profile.tactileAudioProfileID, !soundID.isEmpty {
                tags.append(soundID)
            } else if !tactile {
                tags.append("Silent")
            }
        }
        if profile.keepAwakeActive == true {
            tags.append("Awake")
        }
        if profile.menuBarCollapsed == true {
            tags.append("Compact Bar")
        }
        return tags
    }
}
