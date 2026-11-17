import SwiftUI

struct GlanceWidget: View {
    let calendar: CalendarService
    let accent: Accent

    var body: some View {
        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 0) {
                Text(context.date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()).uppercased())
                    .font(Theme.label)
                    .tracking(0.7)
                    .foregroundStyle(accent.accentText)
                    .lineLimit(1)
                Text(context.date, format: .dateTime.hour().minute())
                    .font(Theme.time(32))
                    .contentTransition(.numericText())
                    .liquidAnimation(Theme.Motion.gentle, value: Int(context.date.timeIntervalSinceReferenceDate / 60))

                Spacer(minLength: 8)

                EventRow(calendar: calendar, accent: accent, now: context.date)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(Theme.cardPadding)
        .card(accent: accent)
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
            Button { calendar.requestAccess() } label: {
                Label("Connect Calendar", systemImage: "calendar.badge.plus")
                    .font(Theme.caption)
            }
            .buttonStyle(SurfaceButtonStyle(accent: accent))
        case .denied:
            Button { CalendarService.openPrivacySettings() } label: {
                Label("Calendar access off", systemImage: "calendar")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.textTertiary)
            }
            .buttonStyle(PressableStyle())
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
