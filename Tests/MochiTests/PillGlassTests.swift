import AppKit
import SwiftUI
import Testing
@testable import Mochi

/// The pill's glass: legible over anything, warm, level, and calm at rest.
@Suite("Pill glass")
struct PillGlassTests {
    /// The tint and dim layers (and the material, taken as passing the
    /// backdrop straight through: the worst case) over an sRGB backdrop.
    private func glass(over backdrop: (Double, Double, Double), dim: Double) -> (Double, Double, Double) {
        func over(_ top: (Double, Double, Double), _ alpha: Double, _ bottom: (Double, Double, Double)) -> (Double, Double, Double) {
            (top.0 * alpha + bottom.0 * (1 - alpha), top.1 * alpha + bottom.1 * (1 - alpha), top.2 * alpha + bottom.2 * (1 - alpha))
        }
        let tinted = over(rgb(PillGlass.tint), PillGlass.tintOpacity, backdrop)
        return over(rgb(PillGlass.dimInk), dim, tinted)
    }

    private func contrast(text opacity: Double, over backdrop: (Double, Double, Double), dim: Double) -> Double {
        let bg = glass(over: backdrop, dim: dim)
        let ink = rgb(PillGlass.ink)
        let text = (ink.0 * opacity + bg.0 * (1 - opacity), ink.1 * opacity + bg.1 * (1 - opacity), ink.2 * opacity + bg.2 * (1 - opacity))
        return contrastRatio(relativeLuminance(text.0, text.1, text.2), relativeLuminance(bg.0, bg.1, bg.2))
    }

    private let white = (1.0, 1.0, 1.0)
    private let black = (0.0, 0.0, 0.0)

    @Test func primaryTextReadsOverWhiteAndBlack() {
        let bright = PillGlass.dim(forLuminance: 1)
        let dark = PillGlass.dim(forLuminance: 0)
        #expect(contrast(text: PillGlass.primaryOpacity, over: white, dim: bright) >= 4.5)
        #expect(contrast(text: PillGlass.primaryOpacity, over: black, dim: dark) >= 4.5)
    }

    @Test func primaryTextReadsOverWhiteEvenIfTheBackdropWasMisjudgedDark() {
        // The estimate can be wrong (a white page in Dark Mode): the lightest dim still holds.
        #expect(contrast(text: PillGlass.primaryOpacity, over: white, dim: PillGlass.dimRange.lowerBound) >= 4.5)
    }

    @Test func secondaryTextReadsOverWhiteAndBlack() {
        #expect(contrast(text: PillGlass.secondaryOpacity, over: white, dim: PillGlass.dim(forLuminance: 1)) >= 4.5)
        #expect(contrast(text: PillGlass.secondaryOpacity, over: black, dim: PillGlass.dim(forLuminance: 0)) >= 4.5)
    }

    @Test func dimRunsFromLightOverDarkToFirmOverLight() {
        #expect(abs(PillGlass.dim(forLuminance: 0) - 0.18) < 0.001)
        #expect(abs(PillGlass.dim(forLuminance: 1) - 0.38) < 0.001)
        // Out-of-range samples are clamped.
        #expect(PillGlass.dim(forLuminance: -1) == PillGlass.dim(forLuminance: 0))
        #expect(PillGlass.dim(forLuminance: 2) == PillGlass.dim(forLuminance: 1))
    }

    @Test func dimNeverDropsAsTheBackdropBrightens() {
        var previous = PillGlass.dim(forLuminance: 0)
        for step in 1...100 {
            let next = PillGlass.dim(forLuminance: Double(step) / 100)
            #expect(next >= previous)
            previous = next
        }
    }

    @Test func theBackdropIsJudgedFromTheAppearanceWithoutCapturingTheScreen() {
        // No pixels are read (that needs Screen Recording): light windows
        // are likely in Light Mode, dark ones in Dark Mode.
        let light = PillGlass.estimatedLuminance(dark: false)
        let dark = PillGlass.estimatedLuminance(dark: true)
        #expect(light > 0.7)
        #expect(dark < 0.3)
        #expect(PillGlass.dim(forLuminance: light) > PillGlass.dim(forLuminance: dark))
    }

    @Test func theTintIsThePanelsWarmBrownBlack() {
        // Warm: red above blue, like the notch panel; not the old cool lilac grey.
        let tint = rgb(PillGlass.tint)
        #expect(tint.0 > tint.2)
        #expect(Theme.Neutral.allCases.map(\.hex).contains(PillGlass.tint))
        #expect(Theme.Neutral.allCases.map(\.hex).contains(PillGlass.dimInk))
        #expect(PillGlass.ink == 0xF6EDE0)
    }
}

@Suite("Pill size and lift")
struct PillLayoutTests {
    @Test func biggerCalmerMeasurements() {
        #expect(PillMetrics.width == 440)
        #expect(PillMetrics.restingHeight == 56)
        #expect(PillMetrics.fieldFontSize == 17)
        #expect(PillMetrics.glyphSize == 12)
        #expect(PillMetrics.hitArea == 26)
    }

    @Test func roomAroundThePillFitsTheShadowAndGlowButNoTilt() {
        let lifted = PillLift.look(lifted: true, reduceMotion: false)
        // The deepest shadow fades out before the window's edge.
        #expect(PillMetrics.margin.bottom >= lifted.shadowY + lifted.shadowRadius * 2)
        #expect(PillMetrics.margin.leading >= lifted.shadowRadius * 1.5)
        #expect(PillMetrics.margin.leading == PillMetrics.margin.trailing)
        // Leaner than the tilted pill's 34pt sides.
        #expect(PillMetrics.margin.leading <= 40)
        // The widest state glow fades out before the window's edge (about two radii).
        let glows: [PillGlow] = [.listening(level: 1), .thinking, .answering]
        let widest = glows.map { $0.look(reduceMotion: false).radius }.max()!
        #expect(PillMetrics.margin.top >= widest * 2)
        #expect(PillMetrics.margin.leading >= widest * 2)
    }

    @Test func draggingLiftsThePillAndLettingGoSettlesIt() {
        let rest = PillLift.look(lifted: false, reduceMotion: false)
        let lifted = PillLift.look(lifted: true, reduceMotion: false)
        #expect(rest.scale == 1)
        #expect(abs(lifted.scale - 1.02) < 0.001)
        #expect(lifted.shadowRadius > rest.shadowRadius)
        #expect(lifted.shadowY > rest.shadowY)
        #expect(lifted.shadowOpacity > rest.shadowOpacity)
    }

    @Test func reduceMotionLiftsWithShadowOnly() {
        let lifted = PillLift.look(lifted: true, reduceMotion: true)
        #expect(lifted.scale == 1)
        #expect(lifted.shadowRadius > PillLift.look(lifted: false, reduceMotion: true).shadowRadius)
    }

    @MainActor @Test func windowControlsShowOnlyOnHover() {
        let chrome = PillChrome()
        #expect(!chrome.showsWindowControls)
        chrome.hovering = true
        #expect(chrome.showsWindowControls)
        chrome.hovering = false
        #expect(!chrome.showsWindowControls)
    }

    @MainActor @Test func dragStateLiftsTheChrome() {
        let chrome = PillChrome()
        #expect(!chrome.lifted)
        chrome.lifted = true
        #expect(PillLift.look(lifted: chrome.lifted, reduceMotion: false).scale > 1)
    }
}
