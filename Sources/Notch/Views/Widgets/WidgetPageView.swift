import SwiftUI

/// Lays a widget page out on the 4 x 2 grid, sized from its container so it
/// adapts to the real page area.
struct WidgetPageView: View {
    let model: NotchViewModel
    let widgets: [WidgetItem]
    /// Non-nil while the Customize editor is open: widgets stop reacting to
    /// hits and the editor's `overlay` is drawn on each one.
    var editing: Binding<WidgetItem.ID?>?
    var overlay: ((WidgetItem) -> AnyView)?

    init(
        model: NotchViewModel,
        widgets: [WidgetItem],
        editing: Binding<WidgetItem.ID?>? = nil,
        overlay: ((WidgetItem) -> AnyView)? = nil
    ) {
        self.model = model
        self.widgets = widgets
        self.editing = editing
        self.overlay = overlay
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                ForEach(Array(ordered.enumerated()), id: \.element.id) { index, item in
                    let frame = WidgetGrid.frame(for: item.size, at: item.position, in: proxy.size, gap: Theme.grid)
                    WidgetView(model: model, item: item)
                        .allowsHitTesting(editing == nil)
                        .overlay {
                            if editing != nil, let overlay { overlay(item) }
                        }
                        .frame(width: frame.width, height: frame.height)
                        .flowIn(index: index + 1)
                        .offset(x: frame.minX, y: frame.minY)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
    }

    /// Row-major, so the stagger reads left to right, top to bottom.
    private var ordered: [WidgetItem] {
        widgets.sorted { ($0.position.row, $0.position.column) < ($1.position.row, $1.position.column) }
    }
}

struct WidgetView: View {
    let model: NotchViewModel
    let item: WidgetItem

    var body: some View {
        switch item.kind {
        case .nowPlaying: NowPlayingWidget(nowPlaying: model.nowPlaying, accent: model.accent)
        case .glance: GlanceWidget(calendar: model.calendar, accent: model.accent)
        case .clock: ClockWidget(size: item.size, accent: model.accent)
        case .nextEvent: NextEventWidget(calendar: model.calendar, accent: model.accent)
        case .timer: TimerWidget(service: model.timers, size: item.size, accent: model.accent)
        case .battery: BatteryWidget(battery: model.battery, accent: model.accent)
        case .appShortcuts: AppShortcutsWidget(apps: item.apps, size: item.size, accent: model.accent, onOpened: { model.onRequestCollapse?() })
        case .askAI: EmptyView() // unavailable until a later project
        }
    }
}
