import SwiftUI

/// The day at a glance. Small is the date over the time; Wide sets the
/// next event beside them; Tall adds the week; Large adds the next two
/// events beside the time and the week.
struct GlanceWidget: View {
    let calendar: CalendarService
    let weather: WeatherService
    var size: WidgetSize = .tall
    let accent: Accent

    var body: some View {
        TimelineView(.everyMinute) { context in
            Group {
                switch size {
                case .small: small(context.date)
                case .wide: wide(context.date)
                case .large, .extraLarge, .full: large(context.date)
                case .tall: tall(context.date)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.horizontal, Theme.cardPadding)
        .padding(.vertical, size.rows == 1 ? Theme.cardPaddingCompact : Theme.cardPadding)
        .card(accent: accent)
        // Glance never asks for the location; it shows what the service has.
        .onAppear { weather.activate() }
    }

    // MARK: Sizes

    private func small(_ date: Date) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            dateLine(date)
            clock(date, font: Theme.time(22), period: 11)
        }
        .frame(maxHeight: .infinity, alignment: .leading)
    }

    private func wide(_ date: Date) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                dateLine(date)
                clock(date, font: Theme.time(22), period: 11)
            }
            .fixedSize(horizontal: true, vertical: false)
            Rectangle()
                .fill(accent.hairline)
                .frame(width: 1)
                .padding(.vertical, 2)
            EventRow(calendar: calendar, accent: accent, now: date)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: .infinity)
    }

    private func tall(_ date: Date) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            dateLine(date)
            // The card's one big element. The tall (1-column) card is about
            // 106pt of inner width, so the hero scales down a little if
            // "12:59" plus its day period would not fit.
            clock(date, font: Theme.hero, period: 13)

            Spacer(minLength: 4)

            // Fills the gap: the week at a glance, today in the accent.
            WeekStrip(now: date, accent: accent)

            Spacer(minLength: 6)

            EventRow(calendar: calendar, accent: accent, now: date)
        }
    }

    /// The time and the week on the left, the next two events on the right.
    private func large(_ date: Date) -> some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                dateLine(date)
                clock(date, font: Theme.hero, period: 13)
                Spacer(minLength: 4)
                WeekStrip(now: date, accent: accent)
            }
            .frame(width: 104, alignment: .leading)
            .frame(maxHeight: .infinity, alignment: .topLeading)
            Rectangle()
                .fill(accent.hairline)
                .frame(width: 1)
            AgendaList(calendar: calendar, accent: accent, now: date, limit: 2, style: .stacked)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    // MARK: Pieces

    private func dateLine(_ date: Date) -> some View {
        Text(Self.dateLine(date, temperature: weather.glanceTemperature))
            .font(Theme.label)
            .tracking(1.0)
            .foregroundStyle(accent.accentText.opacity(0.9))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }

    private func clock(_ date: Date, font: Font, period: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(Self.clock(date))
                .font(font)
                .tracking(-0.5)
                .contentTransition(.numericText())
            if let dayPeriod = Self.dayPeriod(date) {
                Text(dayPeriod)
                    .font(Theme.time(period, weight: .medium))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .liquidAnimation(Theme.Motion.gentle, value: Int(date.timeIntervalSinceReferenceDate / 60))
    }

    /// The date line, with " · 18°" after it when there is a temperature.
    nonisolated static func dateLine(_ date: Date, temperature: String?, locale: Locale = .current) -> String {
        let day = compactDate(date, locale: locale)
        guard let temperature else { return day }
        return "\(day) · \(temperature)"
    }

    /// "WED 18 NOV": weekday, day and month, short enough for a one-column card.
    nonisolated static func compactDate(_ date: Date, locale: Locale = .current) -> String {
        let parts = [
            date.formatted(.dateTime.weekday(.abbreviated).locale(locale)),
            date.formatted(.dateTime.day().locale(locale)),
            date.formatted(.dateTime.month(.abbreviated).locale(locale)),
        ]
        return parts
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".")) }
            .joined(separator: " ")
            .uppercased(with: locale)
    }

    /// Hour and minute without the day period ("3:28", or "15:28" on a 24-hour clock).
    nonisolated static func clock(_ date: Date, locale: Locale = .current) -> String {
        let template = DateFormatter.dateFormat(fromTemplate: "jmm", options: 0, locale: locale) ?? "HH:mm"
        let pattern = template
            .replacingOccurrences(of: "[abB]+", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateFormat = pattern.isEmpty ? "HH:mm" : pattern
        return formatter.string(from: date)
    }

    /// "AM"/"PM" when the locale uses a 12-hour clock, otherwise nil.
    nonisolated static func dayPeriod(_ date: Date, locale: Locale = .current) -> String? {
        let pattern = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale) ?? ""
        guard pattern.contains("a") || pattern.contains("b") || pattern.contains("B") else { return nil }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateFormat = "a"
        return formatter.string(from: date)
    }
}

/// Seven small dots for the week (locale's first weekday first), today in the
/// accent and the rest quiet. Decorative; VoiceOver already gets the date.
struct WeekStrip: View {
    let now: Date
    let accent: Accent

    var body: some View {
        let cal = Calendar.current
        let today = cal.component(.weekday, from: now)
        HStack(spacing: 6) {
            ForEach(0..<7, id: \.self) { i in
                let weekday = (cal.firstWeekday - 1 + i) % 7 + 1
                Circle()
                    .fill(weekday == today ? accent.accent : Theme.cream.opacity(0.18))
                    .frame(width: weekday == today ? 7 : 5, height: weekday == today ? 7 : 5)
                    .frame(width: 8, height: 8)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The calendar line shared by Glance and Next Event: a connect prompt, a
/// denied hint, the next event, or an all-clear.
struct EventRow: View {
    let calendar: CalendarService
    let accent: Accent
    let now: Date

    @ViewBuilder
    var body: some View {
        switch calendar.access {
        case .notDetermined:
            ConnectCalendarButton(accent: accent) { calendar.requestAccess() }
        case .denied:
            Button { CalendarService.openPrivacySettings() } label: {
                ViewThatFits(in: .horizontal) {
                    Label("Calendar access off", systemImage: "calendar").buttonText()
                    Label("Calendar off", systemImage: "calendar").buttonText()
                }
                .foregroundStyle(Theme.textTertiary)
            }
            .buttonStyle(PressableStyle())
            .help("Calendar access is off. Click to open Privacy & Security.")
            .accessibilityLabel("Calendar access off")
        case .granted:
            if let event = calendar.nextEvent {
                HStack(spacing: 8) {
                    Capsule()
                        .fill(event.color)
                        .frame(width: 3, height: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        MarqueeText(text: event.title, font: .system(size: 12, weight: .semibold), speed: 26, gap: 28)
                        Text(CalendarService.describeShort(event, now: now))
                            .font(Theme.caption)
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                            .contentTransition(.numericText())
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if let link = event.meetingLink {
                        // The Tall card is narrow: a round video button
                        // leaves the title and time room to be read.
                        JoinMeetingButton(link: link, accent: accent, compact: true)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Clear for today", systemImage: "checkmark.circle")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .symbolRenderingMode(.hierarchical)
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
    }
}

/// "Connect Calendar" in the shared button style, on one line. Where the
/// whole title doesn't fit (the one-column Glance card) it reads "Calendar"
/// beside the plus-calendar glyph; the tooltip and VoiceOver keep the full text.
struct ConnectCalendarButton: View {
    static let title = "Connect Calendar"
    static let shortTitle = "Calendar"
    static let symbol = "calendar.badge.plus"

    let accent: Accent
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ViewThatFits(in: .horizontal) {
                Label(Self.title, systemImage: Self.symbol).buttonText()
                Label(Self.shortTitle, systemImage: Self.symbol).buttonText()
            }
        }
        .buttonStyle(SurfaceButtonStyle(accent: accent))
        .help(Self.title)
        .accessibilityLabel(Self.title)
    }
}

/// "Join" for an event with a call link, small enough for a one-column card.
struct JoinMeetingButton: View {
    let link: MeetingLink
    let accent: Accent
    /// Just the video glyph in a circle, for narrow cards.
    var compact = false
    /// A smaller circle still, for one-line agenda rows.
    var mini = false

    var body: some View {
        let inset: CGFloat = mini ? 4 : 5
        Button { link.open() } label: {
            if compact {
                Image(systemName: "video.fill")
                    .font(.system(size: mini ? 8 : 10, weight: .semibold))
                    .frame(width: mini ? 10 : 14, height: mini ? 10 : 14)
            } else {
                Label("Join", systemImage: "video.fill").buttonText()
            }
        }
        .buttonStyle(SurfaceButtonStyle(accent: accent, prominent: true,
                                        padding: compact ? EdgeInsets(top: inset, leading: inset, bottom: inset, trailing: inset)
                                                         : EdgeInsets(top: 3, leading: 8, bottom: 3, trailing: 8)))
        .fixedSize()
        .help("Join the call")
        .accessibilityLabel("Join meeting")
    }
}
