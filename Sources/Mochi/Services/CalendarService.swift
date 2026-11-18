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
    }

    private(set) var access: Access
    private(set) var nextEvent: UpcomingEvent?

    /// Created on first use, so building the service (in tests, or before the
    /// user connects a calendar) never opens the event store.
    @ObservationIgnored private lazy var store = EKEventStore()
    @ObservationIgnored private var observer: NSObjectProtocol?
    @ObservationIgnored private var timer: Timer?

    /// `access` overrides the system's authorization status (tests).
    init(access: Access? = nil) {
        self.access = access ?? Self.systemAccess()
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
            forName: .EKEventStoreChanged, object: store, queue: .main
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
        store.requestFullAccessToEvents { [weak self] granted, _ in
            Task { @MainActor in
                self?.access = granted ? .granted : .denied
                self?.reload()
            }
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
            return
        }
        let now = Date()
        guard let horizon = Calendar.current.date(byAdding: .hour, value: 24, to: now) else { return }
        let predicate = store.predicateForEvents(withStart: now, end: horizon, calendars: nil)
        let event = store.events(matching: predicate)
            .filter { !$0.isAllDay && $0.endDate > now }
            .min { $0.startDate < $1.startDate }

        let upcoming = event.map {
            UpcomingEvent(
                title: $0.title ?? "Untitled",
                start: $0.startDate,
                end: $0.endDate,
                color: Color(nsColor: $0.calendar.color)
            )
        }
        if upcoming != nextEvent { nextEvent = upcoming }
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
}
