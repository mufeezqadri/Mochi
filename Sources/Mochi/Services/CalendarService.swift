import EventKit
import SwiftUI

/// The next timed event in the coming 24 hours, via EventKit.
@MainActor
@Observable
final class CalendarService {
    enum Access { case notDetermined, granted, denied }

    struct UpcomingEvent: Equatable {
        var title: String
        var start: Date
        var end: Date
        var color: Color
        /// Calendar item identifier plus start time (a recurring event's
        /// occurrences share the identifier).
        var id = ""
        var meetingLink: MeetingLink?
    }

    /// An event calendar, from any account the Mac knows (iCloud, Google, Exchange…).
    struct CalendarInfo: Equatable, Sendable {
        var id: String
        var title: String
        /// The account it belongs to ("iCloud", "Google").
        var sourceTitle: String
    }

    /// An event as the source reports it, before filtering.
    struct RawEvent {
        var id: String
        var calendarID: String
        var title: String?
        var start: Date
        var end: Date
        var isAllDay: Bool
        var color: Color
        var url: URL?
        var location: String?
        var notes: String?
    }

    private(set) var access: Access
    var nextEvent: UpcomingEvent?
    /// Every upcoming event of the next 24 hours, soonest first (the
    /// agenda widgets list them).
    var upcomingEvents: [UpcomingEvent] = []
    /// Upcoming events (next 24 hours) that carry a call link: what the meeting reminder watches.
    private(set) var meetingEvents: [UpcomingEvent] = []
    /// Identifiers of calendars the user switched off.
    private(set) var excludedCalendars: Set<String>

    static let excludedKey = "notch.calendar.excluded"

    @ObservationIgnored private let source: any CalendarEventSource
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var observer: NSObjectProtocol?
    @ObservationIgnored private var timer: Timer?
    /// Called after every reload (the meeting reminder checks then).
    @ObservationIgnored var onReload: (() -> Void)?

    /// `access` overrides the system's authorization status; `source` the
    /// event store (tests).
    init(access: Access? = nil, defaults: UserDefaults = .standard, source: (any CalendarEventSource)? = nil) {
        self.access = access ?? Self.systemAccess()
        self.defaults = defaults
        self.source = source ?? EventKitSource()
        excludedCalendars = Set(defaults.stringArray(forKey: Self.excludedKey) ?? [])
    }

    /// Every event calendar (empty until access is granted).
    func calendars() -> [CalendarInfo] {
        access == .granted ? source.calendars() : []
    }

    func setIncluded(_ id: String, _ included: Bool) {
        if included { excludedCalendars.remove(id) } else { excludedCalendars.insert(id) }
        defaults.set(excludedCalendars.sorted(), forKey: Self.excludedKey)
        reload()
    }

    private static func systemAccess() -> Access {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .granted
        case .notDetermined: .notDetermined
        default: .denied
        }
    }

    func start() {
        observer = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: source.changeObject, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        timer?.tolerance = 10
        reload()
    }

    func requestAccess() {
        source.requestAccess { [weak self] granted in
            Task { @MainActor in
                self?.access = granted ? .granted : .denied
                self?.reload()
            }
        }
    }

    /// System Settings → Internet Accounts, where Google, Outlook and other
    /// accounts are added; their calendars then appear here through EventKit.
    static func openInternetAccounts() {
        for string in ["x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension",
                       "x-apple.systempreferences:com.apple.preferences.internetaccounts"] {
            if let url = URL(string: string), NSWorkspace.shared.open(url) { return }
        }
    }

    static func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
    }

    func reload() {
        guard access == .granted else {
            nextEvent = nil
            upcomingEvents = []
            meetingEvents = []
            return
        }
        let now = Date()
        guard let horizon = Calendar.current.date(byAdding: .hour, value: 24, to: now) else { return }
        let upcoming = Self.upcoming(source.events(from: now, to: horizon), excluding: excludedCalendars, now: now)
        let next = upcoming.first
        if next != nextEvent { nextEvent = next }
        if upcoming != upcomingEvents { upcomingEvents = upcoming }
        let meetings = upcoming.filter { $0.meetingLink != nil }
        if meetings != meetingEvents { meetingEvents = meetings }
        onReload?()
    }

    /// Up to `limit` events for a list: the next event, then the rest of
    /// the upcoming ones.
    func agenda(limit: Int) -> [UpcomingEvent] {
        guard limit > 0 else { return [] }
        let rest = upcomingEvents.filter { $0 != nextEvent }
        return Array(([nextEvent].compactMap { $0 } + rest).prefix(limit))
    }

    /// Timed events that haven't ended, from calendars not excluded, soonest first.
    nonisolated static func upcoming(_ events: [RawEvent], excluding excluded: Set<String>, now: Date) -> [UpcomingEvent] {
        events
            .filter { !$0.isAllDay && $0.end > now && !excluded.contains($0.calendarID) }
            .sorted { $0.start < $1.start }
            .map {
                UpcomingEvent(
                    title: $0.title ?? "Untitled",
                    start: $0.start,
                    end: $0.end,
                    color: $0.color,
                    id: "\($0.id)@\(Int($0.start.timeIntervalSince1970))",
                    meetingLink: MeetingLink.find(in: [$0.url?.absoluteString, $0.location, $0.notes])
                )
            }
    }

    /// "Now · until 10:30", "in 5m · 10:30", "in 1h 20m · 11:45", "Tomorrow · 09:00".
    nonisolated static func describe(_ event: CalendarService.UpcomingEvent, now: Date) -> String {
        let time = event.start.formatted(.dateTime.hour().minute())
        if event.start <= now {
            return "Now · until " + event.end.formatted(.dateTime.hour().minute())
        }
        if !Calendar.current.isDate(event.start, inSameDayAs: now) {
            return "Tomorrow · " + time
        }
        let minutes = Int(event.start.timeIntervalSince(now) / 60)
        let relative = minutes < 60 ? "in \(max(minutes, 1))m" : "in \(minutes / 60)h \(minutes % 60)m"
        return relative + " · " + time
    }

    /// One short phrase for narrow cards (the Tall Glance): a countdown
    /// within the hour, the clock time later today, "Tomorrow" + time after.
    /// Never long enough to need an ellipsis.
    nonisolated static func describeShort(_ event: CalendarService.UpcomingEvent, now: Date) -> String {
        let time = event.start.formatted(.dateTime.hour().minute())
        if event.start <= now { return "Now" }
        if !Calendar.current.isDate(event.start, inSameDayAs: now) { return "Tomorrow " + time }
        let minutes = Int(event.start.timeIntervalSince(now) / 60)
        return minutes < 60 ? "in \(max(minutes, 1)) min" : time
    }
}

// MARK: Event source

/// Where events come from: EventKit in the app, a fake in tests.
@MainActor
protocol CalendarEventSource: AnyObject {
    /// Posted-from object of the change notification, if any.
    var changeObject: AnyObject? { get }
    func calendars() -> [CalendarService.CalendarInfo]
    func events(from start: Date, to end: Date) -> [CalendarService.RawEvent]
    func requestAccess(_ completion: @escaping @Sendable (Bool) -> Void)
}

/// EventKit, with every account the Mac has (iCloud, Google, Exchange…). The
/// store is created on first use, so building the service (in tests, or
/// before the user connects a calendar) never opens it.
@MainActor
final class EventKitSource: CalendarEventSource {
    private lazy var store = EKEventStore()

    var changeObject: AnyObject? { store }

    func calendars() -> [CalendarService.CalendarInfo] {
        store.calendars(for: .event).map {
            .init(id: $0.calendarIdentifier, title: $0.title, sourceTitle: $0.source?.title ?? "Other")
        }
    }

    func events(from start: Date, to end: Date) -> [CalendarService.RawEvent] {
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        return store.events(matching: predicate).map {
            .init(id: $0.calendarItemIdentifier, calendarID: $0.calendar.calendarIdentifier, title: $0.title,
                  start: $0.startDate, end: $0.endDate, isAllDay: $0.isAllDay,
                  color: Color(nsColor: $0.calendar.color), url: $0.url, location: $0.location, notes: $0.notes)
        }
    }

    func requestAccess(_ completion: @escaping @Sendable (Bool) -> Void) {
        store.requestFullAccessToEvents { granted, _ in completion(granted) }
    }
}

// MARK: Calendars menu

/// The "Calendars" submenu as data: calendars grouped by account, accounts
/// and calendars alphabetical, each with whether it is included.
enum CalendarMenu {
    struct Row: Equatable { var id: String; var title: String; var included: Bool }
    struct Section: Equatable { var title: String; var rows: [Row] }

    static func sections(calendars: [CalendarService.CalendarInfo], excluded: Set<String>) -> [Section] {
        let order: (String, String) -> Bool = { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        return Dictionary(grouping: calendars, by: \.sourceTitle)
            .map { source, items in
                Section(title: source, rows: items.sorted { order($0.title, $1.title) }
                    .map { Row(id: $0.id, title: $0.title, included: !excluded.contains($0.id)) })
            }
            .sorted { order($0.title, $1.title) }
    }
}
