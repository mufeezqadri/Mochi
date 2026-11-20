import SwiftUI

/// App launcher tiles: 1 icon (Small), 4 in a row (Wide), 2 x 2 bigger
/// icons (Tall), then two rows with names: 4 across (Large), 6 (Extra
/// Large) or 8 (Full). Icons have a fixed side: `LazyVGrid` rows take their
/// content's ideal height, so a flexible icon would make a row taller than
/// a 58 pt cell.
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
        let columns = Self.columns(for: size)
        let shown = Array(apps.prefix(WidgetKind.appShortcuts.appLimit(for: size)))
        Group {
            if shown.isEmpty {
                emptyState
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns),
                          spacing: size == .tall ? 10 : 8) {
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

    /// Icons across at `size`: its app limit over its rows.
    static func columns(for size: WidgetSize) -> Int {
        max(WidgetKind.appShortcuts.appLimit(for: size) / size.rows, 1)
    }

    /// Two-row cards with room under each icon show the app's name.
    private var showsNames: Bool { size.rows == 2 && size != .tall }

    @ViewBuilder private var emptyState: some View {
        if size.rows == 2 {
            VStack(spacing: 8) {
                DriftingOrb(systemName: "square.grid.2x2", accent: accent, size: 34)
                emptyAction
            }
        } else {
            emptyAction
        }
    }

    @ViewBuilder private var emptyAction: some View {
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

    /// 34 pt fills a one-row cell (58 less 2 x 11 padding, with a little
    /// slack); Tall's four are bigger; the named rows leave room for names.
    private var iconSide: CGFloat { size == .tall ? 38 : (showsNames ? 32 : 34) }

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
                if showsNames {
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
