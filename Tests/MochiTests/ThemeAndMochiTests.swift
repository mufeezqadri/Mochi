import AppKit
import SwiftUI
import Testing
@testable import Mochi

@MainActor
@Suite struct NotchThemeTests {
    private let art = Accent(hex: 0x3366CC, 0x66CCFF)
    private let day = Theme.daylight(.day)

    @Test func accentSelectionMatrix() {
        for theme in NotchTheme.allCases {
            for follows in [true, false] {
                for hasArt in [true, false] {
                    let result = NotchTheme.resolve(theme: theme, followsArtwork: follows, artwork: hasArt ? art : nil, daylight: day)
                    if follows && hasArt {
                        #expect(result == art)
                    } else if let fixed = theme.fixedAccent {
                        #expect(result == fixed)
                    } else {
                        #expect(result == day)
                    }
                }
            }
        }
    }

    @Test func viewModelAccentFollowsTheTheme() {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        let model = NotchViewModel(defaults: scratch.defaults, pasteboard: makePrivatePasteboard(), calendarAccess: .denied)
        #expect(model.accent == model.daylight)
        model.theme = .matcha
        #expect(model.accent == NotchTheme.matcha.fixedAccent)
    }

    @Test func persistence() {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        #expect(NotchTheme.load(from: scratch.defaults) == .automatic)
        #expect(NotchTheme.loadFollowsArtwork(from: scratch.defaults))
        let first = NotchViewModel(defaults: scratch.defaults, pasteboard: makePrivatePasteboard(), calendarAccess: .denied)
        first.theme = .ocean
        first.themeFollowsArtwork = false
        #expect(scratch.defaults.string(forKey: "notch.theme") == "ocean")
        #expect(scratch.defaults.object(forKey: "notch.theme.followsArtwork") as? Bool == false)
        let second = NotchViewModel(defaults: scratch.defaults, pasteboard: makePrivatePasteboard(), calendarAccess: .denied)
        #expect(second.theme == .ocean)
        #expect(second.themeFollowsArtwork == false)
    }

    @Test func unknownStoredThemeFallsBackToAutomatic() {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        scratch.defaults.set("nonsense", forKey: "notch.theme")
        #expect(NotchTheme.load(from: scratch.defaults) == .automatic)
    }

    @Test(arguments: NotchTheme.allCases.compactMap(\.fixedAccent) + [Theme.daylight(.day)])
    func everyThemeKeepsTextAndFillsReadable(accent: Accent) {
        #expect(accent.accentTextLCH.contrast(against: Theme.Neutral.hover.lab) >= 4.5 - 0.01)
        #expect(accent.accentFill.contrast(against: Theme.Neutral.card.lab) >= 3 - 0.01)
        let text = resolvedRGBA(NSColor(accent.accentText))
        let card = resolvedRGBA(NSColor(accent.card))
        let ratio = contrastRatio(relativeLuminance(text.r, text.g, text.b), relativeLuminance(card.r, card.g, card.b))
        #expect(ratio >= 7)
        #expect(OKLCH(NSColor(accent.accentText)).c <= 0.075)
    }

    @Test func themesAreDistinctWithNames() {
        let accents = NotchTheme.allCases.compactMap(\.fixedAccent)
        #expect(accents.count == NotchTheme.allCases.count - 1)
        for (i, a) in accents.enumerated() { for b in accents[(i + 1)...] { #expect(a != b) } }
        #expect(NotchTheme.allCases.allSatisfy { !$0.displayName.isEmpty })
    }

    @Test func menuModel() {
        let menu = ThemeMenuModel(current: .sunset, followsArtwork: false)
        #expect(menu.rows.map(\.theme) == NotchTheme.allCases)
        #expect(menu.rows.filter(\.checked).map(\.theme) == [.sunset])
        #expect(menu.matchAlbumArt == false)
        #expect(menu.matchAlbumArtTitle == "Match Album Art")
        #expect(ThemeMenuModel(current: .automatic, followsArtwork: true).matchAlbumArt)
    }

    @Test func swatchIsDrawn() {
        let image = NotchTheme.swatch(for: NotchTheme.mochiPink.fixedAccent!)
        #expect(image.size == NSSize(width: 12, height: 12))
    }
}

@MainActor
@Suite struct MochiReactionsTests {
    private func calendar() -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    private func date(_ day: Int, _ hour: Int) -> Date {
        calendar().date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour))!
    }

    @Test func fullChargeFiresOncePerCycleAndRearms() {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        let r = MochiReactions(defaults: scratch.defaults)
        #expect(r.batteryChanged(level: 99, pluggedIn: true) == false)
        #expect(r.batteryChanged(level: 100, pluggedIn: true))
        #expect(r.batteryChanged(level: 100, pluggedIn: true) == false)
        // A dip to 96 is still the same cycle.
        #expect(r.batteryChanged(level: 96, pluggedIn: true) == false)
        #expect(r.batteryChanged(level: 100, pluggedIn: true) == false)
        // Below 95 re-arms.
        #expect(r.batteryChanged(level: 94, pluggedIn: true) == false)
        #expect(r.batteryChanged(level: 100, pluggedIn: true))
        // Unplugging re-arms too; 100% on battery never fires.
        #expect(r.batteryChanged(level: 100, pluggedIn: false) == false)
        #expect(r.batteryChanged(level: 100, pluggedIn: true))
    }

    @Test func greetingOncePerDayAndNotBeforeFive() {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        let clock = TestClock(date(10, 4))
        let r = MochiReactions(defaults: scratch.defaults, now: { clock.now }, calendar: calendar())
        #expect(r.greetingDue() == false)
        clock.now = date(10, 5)
        #expect(r.greetingDue())
        #expect(r.greetingDue() == false)
        clock.now = date(10, 22)
        #expect(r.greetingDue() == false)
        clock.now = date(11, 6)
        #expect(r.greetingDue())
    }

    @Test func greetingPersistsAcrossInstances() {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        let first = MochiReactions(defaults: scratch.defaults, now: { self.date(10, 9) }, calendar: calendar())
        #expect(first.greetingDue())
        let second = MochiReactions(defaults: scratch.defaults, now: { self.date(10, 12) }, calendar: calendar())
        #expect(second.greetingDue() == false)
        #expect(scratch.defaults.string(forKey: "notch.mochi.lastGreeting") == "2026-03-10")
    }

    private func makeModel(_ scratch: ScratchDefaults, hour: Int = 9) -> NotchViewModel {
        let model = NotchViewModel(defaults: scratch.defaults, pasteboard: makePrivatePasteboard(), calendarAccess: .denied)
        model.reactions = MochiReactions(defaults: scratch.defaults, now: { self.date(10, hour) }, calendar: calendar())
        model.isScreenLocked = { false }
        return model
    }

    @Test func greetingWaitsForTheUnlockAndAVisibleNotch() {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        let model = makeModel(scratch)
        var locked = true
        model.isScreenLocked = { locked }
        model.reactToWake()                       // wake on the lock screen: not yet
        #expect(model.transientActivity == nil)
        model.isExpanded = true
        locked = false
        model.reactToWake()                       // panel open: not yet either
        #expect(model.transientActivity == nil)
        model.isExpanded = false
        model.reactToWake()                       // unlocked and visible: good morning
        #expect(model.transientActivity == .mochi(mood: .sleepy, text: "Good morning"))
    }

    @Test func reactionsDefaultOnAndPersist() {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        let model = makeModel(scratch)
        #expect(model.mochiReactions)
        model.mochiReactions = false
        #expect(scratch.defaults.object(forKey: "notch.mochi.reactions") as? Bool == false)
        #expect(makeModel(scratch).mochiReactions == false)
    }

    @Test func timerDoneShowsFaceOnlyWhenOn() {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        let model = makeModel(scratch)
        #expect(model.timerDoneShowsFace)
        model.mochiReactions = false
        #expect(model.timerDoneShowsFace == false)
    }

    @Test func fullChargeAndGreetingPulseMochi() {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        let model = makeModel(scratch)
        let clock = TestClock(date(10, 9))
        model.reactions = MochiReactions(defaults: scratch.defaults, now: { clock.now }, calendar: calendar())
        model.reactToWake()
        #expect(model.transientActivity == .mochi(mood: .sleepy, text: "Good morning"))
        clock.advance(10 * 60)                    // one reaction every ten minutes
        model.batteryReadingChanged(level: 100, pluggedIn: true)
        #expect(model.transientActivity == .mochi(mood: .happy, text: "Fully charged"))
    }

    @Test func settingOffMeansNoMochiPeeks() {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        let model = makeModel(scratch)
        model.mochiReactions = false
        model.reactToWake()
        model.batteryReadingChanged(level: 100, pluggedIn: true)
        #expect(model.transientActivity == nil)
        // The day was not used up while off.
        model.mochiReactions = true
        model.reactToWake()
        #expect(model.transientActivity == .mochi(mood: .sleepy, text: "Good morning"))
    }

    @Test func mochiPeekRules() {
        let a = NotchViewModel.Activity.mochi(mood: .happy, text: "x")
        #expect(a.priority == 35)
        #expect(a.duration == 3)
        #expect(a.isSameKind(as: .mochi(mood: .sleepy, text: "y")))
        #expect(a.priority < NotchViewModel.Activity.timerDone.priority)
        #expect(a.priority > NotchViewModel.Activity.volume(level: 0, muted: false).priority)
    }

    @Test(arguments: [CGFloat(32), 16])
    func mochiPeekIsVisibleInTheCollapsedIsland(height: CGFloat) throws {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        let model = NotchViewModel(defaults: scratch.defaults, pasteboard: makePrivatePasteboard(), calendarAccess: .denied)
        model.notchSize = CGSize(width: 185, height: height)
        model.pulse(.mochi(mood: .happy, text: "Fully charged"))
        let size = model.collapsedSize
        let renderer = ImageRenderer(content: NotchView(model: model).frame(width: size.width, height: size.height))
        renderer.scale = 2
        let bitmap = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
        var lit = 0
        for x in stride(from: 0, to: bitmap.pixelsWide, by: 2) {
            for y in stride(from: 0, to: bitmap.pixelsHigh, by: 2) {
                if let c = bitmap.colorAt(x: x, y: y), c.alphaComponent > 0.5, c.brightnessComponent > 0.3 { lit += 1 }
            }
        }
        #expect(lit > 20)
    }
}
