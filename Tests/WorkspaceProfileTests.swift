// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum WorkspaceProfileTests {
    static func run(_ suite: TestSuite) {
        // 1. Name & symbol sanitization
        suite.expect(WorkspaceProfileSupport.sanitizedName("  Coding Desk  ") == "Coding Desk",
                     "workspace profile name trims surrounding whitespace")
        suite.expect(WorkspaceProfileSupport.sanitizedName("   ", fallback: "Studio") == "Studio",
                     "blank workspace profile name falls back cleanly")
        suite.expect(WorkspaceProfileSupport.sanitizedName(String(repeating: "A", count: 80)).count == 48,
                     "overly long workspace profile name is capped to 48 characters")
        suite.expect(WorkspaceProfileSupport.sanitizedSymbol("headphones") == "headphones",
                     "known preset symbol is preserved")
        suite.expect(WorkspaceProfileSupport.sanitizedSymbol("invalid.symbol.name") == WorkspaceProfileSupport.presetSymbols[0],
                     "unknown workspace symbol falls back to default preset")

        // 2. JSON round-trip & bounded storage
        let displayID = UUID()
        let p1 = WorkspaceProfileSupport.WorkspaceProfile(
            name: "Coding",
            symbolName: "laptopcomputer",
            displayProfileID: displayID,
            displayProfileName: "Dual 4K",
            audioOutputUID: "AppleHDAEngineOutput:1B,0,1,1:0",
            audioOutputName: "Studio Headphones",
            tactileAudioEnabled: true,
            tactileAudioProfileID: "holy-panda",
            keepAwakeActive: true,
            menuBarCollapsed: true
        )
        let p2 = WorkspaceProfileSupport.WorkspaceProfile(
            name: "Presentation",
            symbolName: "desktopcomputer",
            tactileAudioEnabled: false,
            keepAwakeActive: true,
            menuBarCollapsed: false
        )
        let encoded = WorkspaceProfileSupport.encode([p1, p2])
        let decoded = WorkspaceProfileSupport.decode(encoded)
        suite.expect(decoded == [p1, p2],
                     "workspace profiles round-trip losslessly through JSON")
        suite.expect(WorkspaceProfileSupport.decode(Data("not-json".utf8)).isEmpty,
                     "corrupt workspace profile JSON decodes safely to empty array")

        // 3. Profile cycling wraps around and handles missing active IDs
        suite.expect(WorkspaceProfileSupport.nextProfile(after: nil, in: []) == nil,
                     "cycling an empty profile list returns nil")
        suite.expect(WorkspaceProfileSupport.nextProfile(after: nil, in: [p1, p2])?.id == p1.id,
                     "cycling with no active profile selects the first profile")
        suite.expect(WorkspaceProfileSupport.nextProfile(after: p1.id, in: [p1, p2])?.id == p2.id,
                     "cycling advances to the next profile")
        suite.expect(WorkspaceProfileSupport.nextProfile(after: p2.id, in: [p1, p2])?.id == p1.id,
                     "cycling wraps around from the last profile back to the first")
        suite.expect(WorkspaceProfileSupport.nextProfile(after: UUID(), in: [p1, p2])?.id == p1.id,
                     "cycling with a deleted active profile ID falls back to first profile")

        // 4. Summary tags
        let tags1 = WorkspaceProfileSupport.summaryTags(for: p1)
        suite.expect(tags1.contains("Dual 4K")
                && tags1.contains("Studio Headphones")
                && tags1.contains("holy-panda")
                && tags1.contains("Awake")
                && tags1.contains("Compact Bar"),
                     "summary tags capture display, audio, tactile sound, keep awake and menu bar state")
        let tags2 = WorkspaceProfileSupport.summaryTags(for: p2)
        suite.expect(tags2.contains("Silent") && tags2.contains("Awake") && !tags2.contains("Compact Bar"),
                     "summary tags reflect silent tactile audio and expanded menu bar")

        // 5. Overwrite ID preservation & maxProfiles limit invariants
        let overwriteCandidate = WorkspaceProfileSupport.WorkspaceProfile(
            name: "coding", // case-insensitive match for p1 ("Coding")
            symbolName: "headphones",
            tactileAudioEnabled: false,
            keepAwakeActive: false,
            menuBarCollapsed: false
        )
        let overwriteRes = WorkspaceProfileSupport.upsert(overwriteCandidate, into: [p1, p2], currentActiveID: p2.id)
        suite.expect(!overwriteRes.reachedLimit
                     && overwriteRes.profiles.count == 2
                     && overwriteRes.savedProfile?.id == p1.id
                     && overwriteRes.activeProfileID == p1.id
                     && overwriteRes.profiles[0].id == p1.id
                     && overwriteRes.profiles[0].symbolName == "headphones",
                     "overwriting a workspace profile by name preserves existing.id and updates fields")

        // Fill up to maxProfiles
        let fullList = (0..<WorkspaceProfileSupport.maxProfiles).map { idx in
            WorkspaceProfileSupport.WorkspaceProfile(name: "Profile \(idx)")
        }
        let existingActive = fullList[0].id
        let overflowCandidate = WorkspaceProfileSupport.WorkspaceProfile(name: "Profile Overflow")
        let overflowRes = WorkspaceProfileSupport.upsert(overflowCandidate, into: fullList, currentActiveID: existingActive)
        suite.expect(overflowRes.reachedLimit
                     && overflowRes.savedProfile == nil
                     && overflowRes.profiles.count == WorkspaceProfileSupport.maxProfiles
                     && overflowRes.activeProfileID == existingActive
                     && !overflowRes.profiles.contains(where: { $0.id == overflowCandidate.id }),
                     "adding past maxProfiles refuses cleanly without setting activeProfileID to a dropped UUID")

        // Overwriting an existing profile while at maxProfiles still succeeds and preserves id
        let overwriteAtMax = WorkspaceProfileSupport.WorkspaceProfile(name: "PROFILE 3", symbolName: "moon.stars.fill")
        let overwriteAtMaxRes = WorkspaceProfileSupport.upsert(overwriteAtMax, into: fullList, currentActiveID: existingActive)
        suite.expect(!overwriteAtMaxRes.reachedLimit
                     && overwriteAtMaxRes.profiles.count == WorkspaceProfileSupport.maxProfiles
                     && overwriteAtMaxRes.savedProfile?.id == fullList[3].id
                     && overwriteAtMaxRes.activeProfileID == fullList[3].id,
                     "overwriting an existing profile while at maxProfiles succeeds and preserves its ID")

        // 6. Human-readable symbol display names
        for symbol in WorkspaceProfileSupport.presetSymbols {
            let label = WorkspaceProfileSupport.symbolDisplayName(for: symbol)
            suite.expect(!label.isEmpty && !label.contains("."),
                         "preset symbol \(symbol) maps to human-readable label \(label)")
        }

        // 7. Localization coverage across all 15 languages
        for language in AppLanguage.allCases {
            let s = FeatureStrings.workspaceProfiles(language)
            suite.expect(!s.sectionTitle.isEmpty && !s.saveButton.isEmpty && !s.cycleCommandTitle.isEmpty,
                         "workspace profile strings are non-empty for \(language.rawValue)")
        }
    }
}
