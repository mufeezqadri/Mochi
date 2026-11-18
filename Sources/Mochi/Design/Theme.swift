import AppKit
import SwiftUI

/// "Moonstone" — pure black where the panel meets the hardware notch, cool
/// graphite below, and a pearlescent, low-chroma accent (pearl, sea glass,
/// champagne, rose gold) that drifts with the time of day. While music
/// plays, two colors lifted from the artwork take over the accent.
enum Theme {
    // MARK: Neutral ramp (solid, untinted). Use `accent.<step>` for the
    // accent-tinted variants.

    static let base = Neutral.base.color
    static let raised = Neutral.raised.color
    static let card = Neutral.card.color
    static let hover = Neutral.hover.color
    /// Lifts to a clearly visible line under Increase Contrast.
    static let hairline = Color(nsColor: .adaptive(normal: NSColor(hex: Neutral.hairline.hex), highContrast: NSColor(hex: 0x667080)))

    /// Legacy names kept for source compatibility.
    static let ink = base
    static let cardHover = hover

    enum Neutral: CaseIterable, Sendable {
        case base, raised, card, hover, hairline

        var hex: UInt32 {
            switch self {
            case .base: 0x0A0B0E
            case .raised: 0x131519
            case .card: 0x1A1C21
            case .hover: 0x23262C
            case .hairline: 0x2D3138
            }
        }

        var lab: OKLab { OKLab(hex: hex) }
        var color: Color { Color(hex: hex) }
    }

    /// A neutral step leaned toward the accent's hue (3–4% by default).
    /// Lightness is kept so the ramp's contrast never changes.
    static func tinted(_ step: Neutral, by accent: Accent, amount: Double = 0.04) -> Color {
        let n = step.lab
        let a = accent.fromLCH.mixed(with: accent.toLCH, 0.5).lab
        return OKLab(l: n.l, a: n.a + (a.a - n.a) * amount, b: n.b + (a.b - n.b) * amount).color
    }

    // MARK: Text

    static let text = Color(hex: 0xF1EFEA)
    // The quieter steps firm up under Increase Contrast (resolved per
    // appearance, so call sites don't change).
    static let textSecondary = Color(nsColor: .adaptive(normal: NSColor(hex: 0xF1EFEA, alpha: 0.62), highContrast: NSColor(hex: 0xF1EFEA, alpha: 0.86)))
    /// 0.52 keeps ≥4.5:1 on the card and hover steps.
    static let textTertiary = Color(nsColor: .adaptive(normal: NSColor(hex: 0xF1EFEA, alpha: 0.52), highContrast: NSColor(hex: 0xF1EFEA, alpha: 0.72)))
    static let textQuaternary = Color(nsColor: .adaptive(normal: NSColor(hex: 0xF1EFEA, alpha: 0.28), highContrast: NSColor(hex: 0xF1EFEA, alpha: 0.5)))

    // MARK: Semantic

    static let charging = Color(hex: 0x86D9B6)
    static let low = Color(hex: 0xEE8E82)
    static let warning = Color(hex: 0xE6C891)
    /// Screen recording: a warm, calm red (the record button, the live dot).
    static let record = Color(hex: 0xEE6A5E)

    // MARK: Type

    static func display(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold, design: .rounded) }
    static let title = Font.system(size: 13.5, weight: .semibold)
    static let body = Font.system(size: 12, weight: .regular)
    static let caption = Font.system(size: 11, weight: .medium)
    static let label = Font.system(size: 10.5, weight: .semibold)
    /// The one text style for every chip and pill button (Connect Calendar,
    /// Done, Clear, size chips, timer presets, the recorder's buttons…):
    /// rounded semibold, between `caption` and `label`. Apply it with
    /// `.buttonText()`, which also keeps the label on one line.
    static let button = Font.system(size: 11, weight: .semibold, design: .rounded)
    /// The glyph beside `button` text in a `Label`.
    static let buttonIconSize: CGFloat = 10
    static let mono = Font.system(size: 10, weight: .medium, design: .rounded).monospacedDigit()
    /// Rounded, monospaced digits for anything that counts (clocks, timers, percentages).
    static func time(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded).monospacedDigit()
    }
    /// Collapsed-wing readouts: one size for every peek so baselines agree.
    static let wing = time(11.5)
    static let wingCaption = Font.system(size: 8.5, weight: .medium, design: .rounded)

    // MARK: Shape

    static let cardRadius: CGFloat = 16
    static let artworkRadius: CGFloat = 12
    static let chipRadius: CGFloat = 9
    static let cardPadding: CGFloat = 12
    /// The grid unit. Gaps are 8 (or 4 / 16); card insets are 12.
    static let grid: CGFloat = 8
    static let spacing: CGFloat = 8

    // MARK: Motion (legacy aliases; prefer `Theme.Motion`)

    static let openSpring = Motion.flow
    static let closeSpring = Motion.settle
    static let snappy = Motion.ripple

    // MARK: Daylight

    enum Phase: Equatable, Sendable {
        case dawn, day, dusk, night

        init(date: Date) {
            switch Calendar.current.component(.hour, from: date) {
            case 5..<8: self = .dawn
            case 8..<17: self = .day
            case 17..<20: self = .dusk
            default: self = .night
            }
        }
    }

    /// The pure palette for a phase (the keyframe value).
    static func daylight(_ phase: Phase) -> Accent {
        switch phase {
        case .dawn: Accent(hex: 0xEBC4B3, 0xE4D2B4, glow: 0.10)   // blush pearl → champagne
        case .day: Accent(hex: 0xA6D4CA, 0xCADFE6, glow: 0.11)   // sea glass → pearl aqua
        case .dusk: Accent(hex: 0xDFB09D, 0xC6AFCB, glow: 0.10)   // rose gold → mauve pearl
        case .night: Accent(hex: 0x9FB2E2, 0xC3C6E6, glow: 0.08)   // moonstone → silver
        }
    }

    /// Daylight blended continuously across the day: each phase holds for a
    /// while, then melts into the next over a couple of hours (Oklab blend,
    /// smoothstep easing). Cheap enough to call once a minute.
    static func daylight(at date: Date) -> Accent {
        let comps = Calendar.current.dateComponents([.hour, .minute, .second], from: date)
        let hour = Double(comps.hour ?? 0) + Double(comps.minute ?? 0) / 60 + Double(comps.second ?? 0) / 3600
        // (hour, phase) keyframes; the list wraps through midnight.
        let keys: [(Double, Phase)] = [
            (3.5, .night), (5.5, .dawn), (7.0, .dawn), (9.0, .day),
            (16.0, .day), (18.0, .dusk), (19.5, .dusk), (21.5, .night), (27.5, .night),
        ]
        let h = hour < keys[0].0 ? hour + 24 : hour
        for i in 0..<(keys.count - 1) where h >= keys[i].0 && h < keys[i + 1].0 {
            let (h0, p0) = keys[i], (h1, p1) = keys[i + 1]
            if p0 == p1 { return daylight(p0) }
            let t = (h - h0) / (h1 - h0)
            return daylight(p0).blended(with: daylight(p1), t * t * (3 - 2 * t))
        }
        return daylight(.night)
    }
}

// MARK: - Accent

/// A two-stop accent. Stored in OKLCH so it can be blended, tinted and
/// normalized perceptually. `from`/`to`/`gradient` stay for existing views;
/// new code should reach for the semantic tokens (`accent`, `accentText`,
/// `accentWash`, `glowColor`, tinted neutrals).
struct Accent: Equatable, Sendable {
    var fromLCH: OKLCH
    var toLCH: OKLCH
    /// Strength of ambient glows (radial washes). Night is dimmer.
    var glow: Double

    init(_ from: OKLCH, _ to: OKLCH, glow: Double = 0.13) {
        self.fromLCH = from
        self.toLCH = to
        self.glow = glow
    }

    init(hex from: UInt32, _ to: UInt32, glow: Double = 0.13) {
        self.init(OKLCH(hex: from), OKLCH(hex: to), glow: glow)
    }

    /// Source-compatible initializer from two SwiftUI colors.
    init(from: Color, to: Color) {
        self.init(OKLCH(NSColor(from)), OKLCH(NSColor(to)))
    }

    /// Accent from a single artwork color: normalized, with a gentle hue
    /// shift for the second stop.
    init(artwork color: NSColor) {
        let primary = Accent.normalize(OKLCH(color), lightness: 0.80)
        let secondary = Accent.normalize(primary.with(h: (primary.h + 28).truncatingRemainder(dividingBy: 360)), lightness: 0.78)
        self.init(primary, secondary, glow: 0.12)
    }

    /// Accent from artwork: two dominant colors (k-means), normalized in
    /// OKLCH. Returns nil for near-grayscale art; fall back to daylight.
    init?(image: NSImage) {
        guard let (a, b) = image.dominantAccentPair() else { return nil }
        self.init(a, b, glow: 0.12)
    }

    // MARK: Legacy stops

    var from: Color { fromLCH.color }
    var to: Color { toLCH.color }

    var gradient: LinearGradient {
        LinearGradient(colors: [from, to], startPoint: .leading, endPoint: .trailing)
    }

    var verticalGradient: LinearGradient {
        LinearGradient(colors: [from, to], startPoint: .top, endPoint: .bottom)
    }

    var diagonalGradient: LinearGradient {
        LinearGradient(colors: [from, to], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    // MARK: Semantic tokens

    /// The single accent color for fills, icons, progress.
    var accent: Color { from }
    /// Accent-hued text that reads on the dark ramp (L≈0.88, low chroma).
    var accentText: Color { fromLCH.with(l: 0.88, c: min(fromLCH.c, 0.07)).color }
    /// A soft wash of accent for selected/targeted backgrounds.
    var accentWash: Color { from.opacity(0.14) }
    func wash(_ opacity: Double) -> Color { from.opacity(opacity) }
    /// Color for radial glows; already scaled by `glow`.
    var glowColor: Color { from.opacity(glow) }
    var glowSecondary: Color { to.opacity(glow * 0.45) }

    // MARK: Tinted neutrals

    var base: Color { Theme.tinted(.base, by: self) }
    var raised: Color { Theme.tinted(.raised, by: self) }
    var card: Color { Theme.tinted(.card, by: self) }
    var hover: Color { Theme.tinted(.hover, by: self) }
    var hairline: Color { Theme.tinted(.hairline, by: self, amount: 0.06) }

    // MARK: Blending

    func blended(with other: Accent, _ t: Double) -> Accent {
        Accent(
            fromLCH.mixed(with: other.fromLCH, t),
            toLCH.mixed(with: other.toLCH, t),
            glow: glow + (other.glow - glow) * t
        )
    }

    /// Lightness 0.76–0.84, chroma capped low so artwork reads pearlescent, never neon.
    static func normalize(_ c: OKLCH, lightness: Double? = nil) -> OKLCH {
        let l = lightness.map { min(max($0, 0.76), 0.84) } ?? c.l
        return c.with(l: l).normalized(lightness: 0.76...0.84, chroma: 0.04...0.10)
    }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }

    /// A color that switches to `highContrast` when Increase Contrast is on.
    static func adaptive(normal: NSColor, highContrast: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            let high = appearance.bestMatch(from: [
                .accessibilityHighContrastDarkAqua, .accessibilityHighContrastAqua, .darkAqua, .aqua,
            ])
            return high == .accessibilityHighContrastDarkAqua || high == .accessibilityHighContrastAqua
                ? highContrast : normal
        }
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

// MARK: - Artwork color extraction

extension NSImage {
    /// Two dominant colors from a 20×20 sample, clustered with k-means in
    /// Oklab and normalized (L 0.74–0.80, capped chroma). nil when the art
    /// is near-grayscale.
    func dominantAccentPair() -> (OKLCH, OKLCH)? {
        guard let cg = cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let side = 20
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let ctx = CGContext(
                      data: buffer.baseAddress, width: side, height: side,
                      bitsPerComponent: 8, bytesPerRow: side * 4, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }

        var samples: [OKLab] = []
        samples.reserveCapacity(side * side)
        for i in stride(from: 0, to: pixels.count, by: 4) where pixels[i + 3] > 128 {
            samples.append(OKLab(r: Double(pixels[i]) / 255, g: Double(pixels[i + 1]) / 255, b: Double(pixels[i + 2]) / 255))
        }
        guard samples.count >= 8 else { return nil }

        // k-means++-style deterministic seeding: start with the most
        // colorful sample, then repeatedly take the farthest one.
        let k = 5
        var centers: [OKLab] = [samples.max { $0.lch.c < $1.lch.c }!]
        while centers.count < k {
            let next = samples.max { a, b in
                centers.map { a.distanceSquared(to: $0) }.min()! < centers.map { b.distanceSquared(to: $0) }.min()!
            }!
            centers.append(next)
        }

        var assignment = [Int](repeating: 0, count: samples.count)
        for _ in 0..<8 {
            for (i, s) in samples.enumerated() {
                var best = 0, bestD = Double.infinity
                for (j, c) in centers.enumerated() {
                    let d = s.distanceSquared(to: c)
                    if d < bestD { bestD = d; best = j }
                }
                assignment[i] = best
            }
            var sums = [OKLab](repeating: OKLab(l: 0, a: 0, b: 0), count: k)
            var counts = [Int](repeating: 0, count: k)
            for (i, s) in samples.enumerated() {
                let j = assignment[i]
                sums[j].l += s.l; sums[j].a += s.a; sums[j].b += s.b
                counts[j] += 1
            }
            for j in 0..<k where counts[j] > 0 {
                let n = Double(counts[j])
                centers[j] = OKLab(l: sums[j].l / n, a: sums[j].a / n, b: sums[j].b / n)
            }
        }
        var counts = [Int](repeating: 0, count: k)
        for j in assignment { counts[j] += 1 }

        // Score clusters by share × colorfulness; near-black and near-gray
        // clusters can't win.
        struct Cluster { var lch: OKLCH; var share: Double; var score: Double }
        let total = Double(samples.count)
        let clusters: [Cluster] = (0..<k).compactMap { j in
            guard counts[j] > 0 else { return nil }
            let lch = centers[j].lch
            let share = Double(counts[j]) / total
            let colorful = min(lch.c, 0.18) / 0.18
            let visible = lch.l < 0.15 ? 0.3 : 1
            return Cluster(lch: lch, share: share, score: share.squareRoot() * colorful * visible)
        }
        guard let primary = clusters.filter({ $0.lch.c > 0.035 }).max(by: { $0.score < $1.score }) else { return nil }

        let secondary = clusters
            .filter { $0.lch.c > 0.03 && $0.share > 0.05 && $0.lch.hueDistance(to: primary.lch) >= 20 }
            .max { a, b in
                a.score * min(a.lch.hueDistance(to: primary.lch) / 60, 1) < b.score * min(b.lch.hueDistance(to: primary.lch) / 60, 1)
            }

        let a = Accent.normalize(primary.lch, lightness: primary.lch.l + 0.05)
        let bSource = secondary?.lch ?? primary.lch.with(h: (primary.lch.h + 28).truncatingRemainder(dividingBy: 360))
        let b = Accent.normalize(bSource, lightness: bSource.l)
        return (a, b)
    }

    /// Legacy single-color API: the normalized primary dominant color.
    func artworkAccentColor() -> NSColor? {
        dominantAccentPair()?.0.nsColor
    }
}

extension Theme {
    /// The shadow under the notch panel, and the room its window leaves
    /// around the panel so the blur fades out before the window's edge.
    /// `NotchView` casts it and `NotchController` sizes the window from
    /// `padding`, so the two can't drift apart.
    enum PanelShadow {
        struct Style: Equatable, Sendable {
            let opacity: Double
            let radius: CGFloat
            let y: CGFloat
            /// How far the blur reaches past the panel's edge on the side
            /// it is offset toward (about two radii, plus the offset).
            var reach: CGFloat { radius * 2 + abs(y) }
        }

        /// The open panel: a subtle lift, not a dark halo.
        static let open = Style(opacity: 0.28, radius: 14, y: 6)
        /// The collapsed floating island (over a hardware notch it casts none).
        static let island = Style(opacity: 0.3, radius: 10, y: 4)
        static let none = Style(opacity: 0, radius: 10, y: 4)

        /// Room on the window's sides and bottom: the furthest reach plus a
        /// margin, so the shadow is never cut off by a straight edge.
        static let padding: CGFloat = max(open.reach, island.reach) + 12

        static func style(open isOpen: Bool, island: Bool) -> Style {
            isOpen ? open : (island ? Self.island : none)
        }
    }
}
