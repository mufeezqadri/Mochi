import Foundation
import SwiftUI
import Testing
@testable import Mochi

@Suite struct MeetingLinkTests {
    struct Case: Sendable, CustomTestStringConvertible {
        var name: String
        var texts: [String?]
        var service: MeetingLink.Service?
        var url: String?
        var testDescription: String { name }
    }

    static let cases: [Case] = [
        .init(name: "zoom with pwd", texts: ["https://us02web.zoom.us/j/81234567890?pwd=abcDEF123"], service: .zoom,
              url: "https://us02web.zoom.us/j/81234567890?pwd=abcDEF123"),
        .init(name: "company zoom", texts: [nil, "Join: https://acme.zoom.us/j/12345678901."], service: .zoom,
              url: "https://acme.zoom.us/j/12345678901"),
        .init(name: "zoom personal room", texts: ["https://zoom.us/my/jane.doe"], service: .zoom, url: "https://zoom.us/my/jane.doe"),
        .init(name: "meet", texts: ["https://meet.google.com/abc-defg-hij"], service: .meet, url: "https://meet.google.com/abc-defg-hij"),
        .init(name: "meet with params", texts: ["Join at https://meet.google.com/abc-defg-hij?authuser=0, thanks"], service: .meet,
              url: "https://meet.google.com/abc-defg-hij?authuser=0"),
        .init(name: "teams encoded", texts: [nil, nil, "Click here to join the meeting <https://teams.microsoft.com/l/meetup-join/19%3ameeting_ZDk2%40thread.v2/0?context=%7b%22Tid%22%3a%22abc%22%7d>"],
              service: .teams,
              url: "https://teams.microsoft.com/l/meetup-join/19%3ameeting_ZDk2%40thread.v2/0?context=%7b%22Tid%22%3a%22abc%22%7d"),
        .init(name: "teams live", texts: ["https://teams.live.com/meet/9412345678901?p=Abc"], service: .teams,
              url: "https://teams.live.com/meet/9412345678901?p=Abc"),
        .init(name: "webex j.php", texts: ["https://acme.webex.com/acme/j.php?MTID=m123"], service: .webex,
              url: "https://acme.webex.com/acme/j.php?MTID=m123"),
        .init(name: "webex meet", texts: ["https://acme.webex.com/meet/jane"], service: .webex, url: "https://acme.webex.com/meet/jane"),
        .init(name: "outlook angle brackets", texts: [nil, nil, "Join Zoom Meeting <https://zoom.us/j/99887766554?pwd=xyz> Meeting ID: 998"],
              service: .zoom, url: "https://zoom.us/j/99887766554?pwd=xyz"),
        .init(name: "html notes", texts: [nil, nil, #"<p>Join <a href="https://meet.google.com/abc-defg-hij">here</a></p>"#],
              service: .meet, url: "https://meet.google.com/abc-defg-hij"),
        .init(name: "html entities", texts: [#"<a href="https://zoom.us/j/12345678?pwd=a&amp;uname=b">x</a>"#], service: .zoom,
              url: "https://zoom.us/j/12345678?pwd=a&uname=b"),
        .init(name: "trailing punctuation", texts: ["(https://meet.google.com/abc-defg-hij)!"], service: .meet,
              url: "https://meet.google.com/abc-defg-hij"),
        .init(name: "known beats generic", texts: ["https://whereby.com/room", "https://meet.google.com/abc-defg-hij"], service: .meet,
              url: "https://meet.google.com/abc-defg-hij"),
        .init(name: "first known wins", texts: ["https://zoom.us/j/111111111", "https://meet.google.com/abc-defg-hij"], service: .zoom,
              url: "https://zoom.us/j/111111111"),
        .init(name: "generic when alone", texts: ["https://whereby.com/room"], service: .other, url: "https://whereby.com/room"),
        .init(name: "plain url", texts: ["https://example.com/agenda", "see https://docs.google.com/document/d/1"], service: nil, url: nil),
        .init(name: "zoom non meeting", texts: ["https://zoom.us/pricing"], service: nil, url: nil),
        .init(name: "nil and empty", texts: [nil, "", nil], service: nil, url: nil),
        .init(name: "no inputs", texts: [], service: nil, url: nil),
    ]

    @Test(arguments: cases)
    func finds(_ c: Case) {
        let link = MeetingLink.find(in: c.texts)
        #expect(link?.service == c.service)
        #expect(link?.url.absoluteString == c.url)
    }

    @Test func zoomDeepLinkKeepsMeetingIdAndPassword() throws {
        let link = try #require(MeetingLink.find(in: ["https://acme.zoom.us/j/81234567890?pwd=abcDEF123"]))
        #expect(link.appURL?.absoluteString == "zoommtg://zoom.us/join?confno=81234567890&pwd=abcDEF123")
    }

    @Test func zoomDeepLinkWithoutPassword() throws {
        let link = try #require(MeetingLink.find(in: ["https://zoom.us/j/81234567890"]))
        #expect(link.appURL?.absoluteString == "zoommtg://zoom.us/join?confno=81234567890")
    }

    @Test func noDeepLinkWithoutAnId() throws {
        #expect(try #require(MeetingLink.find(in: ["https://zoom.us/my/jane"])).appURL == nil)
        #expect(try #require(MeetingLink.find(in: ["https://meet.google.com/abc-defg-hij"])).appURL == nil)
    }
}

@MainActor
final class FakeMeetingOpener: MeetingOpening {
    var handles = true
    private(set) var opened: [URL] = []
    func hasHandler(for url: URL) -> Bool { handles }
    func open(_ url: URL) { opened.append(url) }
}

@MainActor
@Suite struct MeetingReminderTests {
    let clock = TestClock()
    let link = MeetingLink.find(in: ["https://meet.google.com/abc-defg-hij"])!
    var fired: Box = Box()

    final class Box { var items: [MeetingReminder.Reminder] = []; var enabled = true }

    private func reminder() -> MeetingReminder {
        let box = fired, clock = clock
        return MeetingReminder(now: { clock.now }, isEnabled: { box.enabled }, fire: { box.items.append($0) })
    }

    private func event(in seconds: TimeInterval, link: MeetingLink? = nil, id: String = "e1") -> CalendarService.UpcomingEvent {
        let start = clock.now.addingTimeInterval(seconds)
        return .init(title: "Standup", start: start, end: start.addingTimeInterval(1800), color: .blue, id: id, meetingLink: link ?? self.link)
    }

    @Test func firesOnceWithinFiveMinutes() {
        let r = reminder()
        let e = event(in: 600)
        r.check([e])
        #expect(fired.items.isEmpty)
        clock.now += 330
        r.check([e])
        #expect(fired.items.count == 1)
        #expect(fired.items.first?.minutes == 5)
        clock.now += 15
        r.check([e])
        #expect(fired.items.count == 1)
    }

    @Test func firesNowAtStart() {
        let r = reminder()
        let e = event(in: 200)
        r.check([e])
        clock.now += 200
        r.check([e])
        #expect(fired.items.map(\.minutes) == [4, 0])
        clock.now += 20
        r.check([e])
        #expect(fired.items.count == 2)
    }

    @Test func startIsSkippedWhenTheLeadPeekJustRan() {
        let r = reminder()
        let e = event(in: 30)
        r.check([e])
        clock.now += 35
        r.check([e])
        #expect(fired.items.map(\.minutes) == [1])
    }

    @Test func inProgressMeetingsAreIgnoredAfterTwoMinutes() {
        let r = reminder()
        r.check([event(in: -121)])
        #expect(fired.items.isEmpty)
        r.check([event(in: -60, id: "e2")])
        #expect(fired.items.map(\.minutes) == [0])
    }

    @Test func eventsWithoutLinksNeverFire() {
        let r = reminder()
        var e = event(in: 100)
        e.meetingLink = nil
        r.check([e])
        #expect(fired.items.isEmpty)
    }

    @Test func settingOffFiresNothing() {
        fired.enabled = false
        let r = reminder()
        r.check([event(in: 100)])
        #expect(fired.items.isEmpty)
    }

    @Test func captions() {
        #expect(MeetingReminder.caption(minutes: 0) == "now")
        #expect(MeetingReminder.caption(minutes: 5) == "in 5 min")
    }
}

@MainActor
@Suite struct MeetingPeekModelTests {
    let scratch = ScratchDefaults()
    let model: NotchViewModel
    let opener = FakeMeetingOpener()

    init() {
        model = NotchViewModel(defaults: scratch.defaults, pasteboard: makePrivatePasteboard(), calendarAccess: .denied)
        model.meetingOpener = opener
    }

    private func meeting(_ url: String = "https://meet.google.com/abc-defg-hij") -> NotchViewModel.Activity {
        .meeting(title: "Standup", minutes: 5, link: MeetingLink.find(in: [url])!, id: "e1")
    }

    @Test func settingDefaultsOnAndPersists() {
        #expect(model.meetingPeeks)
        model.meetingPeeks = false
        #expect(scratch.defaults.bool(forKey: "notch.peek.meetings") == false)
        scratch.tearDown()
    }

    @Test func outranksCharging() {
        model.pulse(meeting())
        model.pulse(.charging(50))
        guard case .meeting? = model.transientActivity else { Issue.record("meeting replaced"); return }
        #expect(NotchViewModel.Activity.meeting(title: "", minutes: 0, link: MeetingLink.find(in: ["https://meet.google.com/abc-defg-hij"])!, id: "").priority
                > NotchViewModel.Activity.charging(1).priority)
        #expect(meeting().duration == 6)
        #expect(model.wingWidth(for: meeting()) == max(model.wingWidth, NotchViewModel.textWingWidth))
        scratch.tearDown()
    }

    @Test func showsOverFullscreenLikeAnUrgentPeek() {
        model.isSuppressed = true
        model.pulse(.volume(level: 0.5, muted: false))
        #expect(model.transientActivity == nil)
        model.pulse(meeting())
        #expect(model.transientActivity != nil)
        scratch.tearDown()
    }

    @Test func joinOpensTheLinkAndClearsThePeek() {
        model.pulse(meeting())
        #expect(model.joinShownMeeting())
        #expect(opener.opened.map(\.absoluteString) == ["https://meet.google.com/abc-defg-hij"])
        #expect(model.transientActivity == nil)
        #expect(!model.joinShownMeeting())
        scratch.tearDown()
    }

    @Test func zoomJoinPrefersTheAppWhenInstalled() {
        model.pulse(meeting("https://zoom.us/j/81234567890?pwd=abc"))
        model.joinShownMeeting()
        #expect(opener.opened.first?.scheme == "zoommtg")
        scratch.tearDown()
    }

    @Test func zoomJoinFallsBackToTheWebLink() {
        opener.handles = false
        model.pulse(meeting("https://zoom.us/j/81234567890?pwd=abc"))
        model.joinShownMeeting()
        #expect(opener.opened.first?.absoluteString == "https://zoom.us/j/81234567890?pwd=abc")
        scratch.tearDown()
    }
}

@MainActor
final class FakeEventSource: CalendarEventSource {
    var infos: [CalendarService.CalendarInfo] = []
    var raw: [CalendarService.RawEvent] = []
    var changeObject: AnyObject? { nil }
    func calendars() -> [CalendarService.CalendarInfo] { infos }
    func events(from start: Date, to end: Date) -> [CalendarService.RawEvent] { raw }
    func requestAccess(_ completion: @escaping @Sendable (Bool) -> Void) { completion(true) }
}

@MainActor
@Suite struct CalendarChoiceTests {
    let scratch = ScratchDefaults()
    let source = FakeEventSource()

    private func raw(_ id: String, calendar: String, in seconds: TimeInterval, notes: String? = nil) -> CalendarService.RawEvent {
        let start = Date().addingTimeInterval(seconds)
        return .init(id: id, calendarID: calendar, title: id, start: start, end: start.addingTimeInterval(1800),
                     isAllDay: false, color: .blue, url: nil, location: nil, notes: notes)
    }

    @Test func excludedCalendarsAreLeftOut() {
        source.raw = [raw("a", calendar: "work", in: 600), raw("b", calendar: "home", in: 1200)]
        let service = CalendarService(access: .granted, defaults: scratch.defaults, source: source)
        service.reload()
        #expect(service.nextEvent?.title == "a")
        service.setIncluded("work", false)
        #expect(service.nextEvent?.title == "b")
        service.setIncluded("home", false)
        #expect(service.nextEvent == nil)
        service.setIncluded("work", true)
        #expect(service.nextEvent?.title == "a")
        scratch.tearDown()
    }

    @Test func exclusionsPersist() {
        let service = CalendarService(access: .granted, defaults: scratch.defaults, source: source)
        service.setIncluded("work", false)
        service.setIncluded("home", false)
        #expect(Set(scratch.defaults.stringArray(forKey: "notch.calendar.excluded") ?? []) == ["work", "home"])
        let again = CalendarService(access: .granted, defaults: scratch.defaults, source: source)
        #expect(again.excludedCalendars == ["work", "home"])
        again.setIncluded("home", true)
        #expect(CalendarService(access: .granted, defaults: scratch.defaults, source: source).excludedCalendars == ["work"])
        scratch.tearDown()
    }

    @Test func allCalendarsIncludedByDefault() {
        #expect(CalendarService(access: .granted, defaults: scratch.defaults, source: source).excludedCalendars.isEmpty)
        scratch.tearDown()
    }

    @Test func reloadFillsMeetingLinksAndStableIDs() {
        source.raw = [raw("a", calendar: "work", in: 600, notes: "https://meet.google.com/abc-defg-hij"),
                      raw("b", calendar: "work", in: 900)]
        let service = CalendarService(access: .granted, defaults: scratch.defaults, source: source)
        service.reload()
        #expect(service.nextEvent?.meetingLink?.service == .meet)
        #expect(service.meetingEvents.count == 1)
        #expect(service.nextEvent?.id == service.meetingEvents.first?.id)
        #expect(service.nextEvent?.id.hasPrefix("a@") == true)
        scratch.tearDown()
    }

    /// Every upcoming event is kept for the agenda widgets, soonest first.
    @Test func reloadKeepsTheUpcomingEvents() {
        source.raw = [raw("c", calendar: "work", in: 1800), raw("a", calendar: "work", in: 600),
                      raw("b", calendar: "home", in: 900)]
        let service = CalendarService(access: .granted, defaults: scratch.defaults, source: source)
        service.reload()
        #expect(service.upcomingEvents.map(\.title) == ["a", "b", "c"])
        #expect(service.agenda(limit: 2).map(\.title) == ["a", "b"])
        service.setIncluded("home", false)
        #expect(service.agenda(limit: 5).map(\.title) == ["a", "c"])
        let denied = CalendarService(access: .denied, defaults: scratch.defaults, source: source)
        denied.reload()
        #expect(denied.upcomingEvents.isEmpty)
        scratch.tearDown()
    }

    /// The agenda starts with the next event even when only it is known.
    @Test func agendaLeadsWithTheNextEvent() {
        let service = CalendarService(access: .granted, defaults: scratch.defaults, source: source)
        let next = CalendarService.UpcomingEvent(title: "Next", start: .now.addingTimeInterval(60),
                                                 end: .now.addingTimeInterval(600), color: .blue, id: "n")
        service.nextEvent = next
        #expect(service.agenda(limit: 3) == [next])
        #expect(service.agenda(limit: 0).isEmpty)
        scratch.tearDown()
    }

    @Test func calendarsAreEmptyWithoutAccess() {
        source.infos = [.init(id: "x", title: "X", sourceTitle: "iCloud")]
        #expect(CalendarService(access: .denied, defaults: scratch.defaults, source: source).calendars().isEmpty)
        scratch.tearDown()
    }

    @Test func menuGroupsBySourceAlphabetically() {
        let infos: [CalendarService.CalendarInfo] = [
            .init(id: "1", title: "Work", sourceTitle: "Google"),
            .init(id: "2", title: "Birthdays", sourceTitle: "iCloud"),
            .init(id: "3", title: "Family", sourceTitle: "Google"),
            .init(id: "4", title: "Home", sourceTitle: "iCloud"),
            .init(id: "5", title: "Cal", sourceTitle: "Exchange"),
        ]
        let sections = CalendarMenu.sections(calendars: infos, excluded: ["3"])
        #expect(sections.map(\.title) == ["Exchange", "Google", "iCloud"])
        #expect(sections[1].rows == [.init(id: "3", title: "Family", included: false),
                                     .init(id: "1", title: "Work", included: true)])
        #expect(sections[2].rows.map(\.title) == ["Birthdays", "Home"])
        #expect(CalendarMenu.sections(calendars: [], excluded: []).isEmpty)
    }
}

/// The Tall Glance's one-phrase time: short enough to never need "…".
@Suite struct EventShortDescriptionTests {
    private func event(startingIn seconds: TimeInterval, from now: Date) -> CalendarService.UpcomingEvent {
        CalendarService.UpcomingEvent(title: "Daily Meet", start: now.addingTimeInterval(seconds),
                                      end: now.addingTimeInterval(seconds + 1800), color: .orange)
    }

    @Test func countdownWithinTheHourThenClockTime() {
        let cal = Calendar.current
        let now = cal.date(bySettingHour: 9, minute: 0, second: 0, of: Date(timeIntervalSinceReferenceDate: 800_000_000))!
        #expect(CalendarService.describeShort(event(startingIn: 12 * 60, from: now), now: now) == "in 12 min")
        let later = event(startingIn: 10 * 3600 + 30 * 60, from: now)   // 7:30 PM
        #expect(CalendarService.describeShort(later, now: now) == later.start.formatted(.dateTime.hour().minute()))
        #expect(CalendarService.describeShort(event(startingIn: -60, from: now), now: now) == "Now")
        #expect(CalendarService.describeShort(event(startingIn: 20 * 3600, from: now), now: now).hasPrefix("Tomorrow "))
    }
}
