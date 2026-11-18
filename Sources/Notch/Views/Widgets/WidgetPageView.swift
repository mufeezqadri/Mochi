import SwiftUI

/// Lays a widget page out on the 4 x 2 grid, sized from its container so it
/// adapts to the real page area. An empty page says how to fill it.
struct WidgetPageView: View {
    let model: NotchViewModel
    let widgets: [WidgetItem]

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                if widgets.isEmpty {
                    EmptyPageHint(model: model)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .flowIn(index: 1)
                }
                ForEach(Array(ordered.enumerated()), id: \.element.id) { index, item in
                    let frame = WidgetGrid.frame(for: item.size, at: item.position, in: proxy.size, gap: Theme.grid)
                    WidgetView(model: model, item: item)
                        .frame(width: frame.width, height: frame.height)
                        .flowIn(index: index + 1)
                        .offset(x: frame.minX, y: frame.minY)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        // Nothing may spill past the page onto the panel's rim.
        .clipShape(Rectangle())
    }

    /// Row-major, so the stagger reads left to right, top to bottom.
    private var ordered: [WidgetItem] {
        widgets.sorted { ($0.position.row, $0.position.column) < ($1.position.row, $1.position.column) }
    }
}

/// Shown on a page with no widgets: one way in to edit mode.
private struct EmptyPageHint: View {
    let model: NotchViewModel

    var body: some View {
        let accent = model.accent
        HStack(spacing: 14) {
            DriftingOrb(systemName: "square.grid.2x2", accent: accent, size: 44)
            VStack(alignment: .leading, spacing: 6) {
                Text("This page is empty")
                    .font(Theme.title)
                Text("Add the widgets you want here, at the size you like.")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.textTertiary)
                Button { model.beginEditing() } label: {
                    Label("Add Widgets", systemImage: "plus")
                        .font(Theme.label)
                        .foregroundStyle(Theme.base)
                }
                .buttonStyle(SurfaceButtonStyle(accent: accent, prominent: true))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .card(accent: accent)
    }
}

/// One widget, live. `standIn` draws a still copy of the Now Playing
/// artwork in its slot: in the notch the root's travelling artwork rests
/// there, but edit mode and the gallery move widgets under the pointer.
struct WidgetView: View {
    let model: NotchViewModel
    let item: WidgetItem
    var standIn = false

    var body: some View {
        content
            .overlay(alignment: .leading) {
                if standIn, item.kind == .nowPlaying, model.nowPlaying.track != nil {
                    ArtworkStandIn(nowPlaying: model.nowPlaying, accent: model.accent)
                }
            }
    }

    @ViewBuilder private var content: some View {
        switch item.kind {
        case .nowPlaying: NowPlayingWidget(nowPlaying: model.nowPlaying, accent: model.accent)
        case .glance: GlanceWidget(calendar: model.calendar, accent: model.accent)
        case .clock: ClockWidget(size: item.size, accent: model.accent)
        case .nextEvent: NextEventWidget(calendar: model.calendar, accent: model.accent)
        case .timer:
            if item.size == .full {
                TimerView(service: model.timers, accent: model.accent)
            } else {
                TimerWidget(service: model.timers, size: item.size, accent: model.accent)
            }
        case .battery: BatteryWidget(battery: model.battery, accent: model.accent)
        case .appShortcuts:
            AppShortcutsWidget(
                apps: item.apps, size: item.size, accent: model.accent, editing: model.isEditing,
                onAddApps: { model.beginEditing(selecting: item.id) },
                onOpened: { model.onRequestCollapse?() }
            )
        case .shelf: ShelfView(model: model)
        case .clipboard: ClipboardView(store: model.clipboard, accent: model.accent, showsHero: item.size == .full)
        case .askAI:
            AskAIWidget(size: item.size, accent: model.accent, shortcut: model.askAIShortcut,
                        editing: model.isEditing, onAsk: { model.onAskAI?() })
        }
    }
}

/// A still copy of the Now Playing artwork where the widget keeps its slot
/// (the same `ArtworkFace` the travelling artwork draws).
struct ArtworkStandIn: View {
    let nowPlaying: NowPlayingService
    let accent: Accent

    var body: some View {
        ArtworkFace(image: nowPlaying.artwork, accent: accent)
            .frame(width: NotchLayout.artworkSide, height: NotchLayout.artworkSide)
            .padding(.leading, Theme.cardPadding)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
