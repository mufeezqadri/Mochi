import SwiftUI

struct GlanceWidget: View {
    let calendar: CalendarService
    let accent: Accent

    var body: some View {
        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 0) {
                Text(Self.compactDate(context.date))
                    .font(Theme.label)
                    .tracking(0.7)
                    .foregroundStyle(accent.accentText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                // Sized for the tall (1-column) card: "12:59" at 30pt plus a
                // 13pt day period is about 109pt, inside the ~117pt inner width.
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(Self.clock(context.date))
                        .font(Theme.time(30))
                        .contentTransition(.numericText())
                    if let period = Self.dayPeriod(context.date) {
                        Text(period)
                            .font(Theme.time(13))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .liquidAnimation(Theme.Motion.gentle, value: Int(context.date.timeIntervalSinceReferenceDate / 60))

                Spacer(minLength: 8)

                EventRow(calendar: calendar, accent: accent, now: context.date)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(Theme.cardPadding)
        .card(accent: accent)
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
        date.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute().locale(locale))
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
                        Text(CalendarService.describe(event, now: now))
                            .font(Theme.caption)
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                    }
                }
            } else {
                Label("Nothing else today", systemImage: "checkmark.circle")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.textTertiary)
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
