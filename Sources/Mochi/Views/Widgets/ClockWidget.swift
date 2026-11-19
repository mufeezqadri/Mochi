import SwiftUI

/// The time and day. A one-row cell is only 58 pt tall, so Small stacks a
/// smaller time over the weekday, and Wide puts the weekday and date beside a
/// full-size time; both keep the one-row card's compact vertical inset.
struct ClockWidget: View {
    let size: WidgetSize
    let accent: Accent

    var body: some View {
        TimelineView(.everyMinute) { context in
            Group {
                if size == .wide {
                    HStack(alignment: .center, spacing: 12) {
                        time(context.date, size: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            weekday(context.date)
                            Text(context.date.formatted(.dateTime.month(.wide).day()))
                                .font(Theme.body)
                                .foregroundStyle(Theme.textSecondary)
                                .lineLimit(1)
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        time(context.date, size: 23)
                        weekday(context.date)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .padding(.horizontal, Theme.cardPadding)
        .padding(.vertical, Theme.cardPaddingCompact)
        .card(accent: accent)
    }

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
    }
}
