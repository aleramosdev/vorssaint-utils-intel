// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Pure Display Studio types and algorithms: MCCS 2.2 VCP definitions, Intel
/// IOI2C wire framing, HiDPI mode grouping, EDID override plist synthesis and
/// display profile topology matching. Zero IOKit or AppKit calls so every rule
/// is covered directly by unit tests.
enum DisplayStudioSupport {
    // MARK: - MCCS 2.2 VCP Codes

    enum VCPCode: UInt8, CaseIterable, Codable, Sendable {
        case brightness   = 0x10
        case contrast     = 0x12
        case colorPreset  = 0x14
        case redGain      = 0x16
        case greenGain    = 0x18
        case blueGain     = 0x1A
        case inputSource  = 0x60
        case audioVolume  = 0x62
        case audioMute    = 0x8D
        case powerMode    = 0xD6
        case mccsVersion  = 0xDF
        case restoreFactoryDefaults = 0x04
        case restoreColorDefaults   = 0x08
    }

    /// Common MCCS 2.2 video input source values (VCP 0x60).
    enum InputSource: UInt16, CaseIterable, Codable, Identifiable, Sendable {
        case vga1         = 0x01
        case dvi1         = 0x03
        case dvi2         = 0x04
        case displayPort1 = 0x0F
        case displayPort2 = 0x10
        case hdmi1        = 0x11
        case hdmi2        = 0x12
        case usbC1        = 0x1B
        case usbC2        = 0x19

        var id: UInt16 { rawValue }

        var defaultLabel: String {
            switch self {
            case .vga1: return "VGA"
            case .dvi1: return "DVI 1"
            case .dvi2: return "DVI 2"
            case .displayPort1: return "DisplayPort 1"
            case .displayPort2: return "DisplayPort 2"
            case .hdmi1: return "HDMI 1"
            case .hdmi2: return "HDMI 2"
            case .usbC1: return "USB-C 1"
            case .usbC2: return "USB-C 2"
            }
        }

        static func label(for rawCode: UInt16, aliases: [String: String] = [:],
                          displayFingerprint: String = "") -> String {
            let scopedKey = aliasKey(displayFingerprint: displayFingerprint, code: rawCode)
            if let custom = aliases[scopedKey]?.trimmingCharacters(in: .whitespacesAndNewlines),
               !custom.isEmpty {
                return custom
            }
            if let known = InputSource(rawValue: rawCode) {
                return known.defaultLabel
            }
            return String(format: "Input 0x%02X", rawCode)
        }

        static func aliasKey(displayFingerprint: String, code: UInt16) -> String {
            "\(displayFingerprint)#\(code)"
        }
    }

    enum ColorPreset: UInt16, CaseIterable, Codable, Identifiable, Sendable {
        case sRGB        = 0x01
        case warm5000K   = 0x04
        case neutral6500K = 0x05
        case cool7500K   = 0x06
        case cool9300K   = 0x08
        case user1       = 0x0B

        var id: UInt16 { rawValue }

        var label: String {
            switch self {
            case .sRGB: return "sRGB"
            case .warm5000K: return "5000K"
            case .neutral6500K: return "6500K"
            case .cool7500K: return "7500K"
            case .cool9300K: return "9300K"
            case .user1: return "User"
            }
        }
    }

    enum PowerMode: UInt16, CaseIterable, Codable, Identifiable, Sendable {
        case on      = 0x01
        case standby = 0x04
        case softOff = 0x05

        var id: UInt16 { rawValue }
    }

    // MARK: - Intel IOI2C Wire Framing

    /// 8-bit I2C write address (7-bit address shifted left by 1, write bit 0).
    static func i2cWriteAddress(chipAddress: UInt32 = BrightnessSupport.chipAddress) -> UInt32 {
        (chipAddress & 0x7F) << 1
    }

    /// 8-bit I2C read address (7-bit address shifted left by 1, read bit 1).
    static func i2cReadAddress(chipAddress: UInt32 = BrightnessSupport.chipAddress) -> UInt32 {
        ((chipAddress & 0x7F) << 1) | 1
    }

    /// Complete Intel IOI2C send buffer for a DDC/CI packet. Unlike IOAVService,
    /// which transmits `dataAddress` separately, `kIOI2CSimpleTransactionType`
    /// carries the source host address (`0x51`) as byte 0 of `sendBuffer`.
    static func i2cWriteFrame(dataAddress: UInt32 = BrightnessSupport.dataAddress,
                              packet: [UInt8]) -> [UInt8] {
        [UInt8(truncatingIfNeeded: dataAddress)] + packet
    }

    static func i2cWriteVCPFrame(code: VCPCode, value: UInt16) -> [UInt8] {
        i2cWriteFrame(packet: BrightnessSupport.writePacket(code: code.rawValue, value: value))
    }

    static func i2cReadVCPFrame(code: VCPCode) -> [UInt8] {
        i2cWriteFrame(packet: BrightnessSupport.readRequestPacket(code: code.rawValue))
    }

    /// Builds an EDID UUID string matching the exact byte positions inspected
    /// by `BrightnessSupport.matchScore` (offsets 0, 4, 19 and 30) so Intel
    /// `IOFramebuffer` endpoints score deterministically alongside Apple Silicon
    /// `DCPAVServiceProxy` endpoints.
    static func synthesizedEDIDUUID(vendorID: Int64?,
                                    productID: Int64?,
                                    weekOfManufacture: Int64?,
                                    yearOfManufacture: Int64?,
                                    horizontalImageSizeMM: Int64?,
                                    verticalImageSizeMM: Int64?) -> String {
        let vendorHex: String = {
            guard let vendorID, vendorID > 0 else { return "0000" }
            return String(format: "%04X", UInt16(clamping: vendorID))
        }()
        let productHex: String = {
            guard let productID, productID > 0 else { return "0000" }
            let value = UInt16(clamping: productID)
            return String(format: "%02X%02X", UInt8(value & 0xFF), UInt8(value >> 8))
        }()
        let dateHex: String = {
            guard let week = weekOfManufacture, let year = yearOfManufacture, year >= 1990 else {
                return "0000"
            }
            return String(format: "%02X%02X", UInt8(clamping: week), UInt8(clamping: year - 1990))
        }()
        let sizeHex: String = {
            guard let h = horizontalImageSizeMM, let v = verticalImageSizeMM, h > 0, v > 0 else {
                return "0000"
            }
            return String(format: "%02X%02X", UInt8(clamping: h / 10), UInt8(clamping: v / 10))
        }()
        // Positions:
        // [0..3]  vendorHex  (4 chars)
        // [4..7]  productHex (4 chars)
        // [8..18] "-0000-0000-" (11 chars -> next index is 19)
        // [19..22] dateHex   (4 chars -> next index is 23)
        // [23..29] "-00000-" (7 chars -> next index is 30)
        // [30..33] sizeHex   (4 chars)
        return "\(vendorHex)\(productHex)-0000-0000-\(dateHex)-00000-\(sizeHex)"
    }

    // MARK: - Display Modes & HiDPI Scaling

    enum Rotation: Int, CaseIterable, Codable, Identifiable, Sendable {
        case deg0   = 0
        case deg90  = 90
        case deg180 = 180
        case deg270 = 270

        var id: Int { rawValue }

        var label: String { "\(rawValue)°" }

        /// IOKit framebuffer transform option value used by `IOServiceRequestProbe`
        /// with `kIOFBSetTransform`.
        var ioFramebufferTransformOption: UInt32 {
            switch self {
            case .deg0:   return 0x0000_0400 // kIOFBSetTransform | (kIOScaleRotate0 << 16)
            case .deg90:  return 0x0001_0400 // kIOFBSetTransform | (kIOScaleRotate90 << 16)
            case .deg180: return 0x0002_0400 // kIOFBSetTransform | (kIOScaleRotate180 << 16)
            case .deg270: return 0x0003_0400 // kIOFBSetTransform | (kIOScaleRotate270 << 16)
            }
        }
    }

    struct ModeDescriptor: Equatable, Hashable, Identifiable, Codable, Sendable {
        let modeID: Int32
        let width: Int
        let height: Int
        let pixelWidth: Int
        let pixelHeight: Int
        let refreshRate: Double
        let isUsableForDesktop: Bool

        var id: String {
            "\(width)x\(height)@\(isHiDPI ? "2x" : "1x")@\(Int(refreshRate.rounded()))#\(modeID)"
        }

        var isHiDPI: Bool {
            pixelWidth > width && pixelHeight > height
        }

        var scaleFactor: Double {
            guard width > 0 else { return 1 }
            return Double(pixelWidth) / Double(width)
        }

        var aspectRatio: Double {
            guard height > 0 else { return 16.0 / 9.0 }
            return Double(width) / Double(height)
        }

        var resolutionKey: ResolutionKey {
            ResolutionKey(width: width, height: height, isHiDPI: isHiDPI)
        }

        var resolutionLabel: String {
            "\(width) × \(height)"
        }

        var refreshLabel: String {
            let rounded = refreshRate.rounded()
            if rounded <= 0 { return "60 Hz" }
            if abs(refreshRate - rounded) < 0.05 {
                return "\(Int(rounded)) Hz"
            }
            return String(format: "%.2f Hz", locale: Locale(identifier: "en_US_POSIX"), refreshRate)
        }

        var aspectLabel: String {
            Self.aspectRatioName(width: width, height: height)
        }

        static func aspectRatioName(width: Int, height: Int) -> String {
            guard width > 0, height > 0 else { return "—" }
            let ratio = Double(width) / Double(height)
            let presets: [(String, Double)] = [
                ("16:9", 16.0 / 9.0),
                ("16:10", 16.0 / 10.0),
                ("21:9", 21.0 / 9.0),
                ("32:9", 32.0 / 9.0),
                ("4:3", 4.0 / 3.0),
                ("3:2", 3.0 / 2.0),
                ("5:4", 5.0 / 4.0),
                ("9:16", 9.0 / 16.0),
                ("10:16", 10.0 / 16.0),
            ]
            if let best = presets.min(by: { abs($0.1 - ratio) < abs($1.1 - ratio) }),
               abs(best.1 - ratio) <= 0.06 {
                return best.0
            }
            let divisor = gcd(width, height)
            return "\(width / divisor):\(height / divisor)"
        }

        private static func gcd(_ a: Int, _ b: Int) -> Int {
            var x = abs(a)
            var y = abs(b)
            while y != 0 {
                let r = x % y
                x = y
                y = r
            }
            return max(1, x)
        }
    }

    struct ResolutionKey: Equatable, Hashable, Codable, Sendable {
        let width: Int
        let height: Int
        let isHiDPI: Bool
    }

    struct ResolutionOption: Equatable, Identifiable, Sendable {
        let key: ResolutionKey
        let bestMode: ModeDescriptor
        let refreshRates: [ModeDescriptor]

        var id: String { "\(key.width)x\(key.height)@\(key.isHiDPI ? "hi" : "lo")" }
        var width: Int { key.width }
        var height: Int { key.height }
        var isHiDPI: Bool { key.isHiDPI }
    }

    /// Deduplicates raw CoreGraphics modes into clean resolution stops sorted
    /// from lowest logical width to highest, prioritizing HiDPI when available
    /// and collecting all refresh rates per stop.
    static func groupedResolutions(from modes: [ModeDescriptor],
                                   preferHiDPIOnly: Bool = false,
                                   matchingAspectOf reference: ModeDescriptor? = nil) -> [ResolutionOption] {
        let usable = modes.filter { $0.isUsableForDesktop && $0.width >= 640 && $0.height >= 480 }
        let aspectFiltered: [ModeDescriptor]
        if let reference {
            let refAspect = reference.aspectRatio
            let matching = usable.filter { abs($0.aspectRatio - refAspect) <= 0.08 }
            aspectFiltered = matching.isEmpty ? usable : matching
        } else {
            aspectFiltered = usable
        }

        let hidpiFiltered: [ModeDescriptor]
        if preferHiDPIOnly {
            let onlyHi = aspectFiltered.filter(\.isHiDPI)
            hidpiFiltered = onlyHi.isEmpty ? aspectFiltered : onlyHi
        } else {
            hidpiFiltered = aspectFiltered
        }

        let grouped = Dictionary(grouping: hidpiFiltered, by: \.resolutionKey)
        return grouped.compactMap { key, entries -> ResolutionOption? in
            let sortedByHz = entries.sorted { lhs, rhs in
                if abs(lhs.refreshRate - rhs.refreshRate) > 0.05 {
                    return lhs.refreshRate > rhs.refreshRate
                }
                return lhs.pixelWidth > rhs.pixelWidth
            }
            var uniqueRates: [ModeDescriptor] = []
            for mode in sortedByHz {
                if !uniqueRates.contains(where: { abs($0.refreshRate - mode.refreshRate) < 0.25 }) {
                    uniqueRates.append(mode)
                }
            }
            guard let best = uniqueRates.first else { return nil }
            return ResolutionOption(key: key, bestMode: best, refreshRates: uniqueRates)
        }
        .sorted { lhs, rhs in
            if lhs.width != rhs.width { return lhs.width < rhs.width }
            if lhs.height != rhs.height { return lhs.height < rhs.height }
            return lhs.isHiDPI && !rhs.isHiDPI
        }
    }

    /// Continuous slider stops for a display: merges HiDPI preference per
    /// logical resolution so sliding left-to-right smoothly scales text size
    /// without duplicate HiDPI/LoDPI stops at the same logical width.
    static func sliderStops(from modes: [ModeDescriptor],
                            currentMode: ModeDescriptor?) -> [ResolutionOption] {
        let all = groupedResolutions(from: modes, preferHiDPIOnly: false, matchingAspectOf: currentMode)
        var bestByLogical: [String: ResolutionOption] = [:]
        for option in all {
            let key = "\(option.width)x\(option.height)"
            if let existing = bestByLogical[key] {
                if option.isHiDPI && !existing.isHiDPI {
                    bestByLogical[key] = option
                }
            } else {
                bestByLogical[key] = option
            }
        }
        return bestByLogical.values.sorted { lhs, rhs in
            if lhs.width != rhs.width { return lhs.width < rhs.width }
            return lhs.height < rhs.height
        }
    }

    static func sliderIndex(for current: ModeDescriptor?, in stops: [ResolutionOption]) -> Int {
        guard let current, !stops.isEmpty else { return 0 }
        if let exact = stops.firstIndex(where: { $0.width == current.width && $0.height == current.height }) {
            return exact
        }
        let nearest = stops.enumerated().min { lhs, rhs in
            abs(lhs.element.width - current.width) < abs(rhs.element.width - current.width)
        }
        return nearest?.offset ?? 0
    }

    /// Selects up to `maxCount` evenly-spaced visual scale cards (Larger Text
    /// ↔ Default ↔ More Space) matching Apple's macOS Displays Settings picker,
    /// always including the first, last and active resolution stops.
    static func visualScaleStops(from stops: [ResolutionOption],
                                 currentMode: ModeDescriptor?,
                                 maxCount: Int = 5) -> [ResolutionOption] {
        guard maxCount >= 2, stops.count > maxCount else { return stops }
        var indices = Set<Int>([0, stops.count - 1])
        let currentIdx = sliderIndex(for: currentMode, in: stops)
        indices.insert(currentIdx)
        let step = Double(stops.count - 1) / Double(maxCount - 1)
        for slot in 1..<(maxCount - 1) {
            let candidate = min(stops.count - 1, max(0, Int((Double(slot) * step).rounded())))
            indices.insert(candidate)
        }
        while indices.count > maxCount {
            // Drop the interior non-current index closest to a neighbor.
            let sorted = indices.sorted()
            var bestDrop: Int?
            var smallestGap = Int.max
            for pos in 1..<(sorted.count - 1) {
                let idx = sorted[pos]
                if idx == currentIdx { continue }
                let gap = min(idx - sorted[pos - 1], sorted[pos + 1] - idx)
                if gap < smallestGap {
                    smallestGap = gap
                    bestDrop = idx
                }
            }
            if let drop = bestDrop {
                indices.remove(drop)
            } else {
                break
            }
        }
        return indices.sorted().map { stops[$0] }
    }

    /// Maximum safe 2× HiDPI backing dimensions to avoid generating unsafe
    /// 8K/10K framebuffer modes (`native >= 3840` × 2) on macOS/Intel GPUs.
    static let maxSafeHiDPIBackingWidth = 6144
    static let maxSafeHiDPIBackingHeight = 3456

    /// Recommended logical HiDPI widths for a given native panel size so users
    /// on 1080p, 1440p, ultrawide or 4K monitors get crisp Retina stops without
    /// unsafe 8K/10K 2× backing dimensions.
    static func recommendedHiDPIResolutions(nativeWidth: Int, nativeHeight: Int) -> [(width: Int, height: Int)] {
        guard nativeWidth > 0, nativeHeight > 0 else { return [] }
        let ratio = Double(nativeWidth) / Double(nativeHeight)
        let candidateWidths: [Int]
        if ratio > 3.0 {
            // 32:9 Super-Ultrawide (e.g. 5120x1440)
            candidateWidths = [2560, 2880, 3072]
        } else if ratio > 2.1 {
            // 21:9 Ultrawide (e.g. 2560x1080, 3440x1440)
            candidateWidths = [1680, 1920, 2048, 2240, 2560, 2880, 3008]
        } else if ratio < 1.65 && ratio > 1.5 {
            // 16:10
            candidateWidths = [1280, 1440, 1680, 1920, 2048, 2304, 2560]
        } else {
            // 16:9 standard (1080p, 1440p, 4K)
            candidateWidths = [1280, 1440, 1600, 1680, 1920, 2048, 2304, 2560, 3008]
        }
        var results: [(Int, Int)] = []
        for w in candidateWidths where w <= nativeWidth && w < 3840 && w * 2 <= maxSafeHiDPIBackingWidth {
            let rawHeight = Int((Double(w) / ratio).rounded())
            // Keep even pixel heights for DisplayPort/HDMI scalers.
            let h = rawHeight - (rawHeight % 2)
            guard h >= 480, h * 2 <= maxSafeHiDPIBackingHeight else { continue }
            if !results.contains(where: { $0.0 == w && $0.1 == h }) {
                results.append((w, h))
            }
        }
        if nativeWidth < 3840,
           nativeWidth * 2 <= maxSafeHiDPIBackingWidth,
           nativeHeight * 2 <= maxSafeHiDPIBackingHeight,
           !results.contains(where: { $0.0 == nativeWidth && $0.1 == nativeHeight }) {
            results.append((nativeWidth, nativeHeight))
        }
        return results
    }

    // MARK: - Native EDID / HiDPI Override Plist Generator

    struct EDIDOverrideSpec: Equatable, Sendable {
        let vendorID: UInt32
        let productID: UInt32
        let productName: String
        let logicalResolutions: [(width: Int, height: Int)]
        var customResolutions: [DisplayEDIDSupport.CustomOverrideResolution] = []
        var forceRGB: Bool = false
        var rawEDIDData: Data? = nil

        static func == (lhs: EDIDOverrideSpec, rhs: EDIDOverrideSpec) -> Bool {
            lhs.vendorID == rhs.vendorID
                && lhs.productID == rhs.productID
                && lhs.productName == rhs.productName
                && lhs.forceRGB == rhs.forceRGB
                && lhs.rawEDIDData == rhs.rawEDIDData
                && lhs.customResolutions == rhs.customResolutions
                && lhs.logicalResolutions.count == rhs.logicalResolutions.count
                && zip(lhs.logicalResolutions, rhs.logicalResolutions).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 }
        }

        /// Strictly validated hex folder name (`DisplayVendorID-1e6d`).
        var vendorDirectoryName: String? {
            guard vendorID > 0, vendorID <= 0xFFFF else { return nil }
            return String(format: "DisplayVendorID-%x", vendorID)
        }

        /// Strictly validated hex file name (`DisplayProductID-5b55`).
        var productFileName: String? {
            guard productID > 0, productID <= 0xFFFF else { return nil }
            return String(format: "DisplayProductID-%x", productID)
        }

        var overrideFilePath: String? {
            guard let dir = vendorDirectoryName, let file = productFileName else { return nil }
            return "/Library/Displays/Contents/Resources/Overrides/\(dir)/\(file)"
        }
    }

    /// Encodes a single `scale-resolutions` entry in macOS DisplayServices
    /// format: big-endian 32-bit width, height, flags (`0x00000001`), and when
    /// `hidpi` is true, the `0x00200000` HiDPI marker at bytes 12..15.
    static func encodeScaleResolutionEntry(width: Int, height: Int, hidpi: Bool) -> Data? {
        guard width > 0, height > 0, width <= 15_360, height <= 8_640 else { return nil }
        var bytes = Data(capacity: hidpi ? 16 : 12)
        var w = UInt32(width).bigEndian
        var h = UInt32(height).bigEndian
        var flags = UInt32(1).bigEndian
        withUnsafeBytes(of: &w) { bytes.append(contentsOf: $0) }
        withUnsafeBytes(of: &h) { bytes.append(contentsOf: $0) }
        withUnsafeBytes(of: &flags) { bytes.append(contentsOf: $0) }
        if hidpi {
            var hiFlag = UInt32(0x0020_0000).bigEndian
            withUnsafeBytes(of: &hiFlag) { bytes.append(contentsOf: $0) }
        }
        return bytes
    }

    /// Generates a valid XML plist for `/Library/Displays/Contents/Resources/Overrides/`.
    /// Adds both 2x (physical) HiDPI entries and 1x logical entries for every
    /// requested resolution so macOS registers HiDPI modes cleanly on Intel,
    /// Hackintosh and Apple Silicon displays.
    static func buildEDIDOverridePlistData(spec: EDIDOverrideSpec) -> Data? {
        guard spec.vendorDirectoryName != nil, spec.productFileName != nil else { return nil }
        var entries: [Data] = []
        var seen = Set<String>()
        let explicit = spec.customResolutions.isEmpty
            ? spec.logicalResolutions.map { DisplayEDIDSupport.CustomOverrideResolution(width: $0.width, height: $0.height, hidpi: true) }
            : spec.customResolutions
        for res in explicit {
            let key = "\(res.width)x\(res.height)@\(res.hidpi)"
            guard seen.insert(key).inserted else { continue }
            let safe2x = res.width < 3840
                && res.width * 2 <= maxSafeHiDPIBackingWidth
                && res.height * 2 <= maxSafeHiDPIBackingHeight
            if res.hidpi, safe2x,
               let hi2x = encodeScaleResolutionEntry(width: res.width * 2, height: res.height * 2, hidpi: true) {
                entries.append(hi2x)
            }
            if let lo1x = encodeScaleResolutionEntry(width: res.width, height: res.height, hidpi: false) {
                entries.append(lo1x)
            }
        }
        guard !entries.isEmpty || spec.forceRGB else { return nil }
        let safeName = spec.productName.trimmingCharacters(in: .whitespacesAndNewlines)
        var dict: [String: Any] = [
            "DisplayProductName": safeName.isEmpty ? "HiDPI Display" : safeName,
            "DisplayVendorID": Int(spec.vendorID),
            "DisplayProductID": Int(spec.productID),
        ]
        if !entries.isEmpty {
            dict["scale-resolutions"] = entries
        }
        if spec.forceRGB {
            dict["DisplayPixelEncoding"] = 0
            if let raw = spec.rawEDIDData, let patched = DisplayEDIDSupport.patchForceRGB(raw) {
                dict["IODisplayEDID"] = patched
            }
        }
        return try? PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
    }

    /// Verifies that an override destination path strictly resides under
    /// `/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-<hex>/DisplayProductID-<hex>`
    /// with zero shell metacharacters or path traversal.
    static func isSafeOverridePath(_ path: String) -> Bool {
        let pattern = #"\A/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-[0-9a-f]{1,4}/DisplayProductID-[0-9a-f]{1,4}\z"#
        return path.range(of: pattern, options: .regularExpression) != nil
    }

    // MARK: - Display Profiles & Topology Matching

    enum ImageFilterMode: String, CaseIterable, Codable, Identifiable, Sendable {
        case none
        case grayscale
        case nightRed
        case invert
        case blackout

        var id: String { rawValue }
    }

    struct DisplayImageAdjustment: Equatable, Codable, Sendable {
        var colorTemperatureKelvin: Double = 6500 // 2700...9500
        var gamma: Double = 1.0                   // 0.70...2.20
        var contrast: Double = 1.0                // 0.50...1.60
        var blackLevel: Double = 0.0              // 0.00...0.30
        var softwareBrightness: Double = 1.0      // 0.05...1.00 (sub-zero dimming multiplier)
        var redGain: Double = 1.0                 // 0.50...1.20
        var greenGain: Double = 1.0               // 0.50...1.20
        var blueGain: Double = 1.0                // 0.50...1.20
        var filterMode: ImageFilterMode = .none

        static let neutral = DisplayImageAdjustment()

        init(colorTemperatureKelvin: Double = 6500,
             gamma: Double = 1.0,
             contrast: Double = 1.0,
             blackLevel: Double = 0.0,
             softwareBrightness: Double = 1.0,
             redGain: Double = 1.0,
             greenGain: Double = 1.0,
             blueGain: Double = 1.0,
             filterMode: ImageFilterMode = .none) {
            self.colorTemperatureKelvin = colorTemperatureKelvin
            self.gamma = gamma
            self.contrast = contrast
            self.blackLevel = blackLevel
            self.softwareBrightness = softwareBrightness
            self.redGain = redGain
            self.greenGain = greenGain
            self.blueGain = blueGain
            self.filterMode = filterMode
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            colorTemperatureKelvin = try c.decodeIfPresent(Double.self, forKey: .colorTemperatureKelvin) ?? 6500
            gamma = try c.decodeIfPresent(Double.self, forKey: .gamma) ?? 1.0
            contrast = try c.decodeIfPresent(Double.self, forKey: .contrast) ?? 1.0
            blackLevel = try c.decodeIfPresent(Double.self, forKey: .blackLevel) ?? 0.0
            softwareBrightness = try c.decodeIfPresent(Double.self, forKey: .softwareBrightness) ?? 1.0
            redGain = try c.decodeIfPresent(Double.self, forKey: .redGain) ?? 1.0
            greenGain = try c.decodeIfPresent(Double.self, forKey: .greenGain) ?? 1.0
            blueGain = try c.decodeIfPresent(Double.self, forKey: .blueGain) ?? 1.0
            filterMode = try c.decodeIfPresent(ImageFilterMode.self, forKey: .filterMode) ?? .none
        }

        var isNeutral: Bool {
            abs(colorTemperatureKelvin - 6500) < 1
                && abs(gamma - 1.0) < 0.005
                && abs(contrast - 1.0) < 0.005
                && abs(blackLevel) < 0.005
                && abs(softwareBrightness - 1.0) < 0.005
                && abs(redGain - 1.0) < 0.005
                && abs(greenGain - 1.0) < 0.005
                && abs(blueGain - 1.0) < 0.005
                && filterMode == .none
        }

        func sanitized() -> DisplayImageAdjustment {
            DisplayImageAdjustment(
                colorTemperatureKelvin: min(max(colorTemperatureKelvin, 2700), 9500),
                gamma: min(max(gamma, 0.70), 2.20),
                contrast: min(max(contrast, 0.50), 1.60),
                blackLevel: min(max(blackLevel, 0.0), 0.30),
                softwareBrightness: min(max(softwareBrightness, 0.05), 1.0),
                redGain: min(max(redGain, 0.50), 1.20),
                greenGain: min(max(greenGain, 0.50), 1.20),
                blueGain: min(max(blueGain, 0.50), 1.20),
                filterMode: filterMode
            )
        }
    }

    struct DisplayProfileEntry: Equatable, Codable, Sendable {
        var fingerprint: String
        var displayName: String
        var width: Int
        var height: Int
        var isHiDPI: Bool
        var refreshRate: Double
        var rotation: Rotation
        var originX: Int
        var originY: Int
        var isMain: Bool
        var brightness: Double?
        var contrast: Double?
        var inputSource: UInt16?
        var imageAdjustment: DisplayImageAdjustment?
    }

    struct DisplayProfile: Equatable, Identifiable, Codable, Sendable {
        var id: UUID
        var name: String
        var topologySignature: String
        var autoApply: Bool
        var entries: [DisplayProfileEntry]
        var updatedAt: Date

        init(id: UUID = UUID(),
             name: String,
             topologySignature: String,
             autoApply: Bool = false,
             entries: [DisplayProfileEntry],
             updatedAt: Date = Date()) {
            self.id = id
            self.name = name
            self.topologySignature = topologySignature
            self.autoApply = autoApply
            self.entries = entries
            self.updatedAt = updatedAt
        }
    }

    /// Canonical, order-independent topology signature from connected display
    /// fingerprints so plugging monitors into different ports still matches.
    static func topologySignature(fingerprints: [String]) -> String {
        fingerprints
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .sorted()
            .joined(separator: "|")
    }

    /// Finds the most recently updated auto-apply profile matching the current
    /// monitor topology signature.
    static func matchingAutoProfile(in profiles: [DisplayProfile],
                                    forTopology signature: String) -> DisplayProfile? {
        guard !signature.isEmpty else { return nil }
        return profiles
            .filter { $0.autoApply && $0.topologySignature == signature }
            .sorted { $0.updatedAt > $1.updatedAt }
            .first
    }

    static func encodeProfiles(_ profiles: [DisplayProfile]) -> Data? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(profiles)
    }

    static func decodeProfiles(from data: Data?) -> [DisplayProfile] {
        guard let data, !data.isEmpty else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([DisplayProfile].self, from: data)) ?? []
    }

    static func encodeInputAliases(_ aliases: [String: String]) -> Data? {
        try? JSONEncoder().encode(aliases)
    }

    static func decodeInputAliases(from data: Data?) -> [String: String] {
        guard let data, !data.isEmpty else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }
}
