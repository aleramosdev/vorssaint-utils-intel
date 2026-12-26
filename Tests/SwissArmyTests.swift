// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

enum SwissArmyTests {
    static func run(_ suite: TestSuite) {
        // 1. Smart Automations matching & JSON persistence
        let r1 = SwissArmySupport.AutomationRule(
            name: "Office Wi-Fi -> Dark Mode",
            trigger: .wifiConnected(ssid: "Office-5G"),
            action: .setDarkMode(enabled: true)
        )
        let r2 = SwissArmySupport.AutomationRule(
            name: "Disabled Display Rule",
            isEnabled: false,
            trigger: .externalDisplayConnected,
            action: .setKeepAwake(enabled: true)
        )
        let r3 = SwissArmySupport.AutomationRule(
            name: "Xcode Launch -> Max Render",
            trigger: .appLaunched(bundleID: "com.apple.dt.Xcode"),
            action: .setThermalPreset(preset: "maxRender")
        )
        let rules = [r1, r2, r3]
        suite.expect(SwissArmySupport.matchingRules(rules, for: .wifiConnected(ssid: "office-5g")).map(\.id) == [r1.id],
                     "matchingRules matches Wi-Fi SSID case-insensitively")
        suite.expect(SwissArmySupport.matchingRules(rules, for: .externalDisplayConnected).isEmpty,
                     "matchingRules ignores disabled rules")
        suite.expect(SwissArmySupport.matchingRules(rules, for: .appLaunched(bundleID: "com.apple.dt.xcode")).map(\.id) == [r3.id],
                     "matchingRules matches app launch bundle ID")
        let roundtripped = SwissArmySupport.decodeRules(from: SwissArmySupport.encodeRules(rules))
        suite.expect(roundtripped == rules, "AutomationRule JSON encode/decode roundtrip is exact")

        // 2. Startup Items plist parser & safety guards
        let home = "/Users/tester"
        suite.expect(SwissArmySupport.isManagedStartupPlistPath("/Users/tester/Library/LaunchAgents/com.vendor.helper.plist", homeDirectory: home)
                     && SwissArmySupport.isManagedStartupPlistPath("/Library/LaunchDaemons/org.vendor.daemon.plist", homeDirectory: home)
                     && !SwissArmySupport.isManagedStartupPlistPath("/System/Library/LaunchDaemons/com.apple.foo.plist", homeDirectory: home)
                     && !SwissArmySupport.isManagedStartupPlistPath("/Users/tester/Library/LaunchAgents/../evil.plist", homeDirectory: home),
                     "isManagedStartupPlistPath allows third-party LaunchAgents/Daemons and blocks /System and path traversal")

        suite.expect(SwissArmySupport.isSafeLaunchLabel("com.vendor.updater")
                     && !SwissArmySupport.isSafeLaunchLabel("com.apple.Spotlight")
                     && !SwissArmySupport.isSafeLaunchLabel("com.bad;rm -rf /"),
                     "isSafeLaunchLabel blocks com.apple.* and shell metacharacters")

        let plistDict: [String: Any] = [
            "Label": "com.example.sync",
            "ProgramArguments": ["/usr/local/bin/syncd", "--daemon"],
            "RunAtLoad": true,
            "KeepAlive": false,
        ]
        let parsedItem = SwissArmySupport.parseLaunchPlist(
            plistDict,
            path: "/Users/tester/Library/LaunchAgents/com.example.sync.plist",
            scope: .userAgent,
            disabledOverrides: ["com.example.sync"]
        )
        suite.expect(parsedItem != nil
                     && parsedItem?.label == "com.example.sync"
                     && parsedItem?.program == "/usr/local/bin/syncd"
                     && parsedItem?.runAtLoad == true
                     && parsedItem?.isDisabled == true
                     && parsedItem?.isAppleSystem == false,
                     "parseLaunchPlist extracts label, program, RunAtLoad and disabled override")

        // 3. Offline Dev Toolbox & Command Bar evaluator
        let uuid = SwissArmySupport.generateUUID()
        suite.expect(uuid.count == 36 && UUID(uuidString: uuid) != nil, "generateUUID produces valid RFC 4122 UUID")
        let ulid = SwissArmySupport.generateULID(date: Date(timeIntervalSince1970: 1_700_000_000))
        suite.expect(ulid.count == 26, "generateULID produces 26-char Crockford Base32 ULID")
        let pw = SwissArmySupport.generatePassword(length: 24)
        suite.expect(pw.count == 24, "generatePassword respects requested length")

        suite.expect(SwissArmySupport.encodeBase64("Vorssaint") == "Vm9yc3NhaW50"
                     && SwissArmySupport.decodeBase64("Vm9yc3NhaW50") == "Vorssaint",
                     "Base64 encode/decode roundtrip matches")
        suite.expect(SwissArmySupport.sha256Hex("hello") == "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824",
                     "sha256Hex matches canonical SHA-256 test vector")

        let sampleJWT = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0NTY3ODkwIiwibmFtZSI6IlZvcnNzYWludCIsImV4cCI6MTYwMDAwMDAwMH0.sig"
        let decodedJWT = SwissArmySupport.decodeJWT(sampleJWT, now: Date(timeIntervalSince1970: 1_700_000_000))
        suite.expect(decodedJWT != nil
                     && decodedJWT?.payloadPretty.contains("Vorssaint") == true
                     && decodedJWT?.isExpired == true,
                     "decodeJWT decodes header/payload offline and detects expiration")

        let tsConv = SwissArmySupport.convertUnixTimestamp("1700000000000")
        suite.expect(tsConv?.unixSeconds == 1_700_000_000 && tsConv?.isoUTC == "2023-11-14T22:13:20Z",
                     "convertUnixTimestamp handles millisecond epochs cleanly")
        suite.expect(SwissArmySupport.formatJSON("{\"b\":2,\"a\":1}")?.contains("\"a\" : 1") == true
                     && SwissArmySupport.minifyJSON("{ \"a\": 1, \"b\": 2 }") == "{\"a\":1,\"b\":2}",
                     "formatJSON and minifyJSON validate and format JSON")

        suite.expect(SwissArmySupport.evaluateDevToolboxQuery("uuid")?.detail == "UUID v4"
                     && SwissArmySupport.evaluateDevToolboxQuery("sha256 hello")?.copyValue == "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824"
                     && SwissArmySupport.evaluateDevToolboxQuery("b64d Vm9yc3NhaW50")?.copyValue == "Vorssaint"
                     && SwissArmySupport.evaluateDevToolboxQuery("normal search query") == nil,
                     "evaluateDevToolboxQuery answers dev prefixes and ignores ordinary searches")

        // 4. `/etc/hosts` Profile Switcher
        let baseHosts = "127.0.0.1 localhost\n::1 localhost\n"
        let staging = SwissArmySupport.HostsProfile(name: "Staging", entries: "10.0.0.5 api.staging.local")
        suite.expect(SwissArmySupport.isSafeHostsEntries(staging.entries)
                     && !SwissArmySupport.isSafeHostsEntries("127.0.0.1 evil; rm -rf /"),
                     "isSafeHostsEntries validates host entries and blocks injection")
        let withStaging = SwissArmySupport.applyHostsProfileBlock(currentHosts: baseHosts, profile: staging)
        suite.expect(withStaging.contains("127.0.0.1 localhost")
                     && withStaging.contains("10.0.0.5 api.staging.local")
                     && SwissArmySupport.activeHostsProfileName(in: withStaging) == "Staging",
                     "applyHostsProfileBlock injects delimited block without touching system lines")
        let resetHosts = SwissArmySupport.applyHostsProfileBlock(currentHosts: withStaging, profile: nil)
        suite.expect(resetHosts == baseHosts && SwissArmySupport.activeHostsProfileName(in: resetHosts) == nil,
                     "applyHostsProfileBlock(nil) cleanly restores original hosts file")

        // 5. Wake-on-LAN MAC parser & 102-byte Magic Packet
        suite.expect(SwissArmySupport.parseMACAddress("AA:BB:CC:DD:EE:FF") == [0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF]
                     && SwissArmySupport.parseMACAddress("aa-bb-cc-dd-ee-ff") == [0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF]
                     && SwissArmySupport.parseMACAddress("invalid") == nil,
                     "parseMACAddress supports colon and dash formats and rejects invalid input")
        let magic = SwissArmySupport.buildMagicPacket(macAddress: "00:11:22:33:44:55")
        suite.expect(magic?.count == 102
                     && magic?.prefix(6) == Data(repeating: 0xFF, count: 6)
                     && magic?.suffix(6) == Data([0x00, 0x11, 0x22, 0x33, 0x44, 0x55]),
                     "buildMagicPacket produces exact 102-byte Wake-on-LAN datagram")

        // 6. Screen Ruler geometry & Shift axis snap
        let meas = SwissArmySupport.measure(from: CGPoint(x: 10, y: 20), to: CGPoint(x: 110, y: 20), scaleFactor: 2.0)
        suite.expect(abs(meas.dxPt - 100) < 0.01 && abs(meas.dxPx - 200) < 0.01 && abs(meas.distancePt - 100) < 0.01,
                     "Screen Ruler computes exact pt and Retina px dimensions")
        let snapped = SwissArmySupport.snappedPoint(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 100, y: 5), snapAxes: true)
        suite.expect(abs(snapped.y) < 0.01 && snapped.x > 99,
                     "Screen Ruler Shift axis snap locks nearly horizontal vector to 0 degrees")

        // 7. Localization completeness across all 15 languages
        for lang in AppLanguage.allCases {
            let str = FeatureStrings.swissArmy(lang)
            suite.expect(!str.tabSwissArmy.isEmpty
                         && !str.automationsSection.isEmpty
                         && !str.devToolboxSection.isEmpty
                         && !str.wolSection.isEmpty
                         && !str.startupSection.isEmpty,
                         "SwissArmyStrings complete in \(lang.rawValue)")
        }
    }
}
