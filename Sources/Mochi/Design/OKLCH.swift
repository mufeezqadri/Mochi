import AppKit
import SwiftUI

/// A color in Oklab, Björn Ottosson's perceptual space. Lightness `l` is 0…1,
/// `a`/`b` are the green–red and blue–yellow axes. Mixing and normalizing
/// happen here so blends stay even to the eye (no muddy sRGB midpoints).
struct OKLab: Equatable, Sendable {
    var l: Double
    var a: Double
    var b: Double

    var lch: OKLCH {
        let c = (a * a + b * b).squareRoot()
        var h = atan2(b, a) * 180 / .pi
        if h < 0 { h += 360 }
        return OKLCH(l: l, c: c, h: h)
    }

    func mixed(with other: OKLab, _ t: Double) -> OKLab {
        OKLab(l: l + (other.l - l) * t, a: a + (other.a - a) * t, b: b + (other.b - b) * t)
    }

    func distanceSquared(to o: OKLab) -> Double {
        let dl = l - o.l, da = a - o.a, db = b - o.b
        return dl * dl + da * da + db * db
    }

    // MARK: sRGB conversion

    init(l: Double, a: Double, b: Double) {
        self.l = l; self.a = a; self.b = b
    }

    /// From gamma-encoded sRGB components (0…1).
    init(r: Double, g: Double, b: Double) {
        let lr = OKLab.linear(r), lg = OKLab.linear(g), lb = OKLab.linear(b)
        let l_ = cbrt(0.4122214708 * lr + 0.5363325363 * lg + 0.0514459929 * lb)
        let m_ = cbrt(0.2119034982 * lr + 0.6806995451 * lg + 0.1073969566 * lb)
        let s_ = cbrt(0.0883024619 * lr + 0.2817188376 * lg + 0.6299787005 * lb)
        self.l = 0.2104542553 * l_ + 0.7936177850 * m_ - 0.0040720468 * s_
        self.a = 1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_
        self.b = 0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_
    }

    init(_ color: NSColor) {
        let c = color.usingColorSpace(.sRGB) ?? color.usingColorSpace(.deviceRGB) ?? .gray
        self.init(r: Double(c.redComponent), g: Double(c.greenComponent), b: Double(c.blueComponent))
    }

    init(hex: UInt32) {
        self.init(
            r: Double((hex >> 16) & 0xFF) / 255,
            g: Double((hex >> 8) & 0xFF) / 255,
            b: Double(hex & 0xFF) / 255
        )
    }

    /// WCAG relative luminance of the (clamped) sRGB colour.
    var relativeLuminance: Double {
        let c = linearRGB
        let r = min(max(c.r, 0), 1), g = min(max(c.g, 0), 1), b = min(max(c.b, 0), 1)
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    /// Unclamped linear-light sRGB, used for gamut checks.
    var linearRGB: (r: Double, g: Double, b: Double) {
        let l_ = l + 0.3963377774 * a + 0.2158037573 * b
        let m_ = l - 0.1055613458 * a - 0.0638541728 * b
        let s_ = l - 0.0894841775 * a - 1.2914855480 * b
        let L = l_ * l_ * l_, M = m_ * m_ * m_, S = s_ * s_ * s_
        return (
            4.0767416621 * L - 3.3077115913 * M + 0.2309699292 * S,
            -1.2684380046 * L + 2.6097574011 * M - 0.3413193965 * S,
            -0.0041960863 * L - 0.7034186147 * M + 1.7076147010 * S
        )
    }

    var inGamut: Bool {
        let c = linearRGB
        let e = 0.0005
        return c.r >= -e && c.r <= 1 + e && c.g >= -e && c.g <= 1 + e && c.b >= -e && c.b <= 1 + e
    }

    /// Gamma-encoded, clamped sRGB.
    var srgb: (r: Double, g: Double, b: Double) {
        let c = linearRGB
        return (OKLab.gamma(c.r), OKLab.gamma(c.g), OKLab.gamma(c.b))
    }

    var color: Color {
        let c = srgb
        return Color(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: 1)
    }

    var nsColor: NSColor {
        let c = srgb
        return NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: 1)
    }

    private static func linear(_ x: Double) -> Double {
        x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
    }

    private static func gamma(_ x: Double) -> Double {
        let v = min(max(x, 0), 1)
        return v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055
    }
}

/// Polar Oklab: lightness, chroma, hue in degrees.
struct OKLCH: Equatable, Sendable {
    var l: Double
    var c: Double
    var h: Double

    var lab: OKLab {
        let r = h * .pi / 180
        return OKLab(l: l, a: c * cos(r), b: c * sin(r))
    }

    init(l: Double, c: Double, h: Double) {
        self.l = l; self.c = c; self.h = h
    }

    init(hex: UInt32) { self = OKLab(hex: hex).lch }
    init(_ color: NSColor) { self = OKLab(color).lch }

    var color: Color { gamutMapped.lab.color }
    var nsColor: NSColor { gamutMapped.lab.nsColor }

    func with(l: Double? = nil, c: Double? = nil, h: Double? = nil) -> OKLCH {
        OKLCH(l: l ?? self.l, c: c ?? self.c, h: h ?? self.h)
    }

    /// Reduces chroma (keeping lightness and hue) until the color fits sRGB.
    var gamutMapped: OKLCH {
        if lab.inGamut { return self }
        var lo = 0.0, hi = c
        for _ in 0..<14 {
            let mid = (lo + hi) / 2
            if with(c: mid).lab.inGamut { lo = mid } else { hi = mid }
        }
        return with(c: lo)
    }

    /// Clamps lightness and chroma into a band, then gamut maps.
    func normalized(lightness: ClosedRange<Double>, chroma: ClosedRange<Double>) -> OKLCH {
        OKLCH(
            l: min(max(l, lightness.lowerBound), lightness.upperBound),
            c: min(max(c, chroma.lowerBound), chroma.upperBound),
            h: h
        ).gamutMapped
    }

    /// Smallest angle between two hues, 0…180.
    func hueDistance(to o: OKLCH) -> Double {
        let d = abs(h - o.h).truncatingRemainder(dividingBy: 360)
        return d > 180 ? 360 - d : d
    }

    /// Hue-aware blend: lightness and chroma blend linearly, hue takes the
    /// shortest arc, so far-apart hues pass through colour rather than the
    /// grey a straight Oklab line would cross. A near-gray end takes the
    /// other end's hue.
    func mixed(with other: OKLCH, _ t: Double) -> OKLCH {
        let gray = 0.008
        var h0 = h, h1 = other.h
        if c < gray { h0 = h1 } else if other.c < gray { h1 = h0 }
        var d = (h1 - h0).truncatingRemainder(dividingBy: 360)
        if d > 180 { d -= 360 } else if d < -180 { d += 360 }
        var hue = (h0 + d * t).truncatingRemainder(dividingBy: 360)
        if hue < 0 { hue += 360 }
        return OKLCH(l: l + (other.l - l) * t, c: c + (other.c - c) * t, h: hue)
    }

    /// WCAG contrast ratio of this colour (as sRGB) against `background`.
    func contrast(against background: OKLab) -> Double {
        let a = gamutMapped.lab.relativeLuminance, b = background.relativeLuminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// Lifts lightness (keeping hue and chroma) until `contrast` holds on
    /// `background`. Contrast rises monotonically with L on a dark
    /// background, so this bisects. Unchanged when already compliant.
    func meeting(contrast target: Double, against background: OKLab) -> OKLCH {
        if contrast(against: background) >= target { return self }
        var lo = l, hi = 1.0
        for _ in 0..<16 {
            let mid = (lo + hi) / 2
            if with(l: mid).contrast(against: background) >= target { hi = mid } else { lo = mid }
        }
        return with(l: hi)
    }
}
