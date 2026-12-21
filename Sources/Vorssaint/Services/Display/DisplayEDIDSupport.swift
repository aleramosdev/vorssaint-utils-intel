// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Pure EDID 1.3/1.4 + CEA-861 binary parser, checksum validator, Force-RGB
/// (YCbCr TV-mode strip) patcher and custom HiDPI/LoDPI resolution builder.
/// Works identically on Intel/Hackintosh and Apple Silicon displays.
enum DisplayEDIDSupport {
    struct CustomOverrideResolution: Codable, Equatable, Hashable, Identifiable, Sendable {
        let width: Int
        let height: Int
        let hidpi: Bool

        var id: String { "\(width)x\(height)@\(hidpi ? "2x" : "1x")" }
        var label: String { "\(width) × \(height)\(hidpi ? " HiDPI" : " 1x")" }
    }

    struct ParsedEDID: Equatable, Sendable {
        let rawBytes: Data
        let manufacturerPNP: String
        let vendorID: UInt16
        let productID: UInt16
        let serialNumber: UInt32
        let manufactureWeek: Int
        let manufactureYear: Int
        let edidVersion: String
        let isDigital: Bool
        let colorBitDepth: Int?
        let supportsYCbCr: Bool
        let physicalWidthCM: Int
        let physicalHeightCM: Int
        let displayName: String?
        let nativeTimingWidth: Int?
        let nativeTimingHeight: Int?
        let extensionCount: Int
        let checksumsValid: Bool

        /// EDID 1.4 uses `week == 0xFF` to indicate that `manufactureYear` is
        /// the model year rather than a specific week of manufacture.
        var isModelYear: Bool { manufactureWeek == 0xFF }

        var manufactureDateLabel: String {
            if isModelYear {
                return "Model \(manufactureYear)"
            }
            if manufactureWeek > 0 && manufactureWeek <= 54 {
                return "\(manufactureYear) W\(manufactureWeek)"
            }
            return "\(manufactureYear)"
        }

        var diagonalInches: Double? {
            guard physicalWidthCM > 0, physicalHeightCM > 0 else { return nil }
            let diagCM = hypot(Double(physicalWidthCM), Double(physicalHeightCM))
            let inches = diagCM / 2.54
            return (inches >= 5.0 && inches <= 120.0) ? inches : nil
        }

        func computedPPI(pixelWidth: Int, pixelHeight: Int) -> Int? {
            guard let diag = diagonalInches, diag > 1, pixelWidth > 0, pixelHeight > 0 else { return nil }
            let diagPx = hypot(Double(pixelWidth), Double(pixelHeight))
            return Int((diagPx / diag).rounded())
        }

        var hexDump: String {
            let bytes = [UInt8](rawBytes)
            var lines: [String] = []
            for offset in stride(from: 0, to: bytes.count, by: 16) {
                let slice = bytes[offset..<min(offset + 16, bytes.count)]
                let hex = slice.map { String(format: "%02X", $0) }.joined(separator: " ")
                lines.append(String(format: "%04X: %@", offset, hex))
            }
            return lines.joined(separator: "\n")
        }
    }

    private static let edidHeader: [UInt8] = [0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00]

    static func verifyChecksums(_ data: Data) -> Bool {
        guard data.count >= 128, data.count % 128 == 0 else { return false }
        let bytes = [UInt8](data)
        for blockStart in stride(from: 0, to: bytes.count, by: 128) {
            var sum: UInt32 = 0
            for i in blockStart..<(blockStart + 128) {
                sum += UInt32(bytes[i])
            }
            if (sum & 0xFF) != 0 { return false }
        }
        return true
    }

    static func parse(_ data: Data) -> ParsedEDID? {
        guard data.count >= 128 else { return nil }
        let bytes = [UInt8](data)
        guard Array(bytes[0..<8]) == edidHeader else { return nil }

        // Bytes 8..9: Big-endian 5-bit compressed PNP manufacturer ID
        let rawVendor = (UInt16(bytes[8]) << 8) | UInt16(bytes[9])
        let c1 = Int((rawVendor >> 10) & 0x1F)
        let c2 = Int((rawVendor >> 5) & 0x1F)
        let c3 = Int(rawVendor & 0x1F)
        func pnpChar(_ v: Int) -> Character {
            guard v >= 1, v <= 26, let scalar = UnicodeScalar(64 + v) else { return "?" }
            return Character(scalar)
        }
        let pnp = String([pnpChar(c1), pnpChar(c2), pnpChar(c3)])

        // Bytes 10..11: Little-endian product ID; bytes 12..15: serial
        let productID = UInt16(bytes[10]) | (UInt16(bytes[11]) << 8)
        let serial = UInt32(bytes[12])
            | (UInt32(bytes[13]) << 8)
            | (UInt32(bytes[14]) << 16)
            | (UInt32(bytes[15]) << 24)

        let week = Int(bytes[16])
        let year = 1990 + Int(bytes[17])
        let version = "\(bytes[18]).\(bytes[19])"

        let videoInput = bytes[20]
        let isDigital = (videoInput & 0x80) != 0
        var bitDepth: Int?
        if isDigital, bytes[18] == 1 && bytes[19] >= 4 {
            let depthCode = (videoInput >> 4) & 0x07
            switch depthCode {
            case 1: bitDepth = 6
            case 2: bitDepth = 8
            case 3: bitDepth = 10
            case 4: bitDepth = 12
            case 5: bitDepth = 14
            case 6: bitDepth = 16
            default: bitDepth = nil
            }
        }

        let widthCM = Int(bytes[21])
        let heightCM = Int(bytes[22])

        // Byte 24 (0x18): bits 4..3 indicate supported digital color encoding
        // (00 = RGB 4:4:4 only; 01 = RGB + YCrCb 4:4:4; 10 = RGB + YCrCb 4:2:2; 11 = all)
        var supportsYCbCr = isDigital && ((bytes[24] & 0x18) != 0)

        // Detailed Timing Descriptor #1 (bytes 54..71) for native panel resolution
        var nativeW: Int?
        var nativeH: Int?
        let pixelClock = UInt16(bytes[54]) | (UInt16(bytes[55]) << 8)
        if pixelClock != 0 {
            let hActive = Int(bytes[56]) | (Int(bytes[58] & 0xF0) << 4)
            let vActive = Int(bytes[59]) | (Int(bytes[61] & 0xF0) << 4)
            if hActive >= 640, vActive >= 480 {
                nativeW = hActive
                nativeH = vActive
            }
        }

        // 18-byte descriptor blocks (offsets 54, 72, 90, 108) for Display Name (tag 0xFC)
        var displayName: String?
        for descStart in stride(from: 54, through: 108, by: 18) {
            if bytes[descStart] == 0 && bytes[descStart + 1] == 0
                && bytes[descStart + 2] == 0 && bytes[descStart + 3] == 0xFC {
                let textBytes = bytes[(descStart + 5)..<(descStart + 18)]
                let raw = String(bytes: textBytes, encoding: .ascii)?
                    .components(separatedBy: "\n").first?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if let raw, !raw.isEmpty {
                    displayName = raw
                    break
                }
            }
        }

        // Check CEA-861 / CTA-861 extension blocks for YCbCr 4:4:4 / 4:2:2 flags
        let extCount = Int(bytes[126])
        let totalBlocks = data.count / 128
        if totalBlocks > 1 {
            for blockIdx in 1..<totalBlocks {
                let start = blockIdx * 128
                if bytes[start] == 0x02 { // CEA-861 tag
                    if (bytes[start + 3] & 0x30) != 0 {
                        supportsYCbCr = true
                    }
                }
            }
        }

        return ParsedEDID(
            rawBytes: data,
            manufacturerPNP: pnp,
            vendorID: rawVendor,
            productID: productID,
            serialNumber: serial,
            manufactureWeek: week,
            manufactureYear: year,
            edidVersion: version,
            isDigital: isDigital,
            colorBitDepth: bitDepth,
            supportsYCbCr: supportsYCbCr,
            physicalWidthCM: widthCM,
            physicalHeightCM: heightCM,
            displayName: displayName,
            nativeTimingWidth: nativeW,
            nativeTimingHeight: nativeH,
            extensionCount: extCount,
            checksumsValid: verifyChecksums(data)
        )
    }

    /// Produces a valid Force-RGB EDID patch from live monitor EDID bytes by
    /// clearing YCbCr color encoding flags in both the EDID base block (`0x18`)
    /// and any CEA-861 HDMI extension blocks (byte 3 bits 4–5), then recomputing
    /// exact modulo-256 checksums for every 128-byte block.
    static func patchForceRGB(_ data: Data) -> Data? {
        guard data.count >= 128, data.count % 128 == 0 else { return nil }
        var bytes = [UInt8](data)
        guard Array(bytes[0..<8]) == edidHeader else { return nil }

        // Force base block byte 0x18 bits 4..3 = 00 (RGB 4:4:4 only)
        if (bytes[20] & 0x80) != 0 {
            bytes[24] &= ~0x18
        }
        recomputeChecksum(&bytes, blockStart: 0)

        // Patch any 128-byte CEA-861 extension blocks to strip YCbCr 4:4:4 & 4:2:2
        let blockCount = bytes.count / 128
        if blockCount > 1 {
            for blockIdx in 1..<blockCount {
                let start = blockIdx * 128
                if bytes[start] == 0x02 {
                    bytes[start + 3] &= ~0x30
                }
                recomputeChecksum(&bytes, blockStart: start)
            }
        }

        return Data(bytes)
    }

    private static func recomputeChecksum(_ bytes: inout [UInt8], blockStart: Int) {
        guard blockStart + 128 <= bytes.count else { return }
        var sum: UInt32 = 0
        for i in blockStart..<(blockStart + 127) {
            sum += UInt32(bytes[i])
        }
        bytes[blockStart + 127] = UInt8((256 - (sum & 0xFF)) & 0xFF)
    }

    /// Builds recommended custom HiDPI resolutions for both internal displays
    /// (including Notch-Free 16:10 variants for MacBook panels) and external
    /// monitors across 16:9, 16:10, 21:9, 32:9 and 4:3/3:2 panels.
    static func suggestedOverrideResolutions(nativeWidth: Int,
                                             nativeHeight: Int,
                                             isBuiltIn: Bool) -> [CustomOverrideResolution] {
        var list = DisplayStudioSupport.recommendedHiDPIResolutions(
            nativeWidth: nativeWidth,
            nativeHeight: nativeHeight
        ).map { CustomOverrideResolution(width: $0.width, height: $0.height, hidpi: true) }

        // Built-in MacBook / notched displays benefit from clean 16:10 notch-free stops
        if isBuiltIn, nativeWidth > 0, nativeHeight > 0 {
            let ratio = Double(nativeWidth) / Double(nativeHeight)
            if ratio < 1.58 && ratio > 1.48 {
                let notchFreeWidths = [1280, 1440, 1512, 1680, 1728, 1920, 2048]
                for w in notchFreeWidths where w <= nativeWidth {
                    let h = Int((Double(w) * 10.0 / 16.0).rounded())
                    let evenH = h - (h % 2)
                    let item = CustomOverrideResolution(width: w, height: evenH, hidpi: true)
                    if !list.contains(item) {
                        list.append(item)
                    }
                }
            }
        }

        return list.sorted { lhs, rhs in
            if lhs.width != rhs.width { return lhs.width < rhs.width }
            if lhs.height != rhs.height { return lhs.height < rhs.height }
            return lhs.hidpi && !rhs.hidpi
        }
    }
}
