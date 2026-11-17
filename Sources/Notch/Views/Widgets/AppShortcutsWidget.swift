import SwiftUI

/// App launcher tiles. Icons are placeholders for now; launching arrives with
/// the app-picker work.
struct AppShortcutsWidget: View {
    let apps: [AppRef]
    let size: WidgetSize
    let accent: Accent

    var body: some View {
        let columns = size == .small ? 1 : 4
        let limit = WidgetKind.appShortcuts.appLimit(for: size)
        let slots = Array(apps.prefix(limit)).map(Optional.some)
            + Array(repeating: AppRef?.none, count: max(limit - min(apps.count, limit), 0))
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: 8) {
            ForEach(Array(slots.enumerated()), id: \.offset) { _, app in
                RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous)
                    .fill(accent.hover)
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        Image(systemName: app == nil ? "plus" : "app.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(app == nil ? Theme.textQuaternary : Theme.textSecondary)
                    }
                    .accessibilityLabel(app?.name ?? "Empty slot")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(Theme.cardPadding)
        .card(accent: accent)
    }
}
