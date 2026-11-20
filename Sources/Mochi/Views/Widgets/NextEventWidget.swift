import SwiftUI

/// The calendar at four sizes: Small is the next event's time over its
/// title, Wide the event row with Join, Tall the next three events, Large
/// the rest of today (or tomorrow) as an agenda.
struct NextEventWidget: View {
    let calendar: CalendarService
    var size: WidgetSize = .wide
    let accent: Accent

    var body: some View {
        TimelineView(.everyMinute) { context in
            Group {
                switch size {
                case .small: small(context.date)
                case .tall:
                    AgendaList(calendar: calendar, accent: accent, now: context.date, limit: 3, style: .stacked)
                case .large, .extraLarge, .full:
                    AgendaList(calendar: calendar, accent: accent, now: context.date, limit: 3, style: .lines)
                case .wide:
                    EventRow(calendar: calendar, accent: accent, now: context.date)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: size.rows == 1 ? .leading : .topLeading)
        }
        // A one-row card keeps the compact vertical inset: it leaves the
        // Join button room.
        .padding(.horizontal, Theme.cardPadding)
        .padding(.vertical, size.rows == 1 ? Theme.cardPaddingCompact : Theme.cardPadding)
        .card(accent: accent)
    }

    /// When, in the accent, over the title (Join beside when, so the title
    /// keeps the card's width).
    @ViewBuilder private func small(_ now: Date) -> some View {
        if calendar.access == .granted, let event = calendar.nextEvent {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Circle().fill(event.color).frame(width: 6, height: 6)
                    Text(CalendarService.describeShort(event, now: now))
                        .font(Theme.label)
                        .foregroundStyle(accent.accentText)
                        .lineLimit(1)
                        .contentTransition(.numericText())
                    Spacer(minLength: 0)
                    if let link = event.meetingLink {
                        JoinMeetingButton(link: link, accent: accent, compact: true, mini: true)
                    }
                }
                .frame(height: 18)
                MarqueeText(text: event.title, font: .system(size: 12, weight: .semibold), speed: 26, gap: 28)
            }
        } else {
            EventRow(calendar: calendar, accent: accent, now: now)
        }
    }
}

/// The next few events as a list, shared by Next Event (Tall and Large) and
/// Glance (Large). Without access or events it shows the same prompt or
/// all-clear as `EventRow`.
struct AgendaList: View {
    enum Style {
        /// Each event's title over when it starts (narrow columns).
        case stacked
        /// A header for the day, then one line per event: time, title.
        case lines
    }

    let calendar: CalendarService
    let accent: Accent
    let now: Date
    let limit: Int
    let style: Style

    var body: some View {
        let events = shown
        if calendar.access != .granted || events.isEmpty {
            CalendarPrompt(calendar: calendar, accent: accent, horizontal: style == .lines)
        } else {
            switch style {
            case .stacked: stacked(events)
            case .lines: lines(events)
            }
        }
    }

    /// Up to `limit` events. In lines, only those on the first one's day.
    private var shown: [CalendarService.UpcomingEvent] {
        let all = calendar.agenda(limit: style == .lines ? 24 : limit)
        guard style == .lines, let first = all.first else { return all }
        let day = max(first.start, now)
        return all.filter { max($0.start, now).isSameDay(as: day) }
    }

    private func stacked(_ events: [CalendarService.UpcomingEvent]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(events, id: \.id) { event in
                HStack(spacing: 7) {
                    Capsule().fill(event.color).frame(width: 3, height: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(event.title)
                            .font(.system(size: 11.5, weight: .semibold))
                            .lineLimit(1)
                        Text(CalendarService.describeShort(event, now: now))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                            .contentTransition(.numericText())
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if let link = event.meetingLink {
                        JoinMeetingButton(link: link, accent: accent, compact: true)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            if events.count == 1 {
                Text("Nothing after that")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func lines(_ events: [CalendarService.UpcomingEvent]) -> some View {
        let rows = Array(events.prefix(limit))
        let day = max(rows[0].start, now)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(day.isSameDay(as: now) ? "TODAY" : "TOMORROW")
                    .font(Theme.label)
                    .tracking(1.0)
                    .foregroundStyle(accent.accentText)
                Text(GlanceWidget.compactDate(day))
                    .font(Theme.label)
                    .tracking(1.0)
                    .foregroundStyle(Theme.textTertiary)
                Spacer(minLength: 4)
                if events.count > rows.count {
                    Text("+\(events.count - rows.count) more")
                        .font(Theme.label)
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            .lineLimit(1)
            ForEach(rows, id: \.id) { event in
                HStack(spacing: 8) {
                    Capsule().fill(event.color).frame(width: 3, height: 15)
                    Text(event.start <= now ? "Now" : event.start.formatted(.dateTime.hour().minute()))
                        .font(Theme.mono)
                        .foregroundStyle(event.start <= now ? accent.accentText : Theme.textTertiary)
                        .lineLimit(1)
                        .frame(minWidth: 44, alignment: .leading)
                        .fixedSize()
                    Text(event.title)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let link = event.meetingLink {
                        JoinMeetingButton(link: link, accent: accent, compact: true, mini: true)
                    }
                }
                .frame(height: 18)
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// A two-row calendar card with nothing to list: an emblem, what is
/// going on, and the one thing to do (connect, open Settings, add
/// calendars). `horizontal` sets the emblem beside the words.
struct CalendarPrompt: View {
    let calendar: CalendarService
    let accent: Accent
    var horizontal = false

    private var symbol: String {
        switch calendar.access {
        case .notDetermined: "calendar.badge.plus"
        case .denied: "calendar.badge.exclamationmark"
        case .granted: "checkmark"
        }
    }

    private var title: String {
        switch calendar.access {
        case .notDetermined: "Your next events"
        case .denied: "Calendar is off"
        case .granted: "Clear for today"
        }
    }

    private var detail: String {
        switch calendar.access {
        case .notDetermined: "Connect your calendar to see what's next."
        case .denied: "Allow access in Privacy & Security."
        case .granted: "Nothing else on your calendars."
        }
    }

    var body: some View {
        Group {
            if horizontal {
                HStack(spacing: 14) {
                    DriftingOrb(systemName: symbol, accent: accent, size: 48)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).font(Theme.title).lineLimit(1)
                        Text(detail)
                            .font(Theme.caption)
                            .foregroundStyle(Theme.textTertiary)
                            .lineLimit(2)
                        action.padding(.top, 3)
                    }
                    Spacer(minLength: 0)
                }
            } else {
                VStack(spacing: 5) {
                    DriftingOrb(systemName: symbol, accent: accent, size: 34)
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    action
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var action: some View {
        switch calendar.access {
        case .notDetermined:
            ConnectCalendarButton(accent: accent) { calendar.requestAccess() }
        case .denied:
            Button { CalendarService.openPrivacySettings() } label: {
                Text("Open Settings").buttonText().foregroundStyle(Theme.textSecondary)
            }
            .buttonStyle(SurfaceButtonStyle(accent: accent))
            .help("Calendar access is off. Click to open Privacy & Security.")
        case .granted:
            Button { CalendarService.openInternetAccounts() } label: {
                Text("Add calendars…")
                    .font(Theme.label)
                    .foregroundStyle(accent.accentText)
                    .lineLimit(1)
            }
            .buttonStyle(PressableStyle())
            .help("Add Google, Outlook or other calendars in Internet Accounts")
        }
    }
}

private extension Date {
    func isSameDay(as other: Date) -> Bool { Calendar.current.isDate(self, inSameDayAs: other) }
}
