import AppKit
import SwiftUI
import Testing
@testable import Mochi

// The palette changes often; these tests assert properties (ranges, contrast,
// chroma caps), never exact hex constants.

@Suite("OKLab / OKLCH colour math")
struct ColorMathTests {
    @Test("White, black and mid gray land on the neutral axis")
    func neutralAxis() {
        let white = OKLCH(hex: 0xFFFFFF)
        let black = OKLCH(hex: 0x000000)
        let gray = OKLCH(hex: 0x808080)
        #expect(abs(white.l - 1) < 1e-3)
        #expect(white.c < 1e-3)
        #expect(abs(black.l) < 1e-6)
        #expect(black.c < 1e-6)
        #expect(gray.c < 1e-3)
        #expect(gray.l > 0.55 && gray.l < 0.65)
    }

    @Test("Reference values for sRGB primaries", arguments: [
        (UInt32(0xFF0000), 0.6280, 0.2577, 29.23),
        (UInt32(0x00FF00), 0.8664, 0.2948, 142.50),
        (UInt32(0x0000FF), 0.4520, 0.3132, 264.05),
    ])
    func primaries(hex: UInt32, l: Double, c: Double, h: Double) {
        let lch = OKLCH(hex: hex)
        #expect(abs(lch.l - l) < 0.002)
        #expect(abs(lch.c - c) < 0.002)
        #expect(abs(lch.h - h) < 0.2)
    }

    @Test("sRGB → Oklab → sRGB round trips", arguments: [
        UInt32(0x000000), 0xFFFFFF, 0x123456, 0xA8D8C8, 0xF0D58C, 0x7380D6, 0xFF00FF, 0x00FFFF, 0x0C0B10, 0xEE8E82,
    ])
    func srgbRoundTrip(hex: UInt32) {
        let (r, g, b) = rgb(hex)
        let back = OKLab(r: r, g: g, b: b).srgb
        #expect(abs(back.r - r) < 1e-6)
        #expect(abs(back.g - g) < 1e-6)
        #expect(abs(back.b - b) < 1e-6)
        #expect(OKLab(hex: hex).inGamut)
    }

    @Test("Oklab ↔ OKLCH round trips and hue lands in 0..<360")
    func polarRoundTrip() {
        for hex: UInt32 in [0xFF0000, 0x00FF00, 0x0000FF, 0x7380D6, 0xC78FD0, 0x86D9B6] {
            let lab = OKLab(hex: hex)
            let lch = lab.lch
            #expect(lch.h >= 0 && lch.h < 360)
            #expect(oklabDistance(lab, lch.lab) < 1e-9)
        }
    }

    @Test("NSColor init agrees with the hex init")
    func nsColorInit() {
        let a = OKLab(NSColor(srgbRed: 0.2, green: 0.4, blue: 0.6, alpha: 1))
        let b = OKLab(r: 0.2, g: 0.4, b: 0.6)
        #expect(oklabDistance(a, b) < 1e-6)
    }

    @Test("Gamut mapping keeps lightness and hue, lowers chroma into sRGB")
    func gamutMapping() {
        let wild = OKLCH(l: 0.7, c: 0.4, h: 150)
        #expect(!wild.lab.inGamut)
        let mapped = wild.gamutMapped
        #expect(mapped.lab.inGamut)
        #expect(mapped.l == wild.l)
        #expect(mapped.h == wild.h)
        #expect(mapped.c < wild.c && mapped.c > 0.05)
        let tame = OKLCH(l: 0.7, c: 0.05, h: 150)
        #expect(tame.gamutMapped == tame)
    }

    @Test("normalized clamps lightness and chroma into the band")
    func normalized() {
        let n = OKLCH(l: 0.2, c: 0.3, h: 40).normalized(lightness: 0.7...0.8, chroma: 0.02...0.1)
        #expect(n.l == 0.7)
        #expect(n.c <= 0.1)
        #expect(n.lab.inGamut)
        let up = OKLCH(l: 0.95, c: 0.0, h: 40).normalized(lightness: 0.7...0.8, chroma: 0.02...0.1)
        #expect(up.l == 0.8)
        #expect(abs(up.c - 0.02) < 1e-9)
    }

    @Test("Hue distance wraps around 360")
    func hueDistance() {
        #expect(OKLCH(l: 0.5, c: 0.1, h: 350).hueDistance(to: OKLCH(l: 0.5, c: 0.1, h: 10)) == 20)
        #expect(OKLCH(l: 0.5, c: 0.1, h: 0).hueDistance(to: OKLCH(l: 0.5, c: 0.1, h: 180)) == 180)
        #expect(OKLCH(l: 0.5, c: 0.1, h: 90).hueDistance(to: OKLCH(l: 0.5, c: 0.1, h: 90)) == 0)
        #expect(OKLCH(l: 0.5, c: 0.1, h: 720).hueDistance(to: OKLCH(l: 0.5, c: 0.1, h: 0)) == 0)
    }

    @Test("Mixing hits both endpoints and keeps grays gray")
    func mixing() {
        let a = OKLCH(hex: 0xA8D8C8), b = OKLCH(hex: 0xC78FD0)
        #expect(oklabDistance(a.mixed(with: b, 0).lab, a.lab) < 1e-9)
        #expect(oklabDistance(a.mixed(with: b, 1).lab, b.lab) < 1e-9)
        let mid = OKLCH(hex: 0x000000).mixed(with: OKLCH(hex: 0xFFFFFF), 0.5)
        #expect(mid.c < 1e-3)
        #expect(abs(mid.l - 0.5) < 1e-3)
    }

    @Test("with(l:c:h:) replaces only the given channels")
    func with() {
        let x = OKLCH(l: 0.5, c: 0.1, h: 200)
        #expect(x.with(l: 0.8) == OKLCH(l: 0.8, c: 0.1, h: 200))
        #expect(x.with(c: 0.2, h: 10) == OKLCH(l: 0.5, c: 0.2, h: 10))
    }
}

@Suite("Accent")
struct AccentTests {
    @Test("normalize keeps lightness in 0.72...0.84 and chroma capped", arguments: [
        OKLCH(l: 0.1, c: 0.3, h: 20), OKLCH(l: 0.99, c: 0.0, h: 200), OKLCH(l: 0.5, c: 0.5, h: 140),
        OKLCH(l: 0.8, c: 0.07, h: 300), OKLCH(hex: 0xFF0000), OKLCH(hex: 0x00FF00), OKLCH(hex: 0x0000FF),
    ])
    func normalizeBounds(input: OKLCH) {
        let n = Accent.normalize(input)
        #expect(n.l >= 0.72 - 1e-9 && n.l <= 0.84 + 1e-9)
        #expect(n.c <= 0.12 + 1e-9)
        #expect(n.lab.inGamut)
        #expect(n.h == input.h)
    }

    @Test("normalize honours a requested lightness, clamped to the band")
    func normalizeLightness() {
        let base = OKLCH(l: 0.3, c: 0.08, h: 250)
        #expect(abs(Accent.normalize(base, lightness: 0.8).l - 0.8) < 1e-9)
        #expect(abs(Accent.normalize(base, lightness: 0.2).l - 0.72) < 1e-9)
        #expect(abs(Accent.normalize(base, lightness: 1.5).l - 0.84) < 1e-9)
    }

    @Test("blended interpolates both stops and the glow")
    func blended() {
        let a = Accent(hex: 0xA8D8C8, 0xF0D58C, glow: 0.10)
        let b = Accent(hex: 0x7380D6, 0x9C8BDB, glow: 0.06)
        #expect(a.blended(with: b, 0).isClose(to: a))
        #expect(a.blended(with: b, 1).isClose(to: b))
        let mid = a.blended(with: b, 0.5)
        #expect(abs(mid.glow - 0.08) < 1e-12)
        let expected = a.fromLCH.mixed(with: b.fromLCH, 0.5).lab
        #expect(oklabDistance(mid.fromLCH.lab, expected) < 1e-9)
    }

    @Test("artwork accent is normalized with a hue-shifted second stop")
    func artworkInit() {
        let accent = Accent(artwork: NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        for stop in [accent.fromLCH, accent.toLCH] {
            #expect(stop.l >= 0.72 - 1e-9 && stop.l <= 0.84 + 1e-9)
            #expect(stop.c <= 0.12 + 1e-9)
        }
        #expect(abs(accent.fromLCH.hueDistance(to: accent.toLCH) - 40) < 0.5)
    }

    @Test("Equatable on OKLCH values")
    func equatable() {
        #expect(Accent(hex: 0x112233, 0x445566) == Accent(hex: 0x112233, 0x445566))
        #expect(Accent(hex: 0x112233, 0x445566) != Accent(hex: 0x112233, 0x445567))
    }

    @Test("accentText is light, low-chroma and readable on every tinted card", arguments: [
        Theme.Phase.dawn, .day, .dusk, .night,
    ])
    func accentTextContrast(phase: Theme.Phase) {
        let accent = Theme.daylight(phase)
        let text = resolvedRGBA(NSColor(accent.accentText))
        let card = resolvedRGBA(NSColor(accent.card))
        let ratio = contrastRatio(relativeLuminance(text.r, text.g, text.b), relativeLuminance(card.r, card.g, card.b))
        #expect(ratio >= 7, "accentText on \(phase) card is only \(ratio):1")
        let lch = OKLCH(NSColor(accent.accentText))
        #expect(lch.c <= 0.075)
    }

    @Test("Tinting a neutral keeps its lightness")
    func tintKeepsLightness() {
        let accent = Accent(hex: 0xFF0000, 0x00FF00)
        for step in Theme.Neutral.allCases {
            let tinted = OKLab(NSColor(Theme.tinted(step, by: accent)))
            #expect(abs(tinted.l - step.lab.l) < 0.01, "\(step) lightness drifted")
            #expect(tinted.lch.c < 0.03, "\(step) tint is too strong")
        }
    }
}

@Suite("Artwork colour extraction")
struct ArtworkExtractionTests {
    @Test("A solid colour yields its hue and a +40° companion")
    func solid() throws {
        let (a, b) = try #require(solidImage(0xD03030).dominantAccentPair())
        let source = OKLCH(hex: 0xD03030)
        #expect(a.hueDistance(to: source) < 3)
        #expect(abs(a.hueDistance(to: b) - 40) < 1)
        for stop in [a, b] {
            #expect(stop.l >= 0.72 - 1e-9 && stop.l <= 0.84 + 1e-9)
            #expect(stop.c <= 0.12 + 1e-9)
            #expect(stop.lab.inGamut)
        }
    }

    @Test("A two-colour split yields both colours")
    func twoColourSplit() throws {
        let blue: UInt32 = 0x2050D0, orange: UInt32 = 0xE08020
        let image = makeImage { x, _ in
            let hex = x < 20 ? blue : orange
            return (UInt8((hex >> 16) & 0xFF), UInt8((hex >> 8) & 0xFF), UInt8(hex & 0xFF), 255)
        }
        let (a, b) = try #require(image.dominantAccentPair())
        let hues = [OKLCH(hex: blue), OKLCH(hex: orange)]
        #expect(hues.contains { $0.hueDistance(to: a) < 6 })
        #expect(hues.contains { $0.hueDistance(to: b) < 6 })
        #expect(a.hueDistance(to: b) > 90)
    }

    @Test("Grayscale art returns nil so daylight takes over", arguments: [UInt32(0x000000), 0xFFFFFF, 0x808080])
    func grayscale(hex: UInt32) {
        #expect(solidImage(hex).dominantAccentPair() == nil)
        #expect(Accent(image: solidImage(hex)) == nil)
    }

    @Test("A gray gradient returns nil")
    func grayGradient() {
        let image = makeImage { x, y in
            let v = UInt8((x + y) * 3)
            return (v, v, v, 255)
        }
        #expect(image.dominantAccentPair() == nil)
    }

    @Test("A transparent image returns nil")
    func transparent() {
        #expect(makeImage { _, _ in (0, 0, 0, 0) }.dominantAccentPair() == nil)
    }

    @Test("Neon art comes out calm (capped chroma)")
    func neon() throws {
        let accent = try #require(Accent(image: solidImage(0x00FF66)))
        #expect(accent.fromLCH.c <= 0.12 + 1e-9)
        #expect(accent.toLCH.c <= 0.12 + 1e-9)
        #expect(accent.glow > 0 && accent.glow < 0.25)
    }

    @Test("Extraction is deterministic")
    func deterministic() throws {
        let image = makeImage { x, y in ((x * 6) % 256 == 0 ? 200 : UInt8(x * 6), UInt8(y * 5), 120, 255) }
        let first = try #require(image.dominantAccentPair())
        let second = try #require(image.dominantAccentPair())
        #expect(first.0 == second.0)
        #expect(first.1 == second.1)
    }

    @Test("artworkAccentColor returns the normalized primary")
    func legacyColor() throws {
        let color = try #require(solidImage(0x3070E0).artworkAccentColor())
        let lch = OKLCH(color)
        #expect(lch.l >= 0.71 && lch.l <= 0.85)
    }
}

@Suite("Daylight palette")
struct DaylightTests {
    /// A fixed day (no DST change) in the current calendar, at `hour:minute`.
    static func date(_ hour: Int, _ minute: Int = 0) -> Date {
        var components = DateComponents()
        components.year = 2026; components.month = 6; components.day = 15
        components.hour = hour; components.minute = minute
        return Calendar.current.date(from: components)!
    }

    @Test("Each phase holds its keyframe colour", arguments: [
        (1, Theme.Phase.night), (3, .night), (6, .dawn), (12, .day), (15, .day), (19, .dusk), (23, .night),
    ])
    func holds(hour: Int, phase: Theme.Phase) {
        #expect(Theme.daylight(at: Self.date(hour)).isClose(to: Theme.daylight(phase)))
    }

    @Test("Midpoints of each melt are the halfway Oklab blend", arguments: [
        // (hour, minute, from, to) — the melt windows are 3.5–5.5, 7–9, 16–18, 19.5–21.5.
        (4, 30, Theme.Phase.night, Theme.Phase.dawn), (8, 0, .dawn, .day), (17, 0, .day, .dusk), (20, 30, .dusk, .night),
    ])
    func midpoints(hour: Int, minute: Int, from: Theme.Phase, to: Theme.Phase) {
        let expected = Theme.daylight(from).blended(with: Theme.daylight(to), 0.5)
        #expect(Theme.daylight(at: Self.date(hour, minute)).isClose(to: expected, tolerance: 1e-9))
    }

    @Test("Wraps through midnight without a jump")
    func wrapsMidnight() {
        let before = Theme.daylight(at: Self.date(23, 59))
        let after = Theme.daylight(at: Self.date(0, 1))
        #expect(before.isClose(to: after))
        #expect(after.isClose(to: Theme.daylight(.night)))
    }

    @Test("Continuous: no minute-to-minute step is visible")
    func continuous() {
        var previous = Theme.daylight(at: Self.date(0, 0))
        for minute in stride(from: 1, through: 24 * 60, by: 1) {
            let current = Theme.daylight(at: Self.date(0, 0).addingTimeInterval(Double(minute) * 60))
            let step = max(oklabDistance(previous.fromLCH.lab, current.fromLCH.lab),
                           oklabDistance(previous.toLCH.lab, current.toLCH.lab))
            #expect(step < 0.005, "jump of \(step) at minute \(minute)")
            previous = current
        }
    }

    @Test("Phase(date:) buckets hours", arguments: [
        (4, Theme.Phase.night), (5, .dawn), (7, .dawn), (8, .day), (16, .day), (17, .dusk), (19, .dusk), (20, .night), (0, .night),
    ])
    func phaseBuckets(hour: Int, phase: Theme.Phase) {
        #expect(Theme.Phase(date: Self.date(hour)) == phase)
    }

    @Test("Palette stops are calm and luminous", arguments: [Theme.Phase.dawn, .day, .dusk, .night])
    func paletteProperties(phase: Theme.Phase) {
        let accent = Theme.daylight(phase)
        for stop in [accent.fromLCH, accent.toLCH] {
            #expect(stop.l >= 0.70 && stop.l <= 0.95, "\(phase) lightness \(stop.l)")
            #expect(stop.c <= 0.12, "\(phase) chroma \(stop.c) is neon")
            #expect(stop.c >= 0.01, "\(phase) is fully gray")
            #expect(stop.lab.inGamut)
        }
        #expect(accent.glow > 0 && accent.glow <= 0.25)
    }

    @Test("Night glows least")
    func nightGlowIsDimmest() {
        let night = Theme.daylight(.night).glow
        for phase in [Theme.Phase.dawn, .day, .dusk] {
            #expect(night <= Theme.daylight(phase).glow)
        }
    }
}

@Suite("Neutral ramp and text contrast")
struct ContrastTests {
    static func luminance(_ step: Theme.Neutral) -> Double {
        let (r, g, b) = rgb(step.hex)
        return relativeLuminance(r, g, b)
    }

    /// Text colour (alpha-composited onto `background`) vs the background.
    static func ratio(text: NSColor, on background: Theme.Neutral, appearance: NSAppearance.Name = .darkAqua) -> Double {
        let t = resolvedRGBA(text, appearance: appearance)
        let (br, bg, bb) = rgb(background.hex)
        let r = t.r * t.a + br * (1 - t.a)
        let g = t.g * t.a + bg * (1 - t.a)
        let b = t.b * t.a + bb * (1 - t.a)
        return contrastRatio(relativeLuminance(r, g, b), relativeLuminance(br, bg, bb))
    }

    @Test("The ramp rises in lightness, stays dark and near-neutral")
    func rampOrder() {
        let steps = Theme.Neutral.allCases
        for (a, b) in zip(steps, steps.dropFirst()) {
            #expect(a.lab.l < b.lab.l, "\(a) should be darker than \(b)")
        }
        for step in steps {
            #expect(step.lab.l < 0.35)
            #expect(step.lab.lch.c < 0.03, "\(step) is too colourful")
        }
    }

    @Test("Primary text reaches AAA (7:1) on every ramp step", arguments: Theme.Neutral.allCases)
    func primaryText(step: Theme.Neutral) {
        #expect(Self.ratio(text: NSColor(Theme.text), on: step) >= 7)
    }

    @Test("Secondary text reaches AA (4.5:1) on base, raised, card and hover",
          arguments: [Theme.Neutral.base, .raised, .card, .hover])
    func secondaryText(step: Theme.Neutral) {
        #expect(Self.ratio(text: NSColor(Theme.textSecondary), on: step) >= 4.5)
    }

    @Test("Tertiary text reaches 3:1 (AA large text / UI) on every surface step",
          arguments: [Theme.Neutral.base, .raised, .card, .hover])
    func tertiaryText(step: Theme.Neutral) {
        #expect(Self.ratio(text: NSColor(Theme.textTertiary), on: step) >= 3)
    }

    @Test("Tertiary text reaches AA body (4.5:1) on the card, as Theme.swift documents")
    func tertiaryBodyContrast() {
        let ratio = Self.ratio(text: NSColor(Theme.textTertiary), on: .card)
        #expect(ratio >= 4.5)
        #expect(Self.ratio(text: NSColor(Theme.textTertiary), on: .hover) >= 4.5)
    }

    @Test("Adaptive colours resolve to the normal variant in the standard appearances")
    func adaptiveNormal() {
        let color = NSColor.adaptive(normal: NSColor(hex: 0x102030), highContrast: NSColor(hex: 0xFFFFFF))
        for appearance in [NSAppearance.Name.darkAqua, .aqua] {
            let c = resolvedRGBA(color, appearance: appearance)
            #expect(abs(c.r - Double(0x10) / 255) < 1e-3)
            #expect(abs(c.b - Double(0x30) / 255) < 1e-3)
        }
    }

    @Test("Text steps descend: primary > secondary > tertiary > quaternary")
    func textOrder() {
        let ratios = [Theme.text, Theme.textSecondary, Theme.textTertiary, Theme.textQuaternary]
            .map { Self.ratio(text: NSColor($0), on: .card) }
        #expect(ratios == ratios.sorted(by: >))
    }

    @Test("Semantic colours read on the card (3:1+)")
    func semantic() {
        for color in [Theme.charging, Theme.low, Theme.warning] {
            #expect(Self.ratio(text: NSColor(color), on: .card) >= 3)
        }
    }
}

@Suite("Formatting and motion helpers")
struct FormattingTests {
    @Test("TimeFormat.clock", arguments: [
        (0.0, "0:00"), (59.9, "0:59"), (60, "1:00"), (65, "1:05"), (3599, "59:59"), (3600, "1:00:00"),
        (3725, "1:02:05"), (-5, "0:00"), (.nan, "0:00"), (.infinity, "0:00"),
    ])
    func clock(seconds: Double, expected: String) {
        #expect(TimeFormat.clock(seconds) == expected)
    }

    @Test("Stagger delays grow with the index")
    func stagger() {
        // Animations aren't comparable; just make sure they build for a range of indices.
        for i in 0..<8 { _ = Theme.Motion.stagger(i) }
        #expect(Theme.Motion.staggerStep > 0.02 && Theme.Motion.staggerStep < 0.05)
    }
}

@Suite("Panel shadow")
struct PanelShadowTests {
    @Test("The window leaves more room than any shadow reaches, so none is clipped")
    func paddingCoversEveryShadow() {
        for style in [Theme.PanelShadow.open, Theme.PanelShadow.island, Theme.PanelShadow.none] {
            #expect(Theme.PanelShadow.padding >= style.reach + 8, "reach \(style.reach) vs padding \(Theme.PanelShadow.padding)")
        }
    }

    @Test("The open shadow is a deep, soft lift, not a hard halo")
    func openIsSubtle() {
        let open = Theme.PanelShadow.open
        #expect(open.opacity <= 0.45)
        #expect(open.radius <= 24)
        #expect(open.y <= 12)
        #expect(Theme.PanelShadow.padding >= Theme.PanelShadow.contact.reach + 8)
    }

    @Test("Only the floating island casts a shadow while collapsed")
    func collapsedStyles() {
        #expect(Theme.PanelShadow.style(open: false, island: false).opacity == 0)
        #expect(Theme.PanelShadow.style(open: false, island: true) == Theme.PanelShadow.island)
        #expect(Theme.PanelShadow.style(open: true, island: false) == Theme.PanelShadow.open)
        #expect(Theme.PanelShadow.style(open: true, island: true) == Theme.PanelShadow.open)
    }
}

@Suite("Contrast gate and hue-aware blending")
struct ContrastGateTests {
    @Test("meeting(contrast:) lifts lightness until the ratio holds, keeping hue", arguments: [0.0, 40, 150, 280])
    func gate(hue: Double) {
        let card = Theme.Neutral.card.lab
        let dim = OKLCH(l: 0.30, c: 0.08, h: hue)
        let fixed = dim.meeting(contrast: 4.5, against: card)
        #expect(fixed.contrast(against: card) >= 4.5 - 0.01)
        #expect(fixed.h == dim.h)
        let bright = OKLCH(l: 0.85, c: 0.08, h: hue)
        #expect(bright.meeting(contrast: 4.5, against: card) == bright)
    }

    @Test("Every daylight accent keeps text at 4.5:1 and fills at 3:1", arguments: [Theme.Phase.dawn, .day, .dusk, .night])
    func daylightContrast(phase: Theme.Phase) {
        let accent = Theme.daylight(phase)
        #expect(accent.accentTextLCH.contrast(against: Theme.Neutral.hover.lab) >= 4.5 - 0.01)
        #expect(accent.accentFill.contrast(against: Theme.Neutral.card.lab) >= 3 - 0.01)
    }

    @Test("Far-apart hues blend through colour, not grey")
    func hueAwareMix() {
        let a = OKLCH(l: 0.8, c: 0.1, h: 350), b = OKLCH(l: 0.8, c: 0.1, h: 20)
        let mid = a.mixed(with: b, 0.5)
        #expect(mid.c > 0.09)
        #expect(mid.hueDistance(to: OKLCH(l: 0.8, c: 0.1, h: 5)) < 1)
    }

    @Test("Faintly tinted art blends with daylight; pure gray stays nil")
    func weakArtBlends() throws {
        let day = Theme.daylight(.day)
        #expect(Accent(image: solidImage(0x808080), daylight: day) == nil)
        let faint = try #require(Accent(image: solidImage(0x8A8078), daylight: day))
        #expect(faint.fromLCH.hueDistance(to: day.fromLCH) < 60)
    }
}
