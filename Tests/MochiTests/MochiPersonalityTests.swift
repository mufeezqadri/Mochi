import AppKit
import SwiftUI
import Testing
@testable import Mochi

private func utcCalendar() -> Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
}

private func day(_ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
    utcCalendar().date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour, minute: minute))!
}

private let minute: TimeInterval = 60

// MARK: - The rules

@MainActor
@Suite struct MochiPersonalityRulesTests {
    private func rules(_ scratch: ScratchDefaults, _ clock: TestClock) -> MochiReactions {
        MochiReactions(defaults: scratch.defaults, now: { clock.now }, calendar: utcCalendar())
    }

    // Curious

    @Test func curiousNeedsThirtyMinutesWithoutMusic() {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let clock = TestClock(day(10))
        let r = rules(scratch, clock)
        r.musicChanged(playing: true)
        clock.advance(5 * minute)
        r.musicChanged(playing: false)
        clock.advance(29 * minute)
        #expect(r.songStarted() == false)           // 29 minutes of quiet: just a song
        r.musicChanged(playing: false)
        clock.advance(30 * minute)
        #expect(r.songStarted())                    // 30 minutes: curious
        clock.advance(3 * minute)
        #expect(r.songStarted() == false)           // the next song of the same run
    }

    @Test func curiousCountsQuietFromLaunch() {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let clock = TestClock(day(10))
        let r = rules(scratch, clock)
        clock.advance(29 * minute + 59)
        #expect(r.songStarted() == false)
        r.musicChanged(playing: false)
        clock.advance(30 * minute)
        #expect(r.songStarted())
    }

    @Test func curiousIsNotArmedByAPauseThatEndedTheQuiet() {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let clock = TestClock(day(10))
        let r = rules(scratch, clock)
        clock.advance(40 * minute)
        r.musicChanged(playing: true)               // music resumed (same song): no new song yet
        clock.advance(2 * minute)
        r.musicChanged(playing: false)
        clock.advance(1 * minute)
        #expect(r.songStarted() == false)           // only a minute of quiet since
    }

    @Test func curiousTextIsAShortTitle() {
        #expect(MochiReactions.curiousText(title: "Yellow") == "Yellow")
        #expect(MochiReactions.curiousText(title: "Hello (Remastered 2011)") == "Hello")
        #expect(MochiReactions.curiousText(title: "Song - Live at Wembley") == "Song")
        #expect(MochiReactions.curiousText(title: "Song [Live]") == "Song")
        #expect(MochiReactions.curiousText(title: nil) == "Ooh, music")
        #expect(MochiReactions.curiousText(title: "  ") == "Ooh, music")
        #expect(MochiReactions.curiousText(title: "A Very Long Song Title Indeed") == "Ooh, music")
    }

    // Groovy

    @Test func groovyAfterTwentyMinutesOfMusic() {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let clock = TestClock(day(10))
        let r = rules(scratch, clock)
        #expect(r.grooveDue() == false)             // nothing playing
        r.musicChanged(playing: true)
        clock.advance(19 * minute + 59)
        #expect(r.grooveDue() == false)
        clock.advance(1)
        #expect(r.grooveDue())
        clock.advance(30 * minute)
        #expect(r.grooveDue() == false)             // once per session
    }

    @Test func groovyNeedsContinuousMusic() {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let clock = TestClock(day(10))
        let r = rules(scratch, clock)
        r.musicChanged(playing: true)
        clock.advance(15 * minute)
        r.musicChanged(playing: false)
        clock.advance(1 * minute)
        r.musicChanged(playing: true)
        clock.advance(15 * minute)
        #expect(r.grooveDue() == false)             // 15 continuous minutes, not 30
        clock.advance(5 * minute)
        #expect(r.grooveDue())
    }

    @Test func groovySessionResetsAfterTenQuietMinutes() {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let clock = TestClock(day(10))
        let r = rules(scratch, clock)
        r.musicChanged(playing: true)
        clock.advance(20 * minute)
        #expect(r.grooveDue())
        r.musicChanged(playing: false)
        clock.advance(9 * minute + 59)              // a short break: same session
        r.musicChanged(playing: true)
        clock.advance(25 * minute)
        #expect(r.grooveDue() == false)
        r.musicChanged(playing: false)
        clock.advance(10 * minute)                  // ten quiet minutes: a new session
        r.musicChanged(playing: true)
        clock.advance(20 * minute)
        #expect(r.grooveDue())
    }

    // Focused

    @Test func focusedNeedsAFifteenMinuteTimer() {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let r = rules(scratch, TestClock(day(10)))
        #expect(r.focusTimerStarted(duration: 14 * minute) == false)
        #expect(r.focusTimerStarted(duration: 14 * minute + 59) == false)
        #expect(r.focusTimerStarted(duration: 15 * minute))
        #expect(r.focusTimerStarted(duration: 60 * minute))
    }

    // Proud

    @Test func proudOnTheThirdDayInARow() {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let clock = TestClock(day(1))
        let r = rules(scratch, clock)
        #expect(r.focusCompleted(duration: 15 * minute) == nil)
        #expect(r.focusCompleted(duration: 15 * minute) == nil)
        clock.now = day(2, 23, 30)
        #expect(r.focusCompleted(duration: 20 * minute) == nil)
        clock.now = day(3, 0, 10)
        #expect(r.focusCompleted(duration: 15 * minute) == 3)
        #expect(r.focusCompleted(duration: 15 * minute) == nil)   // once a day
        clock.now = day(4)
        #expect(r.focusCompleted(duration: 15 * minute) == 4)
        clock.now = day(6)                                      // day 5 missed
        #expect(r.focusCompleted(duration: 15 * minute) == nil)
        clock.now = day(7)
        #expect(r.focusCompleted(duration: 15 * minute) == nil)
        clock.now = day(8)
        #expect(r.focusCompleted(duration: 15 * minute) == 3)
    }

    @Test func proudIgnoresShortTimersAndGaps() {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let clock = TestClock(day(1))
        let r = rules(scratch, clock)
        #expect(r.focusCompleted(duration: 15 * minute) == nil)
        clock.now = day(2)
        #expect(r.focusCompleted(duration: 14 * minute) == nil)  // too short: day 2 doesn't count
        clock.now = day(3)
        #expect(r.focusCompleted(duration: 15 * minute) == nil)
        clock.now = day(4)
        #expect(r.focusCompleted(duration: 15 * minute) == nil)  // 3 and 4 only
        clock.now = day(5)
        #expect(r.focusCompleted(duration: 15 * minute) == 3)
    }

    @Test func focusDaysPersist() {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let clock = TestClock(day(1))
        _ = rules(scratch, clock).focusCompleted(duration: 15 * minute)
        clock.now = day(2)
        _ = rules(scratch, clock).focusCompleted(duration: 15 * minute)
        #expect(scratch.defaults.stringArray(forKey: "notch.mochi.focusDays") == ["2026-03-01", "2026-03-02"])
        clock.now = day(3)
        #expect(rules(scratch, clock).focusCompleted(duration: 15 * minute) == 3)
    }

    // Shy

    @Test func shyOnTheFirstPinOfTheDay() {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let clock = TestClock(day(10, 9))
        let r = rules(scratch, clock)
        #expect(r.firstPinToday())
        clock.advance(3 * 3600)
        #expect(r.firstPinToday() == false)
        #expect(rules(scratch, clock).firstPinToday() == false)  // remembered
        clock.now = day(11, 8)
        #expect(r.firstPinToday())
    }

    // Worried

    @Test func worriedOnceAtTenPercentUnplugged() {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let r = rules(scratch, TestClock(day(10)))
        #expect(r.lowBatteryWorry(level: 11, pluggedIn: false) == false)
        #expect(r.lowBatteryWorry(level: 10, pluggedIn: true) == false)
        #expect(r.lowBatteryWorry(level: 10, pluggedIn: false))
        #expect(r.lowBatteryWorry(level: 9, pluggedIn: false) == false)
        #expect(r.lowBatteryWorry(level: 9, pluggedIn: true) == false)   // plugged in: re-arms
        #expect(r.lowBatteryWorry(level: 12, pluggedIn: false) == false)
        #expect(r.lowBatteryWorry(level: 10, pluggedIn: false))
    }

    // Cooldown and deferral

    @Test func tenMinuteCooldown() {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let clock = TestClock(day(10))
        let r = rules(scratch, clock)
        #expect(r.cooldownClear)
        r.noteReaction()
        #expect(r.cooldownClear == false)
        clock.advance(9 * minute + 59)
        #expect(r.cooldownClear == false)
        clock.advance(1)
        #expect(r.cooldownClear)
    }

    @Test func aDeferredReactionKeepsForAMinute() {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let clock = TestClock(day(10))
        let r = rules(scratch, clock)
        #expect(r.takeDeferred() == nil)
        r.deferReaction(.shy, text: "a")
        r.deferReaction(.focused, text: "b")       // the latest wins
        clock.advance(60)
        #expect(r.takeDeferred()?.text == "b")
        #expect(r.takeDeferred() == nil)
        r.deferReaction(.shy, text: "c")
        clock.advance(61)
        #expect(r.takeDeferred() == nil)
    }
}

// MARK: - In the notch

@MainActor
@Suite struct MochiPersonalityModelTests {
    private func makeModel(_ scratch: ScratchDefaults, _ clock: TestClock) -> NotchViewModel {
        let model = NotchViewModel(defaults: scratch.defaults, pasteboard: makePrivatePasteboard(), calendarAccess: .denied)
        model.reactions = MochiReactions(defaults: scratch.defaults, now: { clock.now }, calendar: utcCalendar())
        model.isScreenLocked = { false }
        return model
    }

    @Test func curiousTakesOverTheSongPeekAfterQuiet() {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let clock = TestClock(day(10))
        let model = makeModel(scratch, clock)
        clock.advance(30 * minute)
        model.musicPlayingChanged(true)
        model.trackStarted(id: "a", title: "Yellow")
        #expect(model.transientActivity == .mochi(mood: .curious, text: "Yellow"))
        model.trackStarted(id: "b", title: "Clocks")
        #expect(model.transientActivity == .trackChange("b"))
    }

    @Test func aSongAfterShortQuietIsJustTheSongPeek() {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let clock = TestClock(day(10))
        let model = makeModel(scratch, clock)
        clock.advance(29 * minute)
        model.musicPlayingChanged(true)
        model.trackStarted(id: "a", title: "Yellow")
        #expect(model.transientActivity == .trackChange("a"))
    }

    @Test func groovyOnTheTick() {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let clock = TestClock(day(10))
        let model = makeModel(scratch, clock)
        model.musicPlayingChanged(true)
        clock.advance(19 * minute)
        model.reactionTick()
        #expect(model.transientActivity == nil)
        clock.advance(1 * minute)
        model.reactionTick()
        #expect(model.transientActivity == .mochi(mood: .groovy, text: "Good vibes"))
    }

    @Test func focusedOnALongTimerOrARecording() {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let clock = TestClock(day(10))
        let model = makeModel(scratch, clock)
        model.timerStarted(total: 14 * minute)
        #expect(model.transientActivity == nil)
        model.timerStarted(total: 15 * minute)
        #expect(model.transientActivity == .mochi(mood: .focused, text: "Focus mode"))
        clock.advance(10 * minute)
        model.recordingStarted()
        #expect(model.transientActivity == .mochi(mood: .focused, text: "Recording"))
    }

    @Test func timerServiceReportsStartsNotResumes() {
        let timers = TimerService(now: { Date(timeIntervalSinceReferenceDate: 0) })
        var started: [TimeInterval] = []
        timers.onStart = { started.append($0.total) }
        let id = timers.start(900)
        timers.pause(id)
        timers.resume(id)                             // a resume isn't a start
        timers.cancelAll()
        #expect(started == [900])
    }

    @Test func proudReplacesTheDonePeekOnAStreak() {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let clock = TestClock(day(1))
        makeModel(scratch, clock).timerFinished(total: 15 * minute)
        clock.now = day(2)
        let second = makeModel(scratch, clock)
        second.timerFinished(total: 15 * minute)
        #expect(second.transientActivity == .timerDone)
        clock.now = day(3)
        let third = makeModel(scratch, clock)
        third.timerFinished(total: 25 * minute)
        #expect(third.transientActivity == .mochi(mood: .proud, text: "3-day streak!"))
    }

    @Test func shyOnTheFirstPinOfTheDay() {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let clock = TestClock(day(10))
        let model = makeModel(scratch, clock)
        model.clipboardItemPinned()
        #expect(model.transientActivity == .mochi(mood: .shy, text: "I'll keep that safe"))
        clock.advance(20 * minute)
        model.timerStarted(total: 20 * minute)
        clock.advance(20 * minute)
        model.clipboardItemPinned()                   // second pin today: still focused
        #expect(model.transientActivity == .mochi(mood: .focused, text: "Focus mode"))
    }

    @Test func clipboardReportsPinsNotUnpins() throws {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let pasteboard = makePrivatePasteboard()
        let store = ClipboardStore(pasteboard: pasteboard, defaults: scratch.defaults)
        var pins = 0
        store.onPin = { pins += 1 }
        pasteboard.clearContents()
        pasteboard.setString("hello", forType: .string)
        store.poll()
        let item = try #require(store.items.first)
        store.togglePin(item)
        store.togglePin(store.items[0])
        #expect(pins == 1)
    }

    @Test func tenMinutesBetweenAnyTwoReactions() {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let clock = TestClock(day(10))
        let model = makeModel(scratch, clock)
        model.timerStarted(total: 15 * minute)
        clock.advance(5 * minute)
        model.recordingStarted()
        #expect(model.transientActivity == .mochi(mood: .focused, text: "Focus mode"))
        model.clipboardItemPinned()
        #expect(model.transientActivity == .mochi(mood: .focused, text: "Focus mode"))
        clock.advance(5 * minute)
        model.recordingStarted()
        #expect(model.transientActivity == .mochi(mood: .focused, text: "Recording"))
    }

    @Test func theGreetingAndFullChargeShareTheCooldown() {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let clock = TestClock(day(10, 9))
        let model = makeModel(scratch, clock)
        model.timerStarted(total: 15 * minute)
        model.reactToWake()
        #expect(model.transientActivity == .mochi(mood: .focused, text: "Focus mode"))
        clock.advance(10 * minute)
        model.reactToWake()                           // the day wasn't used up
        #expect(model.transientActivity == .mochi(mood: .sleepy, text: "Good morning"))
    }

    @Test func glyphSwapsIgnoreAndDontStartTheCooldown() {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let clock = TestClock(day(10))
        let model = makeModel(scratch, clock)
        model.timerStarted(total: 15 * minute)
        clock.advance(1 * minute)
        model.batteryReadingChanged(level: 10, pluggedIn: false)
        #expect(model.transientActivity == .lowBattery(10))
        #expect(model.peekFace(for: .lowBattery(10)) == .worried)

        let other = makeModel(scratch, clock)
        other.reactions = MochiReactions(defaults: scratch.defaults, now: { clock.now }, calendar: utcCalendar())
        other.batteryReadingChanged(level: 10, pluggedIn: false)
        #expect(other.transientActivity == .lowBattery(10))
        let calm = makeModel(scratch, clock)
        calm.reactions = other.reactions
        calm.timerStarted(total: 15 * minute)       // the worried peek didn't start a cooldown
        #expect(calm.transientActivity == .mochi(mood: .focused, text: "Focus mode"))
    }

    @Test func neverOverAMoreImportantPeek() {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let clock = TestClock(day(10))
        let model = makeModel(scratch, clock)
        model.pulse(.lowBattery(15))
        model.timerStarted(total: 15 * minute)
        #expect(model.transientActivity == .lowBattery(15))
        // Not shown, so the cooldown didn't start.
        let other = makeModel(scratch, clock)
        other.reactions = model.reactions
        other.recordingStarted()
        #expect(other.transientActivity == .mochi(mood: .focused, text: "Recording"))
    }

    @Test func anOpenPanelHoldsTheReactionUntilItCloses() {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let clock = TestClock(day(10))
        let model = makeModel(scratch, clock)
        model.isExpanded = true
        model.clipboardItemPinned()
        #expect(model.transientActivity == nil)
        clock.advance(30)
        model.isExpanded = false
        #expect(model.transientActivity == .mochi(mood: .shy, text: "I'll keep that safe"))
    }

    @Test func aHeldReactionGoesStaleAfterAMinute() {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let clock = TestClock(day(10))
        let model = makeModel(scratch, clock)
        model.isExpanded = true
        model.timerStarted(total: 15 * minute)
        clock.advance(61)
        model.isExpanded = false
        #expect(model.transientActivity == nil)
    }

    @Test func settingOffMeansNoPersonalities() {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let clock = TestClock(day(10))
        let model = makeModel(scratch, clock)
        model.mochiReactions = false
        clock.advance(40 * minute)
        model.musicPlayingChanged(true)
        model.trackStarted(id: "a", title: "Yellow")
        #expect(model.transientActivity == .trackChange("a"))
        let quiet = makeModel(scratch, clock)
        quiet.mochiReactions = false
        quiet.musicPlayingChanged(true)
        clock.advance(25 * minute)
        quiet.reactionTick()
        quiet.timerStarted(total: 30 * minute)
        quiet.recordingStarted()
        quiet.clipboardItemPinned()
        quiet.batteryReadingChanged(level: 10, pluggedIn: false)
        #expect(quiet.transientActivity == nil)
        for d in 1...3 {
            clock.now = day(d)
            quiet.timerFinished(total: 15 * minute)
        }
        #expect(quiet.transientActivity == .timerDone)
    }

    @Test func lowBatteryAndMeetingShowTheWorriedFaceOnlyWhenOn() {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let model = makeModel(scratch, TestClock(day(10)))
        let link = MeetingLink.find(in: ["https://meet.google.com/abc-defg-hij"])!
        let soon = NotchViewModel.Activity.meeting(title: "Standup", minutes: 1, link: link, id: "e")
        let later = NotchViewModel.Activity.meeting(title: "Standup", minutes: 5, link: link, id: "e")
        let now = NotchViewModel.Activity.meeting(title: "Standup", minutes: 0, link: link, id: "e")
        #expect(model.peekFace(for: .lowBattery(20)) == .worried)
        #expect(model.peekFace(for: soon) == .worried)
        #expect(model.peekFace(for: later) == nil)
        #expect(model.peekFace(for: now) == nil)
        #expect(model.peekFace(for: .timerDone) == .celebrating)
        #expect(model.peekFace(for: .mochi(mood: .shy, text: "")) == .shy)
        #expect(model.peekFace(for: .charging(50)) == nil)
        #expect(model.lowBatteryText(10) == "10% left")
        #expect(model.wingWidth(for: .lowBattery(10)) == max(model.wingWidth, NotchViewModel.wideTextWingWidth))
        #expect(model.meetingWantsOneMinuteNotice)

        model.mochiReactions = false
        #expect(model.peekFace(for: .lowBattery(20)) == nil)
        #expect(model.peekFace(for: soon) == nil)
        #expect(model.peekFace(for: .timerDone) == nil)
        #expect(model.lowBatteryText(10) == "10%")
        #expect(model.wingWidth(for: .lowBattery(10)) == max(model.wingWidth, NotchViewModel.percentWingWidth))
        #expect(model.meetingWantsOneMinuteNotice == false)
    }

    @Test func theLeadingGlyphIsMochiForWorriedPeeks() throws {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let model = makeModel(scratch, TestClock(day(10)))
        model.notchSize = CGSize(width: 185, height: 32)
        model.pulse(.lowBattery(10))
        let on = try leadingPixels(model)
        model.mochiReactions = false
        let off = try leadingPixels(model)
        #expect(on != off)
    }

    private func leadingPixels(_ model: NotchViewModel) throws -> [UInt8] {
        let view = CollapsedView(model: model, activity: .lowBattery(10)).leading.environment(\.wingHeight, 32).frame(width: 24, height: 24).background(.black)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        let rep = NSBitmapImageRep(cgImage: image)
        return Array(UnsafeBufferPointer(start: rep.bitmapData, count: rep.bytesPerRow * rep.pixelsHigh))
    }
}

// MARK: - The meeting's one-minute notice

@MainActor
@Suite struct MeetingOneMinuteTests {
    let clock = TestClock()
    let link = MeetingLink.find(in: ["https://meet.google.com/abc-defg-hij"])!

    final class Box { var items: [MeetingReminder.Reminder] = []; var oneMinute = true }

    private func event(in seconds: TimeInterval) -> CalendarService.UpcomingEvent {
        let start = clock.now.addingTimeInterval(seconds)
        return .init(title: "Standup", start: start, end: start.addingTimeInterval(1800), color: .blue, id: "e1", meetingLink: link)
    }

    @Test func aSecondPeekAtOneMinuteThenNow() {
        let box = Box(), clock = clock
        let r = MeetingReminder(now: { clock.now }, isEnabled: { true }, oneMinuteNotice: { box.oneMinute },
                                fire: { box.items.append($0) })
        let e = event(in: 290)
        r.check([e])
        clock.advance(225)                            // 65s out: not yet
        r.check([e])
        clock.advance(15)                             // 50s out
        r.check([e])
        clock.advance(15)
        r.check([e])
        clock.advance(40)                             // started
        r.check([e])
        #expect(box.items.map(\.minutes) == [5, 1, 0])
    }

    @Test func noOneMinutePeekWhenOff() {
        let box = Box(), clock = clock
        box.oneMinute = false
        let r = MeetingReminder(now: { clock.now }, isEnabled: { true }, oneMinuteNotice: { box.oneMinute },
                                fire: { box.items.append($0) })
        let e = event(in: 290)
        r.check([e])
        clock.advance(240)
        r.check([e])
        clock.advance(60)
        r.check([e])
        #expect(box.items.map(\.minutes) == [5, 0])
    }

    @Test func noRepeatWhenTheLeadPeekWasAlreadyAtOneMinute() {
        let box = Box(), clock = clock
        let r = MeetingReminder(now: { clock.now }, isEnabled: { true }, oneMinuteNotice: { box.oneMinute },
                                fire: { box.items.append($0) })
        let e = event(in: 55)
        r.check([e])
        clock.advance(15)
        r.check([e])
        #expect(box.items.map(\.minutes) == [1])
    }
}

// MARK: - The faces

@MainActor
@Suite struct MochiFaceRenderTests {
    nonisolated static let newMoods: [MochiMood] = [.curious, .worried, .focused, .groovy, .proud, .shy]
    static let accent = NotchTheme.mochiPink.fixedAccent!

    /// The peek face as the notch draws it: 12pt on a 16pt drawn notch,
    /// 18pt beside a hardware notch.
    static func render(_ mood: MochiMood, side: CGFloat, scale: CGFloat) throws -> NSBitmapImageRep {
        let view = MochiPeekFace(mood: mood, accent: accent)
            .environment(\.wingHeight, side == 12 ? 16 : 32)
            .environment(\.mochiFaceSettled, true)
            .frame(width: side, height: side)
            .background(Color.black)
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        return NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
    }

    private static func isInk(_ c: NSColor) -> Bool {
        c.brightnessComponent > 0.75 && c.saturationComponent < 0.3
    }

    @Test(arguments: newMoods, [CGFloat(12), 18])
    func faceIsLitInsideItsCircle(mood: MochiMood, side: CGFloat) throws {
        let scale: CGFloat = 2
        let rep = try Self.render(mood, side: side, scale: scale)
        #expect(rep.pixelsWide == Int(side * scale))
        if let folder = ProcessInfo.processInfo.environment["MOCHI_MOOD_RENDERS"] {
            let big = try Self.render(mood, side: side, scale: 8)
            try big.representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(mood)-\(Int(side))pt.png"))
        }
        let r = Double(rep.pixelsWide) / 2
        var inkInside = 0, litOutside = 0
        for x in 0..<rep.pixelsWide {
            for y in 0..<rep.pixelsHigh {
                guard let c = rep.colorAt(x: x, y: y) else { continue }
                let dx = Double(x) + 0.5 - r, dy = Double(y) + 0.5 - r
                if (dx * dx + dy * dy).squareRoot() <= r {
                    if Self.isInk(c) { inkInside += 1 }
                } else if (dx * dx + dy * dy).squareRoot() > r + 1, c.brightnessComponent > 0.1 {
                    litOutside += 1
                }
            }
        }
        #expect(inkInside >= Int(side / 2))
        #expect(litOutside == 0)
    }

    /// At 12pt every face differs from every other, new and old.
    @Test func everyMoodIsDistinctAtTwelvePoints() throws {
        let all: [MochiMood] = [.celebrating, .happy, .sleepy] + Self.newMoods
        let renders = try all.map { try Self.render($0, side: 12, scale: 2) }
        if let folder = ProcessInfo.processInfo.environment["MOCHI_MOOD_RENDERS"] {
            try Self.writeSheet(all, to: URL(fileURLWithPath: folder).appendingPathComponent("sheet.png"))
        }
        for i in all.indices {
            for j in all.indices where j > i {
                var differing = 0
                for x in 0..<renders[i].pixelsWide {
                    for y in 0..<renders[i].pixelsHigh {
                        let a = renders[i].colorAt(x: x, y: y)!.brightnessComponent
                        let b = renders[j].colorAt(x: x, y: y)!.brightnessComponent
                        if abs(a - b) > 0.25 { differing += 1 }
                    }
                }
                #expect(differing >= 6, "\(all[i]) and \(all[j]) look alike (\(differing) pixels)")
            }
        }
    }

    /// Every mood as the screen shows it (2x pixels, blown up without
    /// smoothing): 12pt on the top row, 18pt below.
    private static func writeSheet(_ moods: [MochiMood], to url: URL) throws {
        let zoom = 6, cell = 18 * 2 * zoom + 12
        let context = try #require(CGContext(data: nil, width: cell * moods.count, height: cell * 2, bitsPerComponent: 8,
                                             bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(gray: 0.5, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: cell * moods.count, height: cell * 2))
        context.interpolationQuality = .none
        for (row, side) in [CGFloat(12), 18].enumerated() {
            for (column, mood) in moods.enumerated() {
                let image = try #require(try render(mood, side: side, scale: 2).cgImage)
                let rect = CGRect(x: column * cell, y: (1 - row) * cell, width: image.width * zoom, height: image.height * zoom)
                context.draw(image, in: rect)
            }
        }
        let sheet = NSBitmapImageRep(cgImage: try #require(context.makeImage()))
        try sheet.representation(using: .png, properties: [:])?.write(to: url)
    }

    @Test func moodsMapToTheirFaces() {
        #expect(MochiMood.curious.face == .curious)
        #expect(MochiMood.worried.face == .worried)
        #expect(MochiMood.focused.face == .focused)
        #expect(MochiMood.groovy.face == .groovy)
        #expect(MochiMood.proud.face == .proud)
        #expect(MochiMood.shy.face == .shy)
        // The old ones are unchanged.
        #expect(MochiMood.celebrating.face == .delighted)
        #expect(MochiMood.happy.face == .content)
        #expect(MochiMood.sleepy.face == .sleepy)
    }
}

@MainActor
@Suite struct RecorderStartNoticeTests {
    @Test func reportsAStartButNotAResume() async throws {
        let h = try RecorderHarness()
        defer { h.tearDown() }
        h.recorder.settings.microphoneOn = false
        var starts = 0
        h.recorder.onStarted = { starts += 1 }
        #expect(await h.startRecording())
        #expect(starts == 1)
        h.recorder.pause()
        h.recorder.resume()
        #expect(h.recorder.phase == .recording)
        #expect(starts == 1)
    }
}
