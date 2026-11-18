import AppKit
import SwiftUI
import Testing
@testable import Notch

/// Every widget must fit the grid cells its size spans. A widget whose
/// content needs more height than its cells is drawn past them and covers
/// the widget in the next row (one grid row is 60 pt tall).
@Suite("Widgets fit their cells")
@MainActor
final class WidgetFitTests {
    let scratch = ScratchDefaults()
    let model: NotchViewModel

    init() {
        model = NotchViewModel(defaults: scratch.defaults, pasteboard: makePrivatePasteboard(), calendarAccess: .denied)
    }

    isolated deinit { scratch.tearDown() }

    private func cell(_ size: WidgetSize) -> CGSize {
        WidgetGrid.frame(for: size, at: GridPosition(column: 0, row: 0), in: model.pageSize, gap: Theme.grid).size
    }

    /// The size `view` takes when offered exactly the cells of `size`.
    private func taken(by view: some View, in size: WidgetSize) -> CGSize {
        NSHostingController(rootView: view.environment(\.colorScheme, .dark)).sizeThatFits(in: cell(size))
    }

    private func widget(_ kind: WidgetKind, _ size: WidgetSize, apps: [AppRef] = []) -> WidgetView {
        WidgetView(model: model, item: WidgetItem(id: UUID(), kind: kind, size: size, position: GridPosition(column: 0, row: 0), apps: apps))
    }

    private func expectFits(_ view: some View, in size: WidgetSize, _ what: String) {
        let taken = taken(by: view, in: size)
        let cell = cell(size)
        #expect(taken.height <= cell.height + 0.5, "\(what) needs \(taken.height) pt of height in a \(cell.height) pt cell")
        #expect(taken.width <= cell.width + 0.5, "\(what) needs \(taken.width) pt of width in a \(cell.width) pt cell")
    }

    @Test func oneRowIsSixtyPointsTall() {
        #expect(cell(.small).height == 60)
    }

    @Test(arguments: WidgetKind.allCases.filter(\.isAvailable))
    func fitsItsCells(kind: WidgetKind) {
        for size in kind.sizes {
            // App Shortcuts is measured full, its tallest state.
            let apps = (0..<kind.appLimit(for: size)).map { AppRef(bundleID: nil, path: "/nowhere/App\($0).app", name: "Application \($0)") }
            expectFits(widget(kind, size, apps: apps), in: size, "\(kind) \(size)")
        }
    }

    @Test func emptyAppShortcutsFits() {
        for size in WidgetKind.appShortcuts.sizes {
            expectFits(widget(.appShortcuts, size), in: size, "empty appShortcuts \(size)")
        }
    }

    /// The test host has no battery reading, so the face is measured directly
    /// at the widest level, charging and low.
    @Test(arguments: [(100, true), (100, false), (5, false), (50, false)])
    func batteryFaceFits(level: Int, pluggedIn: Bool) {
        for size in WidgetKind.battery.sizes {
            let face = BatteryFace(
                level: level,
                symbolName: BatteryService.symbol(level: level, pluggedIn: pluggedIn),
                tint: pluggedIn ? Theme.charging : Theme.low,
                isPluggedIn: pluggedIn,
                accent: model.accent
            )
            expectFits(face, in: size, "battery \(level)% \(size)")
        }
    }

    /// A running timer shows its time inside the ring; the longest is 99:00.
    @Test func runningTimerFits() {
        _ = model.timers.start(TimerService.maxDuration)
        defer { model.timers.cancelAll() }
        for size in WidgetKind.timer.sizes {
            expectFits(widget(.timer, size), in: size, "running timer \(size)")
        }
    }
}
