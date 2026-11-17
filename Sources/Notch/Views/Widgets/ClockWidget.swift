import SwiftUI

struct ClockWidget: View {
    let size: WidgetSize
    let accent: Accent

    var body: some View {
        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 2) {
                Spacer(minLength: 0)
                Text(context.date, format: .dateTime.hour().minute())
                    .font(Theme.time(28))
                    .contentTransition(.numericText())
                    .liquidAnimation(Theme.Motion.gentle, value: Int(context.date.timeIntervalSinceReferenceDate / 60))
                Text(context.date.formatted(.dateTime.weekday(.wide)).uppercased())
                    .font(Theme.label)
                    .tracking(0.7)
                    .foregroundStyle(accent.accentText)
                    .lineLimit(1)
                if size == .wide {
                    Text(context.date.formatted(.dateTime.month(.wide).day()))
                        .font(Theme.body)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .padding(Theme.cardPadding)
        .card(accent: accent)
    }
}
