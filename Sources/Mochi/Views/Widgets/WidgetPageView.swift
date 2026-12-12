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

/// Shown on a page with no widgets. Outside edit mode that is only ever the
/// first page, when every page is empty (empty pages are otherwise hidden
/// and deleted), so it gently says how to fill it. A click opens edit mode
/// too.
private struct EmptyPageHint: View {
    let model: NotchViewModel

    static let title = "Right-click to add widgets"
    static let detail = "Or choose Edit Widgets… from the menu bar icon."

    @State private var hovering = false

    var body: some View {
        let accent = model.accent
        HStack(spacing: 12) {
            DriftingOrb(systemName: "square.grid.2x2", accent: accent, size: 36)
            VStack(alignment: .leading, spacing: 3) {
                Text(Self.title)
                    .font(Theme.title)
                    .foregroundStyle(hovering ? Theme.text : Theme.textSecondary)
                Text(Self.detail)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.textTertiary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .card(highlighted: hovering, accent: accent)
        .contentShape(Rectangle())
        .onHover { h in Theme.Motion.animate(Theme.Motion.hover) { hovering = h } }
        .onTapGesture { model.beginEditing() }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens edit mode")
        .accessibilityAction { model.beginEditing() }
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
            .overlay(alignment: .topLeading) {
                if standIn, item.kind == .nowPlaying, model.nowPlaying.track != nil {
                    ArtworkStandIn(nowPlaying: model.nowPlaying, size: item.size, accent: model.accent)
                }
            }
    }

    @ViewBuilder private var content: some View {
        switch item.kind {
        case .nowPlaying: NowPlayingWidget(nowPlaying: model.nowPlaying, size: item.size, accent: model.accent, lyrics: model.lyrics, lyricsEnabled: model.lyricsEnabled)
        case .glance: GlanceWidget(calendar: model.calendar, weather: model.weather, size: item.size, accent: model.accent)
        case .clock: ClockWidget(size: item.size, accent: model.accent, secondary: model.clockSettings.secondaryTimeZone)
        case .nextEvent: NextEventWidget(calendar: model.calendar, size: item.size, accent: model.accent)
        case .timer:
            if item.size == .full {
                TimerView(service: model.timers, accent: model.accent)
            } else {
                TimerWidget(service: model.timers, size: item.size, accent: model.accent)
            }
        case .record:
            RecordWidget(recorder: model.recorder, size: item.size, accent: model.accent,
                         editing: model.isEditing, onOpen: { model.onRequestCollapse?() })
        case .freeFlow:
            FreeFlowWidget(freeFlow: model.freeFlow, size: item.size, accent: model.accent,
                           editing: model.isEditing, onOpen: { model.onRequestCollapse?() })
        case .battery:
            BatteryWidget(battery: model.battery, size: item.size, devices: model.deviceBatteries, accent: model.accent)
        case .appShortcuts:
            AppShortcutsWidget(
                apps: item.apps, size: item.size, accent: model.accent, editing: model.isEditing,
                onAddApps: { model.beginEditing(selecting: item.id) },
                onOpened: { model.onRequestCollapse?() }
            )
        case .shelf:
            if item.size.area <= 2 {
                ShelfStrip(model: model, vertical: item.size == .tall)
            } else {
                ShelfView(model: model)
            }
        case .clipboard:
            if item.size.area <= 2 {
                ClipboardStrip(store: model.clipboard, accent: model.accent, vertical: item.size == .tall)
            } else {
                ClipboardView(store: model.clipboard, accent: model.accent, showsHero: item.size == .full,
                              requestKeyboard: { model.requestKeyboard?() })
            }
        case .shelfAndClipboard: ShelfClipboardWidget(model: model, size: item.size)
        case .weather:
            WeatherWidget(weather: model.weather, model: model, size: item.size, accent: model.accent, live: !standIn)
        case .askAI:
            AskAIWidget(size: item.size, accent: model.accent, shortcut: model.askAIShortcut,
                        editing: model.isEditing,
                        clip: item.size == .large ? AskAIWidget.suggestion(in: model.clipboard.items) : nil,
                        onAsk: { model.onAskAI?() },
                        onAction: { action, text in model.clipboard.onAskAI?(text, action) })
        }
    }
}

/// A still copy of the Now Playing artwork where the widget keeps its slot
/// (the same `ArtworkFace` the travelling artwork draws).
struct ArtworkStandIn: View {
    let nowPlaying: NowPlayingService
    let size: WidgetSize
    let accent: Accent

    var body: some View {
        GeometryReader { proxy in
            let slot = NowPlayingLayout.artworkRect(for: size, in: proxy.size)
            ArtworkFace(image: nowPlaying.artwork, accent: accent, radius: NowPlayingLayout.artworkRadius(side: slot.width))
                .frame(width: slot.width, height: slot.height)
                .offset(x: slot.minX, y: slot.minY)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
