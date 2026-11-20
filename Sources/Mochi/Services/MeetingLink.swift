import AppKit
import Foundation

/// A video-call link found in a calendar event.
struct MeetingLink: Equatable, Sendable {
    enum Service: Equatable, Sendable { case zoom, meet, teams, webex, other }

    let service: Service
    let url: URL

    // MARK: Finding

    /// The meeting link in `texts` (an event's URL, location, notes: in that
    /// order). A known service beats a generic call link, whatever its place;
    /// otherwise the first one wins. Other URLs are not meeting links.
    static func find(in texts: [String?]) -> MeetingLink? {
        var generic: MeetingLink?
        for text in texts {
            guard let text, !text.isEmpty else { continue }
            for url in urls(in: text) {
                guard let service = classify(url) else { continue }
                let link = MeetingLink(service: service, url: url)
                if service != .other { return link }
                if generic == nil { generic = link }
            }
        }
        return generic
    }

    private static let urlPattern = try! NSRegularExpression(pattern: #"https?://[^\s<>"'\x{00A0}]+"#, options: [.caseInsensitive])

    /// Every http(s) URL in `text`: bare, in `<…>` (Outlook) or in an `href="…"` of HTML notes.
    static func urls(in text: String) -> [URL] {
        let decoded = text
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&#38;", with: "&")
        let range = NSRange(decoded.startIndex..., in: decoded)
        return urlPattern.matches(in: decoded, range: range).compactMap { match in
            guard let r = Range(match.range, in: decoded) else { return nil }
            var s = String(decoded[r])
            while let last = s.last, ".,;:!?)]}>*".contains(last) { s.removeLast() }
            return URL(string: s)
        }
    }

    private static func classify(_ url: URL) -> Service? {
        guard let host = url.host?.lowercased() else { return nil }
        let path = url.path.lowercased()
        if host == "zoom.us" || host.hasSuffix(".zoom.us") {
            return path.hasPrefix("/j/") || path.hasPrefix("/my/") ? .zoom : nil
        }
        if host == "meet.google.com" {
            return path.range(of: #"^/[a-z]{3}-[a-z]{4}-[a-z]{3}"#, options: .regularExpression) != nil ? .meet : nil
        }
        if host == "teams.microsoft.com" {
            return path.hasPrefix("/l/meetup-join/") || path.hasPrefix("/meet/") ? .teams : nil
        }
        if host == "teams.live.com" {
            return path.hasPrefix("/meet/") ? .teams : nil
        }
        if host == "webex.com" || host.hasSuffix(".webex.com") {
            return path.contains("/j.php") || path.contains("/meet/") ? .webex : nil
        }
        let others = ["whereby.com", "meet.jit.si", "bluejeans.com", "gotomeet.me", "chime.aws"]
        if others.contains(where: { host == $0 || host.hasSuffix("." + $0) }), path.count > 1 {
            return .other
        }
        return nil
    }

    // MARK: Opening

    /// For Zoom, the `zoommtg://` deep link (the password kept) when the
    /// meeting id can be read from a `/j/<id>` link; nil otherwise.
    var appURL: URL? {
        guard service == .zoom else { return nil }
        let parts = url.path.split(separator: "/").map(String.init)
        guard parts.count >= 2, parts[0].lowercased() == "j", !parts[1].isEmpty,
              parts[1].allSatisfy(\.isNumber) else { return nil }
        var components = URLComponents()
        components.scheme = "zoommtg"
        components.host = "zoom.us"
        components.path = "/join"
        var items = [URLQueryItem(name: "confno", value: parts[1])]
        if let pwd = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "pwd" })?.value, !pwd.isEmpty {
            items.append(URLQueryItem(name: "pwd", value: pwd))
        }
        components.queryItems = items
        return components.url
    }

    /// The URL `open` uses: the app's deep link when an app handles it, else the web link.
    @MainActor func destination(using opener: some MeetingOpening) -> URL {
        if let appURL, opener.hasHandler(for: appURL) { return appURL }
        return url
    }

    @MainActor func open(using opener: some MeetingOpening = SystemMeetingOpener()) {
        opener.open(destination(using: opener))
    }
}

/// How meeting URLs reach the system; tests swap in a fake.
@MainActor
protocol MeetingOpening {
    func hasHandler(for url: URL) -> Bool
    func open(_ url: URL)
}

struct SystemMeetingOpener: MeetingOpening {
    func hasHandler(for url: URL) -> Bool {
        NSWorkspace.shared.urlForApplication(toOpen: url) != nil
    }

    func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }
}

// MARK: Reminders

/// Decides when a meeting peek is due. It is polled (the model ticks it every
/// few seconds, and after each calendar reload) and fires once per (event, phase):
/// "lead" within five minutes of the start, "start" from the start to two
/// minutes in, and (when `oneMinuteNotice` says so: Mochi's worried face)
/// "soon" in the last minute before it. Both clock and switch are injected for tests.
@MainActor
final class MeetingReminder {
    struct Reminder: Equatable {
        var id: String
        var title: String
        /// 1...5 before the start, 0 at it.
        var minutes: Int
        var link: MeetingLink
    }

    private enum Phase { case lead, soon, start }

    static let leadWindow: TimeInterval = 5 * 60
    static let graceAfterStart: TimeInterval = 2 * 60
    static let duplicateGap: TimeInterval = 60

    private let now: () -> Date
    private let isEnabled: () -> Bool
    private let oneMinuteNotice: () -> Bool
    private let fire: (Reminder) -> Void
    private var handled: [String: Date] = [:]
    private var lastFired: [String: Date] = [:]

    init(now: @escaping () -> Date = Date.init, isEnabled: @escaping () -> Bool,
         oneMinuteNotice: @escaping () -> Bool = { false },
         fire: @escaping (Reminder) -> Void) {
        self.now = now
        self.isEnabled = isEnabled
        self.oneMinuteNotice = oneMinuteNotice
        self.fire = fire
    }

    static func caption(minutes: Int) -> String { minutes <= 0 ? "now" : "in \(minutes) min" }

    func check(_ events: [CalendarService.UpcomingEvent]) {
        let current = now()
        handled = handled.filter { current.timeIntervalSince($0.value) < 6 * 3600 }
        lastFired = lastFired.filter { current.timeIntervalSince($0.value) < 6 * 3600 }
        guard isEnabled() else { return }
        for event in events {
            guard let link = event.meetingLink else { continue }
            let untilStart = event.start.timeIntervalSince(current)
            if untilStart > 0 {
                guard untilStart <= Self.leadWindow else { continue }
                let minutes = max(1, Int((untilStart / 60).rounded(.up)))
                emit(event, link, .lead, minutes: minutes, at: current)
                if minutes == 1, oneMinuteNotice() {
                    emit(event, link, .soon, minutes: 1, at: current)
                }
            } else if -untilStart <= Self.graceAfterStart {
                emit(event, link, .start, minutes: 0, at: current)
            }
        }
    }

    private func emit(_ event: CalendarService.UpcomingEvent, _ link: MeetingLink, _ phase: Phase,
                      minutes: Int, at current: Date) {
        let key = "\(event.id)|\(phase)"
        guard handled[key] == nil else { return }
        handled[key] = current
        // The lead peek just ran (an event that appeared a minute out): don't repeat it at the start.
        if phase != .lead, let last = lastFired[event.id], current.timeIntervalSince(last) < Self.duplicateGap {
            return
        }
        // The one-minute peek doesn't hold back the start's.
        if phase != .soon { lastFired[event.id] = current }
        fire(Reminder(id: event.id, title: event.title, minutes: minutes, link: link))
    }
}
