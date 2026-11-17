import SwiftUI

struct NextEventWidget: View {
    let calendar: CalendarService
    let accent: Accent

    var body: some View {
        TimelineView(.everyMinute) { context in
            EventRow(calendar: calendar, accent: accent, now: context.date)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .padding(Theme.cardPadding)
        .card(accent: accent)
    }
}
