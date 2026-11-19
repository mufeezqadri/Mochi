import SwiftUI

struct NextEventWidget: View {
    let calendar: CalendarService
    let accent: Accent

    var body: some View {
        TimelineView(.everyMinute) { context in
            EventRow(calendar: calendar, accent: accent, now: context.date)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        // Next Event is one row tall: the compact vertical inset leaves the
        // Join button room.
        .padding(.horizontal, Theme.cardPadding)
        .padding(.vertical, Theme.cardPaddingCompact)
        .card(accent: accent)
    }
}
