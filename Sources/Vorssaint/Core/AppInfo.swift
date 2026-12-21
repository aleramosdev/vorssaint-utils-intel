// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Static identity of the app, shared by UI, notifications and tooling.
enum AppInfo {
    static let name = "Vorssaint Utils Intel"
    static let copyright = "© 2026 Vorssaint Utils Intel · Independent GPL-3.0 Universal fork"
    static let websiteURL = URL(string: "https://github.com/aleramosdev/vorssaint-utils-intel")!
    static let repositoryURL = URL(string: "https://github.com/aleramosdev/vorssaint-utils-intel")!
    static let upstreamURL = URL(string: "https://github.com/vorssaint/vorssaint-utils")!
    static let coffeeURL = URL(string: "https://github.com/aleramosdev/vorssaint-utils-intel")!
    static let discordURL = URL(string: "https://github.com/aleramosdev/vorssaint-utils-intel/discussions")!
    static let socialURL = URL(string: "https://github.com/aleramosdev")!

    /// The bundle version. The fallback only applies to the bare binary
    /// (e.g. `--selftest`), never the shipped app, which reads its Info.plist.
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    /// True for the local "Vorssaint Utils Intel (Developer)" build (bundle id ends in `.dev`).
    /// It is never published and never auto-updates; all work is tested here first.
    static var isDeveloperBuild: Bool {
        (Bundle.main.bundleIdentifier ?? "").hasSuffix(".dev")
    }

    /// True when the current version is a pre-release (e.g. 4.0.0-beta.1 or 4.0.0-rc.1).
    static var isBeta: Bool {
        if isDeveloperBuild && UserDefaults.standard.bool(forKey: DefaultsKey.simulateBetaUI) {
            return true
        }
        let v = version.lowercased()
        return v.contains("-beta") || v.contains("-rc") || v.contains("-alpha") || v.contains("-dev")
    }

    /// The git commit a Developer build was compiled from, e.g. "ed2ebba · 2026-06-15 21:30"
    /// (or with a "-dirty" suffix on the SHA for uncommitted changes). build.sh stamps
    /// this into the Developer bundle only, so you can confirm at a glance that the
    /// running dev app matches the source you are about to change. nil in the release app.
    static var buildCommit: String? {
        Bundle.main.object(forInfoDictionaryKey: "VorssaintIntelBuildCommit") as? String
    }
}
