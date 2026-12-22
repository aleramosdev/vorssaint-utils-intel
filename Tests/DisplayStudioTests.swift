// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum DisplayStudioTests {
    static func run(_ suite: TestSuite) {
        // MARK: - MCCS 2.2 VCP & Intel IOI2C Wire Framing

        suite.expect(DisplayStudioSupport.i2cWriteAddress() == 0x6E,
                     "standard DDC 7-bit chip 0x37 maps to 8-bit I2C write address 0x6E")
        suite.expect(DisplayStudioSupport.i2cReadAddress() == 0x6F,
                     "standard DDC 7-bit chip 0x37 maps to 8-bit I2C read address 0x6F")

        let writeContrastFrame = DisplayStudioSupport.i2cWriteVCPFrame(code: .contrast, value: 75)
        suite.expect(writeContrastFrame.count == 7 && writeContrastFrame[0] == 0x51
                     && writeContrastFrame[1] == 0x84 && writeContrastFrame[2] == 0x03
                     && writeContrastFrame[3] == 0x12 && writeContrastFrame[4] == 0x00
                     && writeContrastFrame[5] == 0x4B,
                     "Intel IOI2C Set VCP Contrast packet starts with 0x51 host byte and valid MCCS framing")
        let expectedWriteChecksum = writeContrastFrame.dropLast().reduce(UInt8(0x6E)) { $0 ^ $1 }
        suite.expect(writeContrastFrame.last == expectedWriteChecksum,
                     "Intel IOI2C Set VCP packet ends with exact DDC/CI XOR checksum")

        let readInputFrame = DisplayStudioSupport.i2cReadVCPFrame(code: .inputSource)
        suite.expect(readInputFrame.count == 5 && readInputFrame[0] == 0x51
                     && readInputFrame[1] == 0x82 && readInputFrame[2] == 0x01
                     && readInputFrame[3] == 0x60,
                     "Intel IOI2C Get VCP Input Source packet carries exact read request bytes")
        let expectedReadChecksum = readInputFrame.dropLast().reduce(UInt8(0x6E)) { $0 ^ $1 }
        suite.expect(readInputFrame.last == expectedReadChecksum,
                     "Intel IOI2C Get VCP packet carries exact XOR checksum")

        // Verify reply parsing for new VCP codes (contrast, input source, power mode)
        func makeReply(code: UInt8, current: UInt16, maximum: UInt16) -> [UInt8] {
            var bytes: [UInt8] = [
                0x6E, 0x88, 0x02, 0x00, code, 0x00,
                UInt8(maximum >> 8), UInt8(maximum & 0xFF),
                UInt8(current >> 8), UInt8(current & 0xFF),
            ]
            bytes.append(bytes.reduce(UInt8(0x50)) { $0 ^ $1 })
            return bytes
        }
        let parsedContrast = BrightnessSupport.parseReply(makeReply(code: 0x12, current: 64, maximum: 100), code: 0x12)
        suite.expect(parsedContrast?.current == 64 && parsedContrast?.maximum == 100,
                     "DDC reply parser decodes contrast VCP 0x12")
        let parsedInput = BrightnessSupport.parseReply(makeReply(code: 0x60, current: 0x11, maximum: 0x1B), code: 0x60)
        suite.expect(parsedInput?.current == 0x11,
                     "DDC reply parser decodes HDMI 1 input source VCP 0x60")

        // Custom input source aliases
        let aliases = [
            DisplayStudioSupport.InputSource.aliasKey(displayFingerprint: "100:200:300", code: 0x11): "PlayStation 5",
        ]
        suite.expect(DisplayStudioSupport.InputSource.label(for: 0x11, aliases: aliases, displayFingerprint: "100:200:300") == "PlayStation 5",
                     "custom monitor input alias overrides default label")
        suite.expect(DisplayStudioSupport.InputSource.label(for: 0x11, aliases: aliases, displayFingerprint: "999:999:999") == "HDMI 1",
                     "input alias stays scoped to its monitor fingerprint")
        suite.expect(DisplayStudioSupport.InputSource.label(for: 0x0F) == "DisplayPort 1",
                     "known MCCS input code returns friendly default name")

        // Synthesized EDID UUID alignment with BrightnessSupport.matchScore
        let uuid = DisplayStudioSupport.synthesizedEDIDUUID(
            vendorID: 0x1E6D,
            productID: 0x5B55,
            weekOfManufacture: 12,
            yearOfManufacture: 2024,
            horizontalImageSizeMM: 600,
            verticalImageSizeMM: 340
        )
        var serviceIdentity = BrightnessSupport.ServiceIdentity()
        serviceIdentity.edidUUID = uuid
        serviceIdentity.ioDisplayLocation = "IOService:/AppleACPIPlatformExpert/PCI0@0/PEG0/display0"
        serviceIdentity.productName = "LG UltraFine"
        serviceIdentity.serialNumber = 424242

        var displayIdentity = BrightnessSupport.DisplayIdentity()
        displayIdentity.vendorID = 0x1E6D
        displayIdentity.productID = 0x5B55
        displayIdentity.weekOfManufacture = 12
        displayIdentity.yearOfManufacture = 2024
        displayIdentity.horizontalImageSize = 600
        displayIdentity.verticalImageSize = 340
        displayIdentity.ioDisplayLocation = "IOService:/AppleACPIPlatformExpert/PCI0@0/PEG0/display0"
        displayIdentity.productName = "LG UltraFine"
        displayIdentity.serialNumber = 424242

        let matchScore = BrightnessSupport.matchScore(service: serviceIdentity, display: displayIdentity, requireIdentity: true)
        suite.expect(matchScore == 16,
                     "synthesized Intel EDID UUID scores full 16 points against BrightnessSupport.matchScore (got \(matchScore))")

        // MARK: - HiDPI Mode Grouping & Slider Stops

        let sampleModes: [DisplayStudioSupport.ModeDescriptor] = [
            .init(modeID: 1, width: 1280, height: 720, pixelWidth: 2560, pixelHeight: 1440, refreshRate: 60, isUsableForDesktop: true),
            .init(modeID: 2, width: 1280, height: 720, pixelWidth: 1280, pixelHeight: 720, refreshRate: 60, isUsableForDesktop: true),
            .init(modeID: 3, width: 1920, height: 1080, pixelWidth: 3840, pixelHeight: 2160, refreshRate: 60, isUsableForDesktop: true),
            .init(modeID: 4, width: 1920, height: 1080, pixelWidth: 3840, pixelHeight: 2160, refreshRate: 144, isUsableForDesktop: true),
            .init(modeID: 5, width: 1920, height: 1080, pixelWidth: 1920, pixelHeight: 1080, refreshRate: 144, isUsableForDesktop: true),
            .init(modeID: 6, width: 2560, height: 1440, pixelWidth: 5120, pixelHeight: 2880, refreshRate: 120, isUsableForDesktop: true),
            .init(modeID: 7, width: 3840, height: 2160, pixelWidth: 3840, pixelHeight: 2160, refreshRate: 144, isUsableForDesktop: true),
            .init(modeID: 8, width: 1024, height: 768, pixelWidth: 1024, pixelHeight: 768, refreshRate: 60, isUsableForDesktop: true), // 4:3 different aspect
            .init(modeID: 9, width: 320, height: 240, pixelWidth: 320, pixelHeight: 240, refreshRate: 60, isUsableForDesktop: false),
        ]

        let current1080Hi = sampleModes[3]
        let stops = DisplayStudioSupport.sliderStops(from: sampleModes, currentMode: current1080Hi)
        suite.expect(stops.map(\.width) == [1280, 1920, 2560, 3840],
                     "slider stops filter to matching 16:9 aspect ratio, sort ascending and deduplicate HiDPI/LoDPI")
        suite.expect(stops[1].isHiDPI && abs(stops[1].bestMode.refreshRate - 144) < 0.1
                     && stops[1].refreshRates.count == 2,
                     "slider stop prefers HiDPI and highest refresh rate while preserving secondary refresh options")
        suite.expect(DisplayStudioSupport.sliderIndex(for: current1080Hi, in: stops) == 1,
                     "slider index locates current logical mode accurately")
        suite.expect(DisplayStudioSupport.ModeDescriptor.aspectRatioName(width: 3440, height: 1440) == "21:9"
                     && DisplayStudioSupport.ModeDescriptor.aspectRatioName(width: 5120, height: 1440) == "32:9"
                     && DisplayStudioSupport.ModeDescriptor.aspectRatioName(width: 2560, height: 1600) == "16:10",
                     "aspect ratio classifier labels ultrawide, super-ultrawide and 16:10 panels")

        let rec1080 = DisplayStudioSupport.recommendedHiDPIResolutions(nativeWidth: 1920, nativeHeight: 1080)
        suite.expect(rec1080.contains(where: { $0.width == 1440 && $0.height == 810 })
                     && rec1080.contains(where: { $0.width == 1600 && $0.height == 900 })
                     && rec1080.contains(where: { $0.width == 1920 && $0.height == 1080 }),
                     "1080p panel receives crisp 16:9 HiDPI target stops")

        // MARK: - Native EDID / HiDPI Override Plist & Path Safety

        let spec = DisplayStudioSupport.EDIDOverrideSpec(
            vendorID: 0x1E6D,
            productID: 0x5B55,
            productName: "LG 27GN950",
            logicalResolutions: [(1440, 810), (1920, 1080), (1920, 1080)]
        )
        suite.expect(spec.overrideFilePath == "/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-1e6d/DisplayProductID-5b55",
                     "EDID override path formats lowercase hex vendor and product identifiers")
        suite.expect(spec.overrideFilePath.map(DisplayStudioSupport.isSafeOverridePath) == true,
                     "valid override path passes strict regex guard")
        suite.expect(!DisplayStudioSupport.isSafeOverridePath("/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-1e6d/../../etc/passwd")
                     && !DisplayStudioSupport.isSafeOverridePath("/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-1e6d/DisplayProductID-5b55;rm -rf /"),
                     "override path validator rejects traversal and shell metacharacters")

        let plistData = DisplayStudioSupport.buildEDIDOverridePlistData(spec: spec)
        suite.expect(plistData != nil, "EDID override plist serializes cleanly")
        if let plistData,
           let parsed = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any],
           let resolutions = parsed["scale-resolutions"] as? [Data] {
            suite.expect(parsed["DisplayVendorID"] as? Int == 0x1E6D
                         && parsed["DisplayProductID"] as? Int == 0x5B55
                         && resolutions.count == 4,
                         "EDID override plist deduplicates resolutions and writes paired 2x HiDPI + 1x entries")
            suite.expect(resolutions[0].count == 16 && resolutions[1].count == 12,
                         "HiDPI 2x scale-resolution entry is 16 bytes with 0x00200000 flag and 1x entry is 12 bytes")
        } else {
            suite.expect(false, "EDID override plist parses back as a valid property list")
        }

        // MARK: - Display Profiles & Topology Matching

        let sigA = DisplayStudioSupport.topologySignature(fingerprints: ["200:2:2", "100:1:1"])
        let sigB = DisplayStudioSupport.topologySignature(fingerprints: ["100:1:1", "200:2:2"])
        suite.expect(sigA == sigB && sigA == "100:1:1|200:2:2",
                     "topology signature is canonical and port-order independent")

        let profile1 = DisplayStudioSupport.DisplayProfile(
            name: "Desk Setup",
            topologySignature: sigA,
            autoApply: true,
            entries: [
                .init(fingerprint: "100:1:1", displayName: "Built-in", width: 1680, height: 1050,
                      isHiDPI: true, refreshRate: 60, rotation: .deg0, originX: 0, originY: 0,
                      isMain: true, brightness: 0.75, contrast: nil, inputSource: nil,
                      imageAdjustment: .neutral),
            ]
        )
        let encodedProfiles = DisplayStudioSupport.encodeProfiles([profile1])
        let decodedProfiles = DisplayStudioSupport.decodeProfiles(from: encodedProfiles)
        suite.expect(decodedProfiles.count == 1 && decodedProfiles[0].name == "Desk Setup"
                     && decodedProfiles[0].autoApply == true,
                     "display profiles round-trip cleanly through JSON")
        suite.expect(DisplayStudioSupport.matchingAutoProfile(in: decodedProfiles, forTopology: sigB)?.name == "Desk Setup",
                     "auto-apply matcher resolves the profile for a matching topology")

        // MARK: - Phase 2: Color Temperature, Gamma/Filters, .cube LUT, Virtual Presets & External HDR

        let neutralRGB = DisplayImageSupport.kelvinToRGBMultipliers(6500)
        suite.expect(neutralRGB.red == 1.0 && neutralRGB.green == 1.0 && neutralRGB.blue == 1.0,
                     "6500K color temperature returns exact identity RGB multipliers")
        let warmRGB = DisplayImageSupport.kelvinToRGBMultipliers(3000)
        suite.expect(warmRGB.red >= warmRGB.green && warmRGB.green > warmRGB.blue && warmRGB.blue < 0.65,
                     "3000K warm color temperature attenuates blue smoothly")
        let coolRGB = DisplayImageSupport.kelvinToRGBMultipliers(9000)
        suite.expect(coolRGB.blue == 1.0 && coolRGB.red < 0.95,
                     "9000K cool color temperature attenuates red relative to blue")

        let linearRamp: [Float] = [0.0, 0.25, 0.5, 0.75, 1.0]
        let blackout = DisplayImageSupport.computeTransferTables(
            baselineRed: linearRamp, baselineGreen: linearRamp, baselineBlue: linearRamp,
            adjustment: .init(filterMode: .blackout)
        )
        suite.expect(blackout.red.allSatisfy { $0 == 0 } && blackout.blue.allSatisfy { $0 == 0 },
                     "OLED blackout drives entire transfer curve to zero")

        let nightRed = DisplayImageSupport.computeTransferTables(
            baselineRed: linearRamp, baselineGreen: linearRamp, baselineBlue: linearRamp,
            adjustment: .init(filterMode: .nightRed)
        )
        suite.expect(nightRed.blue.allSatisfy { $0 == 0 } && nightRed.red.last == 1.0 && (nightRed.green.last ?? 1) < 0.2,
                     "Night Red filter eliminates blue channel and preserves red luminance")

        let inverted = DisplayImageSupport.computeTransferTables(
            baselineRed: linearRamp, baselineGreen: linearRamp, baselineBlue: linearRamp,
            adjustment: .init(filterMode: .invert)
        )
        suite.expect(abs((inverted.red.first ?? 0) - 1.0) < 0.001 && abs((inverted.red.last ?? 1) - 0.0) < 0.001,
                     "Invert filter reverses luminance ramp")

        let cube3DText = """
        # Sample 2x2x2 3D LUT
        TITLE "Warm Cinema"
        LUT_3D_SIZE 2
        0.0 0.0 0.0
        1.0 0.0 0.0
        0.0 1.0 0.0
        1.0 1.0 0.0
        0.0 0.0 0.8
        1.0 0.0 0.8
        0.0 1.0 0.8
        0.95 0.90 0.80
        """
        let parsedCube = DisplayImageSupport.CubeLUT.parse(text: cube3DText)
        suite.expect(parsedCube?.title == "Warm Cinema"
                     && parsedCube?.kind == .lut3D(size: 2)
                     && parsedCube?.diagonalCurve.blue.last == 0.80,
                     "3D .cube LUT parser extracts title, cube size and diagonal RGB ramp")
        suite.expect(DisplayImageSupport.CubeLUT.parse(text: "LUT_3D_SIZE 4\n0 0 0\n") == nil,
                     "truncated .cube LUT is rejected safely")

        suite.expect(DisplayImageSupport.isEveningScheduleActive(hour: 22, startHour: 21, endHour: 7)
                     && DisplayImageSupport.isEveningScheduleActive(hour: 3, startHour: 21, endHour: 7)
                     && !DisplayImageSupport.isEveningScheduleActive(hour: 14, startHour: 21, endHour: 7),
                     "evening warm schedule wraps cleanly across midnight")

        let virtualSpec = DisplayImageSupport.VirtualDisplaySpec(
            name: "Studio Virtual 4K",
            preset: .qhd169,
            hiDPI: true,
            connectOnLaunch: true,
            mirrorPhysicalFingerprint: "100:200:300"
        )
        let decodedSpecs = DisplayImageSupport.decodeVirtualSpecs(
            from: DisplayImageSupport.encodeVirtualSpecs([virtualSpec])
        )
        suite.expect(decodedSpecs.count == 1 && decodedSpecs[0].width == 2560
                     && decodedSpecs[0].mirrorPhysicalFingerprint == "100:200:300",
                     "virtual display specs persist cleanly across launches")

        suite.expect(ExtraBrightnessSupport.isSupportedExternalHDRPanel(isBuiltIn: false, potentialEDR: 1.6, externalEnabled: true)
                     && !ExtraBrightnessSupport.isSupportedExternalHDRPanel(isBuiltIn: true, potentialEDR: 1.6, externalEnabled: true)
                     && !ExtraBrightnessSupport.isSupportedExternalHDRPanel(isBuiltIn: false, potentialEDR: 1.6, externalEnabled: false)
                     && !ExtraBrightnessSupport.isSupportedExternalHDRPanel(isBuiltIn: false, potentialEDR: 1.0, externalEnabled: true),
                     "external HDR extra brightness eligibility gates built-in, toggle and headroom accurately")

        // MARK: - Pro Display Studio: EDID Parser, Force RGB Patcher, Sub-Zero Dimming & Custom Virtual Ladder

        var fakeEDID = [UInt8](repeating: 0, count: 256)
        // Standard 8-byte EDID magic header
        fakeEDID[0] = 0x00; fakeEDID[1] = 0xFF; fakeEDID[2] = 0xFF; fakeEDID[3] = 0xFF
        fakeEDID[4] = 0xFF; fakeEDID[5] = 0xFF; fakeEDID[6] = 0xFF; fakeEDID[7] = 0x00
        // Manufacturer "DEL" (D=4, E=5, L=12 -> (4<<10)|(5<<5)|12 = 0x10AC)
        fakeEDID[8] = 0x10; fakeEDID[9] = 0xAC
        fakeEDID[10] = 0x55; fakeEDID[11] = 0x5B
        fakeEDID[16] = 12; fakeEDID[17] = 35 // Week 12, 2025
        fakeEDID[18] = 1; fakeEDID[19] = 4   // EDID 1.4
        fakeEDID[20] = 0xB5 // Digital (0x80) | 10-bit (0x30) | DisplayPort (0x05)
        fakeEDID[21] = 60; fakeEDID[22] = 34 // 60 x 34 cm (~27.1")
        fakeEDID[24] = 0x18 // Advertises RGB + YCbCr 4:4:4 + YCbCr 4:2:2
        fakeEDID[126] = 1   // 1 CEA-861 extension block
        // Base block checksum
        let baseSum = fakeEDID[0..<127].reduce(UInt32(0)) { $0 + UInt32($1) }
        fakeEDID[127] = UInt8((256 - (baseSum & 0xFF)) & 0xFF)
        // CEA-861 extension block with YCbCr 4:4:4 + 4:2:2 bits (0x30) set in byte 3
        fakeEDID[128] = 0x02; fakeEDID[129] = 0x03; fakeEDID[130] = 0x04; fakeEDID[131] = 0xF0
        let extSum = fakeEDID[128..<255].reduce(UInt32(0)) { $0 + UInt32($1) }
        fakeEDID[255] = UInt8((256 - (extSum & 0xFF)) & 0xFF)

        let rawEDIDData = Data(fakeEDID)
        let parsedEDID = DisplayEDIDSupport.parse(rawEDIDData)
        suite.expect(parsedEDID?.manufacturerPNP == "DEL"
                     && parsedEDID?.colorBitDepth == 10
                     && parsedEDID?.supportsYCbCr == true
                     && parsedEDID?.checksumsValid == true,
                     "EDID 1.4 + CEA-861 parser extracts PNP, 10-bit depth, YCbCr flag and valid checksums")
        suite.expect((parsedEDID?.diagonalInches ?? 0) > 26.5 && (parsedEDID?.diagonalInches ?? 0) < 27.5
                     && (parsedEDID?.computedPPI(pixelWidth: 3840, pixelHeight: 2160) ?? 0) > 155,
                     "EDID physical panel dimensions compute accurate diagonal inches and PPI")

        let patchedRGB = DisplayEDIDSupport.patchForceRGB(rawEDIDData)
        let reparsedRGB = patchedRGB.flatMap { DisplayEDIDSupport.parse($0) }
        suite.expect(reparsedRGB != nil
                     && reparsedRGB?.supportsYCbCr == false
                     && reparsedRGB?.checksumsValid == true,
                     "Force RGB EDID patcher strips YCbCr from base + CEA-861 blocks with valid checksums")

        let forceRGBSpec = DisplayStudioSupport.EDIDOverrideSpec(
            vendorID: 0x10AC,
            productID: 0x5B55,
            productName: "Dell 4K",
            logicalResolutions: [],
            customResolutions: [.init(width: 2560, height: 1440, hidpi: true)],
            forceRGB: true,
            rawEDIDData: rawEDIDData
        )
        if let forcePlist = DisplayStudioSupport.buildEDIDOverridePlistData(spec: forceRGBSpec),
           let dict = try? PropertyListSerialization.propertyList(from: forcePlist, format: nil) as? [String: Any] {
            suite.expect(dict["DisplayPixelEncoding"] as? Int == 0
                         && (dict["IODisplayEDID"] as? Data) == patchedRGB,
                         "Force RGB override plist embeds patched RGB-only EDID and DisplayPixelEncoding=0")
        } else {
            suite.expect(false, "Force RGB override plist serializes cleanly")
        }

        let builtInNotchSuggestions = DisplayEDIDSupport.suggestedOverrideResolutions(
            nativeWidth: 3024, nativeHeight: 1964, isBuiltIn: true
        )
        suite.expect(builtInNotchSuggestions.contains(where: { $0.width == 1512 && $0.height == 944 && $0.hidpi }),
                     "built-in notched display receives Notch-Free 16:10 HiDPI override suggestions")

        let customVirtual = DisplayImageSupport.VirtualDisplaySpec(
            name: "Ultrawide Custom",
            preset: .custom,
            customWidth: 3440,
            customHeight: 1440,
            hiDPI: true,
            refreshRate: 120
        )
        suite.expect(customVirtual.width == 3440 && customVirtual.height == 1440
                     && customVirtual.refreshRate == 120
                     && customVirtual.modeLadder.count >= 6,
                     "custom virtual display generates smooth multi-stop HiDPI mode ladder at 120 Hz")

        let subZero = DisplayImageSupport.computeTransferTables(
            baselineRed: linearRamp, baselineGreen: linearRamp, baselineBlue: linearRamp,
            adjustment: .init(softwareBrightness: 0.40)
        )
        suite.expect(abs((subZero.red.last ?? 0) - 0.40) < 0.01 && abs((subZero.blue.last ?? 0) - 0.40) < 0.01,
                     "sub-zero software dimming scales luminance uniformly below hardware minimum")

        // MARK: - Localization Completeness & Positional Formatters (All 15 Languages)

        let displayFirstLanguages: Set<AppLanguage> = [.tr, .ja, .ko, .zhHans, .zhHK, .zhTW]
        for lang in AppLanguage.allCases {
            let s = FeatureStrings.displayStudio(lang)
            let p = FeatureStrings.displayStudioPro(lang)
            suite.expect(!s.pageTitle.isEmpty && !s.installOverrideButton.isEmpty && !s.profilesSection.isEmpty,
                         "DisplayStudioStrings populated for \(lang.rawValue)")
            suite.expect(!p.arrangementTitle.isEmpty && !p.forceRGBToggle.isEmpty && !p.iccProfileLabel.isEmpty,
                         "DisplayStudioProStrings populated for \(lang.rawValue)")

            let formatted = String(format: s.confirmModeBannerFormat, "2560 × 1440", "Studio Display", 12)
            let resRange = formatted.range(of: "2560 × 1440")
            let nameRange = formatted.range(of: "Studio Display")
            let secRange = formatted.range(of: "12")
            suite.expect(resRange != nil && nameRange != nil && secRange != nil,
                         "confirmModeBannerFormat renders resolution, display name and countdown for \(lang.rawValue)")
            if let resRange, let nameRange {
                if displayFirstLanguages.contains(lang) {
                    suite.expect(nameRange.lowerBound < resRange.lowerBound,
                                 "confirmModeBannerFormat places display name (%2$@) before resolution (%1$@) for \(lang.rawValue)")
                } else {
                    suite.expect(resRange.lowerBound < nameRange.lowerBound,
                                 "confirmModeBannerFormat places resolution before display name for \(lang.rawValue)")
                }
            }
        }

        // MARK: - Security & Edge-Case Hardening Tests

        // 1. isSafeOverridePath rejects trailing newline (\z vs $)
        suite.expect(!DisplayStudioSupport.isSafeOverridePath("/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-1e6d/DisplayProductID-5b55\n"),
                     "override path validator rejects trailing newline")
        suite.expect(!DisplayStudioSupport.isSafeOverridePath("/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-1e6d/DisplayProductID-5b55\n/etc/passwd"),
                     "override path validator rejects multiline injection")

        // 2. Safe HiDPI 2x backing caps for 4K / 5K panels (no unsafe 8K/10K 2x entries)
        let rec4K = DisplayStudioSupport.recommendedHiDPIResolutions(nativeWidth: 3840, nativeHeight: 2160)
        suite.expect(rec4K.allSatisfy { $0.width < 3840 && $0.width * 2 <= DisplayStudioSupport.maxSafeHiDPIBackingWidth },
                     "4K panel HiDPI recommendations never exceed safe 2x backing pixel caps")
        let uhdSpec = DisplayStudioSupport.EDIDOverrideSpec(
            vendorID: 0x1E6D,
            productID: 0x5B55,
            productName: "4K Monitor",
            logicalResolutions: [(3840, 2160)]
        )
        if let uhdPlist = DisplayStudioSupport.buildEDIDOverridePlistData(spec: uhdSpec),
           let parsed = try? PropertyListSerialization.propertyList(from: uhdPlist, format: nil) as? [String: Any],
           let entries = parsed["scale-resolutions"] as? [Data] {
            suite.expect(entries.count == 1 && entries[0].count == 12,
                         "4K native 3840x2160 entry emits only safe 1x mode, skipping unsafe 7680x4320 2x HiDPI")
        } else {
            suite.expect(false, "4K override plist serializes cleanly")
        }

        // 3. CubeLUT DOMAIN_MIN / DOMAIN_MAX normalization + invalid/duplicate headers & NaN rows
        let domainLUTText = """
        TITLE "Domain Normalized"
        LUT_1D_SIZE 3
        DOMAIN_MIN 0.2 0.2 0.2
        DOMAIN_MAX 0.8 0.8 0.8
        0.0 0.0 0.0
        0.5 0.5 0.5
        1.0 1.0 1.0
        """
        let domainLUT = DisplayImageSupport.CubeLUT.parse(text: domainLUTText)
        suite.expect(domainLUT != nil && domainLUT?.diagonalCurve.domainMin.0 == 0.2
                     && domainLUT?.diagonalCurve.domainMax.0 == 0.8,
                     "1D .cube LUT preserves DOMAIN_MIN and DOMAIN_MAX bounds")
        if let curve = domainLUT?.diagonalCurve {
            let ramp: [Float] = [0.0, 0.2, 0.5, 0.8, 1.0]
            let tables = DisplayImageSupport.computeTransferTables(
                baselineRed: ramp, baselineGreen: ramp, baselineBlue: ramp,
                adjustment: .neutral,
                lutDiagonal: curve
            )
            suite.expect(abs(tables.red[0] - 0.0) < 0.001
                         && abs(tables.red[1] - 0.0) < 0.001
                         && abs(tables.red[2] - 0.5) < 0.001
                         && abs(tables.red[3] - 1.0) < 0.001
                         && abs(tables.red[4] - 1.0) < 0.001,
                         "computeTransferTables normalizes LUT input samples using DOMAIN_MIN and DOMAIN_MAX")
        }

        let duplicateHeaderLUT = """
        LUT_1D_SIZE 2
        LUT_1D_SIZE 2
        0.0 0.0 0.0
        1.0 1.0 1.0
        """
        suite.expect(DisplayImageSupport.CubeLUT.parse(text: duplicateHeaderLUT) == nil,
                     "duplicate LUT size header is rejected")
        suite.expect(DisplayImageSupport.CubeLUT.parse(text: "LUT_1D_SIZE 2\nLUT_3D_SIZE 2\n0 0 0\n1 1 1\n") == nil,
                     "conflicting 1D and 3D LUT size headers are rejected")
        suite.expect(DisplayImageSupport.CubeLUT.parse(text: "LUT_3D_SIZE 99\n0 0 0\n") == nil,
                     "out-of-range LUT_3D_SIZE header is rejected early")
        suite.expect(DisplayImageSupport.CubeLUT.parse(text: "LUT_1D_SIZE 2\n0.0 NaN 0.0\n1.0 1.0 1.0\n") == nil,
                     "NaN RGB row in .cube LUT is rejected instead of skipped")
        suite.expect(DisplayImageSupport.CubeLUT.parse(text: "LUT_1D_SIZE 2\nDOMAIN_MIN 0.9 0.9 0.9\nDOMAIN_MAX 0.2 0.2 0.2\n0 0 0\n1 1 1\n") == nil,
                     "inverted DOMAIN_MIN >= DOMAIN_MAX is rejected")

        // 4. EDID patchForceRGB non-128-byte rejection & EDID 1.4 week == 0xFF (model year)
        var nonAlignedEDID = rawEDIDData
        nonAlignedEDID.append(contentsOf: [0x01, 0x02])
        suite.expect(DisplayEDIDSupport.patchForceRGB(nonAlignedEDID) == nil,
                     "patchForceRGB rejects non-128-byte-multiple EDID payloads")

        var modelYearEDID = [UInt8](repeating: 0, count: 128)
        modelYearEDID[0] = 0x00; modelYearEDID[1] = 0xFF; modelYearEDID[2] = 0xFF; modelYearEDID[3] = 0xFF
        modelYearEDID[4] = 0xFF; modelYearEDID[5] = 0xFF; modelYearEDID[6] = 0xFF; modelYearEDID[7] = 0x00
        modelYearEDID[8] = 0x06; modelYearEDID[9] = 0x10 // APP
        modelYearEDID[16] = 0xFF // Model year flag in EDID 1.4
        modelYearEDID[17] = 35   // 1990 + 35 = 2025
        modelYearEDID[18] = 1; modelYearEDID[19] = 4
        let mySum = modelYearEDID[0..<127].reduce(UInt32(0)) { $0 + UInt32($1) }
        modelYearEDID[127] = UInt8((256 - (mySum & 0xFF)) & 0xFF)
        let parsedModelYear = DisplayEDIDSupport.parse(Data(modelYearEDID))
        suite.expect(parsedModelYear?.isModelYear == true
                     && parsedModelYear?.manufactureYear == 2025
                     && parsedModelYear?.manufactureDateLabel == "Model 2025",
                     "EDID 1.4 week == 0xFF parses cleanly as model year without W255 artifact")

        // 5. ExtraBrightnessSupport clamshell XDR MacBook + external SDR/HDR gating
        suite.expect(!ExtraBrightnessSupport.isScreenSupported(
            isBuiltIn: false, model: "Mac16,1", localizedName: "DELL U2723QE",
            potentialEDR: 1.0, externalEnabled: false),
                     "clamshell XDR MacBook modelIdentifier never matches external SDR monitor when externalEnabled is false")
        suite.expect(!ExtraBrightnessSupport.isScreenSupported(
            isBuiltIn: false, model: "Mac16,1", localizedName: "LG OLED HDR",
            potentialEDR: 2.5, externalEnabled: false),
                     "external HDR monitor is blocked when extraBrightnessExternalEnabled is false")
        suite.expect(ExtraBrightnessSupport.isScreenSupported(
            isBuiltIn: false, model: "Mac16,1", localizedName: "LG OLED HDR",
            potentialEDR: 2.5, externalEnabled: true),
                     "external HDR monitor is allowed when extraBrightnessExternalEnabled is true and EDR > threshold")
        suite.expect(ExtraBrightnessSupport.isScreenSupported(
            isBuiltIn: true, model: "Mac16,1", localizedName: "Built-in Retina Display",
            potentialEDR: 2.0, externalEnabled: false),
                     "built-in XDR MacBook panel stays supported regardless of externalEnabled toggle")

        // MARK: - Phase 3 Display Studio & HiDPI Pro Tests

        // 6. Visual scale stops picker (always includes min, max and active stop, capped at maxCount)
        let nineModes = [1024, 1280, 1440, 1600, 1680, 1920, 2048, 2560, 3008].enumerated().map { idx, w in
            DisplayStudioSupport.ModeDescriptor(
                modeID: Int32(idx + 1),
                width: w,
                height: Int((Double(w) / (16.0 / 9.0)).rounded()),
                pixelWidth: w * 2,
                pixelHeight: Int((Double(w) / (16.0 / 9.0)).rounded()) * 2,
                refreshRate: 60,
                isUsableForDesktop: true
            )
        }
        let allStops = DisplayStudioSupport.sliderStops(from: nineModes, currentMode: nineModes[4])
        let visual = DisplayStudioSupport.visualScaleStops(from: allStops, currentMode: nineModes[4], maxCount: 5)
        suite.expect(visual.count == 5, "visualScaleStops caps 9 stops cleanly to 5 visual cards")
        suite.expect(visual.first?.width == 1024 && visual.last?.width == 3008,
                     "visualScaleStops always anchors smallest and largest logical widths")
        suite.expect(visual.contains(where: { $0.width == 1680 }),
                     "visualScaleStops always preserves the currently active resolution stop")

        // 7. Multi-monitor synced brightness preserves per-display offset and clamps cleanly
        suite.expect(abs(DisplayImageSupport.syncedBrightnessLevel(current: 0.4, delta: 0.2) - 0.6) < 0.0001,
                     "syncedBrightnessLevel shifts sibling brightness by exact relative delta")
        suite.expect(DisplayImageSupport.syncedBrightnessLevel(current: 0.9, delta: 0.3) == 1.0,
                     "syncedBrightnessLevel clamps upper bound at 1.0")
        suite.expect(DisplayImageSupport.syncedBrightnessLevel(current: 0.1, delta: -0.3) == 0.0,
                     "syncedBrightnessLevel clamps lower bound at 0.0")
        suite.expect(DisplayImageSupport.syncedBrightnessLevel(current: 0.5, delta: .nan) == 0.5,
                     "syncedBrightnessLevel ignores non-finite deltas safely")

        // 8. Local solar schedule (zero GPS/network) produces sensible hemisphere-aware windows
        let saoPauloTZ = TimeZone(identifier: "America/Sao_Paulo") ?? .current
        let nycTZ = TimeZone(identifier: "America/New_York") ?? .current
        var decCal = Calendar(identifier: .gregorian)
        decCal.timeZone = saoPauloTZ
        let decDate = decCal.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 12, minute: 0)) ?? Date()
        let spDec = DisplayImageSupport.approximateSolarWindow(date: decDate, timeZone: saoPauloTZ)
        let nyDec = DisplayImageSupport.approximateSolarWindow(date: decDate, timeZone: nycTZ)
        suite.expect(spDec.sunriseMinutes < spDec.sunsetMinutes && spDec.sunsetMinutes > 18 * 60,
                     "Southern Hemisphere December sunset is after 18:00 local")
        suite.expect(nyDec.sunsetMinutes < spDec.sunsetMinutes,
                     "Northern Hemisphere December daylight is shorter than Southern Hemisphere December")
        let noonDate = decCal.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 12, minute: 0)) ?? Date()
        let midnightDate = decCal.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 23, minute: 30)) ?? Date()
        suite.expect(!DisplayImageSupport.isSolarNightActive(date: noonDate, timeZone: saoPauloTZ),
                     "Local solar schedule is inactive at local noon")
        suite.expect(DisplayImageSupport.isSolarNightActive(date: midnightDate, timeZone: saoPauloTZ),
                     "Local solar schedule is active at 23:30 local")
        suite.expect(DisplayImageSupport.formattedSolarWindow(date: noonDate, timeZone: saoPauloTZ).contains(":"),
                     "formattedSolarWindow formats HH:MM range")

        // 9. All 15 languages cover the Phase 3 DisplayStudioProStrings fields cleanly
        for lang in AppLanguage.allCases {
            let p = FeatureStrings.displayStudioPro(lang)
            let fields = [
                p.largerTextLabel, p.defaultScaleLabel, p.moreSpaceLabel,
                p.syncBrightnessToggle, p.syncBrightnessCaption,
                p.solarScheduleToggle, p.solarScheduleCaption,
                p.dummyPresetsTitle, p.dummyPresetRecord1080,
                p.dummyPresetRemote1440, p.dummyPresetSidecar43,
                p.dummyPresetUltrawide, p.instantHiDPIAutoReconnectNote,
            ]
            suite.expect(fields.allSatisfy { !$0.isEmpty && !$0.contains("\u{2014}") },
                         "Phase 3 DisplayStudioProStrings populated without em-dashes for \(lang.rawValue)")
        }
    }
}
