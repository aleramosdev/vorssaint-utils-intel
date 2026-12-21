// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Carbon.HIToolbox
import Foundation

enum TactileAudioTests {
    static func run(_ suite: TestSuite) {
        // MARK: - All 14 Built-In Studio Switch Profiles & Row Mapping

        suite.expect(TactileAudioSupport.BuiltInProfile.allCases.count == 14,
                     "all 14 studio-recorded mechanical and vintage switch profiles are defined")
        suite.expect(TactileAudioSupport.BuiltInProfile.resolved("linearDeep") == .alpaca
                && TactileAudioSupport.BuiltInProfile.resolved("retroTypewriter") == .vintageTypewriter
                && TactileAudioSupport.BuiltInProfile.resolved("clickyClassic") == .mxBlue,
                     "legacy profile IDs migrate cleanly to studio-recorded profiles")
        suite.expect(TactileAudioSupport.physicalRow(forKeyCode: UInt16(kVK_ANSI_1)) == 0
                && TactileAudioSupport.physicalRow(forKeyCode: UInt16(kVK_ANSI_Q)) == 1
                && TactileAudioSupport.physicalRow(forKeyCode: UInt16(kVK_ANSI_A)) == 2
                && TactileAudioSupport.physicalRow(forKeyCode: UInt16(kVK_ANSI_Z)) == 3
                && TactileAudioSupport.physicalRow(forKeyCode: UInt16(kVK_Space)) == 4,
                     "physical keycodes map accurately to keyboard rows R0..R4")

        // Zero-lag MP3 silence trimming, peak normalization and typewriter bell layering
        let padded: [Float] = Array(repeating: 0.0, count: 1400) + [0.02, 0.25, -0.18, 0.05]
        let trimmed = TactileAudioSupport.trimLeadingSilence(padded, threshold: 0.004, preRollFrames: 32)
        suite.expect(trimmed.count == 36 && trimmed.first == 0,
                     "leading MP3 encoder silence is stripped with smooth anti-click ramp")
        let normalized = TactileAudioSupport.normalizePeak([0.1, -0.2, 0.05], targetPeak: 0.80)
        let normPeak = normalized.reduce(Float(0)) { max($0, abs($1)) }
        suite.expect(abs(normPeak - 0.80) < 0.02,
                     "peak normalization lifts quiet switch recordings to studio ceiling")
        // Unconditional non-finite scrubbing even when peak is silent or already near target
        let scrubbedQuiet = TactileAudioSupport.normalizePeak([0.0, .nan, .infinity, -.infinity], targetPeak: 0.86)
        suite.expect(scrubbedQuiet.allSatisfy { $0.isFinite && $0 == 0 },
                     "normalizePeak unconditionally scrubs non-finite samples even on silent buffers")
        let scrubbedNearTarget = TactileAudioSupport.normalizePeak([0.86, .nan, -0.5, .infinity], targetPeak: 0.86)
        suite.expect(scrubbedNearTarget.allSatisfy(\.isFinite) && scrubbedNearTarget[1] == 0 && scrubbedNearTarget[3] == 0,
                     "normalizePeak unconditionally scrubs non-finite samples even when scale is near 1.0")
        let layered = TactileAudioSupport.layerSamples([0.4, 0.2], overlay: [0.5, 0.3], overlayDelayFrames: 10, overlayGain: 0.7)
        suite.expect(layered.count == 12 && layered.allSatisfy(\.isFinite),
                     "bell layering combines primary strike and delayed overlay cleanly")
        let layeredNaN = TactileAudioSupport.layerSamples([.nan, 0.3], overlay: [.infinity, 0.2], overlayDelayFrames: 2, overlayGain: .nan)
        suite.expect(layeredNaN.allSatisfy(\.isFinite),
                     "layerSamples scrubs non-finite inputs and gain safely")

        // Int.min variation seed must never trap (abs(Int.min) overflow guard)
        let minSeedIdx = TactileAudioSupport.variantIndex(seed: Int.min, count: 5)
        suite.expect(minSeedIdx >= 0 && minSeedIdx < 5,
                     "variantIndex handles Int.min safely without overflow trap")
        let pandaBank = TactileAudioSupport.synthesizeBank(for: .holyPanda, variations: 3)
        let minSeedBuf = pandaBank.buffer(for: UInt16(kVK_Space), group: .space, phase: .down, variationSeed: Int.min)
        suite.expect(minSeedBuf != nil && !(minSeedBuf?.isEmpty ?? true),
                     "SampleBank.buffer handles Int.min variationSeed without trapping")

        for profile in TactileAudioSupport.BuiltInProfile.allCases {
            let bank = TactileAudioSupport.synthesizeBank(for: profile, variations: 2)
            suite.expect(bank.id == profile.rawValue && !bank.isCustomPack,
                         "bank metadata matches \(profile.rawValue)")

            for group in TactileAudioSupport.KeyGroup.allCases {
                for phase in TactileAudioSupport.KeyPhase.allCases {
                    let variants = bank.groupBuffers[group]?[phase] ?? []
                    suite.expect(variants.count == 2,
                                 "\(profile.rawValue)/\(group.rawValue)/\(phase.rawValue) has expected variants")
                    guard let first = variants.first else { continue }
                    let allFinite = first.allSatisfy(\.isFinite)
                    let peak = first.reduce(Float(0)) { max($0, abs($1)) }
                    suite.expect(allFinite && first.count >= 64 && peak > 0.01 && peak <= 0.90,
                                 "\(profile.rawValue)/\(group.rawValue)/\(phase.rawValue) produces bounded non-silent audio (peak \(peak))")
                }
            }
        }

        // Vintage typewriter Return key includes subtle carriage bell tail (> 0.15s at 48kHz)
        let typewriter = TactileAudioSupport.synthesizeBank(for: .vintageTypewriter, variations: 2)
        let enterDown = typewriter.buffer(for: UInt16(kVK_Return), group: .enter, phase: .down, variationSeed: 0) ?? []
        suite.expect(enterDown.count > 8_000,
                     "vintage typewriter Return key carries extended carriage bell resonance")

        // MARK: - 3D Spatial Panning & Constant-Power Law

        let leftPan = TactileAudioSupport.horizontalPan(forKeyCode: UInt16(kVK_Escape))
        let centerPan = TactileAudioSupport.horizontalPan(forKeyCode: UInt16(kVK_Space))
        let rightPan = TactileAudioSupport.horizontalPan(forKeyCode: UInt16(kVK_Return))
        suite.expect(leftPan < -0.7 && abs(centerPan) < 0.01 && rightPan > 0.7,
                     "keyboard spatial pan progresses left (Esc) -> center (Space) -> right (Return)")

        let leftGains = TactileAudioSupport.stereoGains(pan: -1.0, spatialWidth: 1.0)
        let centerGains = TactileAudioSupport.stereoGains(pan: 0.0, spatialWidth: 1.0)
        let rightGains = TactileAudioSupport.stereoGains(pan: 1.0, spatialWidth: 1.0)
        suite.expect(leftGains.left > leftGains.right
                     && abs(centerGains.left - centerGains.right) < 0.001
                     && rightGains.right > rightGains.left,
                     "constant-power stereo panning shifts energy toward the physical key side")

        let zeroWidth = TactileAudioSupport.stereoGains(pan: -1.0, spatialWidth: 0.0)
        suite.expect(abs(zeroWidth.left - zeroWidth.right) < 0.001,
                     "zero spatial width collapses cleanly to centered mono")

        let mouseLeftEdge = TactileAudioSupport.mouseHorizontalPan(cursorX: 0, screenMinX: 0, screenWidth: 2000)
        let mouseRightEdge = TactileAudioSupport.mouseHorizontalPan(cursorX: 2000, screenMinX: 0, screenWidth: 2000)
        suite.expect(abs(mouseLeftEdge - (-0.65)) < 0.001 && abs(mouseRightEdge - 0.65) < 0.001,
                     "mouse panning maps smoothly within [-0.65, +0.65]")

        // Multi-monitor mouse panning & NaN/Inf guards
        let screens = [
            TactileAudioSupport.ScreenSpan(minX: -1920, minY: 0, width: 1920, height: 1080),
            TactileAudioSupport.ScreenSpan(minX: 0, minY: 0, width: 1440, height: 900),
            TactileAudioSupport.ScreenSpan(minX: 1440, minY: 0, width: 2560, height: 1440),
        ]
        let leftMonitorCenter = TactileAudioSupport.mouseHorizontalPan(cursorX: -960, cursorY: 500, screens: screens)
        let rightMonitorRight = TactileAudioSupport.mouseHorizontalPan(cursorX: 4000, cursorY: 700, screens: screens)
        suite.expect(abs(leftMonitorCenter) < 0.001 && abs(rightMonitorRight - 0.65) < 0.001,
                     "multi-monitor mouse panning maps cursor relative to its containing display")

        let nanGains = TactileAudioSupport.stereoGains(pan: .nan, spatialWidth: .nan, crossfeed: .nan)
        suite.expect(nanGains.left.isFinite && nanGains.right.isFinite && abs(nanGains.left - nanGains.right) < 0.001,
                     "stereoGains guards NaN inputs safely before clamping")
        let infGains = TactileAudioSupport.stereoGains(pan: .infinity, spatialWidth: .infinity)
        suite.expect(infGains.left.isFinite && infGains.right.isFinite,
                     "stereoGains guards infinite inputs safely before clamping")
        suite.expect(TactileAudioSupport.mouseHorizontalPan(cursorX: .nan, screenMinX: 0, screenWidth: 1440) == 0
                     && TactileAudioSupport.mouseHorizontalPan(cursorX: .infinity, cursorY: 0, screens: screens) == 0,
                     "mouseHorizontalPan guards non-finite cursor coordinates")
        suite.expect(TactileAudioSupport.clampedFinite(Float.nan, min: 0, max: 1, fallback: 0.5) == 0.5
                     && TactileAudioSupport.clampedFinite(Double.infinity, min: 0.5, max: 2.0, fallback: 1.0) == 1.0,
                     "clampedFinite returns fallback for NaN and infinity instead of propagating NaN")

        // F1..F12 horizontal spatial pan progression
        let f1Pan = TactileAudioSupport.horizontalPan(forKeyCode: UInt16(kVK_F1))
        let f6Pan = TactileAudioSupport.horizontalPan(forKeyCode: UInt16(kVK_F6))
        let f12Pan = TactileAudioSupport.horizontalPan(forKeyCode: UInt16(kVK_F12))
        suite.expect(f1Pan < -0.5 && abs(f6Pan) < 0.1 && f12Pan > 0.8,
                     "F1..F12 keys span smoothly from left to right")

        // Modifier key flagsChanged transition detection
        let lShiftRaw: UInt64 = CGEventFlags.maskShift.rawValue | 0x0000_0002
        let bothShiftRaw: UInt64 = CGEventFlags.maskShift.rawValue | 0x0000_0002 | 0x0000_0004
        suite.expect(TactileAudioSupport.modifierPhase(keyCode: UInt16(kVK_Shift), flagsRawValue: lShiftRaw, previousFlagsRawValue: 0) == .down,
                     "left Shift press detected as .down")
        suite.expect(TactileAudioSupport.modifierPhase(keyCode: UInt16(kVK_RightShift), flagsRawValue: bothShiftRaw, previousFlagsRawValue: lShiftRaw) == .down,
                     "right Shift press while left Shift is held detected as .down")
        suite.expect(TactileAudioSupport.modifierPhase(keyCode: UInt16(kVK_RightShift), flagsRawValue: lShiftRaw, previousFlagsRawValue: bothShiftRaw) == .up,
                     "right Shift release while left Shift remains held detected as .up")
        suite.expect(TactileAudioSupport.modifierPhase(keyCode: UInt16(kVK_CapsLock), flagsRawValue: CGEventFlags.maskAlphaShift.rawValue, previousFlagsRawValue: 0) == .down,
                     "CapsLock toggle detected as .down")

        // MARK: - Soft Clipper (C1 Continuity at Knee 0.65)

        suite.expect(TactileAudioSupport.softClip(0.3) == 0.3,
                     "soft clipper leaves quiet signals transparent")
        suite.expect(TactileAudioSupport.softClip(0.65) == 0.65 && TactileAudioSupport.softClip(-0.65) == -0.65,
                     "soft clipper is exact at ±0.65 knee")
        let eps: Float = 1e-4
        let rightVal = TactileAudioSupport.softClip(0.65 + eps)
        let rightSlope = (rightVal - 0.65) / eps
        suite.expect(abs(rightVal - (0.65 + eps)) < 1e-5 && abs(rightSlope - 1.0) < 0.01,
                     "soft clipper is C1-continuous with unit slope across the 0.65 knee")
        suite.expect(abs(TactileAudioSupport.softClip(-1.2) + TactileAudioSupport.softClip(1.2)) < 1e-6,
                     "soft clipper is odd-symmetric")
        suite.expect(TactileAudioSupport.softClip(5.0) < 0.96 && TactileAudioSupport.softClip(-5.0) > -0.96,
                     "soft clipper bounds extreme burst peaks cleanly below 1.0")
        suite.expect(TactileAudioSupport.softClip(.nan) == 0 && TactileAudioSupport.softClip(.infinity) == 0,
                     "soft clipper sanitizes NaN and infinity safely")

        // MARK: - Contextual Auto-Mute State Machine

        suite.expect(TactileAudioSupport.evaluateAutoMute(
            enabled: true, autoMuteOnMic: true, microphoneInUse: true,
            musicMode: .off, musicPlaying: false, frontmostBundleID: nil,
            mutedAppBundleIDs: [], pauseInPasswords: true, secureInputActive: false
        ) == .muted, "active microphone mutes tactile audio immediately")

        suite.expect(TactileAudioSupport.evaluateAutoMute(
            enabled: true, autoMuteOnMic: true, microphoneInUse: false,
            musicMode: .duck50, musicPlaying: true, frontmostBundleID: nil,
            mutedAppBundleIDs: [], pauseInPasswords: true, secureInputActive: false
        ) == .ducked(0.45), "playing music with duck50 reduces volume smoothly")

        suite.expect(TactileAudioSupport.evaluateAutoMute(
            enabled: true, autoMuteOnMic: true, microphoneInUse: false,
            musicMode: .off, musicPlaying: false, frontmostBundleID: "com.apple.logic10",
            mutedAppBundleIDs: ["com.apple.logic10"], pauseInPasswords: true, secureInputActive: false
        ) == .muted, "muted app bundle ID silences tactile audio while focused")

        suite.expect(TactileAudioSupport.evaluateAutoMute(
            enabled: true, autoMuteOnMic: false, microphoneInUse: false,
            musicMode: .off, musicPlaying: false, frontmostBundleID: nil,
            mutedAppBundleIDs: [], pauseInPasswords: true, secureInputActive: true
        ) == .muted, "macOS Secure Input pauses tactile audio in password fields")

        // MARK: - Custom SoundPack JSON Manifest, ID, Path, SSRF & Zip-Slip Security

        suite.expect(TactileAudioSupport.isValidSoundPackID("amber-switches_1.0")
                     && !TactileAudioSupport.isValidSoundPackID(".hidden")
                     && !TactileAudioSupport.isValidSoundPackID("a..b")
                     && !TactileAudioSupport.isValidSoundPackID("has space")
                     && !TactileAudioSupport.isValidSoundPackID("bad/slash")
                     && !TactileAudioSupport.isValidSoundPackID(String(repeating: "a", count: 65)),
                     "isValidSoundPackID enforces strict identifier grammar")

        let validPackJSON = Data("""
        {
          "id": "  amber-switches  ",
          "name": "  Amber Studio  ",
          "author": "Community",
          "defaultGain": 0.9,
          "groups": {
            "alpha": { "down": ["alpha_1.wav", "alpha_2.mp3"], "up": ["alpha_up.wav"] },
            "space": { "down": ["space.wav"] }
          }
        }
        """.utf8)
        let parsedPack = TactileAudioSupport.parseSoundPackManifest(from: validPackJSON)
        suite.expect(parsedPack?.id == "amber-switches" && parsedPack?.name == "Amber Studio",
                     "valid pack.json parses cleanly and returns trimmed id/name")

        let leadingDotIDJSON = Data("""
        {
          "id": ".dot-pack",
          "name": "Hidden",
          "groups": { "alpha": { "down": ["a.wav"] } }
        }
        """.utf8)
        suite.expect(TactileAudioSupport.parseSoundPackManifest(from: leadingDotIDJSON) == nil,
                     "pack.json with leading-dot id is rejected")

        let maliciousPackJSON = Data("""
        {
          "id": "bad-pack",
          "name": "Traversal",
          "groups": {
            "alpha": { "down": ["../../etc/passwd.wav"] }
          }
        }
        """.utf8)
        suite.expect(TactileAudioSupport.parseSoundPackManifest(from: maliciousPackJSON) == nil,
                     "pack.json with directory traversal is rejected")

        suite.expect(!TactileAudioSupport.isSafeRelativeAudioPath("./a.wav")
                     && !TactileAudioSupport.isSafeRelativeAudioPath("sub//a.wav")
                     && !TactileAudioSupport.isSafeRelativeAudioPath("/abs/a.wav")
                     && !TactileAudioSupport.isSafeRelativeAudioPath("a\\b.wav")
                     && !TactileAudioSupport.isSafeRelativeAudioPath("script.sh")
                     && TactileAudioSupport.isSafeRelativeAudioPath("press/GENERIC_R0.mp3"),
                     "isSafeRelativeAudioPath rejects dot/empty/absolute/non-audio paths and allows safe subpaths")

        let communityConfigJSON = Data("""
        {
          "name": "Custom Tactile",
          "author": "Maker",
          "sounds": {
            "generic": { "down": ["k1.mp3"], "up": ["k1_up.mp3"] },
            "space": { "down": ["space.mp3"] }
          }
        }
        """.utf8)
        let parsedCommunity = TactileAudioSupport.parseOpenMultiFileConfigJSON(
            from: communityConfigJSON,
            fallbackFolderName: "My Custom Pack 2026"
        )
        suite.expect(parsedCommunity?.id == "my-custom-pack-2026"
                && parsedCommunity?.name == "Custom Tactile"
                && parsedCommunity?.groups["alpha"]?.down == ["k1.mp3"]
                && parsedCommunity?.groups["space"]?.down == ["space.mp3"],
                     "community config.json multi-file packs sanitize derived ID and import seamlessly")

        // Remote HTTPS & SSRF URL guard
        suite.expect(TactileAudioSupport.isSafeRemoteHTTPSURL("https://raw.githubusercontent.com/user/repo/main/catalog.json"),
                     "public HTTPS URL passes SSRF guard")
        suite.expect(!TactileAudioSupport.isSafeRemoteHTTPSURL("http://example.com/pack.zip")
                     && !TactileAudioSupport.isSafeRemoteHTTPSURL("https://localhost/pack.zip")
                     && !TactileAudioSupport.isSafeRemoteHTTPSURL("https://127.0.0.1/pack.zip")
                     && !TactileAudioSupport.isSafeRemoteHTTPSURL("https://10.0.0.5/pack.zip")
                     && !TactileAudioSupport.isSafeRemoteHTTPSURL("https://172.16.1.1/pack.zip")
                     && !TactileAudioSupport.isSafeRemoteHTTPSURL("https://192.168.1.10/pack.zip")
                     && !TactileAudioSupport.isSafeRemoteHTTPSURL("https://169.254.169.254/latest/meta-data/")
                     && !TactileAudioSupport.isSafeRemoteHTTPSURL("https://[::1]/pack.zip")
                     && !TactileAudioSupport.isSafeRemoteHTTPSURL("https://[fe80::1]/pack.zip")
                     && !TactileAudioSupport.isSafeRemoteHTTPSURL("https://[::ffff:127.0.0.1]/pack.zip")
                     && !TactileAudioSupport.isSafeRemoteHTTPSURL("https://2130706433/pack.zip")
                     && !TactileAudioSupport.isSafeRemoteHTTPSURL("https://myhost.local/pack.zip"),
                     "SSRF guard rejects HTTP, loopback, private, link-local, IPv6-mapped and numeric IP URLs")

        // Pre-extraction zip listing validation (zip-slip, symlinks, entry count, zip bomb)
        let goodZipListing = """
        Archive:  /tmp/good.zip
        Zip file size: 2048 bytes, number of entries: 2
        -rw-r--r--  2.0 unx      120 b-      100 defN 26-Dec-21 17:38 pack/pack.json
        -rw-r--r--  2.0 unx     4096 b-     2000 defN 26-Dec-21 17:38 pack/alpha 1.wav
        2 files, 4216 bytes uncompressed, 2100 bytes compressed:  50.2%
        """
        suite.expect(TactileAudioSupport.validateZipListing(goodZipListing),
                     "validateZipListing accepts clean archive with spaces in filenames")

        let symlinkZipListing = """
        Archive:  /tmp/sym.zip
        Zip file size: 512 bytes, number of entries: 2
        -rw-r--r--  2.0 unx      120 b-      100 stor 26-Dec-21 17:38 pack/pack.json
        lrwxrwxrwx  2.0 unx       11 b-       11 stor 26-Dec-21 17:38 pack/evil.wav
        2 files, 131 bytes uncompressed, 111 bytes compressed:  0.0%
        """
        suite.expect(!TactileAudioSupport.validateZipListing(symlinkZipListing),
                     "validateZipListing rejects symlink entries")

        let slipZipListing = """
        Archive:  /tmp/slip.zip
        Zip file size: 512 bytes, number of entries: 1
        -rw-r--r--  2.0 unx      120 b-      100 stor 26-Dec-21 17:38 ../../evil.wav
        1 file, 120 bytes uncompressed, 100 bytes compressed:  0.0%
        """
        suite.expect(!TactileAudioSupport.validateZipListing(slipZipListing),
                     "validateZipListing rejects zip-slip .. traversal paths")

        let absZipListing = """
        Archive:  /tmp/abs.zip
        Zip file size: 512 bytes, number of entries: 1
        -rw-r--r--  2.0 unx      120 b-      100 stor 26-Dec-21 17:38 /etc/passwd
        1 file, 120 bytes uncompressed, 100 bytes compressed:  0.0%
        """
        suite.expect(!TactileAudioSupport.validateZipListing(absZipListing),
                     "validateZipListing rejects absolute paths")

        let bombZipListing = """
        Archive:  /tmp/bomb.zip
        Zip file size: 1024 bytes, number of entries: 1
        -rw-r--r--  2.0 unx 200000000 b-     1000 defN 26-Dec-21 17:38 pack/huge.wav
        1 file, 200000000 bytes uncompressed, 1000 bytes compressed:  99.9%
        """
        suite.expect(!TactileAudioSupport.validateZipListing(bombZipListing),
                     "validateZipListing rejects archives exceeding 150 MB uncompressed cap")

        let tooManyEntriesListing = (0..<501).map {
            "-rw-r--r--  2.0 unx       10 b-       10 stor 26-Dec-21 17:38 pack/k\($0).wav"
        }.joined(separator: "\n")
        suite.expect(!TactileAudioSupport.validateZipListing(tooManyEntriesListing),
                     "validateZipListing rejects archives exceeding 500 entries")

        let catalogJSON = Data("""
        {
          "version": 1,
          "packs": [
            {
              "id": "studio-ivory",
              "name": "Studio Ivory",
              "author": "Community",
              "description": "Warm PBT soundpack",
              "downloadURL": "https://example.com/packs/studio-ivory.zip",
              "sizeKB": 420
            },
            {
              "id": "insecure-pack",
              "name": "HTTP Reject",
              "author": "Test",
              "description": "Must be rejected",
              "downloadURL": "http://example.com/bad.zip"
            },
            {
              "id": "ssrf-pack",
              "name": "Localhost Reject",
              "author": "Test",
              "description": "Must be rejected",
              "downloadURL": "https://127.0.0.1/bad.zip"
            }
          ]
        }
        """.utf8)
        let catalog = TactileAudioSupport.parseCommunityCatalog(from: catalogJSON)
        suite.expect(catalog.count == 1 && catalog[0].id == "studio-ivory",
                     "community catalog parser accepts public HTTPS entries and rejects HTTP/loopback URLs")

        // MARK: - Keystroke HUD Formatter & Extended Key Glyphs

        let plainA = TactileAudioSupport.formatHUDBadge(
            keyCode: UInt16(kVK_ANSI_A), command: false, option: false, control: false, shift: false,
            shortcutsOnly: true
        )
        suite.expect(plainA == nil, "shortcuts-only HUD hides ordinary typing keys")

        let cmdShiftP = TactileAudioSupport.formatHUDBadge(
            keyCode: UInt16(kVK_ANSI_P), command: true, option: false, control: false, shift: true,
            shortcutsOnly: true
        )
        suite.expect(cmdShiftP?.text == "⇧ ⌘ P" && cmdShiftP?.isShortcut == true,
                     "HUD formats shortcut modifiers in standard macOS order")

        suite.expect(TactileAudioSupport.keyGlyph(for: UInt16(kVK_ANSI_Keypad5)) == "5"
                     && TactileAudioSupport.keyGlyph(for: UInt16(kVK_Home)) == "Home"
                     && TactileAudioSupport.keyGlyph(for: UInt16(kVK_End)) == "End"
                     && TactileAudioSupport.keyGlyph(for: UInt16(kVK_PageUp)) == "PgUp"
                     && TactileAudioSupport.keyGlyph(for: UInt16(kVK_PageDown)) == "PgDn"
                     && TactileAudioSupport.keyGlyph(for: UInt16(kVK_F13)) == "F13"
                     && TactileAudioSupport.keyGlyph(for: UInt16(kVK_F20)) == "F20"
                     && TactileAudioSupport.keyGlyph(for: UInt16(kVK_ISO_Section)) == "§"
                     && TactileAudioSupport.keyGlyph(for: UInt16(kVK_JIS_Yen)) == "¥",
                     "keyGlyph covers numpad, navigation, F13-F20 and ISO/JIS keys")

        // MARK: - Localization Completeness (All 15 Languages)

        for lang in AppLanguage.allCases {
            let s = FeatureStrings.tactileAudio(lang)
            suite.expect(!s.pageTitle.isEmpty && !s.enableToggle.isEmpty && !s.packsCardTitle.isEmpty,
                         "TactileAudioStrings populated for \(lang.rawValue)")
            suite.expect(s.pageSubtitle.contains("14"),
                         "TactileAudioStrings pageSubtitle reflects 14 studio profiles for \(lang.rawValue)")
        }
    }
}
