import SwiftUI

/// App launcher tiles: 1 icon (small), 4 in a row (wide) or 4 x 2 with names (large).
/// Icons have a fixed side: `LazyVGrid` rows take their content's ideal
/// height, so a flexible icon would make a row taller than a 60 pt cell.
struct AppShortcutsWidget: View {
    let apps: [AppRef]
    let size: WidgetSize
    let accent: Accent
    /// In edit mode an empty widget asks for apps to be dropped on it.
    var editing = false
    /// An empty widget's Add Apps button (enters edit mode with it selected).
    var onAddApps: () -> Void = {}
    var onOpened: () -> Void = {}

    var body: some View {
        let columns = size == .small ? 1 : 4
        let shown = Array(apps.prefix(WidgetKind.appShortcuts.appLimit(for: size)))
        Group {
            if shown.isEmpty {
                emptyState
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: 8) {
                    ForEach(Array(shown.enumerated()), id: \.offset) { _, app in
                        tile(app)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.horizontal, Theme.cardPadding)
        .padding(.vertical, Theme.cardPaddingCompact)
        .card(accent: accent)
    }

    @ViewBuilder private var emptyState: some View {
        if editing {
            Label("Drop apps here", systemImage: "plus.app")
                .font(Theme.caption)
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        } else {
            Button(action: onAddApps) {
                Label("Add Apps", systemImage: "plus")
                    .buttonText()
                    .foregroundStyle(accent.accentText)
            }
            .buttonStyle(SurfaceButtonStyle(accent: accent))
            .help("Choose the apps this widget opens")
        }
    }

    /// 34 pt fills a one-row cell (60 less 2 x 12 padding, with a little
    /// slack); Large leaves room for two rows of names.
    private var iconSide: CGFloat { size == .large ? 32 : 34 }

    private func tile(_ app: AppRef) -> some View {
        let resolved = AppShortcuts.resolve(app) != nil
        return Button {
            AppShortcuts.open(app)
            onOpened()
        } label: {
            VStack(spacing: 3) {
                Group {
                    if let image = AppShortcuts.icon(for: app) {
                        Image(nsImage: image).resizable().interpolation(.high)
                    } else {
                        Image(systemName: "app.dashed").resizable().scaledToFit()
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                .aspectRatio(1, contentMode: .fit)
                .frame(width: iconSide, height: iconSide)
                if size == .large {
                    Text(app.name)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity)
            .opacity(resolved ? 1 : 0.35)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(resolved ? app.name : "\(app.name) can't be found")
        .accessibilityLabel(app.name)
    }
}
