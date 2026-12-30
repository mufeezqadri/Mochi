import SwiftUI

/// The time and day. A one-row cell is only 58 pt tall, so Small stacks a
/// smaller time over the weekday, and Wide puts the weekday and date beside a
/// full-size time; both keep the one-row card's compact vertical inset. Tall
/// stacks big hours over minutes; Large sets a clock face beside the time,
/// the date and how much of the day is left.
struct ClockWidget: View {
    let size: WidgetSize
    let accent: Accent
    /// An optional second city, shown in Wide and Large only.
    var secondary: TimeZone? = nil

    var body: some View {
        TimelineView(.everyMinute) { context in
            Group {
                switch size {
                case .small:
                    VStack(alignment: .leading, spacing: 0) {
                        time(context.date, size: 23)
                        weekday(context.date)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                case .wide:
                    HStack(alignment: .center, spacing: 12) {
                        time(context.date, size: secondary == nil ? 28 : 26)
                        VStack(alignment: .leading, spacing: secondary == nil ? 2 : 1) {
                            weekday(context.date)
                            dayAndMonth(context.date)
                            if let secondary { secondaryLine(context.date, in: secondary) }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                case .tall:
                    tall(context.date)
                default:
                    large(context.date)
                }
            }
        }
        .padding(.horizontal, Theme.cardPadding)
        .padding(.vertical, size.rows == 1 ? Theme.cardPaddingCompact : Theme.cardPadding)
        .card(accent: accent)
    }

    // MARK: Tall and Large

    /// The weekday over big hours and minutes, one above the other.
    private func tall(_ date: Date) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            weekday(date)
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: -9) {
                Text(Self.hours(date))
                    .foregroundStyle(Theme.text)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(Self.minutes(date))
                        .foregroundStyle(accent.accentText)
                    if let period = GlanceWidget.dayPeriod(date) {
                        Text(period)
                            .font(Theme.time(12, weight: .medium))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
            }
            .font(Theme.time(40))
            .tracking(-0.5)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .contentTransition(.numericText())
            .liquidAnimation(Theme.Motion.gentle, value: Int(date.timeIntervalSinceReferenceDate / 60))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(date.formatted(.dateTime.weekday(.wide).hour().minute()))
    }

    /// A clock face beside the weekday, the time, the date and the day's bar.
    private func large(_ date: Date) -> some View {
        HStack(spacing: 16) {
            ClockFace(date: date, accent: accent)
                .frame(width: 96, height: 96)
            VStack(alignment: .leading, spacing: 0) {
                weekday(date)
                time(date, size: 26)
                dayAndMonth(date)
                if let secondary { secondaryLine(date, in: secondary) }
                Spacer(minLength: secondary == nil ? 6 : 2)
                DayBar(progress: Self.dayProgress(date), accent: accent)
                    .frame(height: 4)
                Text(Self.dayLeft(date))
                    .font(Theme.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                    .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Pieces

    private func time(_ date: Date, size: CGFloat) -> some View {
        Text(date, format: .dateTime.hour().minute())
            .font(Theme.time(size))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .contentTransition(.numericText())
            .liquidAnimation(Theme.Motion.gentle, value: Int(date.timeIntervalSinceReferenceDate / 60))
    }

    private func weekday(_ date: Date) -> some View {
        Text(date.formatted(.dateTime.weekday(.wide)).uppercased())
            .font(Theme.label)
            .tracking(0.7)
            .foregroundStyle(accent.accentText)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }

    private func dayAndMonth(_ date: Date) -> some View {
        Text(date.formatted(.dateTime.month(.wide).day()))
            .font(Theme.body)
            .foregroundStyle(Theme.textSecondary)
            .lineLimit(1)
    }

    /// The second city's time, e.g. "New York · 7:00 PM".
    @ViewBuilder private func secondaryLine(_ date: Date, in zone: TimeZone) -> some View {
        Text("\(ClockSettings.cityLabel(for: zone)) · \(Self.secondaryTime(date, in: zone))")
            .font(Theme.caption)
            .foregroundStyle(Theme.textTertiary)
            .lineLimit(1)
            .contentTransition(.numericText())
            .liquidAnimation(Theme.Motion.gentle, value: Int(date.timeIntervalSinceReferenceDate / 60))
    }

    /// `date` as the time of day in `zone`.
    nonisolated static func secondaryTime(_ date: Date, in zone: TimeZone, locale: Locale = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = zone
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    /// The hour alone ("3", or "15" on a 24-hour clock).
    nonisolated static func hours(_ date: Date, locale: Locale = .current) -> String {
        date.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).locale(locale))
    }

    /// The minutes, two digits.
    nonisolated static func minutes(_ date: Date, locale: Locale = .current) -> String {
        date.formatted(.dateTime.minute(.twoDigits).locale(locale))
    }

    /// How much of the day has gone, 0 at midnight to 1 at the next.
    nonisolated static func dayProgress(_ date: Date, calendar: Calendar = .current) -> Double {
        let start = calendar.startOfDay(for: date)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return 0 }
        return min(max(date.timeIntervalSince(start) / end.timeIntervalSince(start), 0), 1)
    }

    /// "8h 40m left today", or "30m left today" in the last hour.
    nonisolated static func dayLeft(_ date: Date, calendar: Calendar = .current) -> String {
        let start = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        let minutes = max(Int(end.timeIntervalSince(date) / 60), 0)
        return (minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m") + " left today"
    }
}

/// A clock face: twelve ticks, an hour and a minute hand, a soft accent
/// wash. It only moves once a minute, so Reduce Motion has nothing to stop.
struct ClockFace: View {
    let date: Date
    let accent: Accent

    var body: some View {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        let minute = Double(parts.minute ?? 0)
        let hour = Double((parts.hour ?? 0) % 12) + minute / 60
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [accent.wash(0.16), accent.wash(0.04)], center: .center,
                                         startRadius: 0, endRadius: side / 2))
                Circle()
                    .strokeBorder(accent.hairline, lineWidth: 1)
                ForEach(0..<12, id: \.self) { tick in
                    let quarter = tick % 3 == 0
                    Capsule()
                        .fill(quarter ? Theme.textSecondary : Theme.textQuaternary)
                        .frame(width: quarter ? 2 : 1.5, height: quarter ? 7 : 4)
                        .offset(y: -side / 2 + (quarter ? 9 : 8))
                        .rotationEffect(.degrees(Double(tick) * 30))
                }
                hand(length: side * 0.26, width: 3.5, color: Theme.text)
                    .rotationEffect(.degrees(hour * 30))
                hand(length: side * 0.36, width: 2.5, color: accent.accentText)
                    .rotationEffect(.degrees(minute * 6))
                Circle()
                    .fill(accent.accent)
                    .frame(width: 6, height: 6)
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityHidden(true)
    }

    /// A hand pointing up from the centre, `length` long.
    private func hand(length: CGFloat, width: CGFloat, color: Color) -> some View {
        Capsule()
            .fill(color)
            .frame(width: width, height: length)
            .offset(y: -length / 2 + width / 2)
    }
}

/// A thin bar of how much of the day has gone.
private struct DayBar: View {
    let progress: Double
    let accent: Accent

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.hairline)
                Capsule()
                    .fill(accent.gradient)
                    .frame(width: max(geo.size.height, geo.size.width * progress))
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Day")
        .accessibilityValue("\(Int((progress * 100).rounded())) percent gone")
    }
}
