// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Pure math and data models for Display Studio Phase 2: Kelvin color temperature,
/// gamma/contrast/black-point transfer curves, Adobe/DaVinci `.cube` 3D LUT
/// parsing, evening color schedule evaluation and virtual display presets.
enum DisplayImageSupport {
    // MARK: - Color Temperature (Kelvin -> Linear RGB Multipliers)

    /// Converts a color temperature in Kelvin (`2700K`..`9500K`) into normalized
    /// RGB multipliers anchored so `6500K` returns `(1.0, 1.0, 1.0)`.
    static func kelvinToRGBMultipliers(_ kelvin: Double) -> (red: Float, green: Float, blue: Float) {
        let clamped = min(max(kelvin, 2700), 9500)
        if abs(clamped - 6500) < 1 {
            return (1.0, 1.0, 1.0)
        }
        let temp = clamped / 100.0
        let r: Double
        let g: Double
        let b: Double

        if temp <= 66.0 {
            r = 255.0
            g = 99.4708025861 * log(temp) - 161.1195681661
            if temp <= 19.0 {
                b = 0.0
            } else {
                b = 138.5177312231 * log(temp - 10.0) - 305.0447927307
            }
        } else {
            r = 329.698727446 * pow(temp - 60.0, -0.1332047592)
            g = 288.1221695283 * pow(temp - 60.0, -0.0755148492)
            b = 255.0
        }

        let nr = min(max(r / 255.0, 0.0), 1.0)
        let ng = min(max(g / 255.0, 0.0), 1.0)
        let nb = min(max(b / 255.0, 0.0), 1.0)
        let peak = max(nr, max(ng, nb), 0.001)
        return (Float(nr / peak), Float(ng / peak), Float(nb / peak))
    }

    // MARK: - Gamma Transfer Table Synthesis

    struct RGBTransferTables: Equatable, Sendable {
        let red: [Float]
        let green: [Float]
        let blue: [Float]
    }

    /// Computes adjusted RGB gamma transfer tables from an untouched baseline
    /// curve, combining Kelvin temperature, gamma exponent, software contrast,
    /// black point, per-channel gains, visual filters and optional 1D LUT curve.
    static func computeTransferTables(
        baselineRed: [Float],
        baselineGreen: [Float],
        baselineBlue: [Float],
        adjustment rawAdjustment: DisplayStudioSupport.DisplayImageAdjustment,
        lutDiagonal: CubeLUT.DiagonalCurve? = nil
    ) -> RGBTransferTables {
        let count = min(baselineRed.count, min(baselineGreen.count, baselineBlue.count))
        guard count > 0 else {
            return RGBTransferTables(red: [], green: [], blue: [])
        }

        let adj = rawAdjustment.sanitized()
        if adj.filterMode == .blackout {
            let zero = [Float](repeating: 0, count: count)
            return RGBTransferTables(red: zero, green: zero, blue: zero)
        }

        if adj.isNeutral, lutDiagonal == nil {
            return RGBTransferTables(
                red: Array(baselineRed.prefix(count)),
                green: Array(baselineGreen.prefix(count)),
                blue: Array(baselineBlue.prefix(count))
            )
        }

        let kelvinRGB = kelvinToRGBMultipliers(adj.colorTemperatureKelvin)
        let dim = Float(adj.softwareBrightness)
        let redGain = Float(adj.redGain) * kelvinRGB.red * dim
        let greenGain: Float
        let blueGain: Float
        if adj.filterMode == .nightRed {
            greenGain = Float(adj.greenGain) * kelvinRGB.green * 0.14 * dim
            blueGain = 0.0
        } else {
            greenGain = Float(adj.greenGain) * kelvinRGB.green * dim
            blueGain = Float(adj.blueGain) * kelvinRGB.blue * dim
        }

        let invGamma = 1.0 / adj.gamma
        let contrast = adj.contrast
        let blackLevel = adj.blackLevel
        let invert = adj.filterMode == .invert

        func transform(_ sample: Float, gain: Float, lutChannel: [Float]?,
                       domainMin: Float, domainMax: Float) -> Float {
            var v = Double(min(max(sample, 0), 1))
            if invert { v = 1.0 - v }
            // Gamma curve
            if abs(adj.gamma - 1.0) >= 0.001 {
                v = pow(max(v, 0.0), invGamma)
            }
            // Software contrast around midpoint 0.5
            if abs(contrast - 1.0) >= 0.001 {
                v = (v - 0.5) * contrast + 0.5
            }
            // Black level lift
            if blackLevel > 0.0001 {
                v = blackLevel + v * (1.0 - blackLevel)
            }
            v = min(max(v, 0.0), 1.0)
            // Optional 1D/diagonal LUT sampling with DOMAIN_MIN / DOMAIN_MAX normalization
            if let lutChannel, lutChannel.count >= 2 {
                let span = Double(domainMax - domainMin)
                let normalizedInput: Double
                if span > 1e-6 {
                    normalizedInput = min(max((v - Double(domainMin)) / span, 0.0), 1.0)
                } else {
                    normalizedInput = v
                }
                let scaled = normalizedInput * Double(lutChannel.count - 1)
                let lo = Int(floor(scaled))
                let hi = min(lo + 1, lutChannel.count - 1)
                let frac = scaled - Double(lo)
                v = Double(lutChannel[lo]) * (1.0 - frac) + Double(lutChannel[hi]) * frac
            }
            let out = Float(v) * gain
            return min(max(out.isFinite ? out : 0, 0), 1)
        }

        var outR = [Float](repeating: 0, count: count)
        var outG = [Float](repeating: 0, count: count)
        var outB = [Float](repeating: 0, count: count)

        let dMin = lutDiagonal?.domainMin ?? (0, 0, 0)
        let dMax = lutDiagonal?.domainMax ?? (1, 1, 1)

        // Note: `.grayscale` desaturation is handled via CoreGraphics
        // `CGDisplayForceToGray` in `DisplayImageEngine` because 1D transfer
        // tables cannot cross-mix RGB channels.
        for i in 0..<count {
            outR[i] = transform(baselineRed[i], gain: redGain, lutChannel: lutDiagonal?.red,
                                domainMin: dMin.0, domainMax: dMax.0)
            outG[i] = transform(baselineGreen[i], gain: greenGain, lutChannel: lutDiagonal?.green,
                                domainMin: dMin.1, domainMax: dMax.1)
            outB[i] = transform(baselineBlue[i], gain: blueGain, lutChannel: lutDiagonal?.blue,
                                domainMin: dMin.2, domainMax: dMax.2)
        }

        return RGBTransferTables(red: outR, green: outG, blue: outB)
    }

    // MARK: - Evening & Local Solar Schedule

    static func isEveningScheduleActive(hour: Int, startHour: Int, endHour: Int) -> Bool {
        let h = ((hour % 24) + 24) % 24
        let start = ((startHour % 24) + 24) % 24
        let end = ((endHour % 24) + 24) % 24
        if start == end { return false }
        if start < end {
            return h >= start && h < end
        }
        return h >= start || h < end
    }

    /// Clamps a sibling display's brightness after applying a relative delta
    /// from the display the user just adjusted (preserving per-monitor offsets).
    static func syncedBrightnessLevel(current: Double, delta: Double) -> Double {
        guard current.isFinite, delta.isFinite else { return min(max(current.isFinite ? current : 0.5, 0), 1) }
        return min(max(current + delta, 0), 1)
    }

    /// Estimates local sunrise and sunset (minutes since midnight) purely from
    /// day-of-year and time-zone hemisphere — zero GPS, zero network requests.
    static func approximateSolarWindow(date: Date = Date(),
                                       timeZone: TimeZone = .current) -> (sunriseMinutes: Int, sunsetMinutes: Int) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let dayOfYear = cal.ordinality(of: .day, in: .year, for: date) ?? 172
        let latitudeDeg = estimatedLatitudeDegrees(for: timeZone.identifier)
        let latRad = latitudeDeg * .pi / 180.0
        // Solar declination approximation (Cooper's equation)
        let declinationDeg = 23.44 * sin((2.0 * .pi / 365.0) * Double(dayOfYear - 81))
        let declRad = declinationDeg * .pi / 180.0
        let cosHourAngle = min(max(-tan(latRad) * tan(declRad), -0.95), 0.95)
        let halfDayHours = acos(cosHourAngle) * 180.0 / .pi / 15.0
        let sunriseMinutes = max(240, min(540, Int(((12.0 - halfDayHours) * 60.0).rounded())))
        let sunsetMinutes = max(900, min(1320, Int(((12.0 + halfDayHours) * 60.0).rounded())))
        return (sunriseMinutes, sunsetMinutes)
    }

    static func isSolarNightActive(date: Date = Date(), timeZone: TimeZone = .current) -> Bool {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let comps = cal.dateComponents([.hour, .minute], from: date)
        let nowMinutes = (comps.hour ?? 12) * 60 + (comps.minute ?? 0)
        let window = approximateSolarWindow(date: date, timeZone: timeZone)
        return nowMinutes < window.sunriseMinutes || nowMinutes >= window.sunsetMinutes
    }

    static func formattedSolarWindow(date: Date = Date(), timeZone: TimeZone = .current) -> String {
        let w = approximateSolarWindow(date: date, timeZone: timeZone)
        let fmt: (Int) -> String = { mins in
            String(format: "%02d:%02d", mins / 60, mins % 60)
        }
        return "\(fmt(w.sunsetMinutes)) – \(fmt(w.sunriseMinutes))"
    }

    private static func estimatedLatitudeDegrees(for timeZoneID: String) -> Double {
        let lower = timeZoneID.lowercased()
        let southernHints = [
            "sao_paulo", "rio_branco", "manaus", "fortaleza", "recife", "bahia", "belem",
            "campo_grande", "cuiaba", "porto_velho", "araguaina", "maceio", "santarem",
            "buenos_aires", "argentina", "montevideo", "santiago", "asuncion", "lima",
            "la_paz", "australia", "auckland", "johannesburg", "cape_town", "harare",
            "luanda", "maputo", "antananarivo", "windhoek", "jakarta", "makassar",
        ]
        if southernHints.contains(where: { lower.contains($0) }) {
            return -25.0
        }
        return 38.0
    }

    // MARK: - .cube 3D & 1D LUT Parser

    struct CubeLUT: Equatable, Sendable {
        enum Kind: Equatable, Sendable {
            case lut1D(size: Int)
            case lut3D(size: Int)
        }

        struct DiagonalCurve: Equatable, Sendable {
            let red: [Float]
            let green: [Float]
            let blue: [Float]
            let domainMin: (Float, Float, Float)
            let domainMax: (Float, Float, Float)

            init(red: [Float], green: [Float], blue: [Float],
                 domainMin: (Float, Float, Float) = (0, 0, 0),
                 domainMax: (Float, Float, Float) = (1, 1, 1)) {
                self.red = red
                self.green = green
                self.blue = blue
                self.domainMin = domainMin
                self.domainMax = domainMax
            }

            static func == (lhs: DiagonalCurve, rhs: DiagonalCurve) -> Bool {
                lhs.red == rhs.red
                    && lhs.green == rhs.green
                    && lhs.blue == rhs.blue
                    && lhs.domainMin.0 == rhs.domainMin.0
                    && lhs.domainMin.1 == rhs.domainMin.1
                    && lhs.domainMin.2 == rhs.domainMin.2
                    && lhs.domainMax.0 == rhs.domainMax.0
                    && lhs.domainMax.1 == rhs.domainMax.1
                    && lhs.domainMax.2 == rhs.domainMax.2
            }
        }

        let title: String
        let kind: Kind
        let domainMin: (Float, Float, Float)
        let domainMax: (Float, Float, Float)
        /// Flat RGB triplets (`count == expectedEntries * 3`).
        let rgbValues: [Float]

        static func == (lhs: CubeLUT, rhs: CubeLUT) -> Bool {
            lhs.title == rhs.title
                && lhs.kind == rhs.kind
                && lhs.domainMin.0 == rhs.domainMin.0
                && lhs.domainMin.1 == rhs.domainMin.1
                && lhs.domainMin.2 == rhs.domainMin.2
                && lhs.domainMax.0 == rhs.domainMax.0
                && lhs.domainMax.1 == rhs.domainMax.1
                && lhs.domainMax.2 == rhs.domainMax.2
                && lhs.rgbValues == rhs.rgbValues
        }

        /// Extracts the neutral diagonal curve (R=G=B ramp) so any 1D or 3D
        /// `.cube` file can be applied directly to a monitor's hardware gamma
        /// transfer table with zero GPU overhead, preserving `DOMAIN_MIN` /
        /// `DOMAIN_MAX` normalization bounds.
        var diagonalCurve: DiagonalCurve {
            switch kind {
            case .lut1D(let size):
                var r: [Float] = []
                var g: [Float] = []
                var b: [Float] = []
                r.reserveCapacity(size)
                g.reserveCapacity(size)
                b.reserveCapacity(size)
                for i in 0..<size {
                    let base = i * 3
                    r.append(rgbValues[base])
                    g.append(rgbValues[base + 1])
                    b.append(rgbValues[base + 2])
                }
                return DiagonalCurve(red: r, green: g, blue: b, domainMin: domainMin, domainMax: domainMax)
            case .lut3D(let size):
                var r: [Float] = []
                var g: [Float] = []
                var b: [Float] = []
                r.reserveCapacity(size)
                g.reserveCapacity(size)
                b.reserveCapacity(size)
                // Standard Adobe .cube ordering: red changes fastest, then green, then blue.
                for i in 0..<size {
                    let index = i + i * size + i * size * size
                    let base = index * 3
                    r.append(rgbValues[base])
                    g.append(rgbValues[base + 1])
                    b.append(rgbValues[base + 2])
                }
                return DiagonalCurve(red: r, green: g, blue: b, domainMin: domainMin, domainMax: domainMax)
            }
        }

        /// Parses a standard Adobe / DaVinci `.cube` file. Rejects malformed,
        /// duplicate or out-of-range size headers, non-finite rows, or
        /// oversized/truncated tables early before allocating unbounded arrays.
        static func parse(text: String, fallbackTitle: String = "Custom LUT") -> CubeLUT? {
            var title = fallbackTitle
            var size1D: Int?
            var size3D: Int?
            var expectedFloats: Int?
            var domainMin: (Float, Float, Float) = (0, 0, 0)
            var domainMax: (Float, Float, Float) = (1, 1, 1)
            var values: [Float] = []

            for rawLine in text.split(whereSeparator: \.isNewline) {
                let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }

                let parts = trimmed.split(whereSeparator: \.isWhitespace)
                guard let keyword = parts.first else { continue }

                if keyword == "TITLE" {
                    let rest = trimmed.dropFirst("TITLE".count)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                    if !rest.isEmpty { title = rest }
                    continue
                }
                if keyword == "LUT_1D_SIZE" {
                    guard size1D == nil, size3D == nil,
                          parts.count == 2,
                          let n = Int(parts[1]), (2...4096).contains(n) else {
                        return nil
                    }
                    size1D = n
                    let expected = n * 3
                    expectedFloats = expected
                    values.reserveCapacity(expected)
                    continue
                }
                if keyword == "LUT_3D_SIZE" {
                    guard size1D == nil, size3D == nil,
                          parts.count == 2,
                          let n = Int(parts[1]), (2...65).contains(n) else {
                        return nil
                    }
                    size3D = n
                    let expected = n * n * n * 3
                    expectedFloats = expected
                    values.reserveCapacity(expected)
                    continue
                }
                if keyword == "DOMAIN_MIN" {
                    guard parts.count == 4,
                          let a = Float(parts[1]), a.isFinite,
                          let b = Float(parts[2]), b.isFinite,
                          let c = Float(parts[3]), c.isFinite else {
                        return nil
                    }
                    domainMin = (a, b, c)
                    continue
                }
                if keyword == "DOMAIN_MAX" {
                    guard parts.count == 4,
                          let a = Float(parts[1]), a.isFinite,
                          let b = Float(parts[2]), b.isFinite,
                          let c = Float(parts[3]), c.isFinite else {
                        return nil
                    }
                    domainMax = (a, b, c)
                    continue
                }
                if keyword == "LUT_1D_INPUT_RANGE" || keyword == "LUT_3D_INPUT_RANGE" {
                    guard parts.count == 3,
                          let lo = Float(parts[1]), lo.isFinite,
                          let hi = Float(parts[2]), hi.isFinite,
                          hi > lo else {
                        return nil
                    }
                    domainMin = (lo, lo, lo)
                    domainMax = (hi, hi, hi)
                    continue
                }

                // Data row: reject early if size header missing, row malformed/NaN, or table overflows.
                guard let maxExpected = expectedFloats,
                      parts.count == 3,
                      values.count + 3 <= maxExpected,
                      let r = Float(parts[0]), r.isFinite,
                      let g = Float(parts[1]), g.isFinite,
                      let b = Float(parts[2]), b.isFinite else {
                    return nil
                }
                values.append(min(max(r, 0), 1))
                values.append(min(max(g, 0), 1))
                values.append(min(max(b, 0), 1))
            }

            guard domainMax.0 > domainMin.0,
                  domainMax.1 > domainMin.1,
                  domainMax.2 > domainMin.2 else {
                return nil
            }

            if let n3 = size3D, let expected = expectedFloats {
                guard values.count == expected else { return nil }
                return CubeLUT(title: title, kind: .lut3D(size: n3),
                               domainMin: domainMin, domainMax: domainMax, rgbValues: values)
            }
            if let n1 = size1D, let expected = expectedFloats {
                guard values.count == expected else { return nil }
                return CubeLUT(title: title, kind: .lut1D(size: n1),
                               domainMin: domainMin, domainMax: domainMax, rgbValues: values)
            }
            return nil
        }
    }

    // MARK: - Virtual Display Presets & Specs

    enum VirtualDisplayPreset: String, CaseIterable, Codable, Identifiable, Sendable {
        case fullHD169
        case qhd169
        case uhd4K169
        case macBook1610
        case ultrawide219
        case superUltrawide329
        case studio32
        case tablet43
        case classic54
        case vertical916
        case custom

        var id: String { rawValue }

        var title: String {
            switch self {
            case .fullHD169: return "16:9 · 1920 × 1080 HiDPI"
            case .qhd169: return "16:9 · 2560 × 1440 HiDPI"
            case .uhd4K169: return "16:9 · 3840 × 2160 HiDPI"
            case .macBook1610: return "16:10 · 1680 × 1050 HiDPI"
            case .ultrawide219: return "21:9 · 2560 × 1080 HiDPI"
            case .superUltrawide329: return "32:9 · 3840 × 1080 HiDPI"
            case .studio32: return "3:2 · 1920 × 1280 HiDPI"
            case .tablet43: return "4:3 · 1024 × 768 HiDPI"
            case .classic54: return "5:4 · 1280 × 1024 HiDPI"
            case .vertical916: return "9:16 · 1080 × 1920 HiDPI"
            case .custom: return "Custom Resolution"
            }
        }

        var logicalSize: (width: Int, height: Int) {
            switch self {
            case .fullHD169: return (1920, 1080)
            case .qhd169: return (2560, 1440)
            case .uhd4K169: return (3840, 2160)
            case .macBook1610: return (1680, 1050)
            case .ultrawide219: return (2560, 1080)
            case .superUltrawide329: return (3840, 1080)
            case .studio32: return (1920, 1280)
            case .tablet43: return (1024, 768)
            case .classic54: return (1280, 1024)
            case .vertical916: return (1080, 1920)
            case .custom: return (1920, 1080)
            }
        }

        /// Builds a smooth 8-stop scaled mode ladder preserving exact aspect
        /// ratio and even dimensions for any virtual display width × height.
        static func dynamicModeLadder(width: Int, height: Int) -> [(width: Int, height: Int)] {
            let baseW = max(640, width - (width % 2))
            let baseH = max(480, height - (height % 2))
            let ratio = Double(baseW) / Double(baseH)
            let fractions: [Double] = [1.00, 0.90, 0.85, 0.80, 0.75, 0.67, 0.60, 0.50]
            var results: [(Int, Int)] = []
            for f in fractions {
                var w = Int((Double(baseW) * f).rounded())
                w -= w % 2
                var h = Int((Double(w) / ratio).rounded())
                h -= h % 2
                guard w >= 640, h >= 480 else { continue }
                if !results.contains(where: { $0.0 == w && $0.1 == h }) {
                    results.append((w, h))
                }
            }
            if results.isEmpty {
                results.append((baseW, baseH))
            }
            return results
        }

        var modeLadder: [(width: Int, height: Int)] {
            Self.dynamicModeLadder(width: logicalSize.width, height: logicalSize.height)
        }
    }

    struct VirtualDisplaySpec: Codable, Equatable, Identifiable, Sendable {
        var id: UUID
        var name: String
        var preset: VirtualDisplayPreset
        var width: Int
        var height: Int
        var hiDPI: Bool
        var refreshRate: Double
        var connectOnLaunch: Bool
        /// Optional physical display fingerprint to mirror onto for instant HiDPI.
        var mirrorPhysicalFingerprint: String?

        init(id: UUID = UUID(),
             name: String,
             preset: VirtualDisplayPreset,
             customWidth: Int? = nil,
             customHeight: Int? = nil,
             hiDPI: Bool = true,
             refreshRate: Double = 60,
             connectOnLaunch: Bool = false,
             mirrorPhysicalFingerprint: String? = nil) {
            self.id = id
            self.name = name
            self.preset = preset
            let w = customWidth ?? preset.logicalSize.width
            let h = customHeight ?? preset.logicalSize.height
            self.width = max(640, min(7680, w - (w % 2)))
            self.height = max(480, min(4320, h - (h % 2)))
            self.hiDPI = hiDPI
            self.refreshRate = min(max(refreshRate, 30), 120)
            self.connectOnLaunch = connectOnLaunch
            self.mirrorPhysicalFingerprint = mirrorPhysicalFingerprint
        }

        var modeLadder: [(width: Int, height: Int)] {
            VirtualDisplayPreset.dynamicModeLadder(width: width, height: height)
        }
    }

    static func encodeVirtualSpecs(_ specs: [VirtualDisplaySpec]) -> Data? {
        try? JSONEncoder().encode(specs)
    }

    static func decodeVirtualSpecs(from data: Data?) -> [VirtualDisplaySpec] {
        guard let data, !data.isEmpty else { return [] }
        return (try? JSONDecoder().decode([VirtualDisplaySpec].self, from: data)) ?? []
    }

    static func encodeImageAdjustments(_ map: [String: DisplayStudioSupport.DisplayImageAdjustment]) -> Data? {
        try? JSONEncoder().encode(map)
    }

    static func decodeImageAdjustments(from data: Data?) -> [String: DisplayStudioSupport.DisplayImageAdjustment] {
        guard let data, !data.isEmpty else { return [:] }
        return (try? JSONDecoder().decode([String: DisplayStudioSupport.DisplayImageAdjustment].self, from: data)) ?? [:]
    }
}
