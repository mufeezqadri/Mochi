import Foundation
import SwiftUI
import Testing
@testable import Mochi

private func item(_ kind: WidgetKind, _ size: WidgetSize, _ column: Int = 0, _ row: Int = 0) -> WidgetItem {
    WidgetItem(kind: kind, size: size, position: GridPosition(column: column, row: row))
}

private func layout(_ widgets: [WidgetItem]) -> (PageLayout, Page.ID) {
    let page = Page(name: "P", symbol: "star", widgets: widgets)
    return (PageLayout(pages: [page]), page.id)
}

/// No overlaps, nothing off-grid, every size supported.
private func isValid(_ items: [WidgetItem]) -> Bool {
    var kept: [WidgetItem] = []
    for i in items {
        guard i.kind.sizes.contains(i.size), WidgetGrid.fits(i.size, at: i.position, among: kept) else { return false }
        kept.append(i)
    }
    return true
}

@Suite("Make room")
struct MakeRoomPlanTests {
    @Test func fullHomeShrinksNowPlayingForClock() throws {
        var (l, id) = layout([item(.nowPlaying, .extraLarge), item(.glance, .tall, 3, 0)])
        let np = l.pages[0].widgets[0].id
        #expect(throws: LayoutError.pageFull) { try l.addWidget(.clock, to: id) }
        let added = try l.addWidgetMakingRoom(.clock, to: id)
        let items = l.pages[0].widgets
        #expect(items.first { $0.id == np }?.size == .large)
        #expect(items.first { $0.id == np }?.position == .origin)
        let clock = try #require(items.first { $0.id == added.id })
        #expect(clock.size == .small)
        #expect(clock.position == GridPosition(column: 2, row: 0))
        #expect(added.plan.resizes.map(\.kind) == [.nowPlaying])
        #expect(isValid(items))
    }

    @Test func fullShelfShrinksForBattery() throws {
        var (l, id) = layout([item(.shelfAndClipboard, .full)])
        let added = try l.addWidgetMakingRoom(.battery, to: id)
        #expect(l.pages[0].widgets[0].size == .extraLarge)
        #expect(l.widget(added.id)?.position == GridPosition(column: 3, row: 0))
        #expect(isValid(l.pages[0].widgets))
    }

    @Test func prefersShrinkingFewerWidgets() throws {
        // Two Large widgets: shrinking one frees enough for a Small.
        let (l, id) = layout([item(.appShortcuts, .large), item(.shelf, .large, 2, 0)])
        let plan = try #require(l.makeRoomPlan(adding: .battery, on: id))
        #expect(plan.resizes.count == 1)
    }

    @Test func nilWhenNothingCanShrink() {
        let (l, id) = layout([
            item(.glance, .tall, 0, 0), item(.glance, .tall, 1, 0), item(.battery, .small, 2, 0),
            item(.battery, .small, 2, 1), item(.glance, .tall, 3, 0),
        ])
        #expect(l.makeRoomPlan(adding: .clock, on: id) == nil)
        var copy = l
        #expect(throws: LayoutError.pageFull) { try copy.addWidgetMakingRoom(.clock, to: id) }
        #expect(copy == l)
    }

    @Test func honoursAnExplicitSize() throws {
        let (l, id) = layout([
            item(.nowPlaying, .tall), item(.battery, .small, 1, 0), item(.battery, .small, 1, 1),
            item(.clock, .small, 2, 0), item(.clock, .small, 2, 1), item(.timer, .small, 3, 0), item(.timer, .small, 3, 1),
        ])
        // A Wide Clock needs a 2 x 1 strip: shrinking Now Playing frees only one cell.
        #expect(l.makeRoomPlan(adding: .clock, size: .wide, on: id) == nil)
        #expect(l.makeRoomPlan(adding: .clock, size: .small, on: id)?.position == GridPosition(column: 0, row: 1))
        let (full, fid) = layout([item(.shelfAndClipboard, .full)])
        let plan = try #require(full.makeRoomPlan(adding: .clock, size: .wide, on: fid))
        #expect(plan.size == .wide)
        #expect(plan.resizes.first?.to == .large)
    }

    @Test func singletonRulesStillWin() {
        var (l, id) = layout([item(.nowPlaying, .extraLarge), item(.glance, .tall, 3, 0)])
        l.pages.append(Page(name: "S", symbol: "star", widgets: [item(.shelf, .full)]))
        #expect(throws: LayoutError.onlyOne(.shelf)) { try l.addWidgetMakingRoom(.shelf, to: id) }
    }

    @Test(arguments: [PageLayout.standard, PageLayout.separateFeatures])
    func neverOverlapsOrLeavesTheGrid(layout base: PageLayout) throws {
        for page in base.pages {
            for kind in WidgetKind.allCases where base.canAdd(kind) {
                var l = base
                guard let result = try? l.addWidgetMakingRoom(kind, to: page.id) else { continue }
                let items = try #require(l.page(page.id)).widgets
                #expect(isValid(items), "\(kind) on \(page.name)")
                #expect(items.count == page.widgets.count + 1)
                #expect(l.widget(result.id)?.kind == kind)
                // Others only ever shrink and keep their origin.
                for old in page.widgets {
                    let now = try #require(l.widget(old.id))
                    #expect(now.position == old.position)
                    #expect(now.size.area <= old.size.area)
                }
            }
        }
    }
}

@Suite("Make room in the editor")
@MainActor
final class MakeRoomModelTests {
    let scratch = ScratchDefaults()
    let store: LayoutStore
    let model: CustomizeModel

    init() throws {
        store = LayoutStore(defaults: scratch.defaults)
        try store.update { $0 = PageLayout.standard }
        model = CustomizeModel(store: store)
    }

    isolated deinit { scratch.tearDown() }

    @Test func addingToAFullPageShrinksAndSaysSo() throws {
        let home = try #require(model.page)
        model.add(kind: .clock)
        #expect(model.message == nil)
        #expect(model.madeRoomNote == "Made Now Playing smaller to fit Clock.")
        #expect(model.newPageOffer == nil)
        let items = try #require(store.layout.page(home.id)).widgets
        #expect(items.count == 3)
        #expect(isValid(items))
        #expect(model.widget?.kind == .clock)
    }

    @Test func dropMakesRoomToo() throws {
        model.drop(kind: .clock, at: GridPosition(column: 3, row: 1))
        #expect(model.madeRoomNote != nil)
        #expect(model.widget?.kind == .clock)
        #expect(isValid(try #require(model.page).widgets))
    }

    @Test func theNoteClearsOnTheNextAction() {
        model.add(kind: .clock)
        model.select(widget: nil)
        #expect(model.madeRoomNote == nil)
    }

    @Test func offersANewPageWhenNothingCanShrink() throws {
        let packed = [
            item(.glance, .tall, 0, 0), item(.glance, .tall, 1, 0), item(.battery, .small, 2, 0),
            item(.battery, .small, 2, 1), item(.glance, .tall, 3, 0),
        ]
        try store.update { $0.pages[0].widgets = packed }
        model.add(kind: .clock)
        #expect(model.message == LayoutError.pageFull.message)
        #expect(model.newPageOffer == NewPageOffer(kind: .clock, size: nil))
        #expect(model.madeRoomNote == nil)

        let before = model.pages.count
        model.addToNewPage()
        #expect(model.message == nil)
        #expect(model.newPageOffer == nil)
        #expect(model.pages.count == before + 1)
        #expect(model.page?.name == "Page \(before + 1)")
        #expect(model.page?.widgets.map(\.kind) == [.clock])
        #expect(model.widget?.kind == .clock)
    }

    @Test func noOfferAtThePageLimit() throws {
        let packed = [
            item(.glance, .tall, 0, 0), item(.glance, .tall, 1, 0), item(.battery, .small, 2, 0),
            item(.battery, .small, 2, 1), item(.glance, .tall, 3, 0),
        ]
        try store.update { layout in
            layout.pages[0].widgets = packed
            while layout.canAddPage { try layout.addPage(name: "x\(layout.pages.count)", symbol: "star") }
        }
        model.add(kind: .clock)
        #expect(model.message == LayoutError.pageFull.message)
        #expect(model.newPageOffer == nil)
    }

    @Test func singletonErrorsComeFirst() {
        // Shelf & Clipboard is placed, so another Shelf is refused outright.
        model.add(kind: .shelf)
        #expect(model.newPageOffer == nil)
        #expect(model.madeRoomNote == nil)
        #expect(model.message != nil)
    }
}

private typealias NewPageOffer = CustomizeModel.NewPageOffer

@Suite("Header battery")
@MainActor
struct HeaderBatteryTests {
    @Test(arguments: [
        (HeaderBatteryMode.always, false, 10, true), (.always, false, 80, true), (.always, true, 80, true),
        (.whenLowOrCharging, false, 10, true), (.whenLowOrCharging, false, 20, true),
        (.whenLowOrCharging, false, 80, false), (.whenLowOrCharging, true, 80, true),
        (.never, false, 10, false), (.never, true, 80, false), (.never, true, 10, false),
    ])
    func visibility(mode: HeaderBatteryMode, charging: Bool, level: Int, shown: Bool) {
        #expect(mode.isVisible(level: level, charging: charging) == shown)
    }

    @Test func defaultsToAlways() {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        let model = NotchViewModel(defaults: scratch.defaults, pasteboard: makePrivatePasteboard(), calendarAccess: .denied)
        #expect(model.headerBattery == .always)
        scratch.defaults.set("bogus", forKey: HeaderBatteryMode.defaultsKey)
        #expect(HeaderBatteryMode.load(from: scratch.defaults) == .always)
    }

    @Test func persistsAcrossLaunches() {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        let model = NotchViewModel(defaults: scratch.defaults, pasteboard: makePrivatePasteboard(), calendarAccess: .denied)
        model.headerBattery = .whenLowOrCharging
        #expect(scratch.defaults.string(forKey: "notch.header.battery") == "whenLowOrCharging")
        let again = NotchViewModel(defaults: scratch.defaults, pasteboard: makePrivatePasteboard(), calendarAccess: .denied)
        #expect(again.headerBattery == .whenLowOrCharging)
    }
}

@Suite("Edge fade")
struct EdgeFadeTests {
    private func opaque(_ stops: [Gradient.Stop]) -> [Bool] {
        stops.map { $0.color == .black }
    }

    @Test func aStripThatFitsDoesNotFade() {
        let stops = EdgeFadeScroll<EmptyView>.stops(offset: 0, contentEnd: 100, viewport: 200, fade: 18)
        #expect(opaque(stops) == [true, true, true, true])
    }

    @Test func fadesTheTrailingEdgeWhileMoreLiesBeyond() {
        let stops = EdgeFadeScroll<EmptyView>.stops(offset: 0, contentEnd: 400, viewport: 200, fade: 20)
        #expect(opaque(stops) == [true, true, true, false])
        #expect(stops[2].location == 0.9)
    }

    @Test func fadesTheLeadingEdgeOnceScrolled() {
        let stops = EdgeFadeScroll<EmptyView>.stops(offset: -50, contentEnd: 200, viewport: 200, fade: 20)
        #expect(opaque(stops) == [false, true, true, true])
        #expect(stops[1].location == 0.1)
    }
}
