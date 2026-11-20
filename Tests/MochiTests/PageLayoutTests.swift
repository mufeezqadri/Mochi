import CoreGraphics
import Foundation
import Testing
@testable import Mochi

@Suite struct PageLayoutTests {
    private func widgets(_ layout: PageLayout, _ id: Page.ID) -> [WidgetItem] {
        layout.page(id)?.widgets ?? []
    }

    /// A layout with a single empty widget page.
    private func emptyPage() -> (PageLayout, Page.ID) {
        let l = PageLayout(pages: [Page(name: "A", symbol: "star")])
        return (l, l.pages[0].id)
    }

    @Test func standardLayoutMatchesToday() {
        let l = PageLayout.standard
        #expect(l.pages.map(\.name) == ["Home", "Shelf", "Timer"])
        #expect(l.pages.map(\.symbol) == ["sparkles", "tray.full.fill", "timer"])
        let w = l.pages[0].widgets
        #expect(w.map(\.kind) == [.nowPlaying, .glance])
        #expect(w.map(\.size) == [.extraLarge, .tall])
        #expect(w.map(\.position) == [GridPosition(column: 0, row: 0), GridPosition(column: 3, row: 0)])
        // The old feature pages are now one Full widget each; the Shelf and
        // the Clipboard share one Shelf & Clipboard.
        #expect(l.pages[1...].map { $0.widgets.map(\.kind) } == [[.shelfAndClipboard], [.timer]])
        #expect(l.pages[1...].allSatisfy { $0.widgets.map(\.size) == [.full] && $0.widgets[0].position == .origin })
    }

    @Test func standardIsStable() {
        #expect(PageLayout.standard == PageLayout.standard)
    }

    @Test func sizesSpanCells() {
        #expect(WidgetSize.allCases.map { [$0.columns, $0.rows] } == [[1, 1], [1, 2], [2, 1], [2, 2], [3, 2], [4, 2]])
    }

    @Test func frameDividesContainer() {
        let f = WidgetGrid.frame(for: .wide, at: .init(column: 1, row: 1), in: CGSize(width: 588, height: 128))
        #expect(f == CGRect(x: 149, y: 68, width: 290, height: 60))
    }

    @Test func addWidgetPicksLargestThatFits() throws {
        var (l, id) = emptyPage()
        let np = try l.addWidget(.nowPlaying, to: id)
        #expect(widgets(l, id).first { $0.id == np }?.size == .full)
        l.removeWidget(np)
        // Beside a Small Clock, Full no longer fits: Extra Large does.
        let clock = try l.addWidget(.clock, size: .small, at: GridPosition(column: 3, row: 0), to: id)
        let smaller = try l.addWidget(.nowPlaying, to: id)
        let battery = try l.addWidget(.battery, to: id)
        let items = widgets(l, id)
        #expect(items.first { $0.id == smaller }?.size == .extraLarge)
        #expect(items.first { $0.id == smaller }?.position == GridPosition(column: 0, row: 0))
        #expect(items.first { $0.id == clock }?.position == GridPosition(column: 3, row: 0))
        #expect(items.first { $0.id == battery }?.size == .small)
        #expect(items.first { $0.id == battery }?.position == GridPosition(column: 3, row: 1))
    }

    @Test func rejectsWhenPageFull() throws {
        var (l, id) = emptyPage()
        _ = try l.addWidget(.nowPlaying, size: .extraLarge, to: id)
        _ = try l.addWidget(.glance, to: id)
        let before = l
        #expect(throws: LayoutError.pageFull) { try l.addWidget(.battery, to: id) }
        #expect(l == before)
        #expect(LayoutError.pageFull.message == "This page is full. Remove or shrink a widget, or add a page.")
    }

    @Test func moveIntoNeighbourSwapsOrIsRejected() throws {
        var (l, id) = emptyPage()
        let np = try l.addWidget(.nowPlaying, size: .large, at: GridPosition(column: 0, row: 0), to: id)
        let clock = try l.addWidget(.clock, size: .small, at: GridPosition(column: 3, row: 0), to: id)
        // Onto the Large widget: it fits where the clock was (pulled back
        // onto the grid), so the two swap.
        try l.moveWidget(clock, to: GridPosition(column: 1, row: 1))
        #expect(widgets(l, id).first { $0.id == np }?.position == GridPosition(column: 2, row: 0))
        try l.moveWidget(clock, to: GridPosition(column: 3, row: 0))
        try l.moveWidget(np, to: .origin)
        let before = l
        let wide = try l.addWidget(.nextEvent, size: .wide, at: GridPosition(column: 2, row: 1), to: id)
        #expect(throws: LayoutError.doesNotFit) { try l.moveWidget(wide, to: GridPosition(column: 3, row: 1)) }
        #expect(l != before)
        try l.moveWidget(clock, to: GridPosition(column: 2, row: 0))
        #expect(widgets(l, id).first { $0.id == clock }?.position == GridPosition(column: 2, row: 0))
    }

    @Test func rejectsResizeToUnsupportedSize() throws {
        var (l, id) = emptyPage()
        let clock = try l.addWidget(.clock, size: .small, at: GridPosition(column: 3, row: 0), to: id)
        let before = l
        #expect(throws: LayoutError.unsupportedSize) { try l.resizeWidget(clock, to: .full) }
        #expect(l == before)
    }

    // MARK: Resize finds room

    /// A widget in the last column grows to the left: it can't grow right.
    @Test func resizeGrowsLeftAtTheRightEdge() throws {
        var (l, id) = emptyPage()
        let clock = try l.addWidget(.clock, size: .small, at: GridPosition(column: 3, row: 1), to: id)
        try l.resizeWidget(clock, to: .wide)
        let item = try #require(widgets(l, id).first)
        #expect(item.size == .wide)
        #expect(item.position == GridPosition(column: 2, row: 1))
    }

    /// A widget on the bottom row grows upward into a two-row size.
    @Test func resizeGrowsUpFromTheBottomRow() throws {
        var (l, id) = emptyPage()
        let apps = try l.addWidget(.appShortcuts, size: .small, at: GridPosition(column: 0, row: 1), to: id)
        try l.resizeWidget(apps, to: .large)
        let item = try #require(widgets(l, id).first)
        #expect(item.size == .large)
        #expect(item.position == GridPosition(column: 0, row: 0))
    }

    @Test func resizeKeepsItsOriginWhenItFitsThere() throws {
        var (l, id) = emptyPage()
        let clock = try l.addWidget(.clock, size: .small, at: GridPosition(column: 1, row: 0), to: id)
        try l.resizeWidget(clock, to: .wide)
        #expect(widgets(l, id).first?.position == GridPosition(column: 1, row: 0))
        // Shrinking never moves a widget.
        try l.resizeWidget(clock, to: .small)
        #expect(widgets(l, id).first?.position == GridPosition(column: 1, row: 0))
    }

    /// Blocked on both sides in its row, the widget moves to the nearest
    /// spot with room instead of being refused.
    @Test func resizeMovesToTheNearestRoomWhenBlocked() throws {
        var (l, id) = emptyPage()
        let clock = try l.addWidget(.clock, size: .small, at: GridPosition(column: 0, row: 0), to: id)
        _ = try l.addWidget(.battery, size: .small, at: GridPosition(column: 1, row: 0), to: id)
        try l.resizeWidget(clock, to: .wide)
        let item = try #require(widgets(l, id).first { $0.id == clock })
        #expect(item.size == .wide)
        #expect(item.position == GridPosition(column: 0, row: 1))
        // Nothing else moved.
        #expect(widgets(l, id).first { $0.kind == .battery }?.position == GridPosition(column: 1, row: 0))
    }

    /// The page the bug was reported on: a small clock in the last column
    /// with free cells beside it could not be made wide.
    @Test func resizeOnTheReportedPage() throws {
        var (l, id) = emptyPage()
        let small = try l.addWidget(.clock, size: .small, at: GridPosition(column: 3, row: 1), to: id)
        _ = try l.addWidget(.battery, size: .small, at: GridPosition(column: 3, row: 0), to: id)
        _ = try l.addWidget(.clock, size: .wide, at: GridPosition(column: 0, row: 0), to: id)
        try l.resizeWidget(small, to: .wide)
        let item = try #require(widgets(l, id).first { $0.id == small })
        #expect(item.size == .wide)
        #expect(item.position == GridPosition(column: 2, row: 1))
    }

    /// Growing around its own cell wins over a nearer spot elsewhere.
    @Test func resizePrefersGrowingAroundItself() throws {
        var (l, id) = emptyPage()
        let clock = try l.addWidget(.clock, size: .small, at: GridPosition(column: 1, row: 1), to: id)
        _ = try l.addWidget(.battery, size: .small, at: GridPosition(column: 2, row: 1), to: id)
        // (1, 0) is just as near, but (0, 1) keeps the clock where it is.
        try l.resizeWidget(clock, to: .wide)
        #expect(widgets(l, id).first { $0.id == clock }?.position == GridPosition(column: 0, row: 1))
    }

    @Test func resizeWithNoRoomAnywhereIsRejected() throws {
        var (l, id) = emptyPage()
        // Every row keeps at most one free cell with nothing beside it.
        let clock = try l.addWidget(.clock, size: .small, at: GridPosition(column: 0, row: 0), to: id)
        _ = try l.addWidget(.nextEvent, size: .wide, at: GridPosition(column: 1, row: 0), to: id)
        _ = try l.addWidget(.battery, size: .small, at: GridPosition(column: 1, row: 1), to: id)
        _ = try l.addWidget(.battery, size: .small, at: GridPosition(column: 3, row: 1), to: id)
        let before = l
        #expect(!l.canResize(clock, to: .wide))
        #expect(throws: LayoutError.noRoomForSize) { try l.resizeWidget(clock, to: .wide) }
        #expect(l == before)
        // The reason names the real problem: the page is not full.
        #expect(LayoutError.noRoomForSize.message == "There's no room for that size on this page. Move, shrink or remove another widget first.")
        #expect(LayoutError.noRoomForSize.message != LayoutError.pageFull.message)
    }

    @Test func canResizeMatchesResize() throws {
        var (l, id) = emptyPage()
        let apps = try l.addWidget(.appShortcuts, size: .small, at: GridPosition(column: 3, row: 1), to: id)
        #expect(l.canResize(apps, to: .small))
        #expect(l.canResize(apps, to: .wide))
        #expect(l.canResize(apps, to: .large))
        #expect(l.canResize(apps, to: .tall))
        var (spare, spareID) = emptyPage()
        let clock = try spare.addWidget(.clock, size: .small, to: spareID)
        #expect(!spare.canResize(clock, to: .full))  // not a size the Clock comes in
        #expect(!l.canResize(UUID(), to: .small))
        _ = try l.addWidget(.glance, size: .tall, at: GridPosition(column: 2, row: 0), to: id)
        _ = try l.addWidget(.nowPlaying, size: .large, at: GridPosition(column: 0, row: 0), to: id)
        #expect(!l.canResize(apps, to: .wide))
        #expect(!l.canResize(apps, to: .large))
        #expect(l.canResize(apps, to: .small))
    }

    @Test func resizeOriginIgnoresTheWidgetItself() {
        let wide = WidgetItem(id: UUID(), kind: .appShortcuts, size: .wide, position: GridPosition(column: 2, row: 1), apps: [])
        // Its own two cells are free for the larger footprint.
        #expect(WidgetGrid.origin(resizing: wide, to: .large, among: [wide]) == GridPosition(column: 2, row: 0))
        #expect(WidgetGrid.origin(resizing: wide, to: .small, among: [wide]) == GridPosition(column: 2, row: 1))
    }

    @Test func shelfAndClipboardAtMostOnce() throws {
        var l = PageLayout(pages: [
            Page.fullPage(id: UUID(), kind: .shelf), Page.fullPage(id: UUID(), kind: .clipboard), Page.fullPage(id: UUID(), kind: .timer),
        ])
        let home = try l.addPage(name: "X", symbol: "star")
        for kind in [WidgetKind.shelf, .clipboard] {
            #expect(!l.canAdd(kind))
            #expect(throws: LayoutError.onlyOne(kind)) { try l.addWidget(kind, size: .large, to: home) }
        }
        // Timers may repeat.
        #expect(l.canAdd(.timer))
        let shelf = try #require(l.page(containing: .shelf))
        try l.removePage(shelf.id)
        #expect(l.canAdd(.shelf))
        _ = try l.addWidget(.shelf, size: .large, to: home)
        #expect(LayoutError.onlyOne(.shelf).message == "You already have a Shelf widget. Move that one instead.")
    }

    @Test func cannotRemoveLastPage() throws {
        var l = PageLayout.standard
        while l.pages.count > 1 { try l.removePage(l.pages[0].id) }
        #expect(throws: LayoutError.lastPage) { try l.removePage(l.pages[0].id) }
        #expect(l.pages.count == 1)
    }

    @Test func pageLimit() throws {
        var l = PageLayout.standard
        _ = try l.addPage(name: "A", symbol: "star", widgets: [])
        _ = try l.addPage(name: "B", symbol: "star", widgets: [])
        _ = try l.addPage(name: "B2", symbol: "star", widgets: [])
        #expect(l.pages.count == PageLayout.maxPages)
        #expect(throws: LayoutError.tooManyPages) {
            try l.addPage(name: "C", symbol: "star", widgets: [])
        }
    }

    /// The header has room for 6 tabs; without a Shelf widget the temporary
    /// Shelf may need one, so only 5 pages may be added then.
    @Test func pageLimitLeavesRoomForTemporaryShelf() throws {
        var l = PageLayout.standard
        try l.removePage(l.pages[1].id)                       // Shelf
        #expect(l.pageLimit == PageLayout.maxPages - 1)
        _ = try l.addPage(name: "A", symbol: "star", widgets: [])
        _ = try l.addPage(name: "B", symbol: "star", widgets: [])
        _ = try l.addPage(name: "B2", symbol: "star", widgets: [])
        #expect(l.pages.count == 5)
        #expect(!l.canAddPage)
        #expect(throws: LayoutError.tooManyPages) {
            try l.addPage(name: "C", symbol: "star", widgets: [])
        }
        // A Shelf widget on any page lifts the limit back to 6.
        _ = try l.addWidget(.shelf, size: .full, to: l.pages[4].id)
        #expect(l.pageLimit == PageLayout.maxPages)
        _ = try l.addPage(name: "C", symbol: "star")
        #expect(!l.canAddPage)
    }

    @Test func removingShelfFromFullLayoutIsAllowed() throws {
        var l = PageLayout.standard
        _ = try l.addPage(name: "A", symbol: "star", widgets: [])
        _ = try l.addPage(name: "B", symbol: "star", widgets: [])
        _ = try l.addPage(name: "B2", symbol: "star", widgets: [])
        let shelf = try #require(l.page(containing: .shelf))
        try l.removePage(shelf.id)
        #expect(l.pages.count == PageLayout.maxPages - 1)
        #expect(throws: LayoutError.tooManyPages) {
            try l.addPage(name: "C", symbol: "star", widgets: [])
        }
    }

    /// Removing the Shelf widget from a six-page layout must not cost a
    /// page on the next launch: the limit only applies to adding pages.
    @Test func normalizedCapsPagesAtTheMaximumOnly() {
        let pages = (0..<7).map { Page(name: "P\($0)", symbol: "star") }
        #expect(PageLayout(pages: pages).normalized().pages.count == PageLayout.maxPages)
        #expect(PageLayout(pages: Array(pages.prefix(6))).normalized().pages.count == PageLayout.maxPages)
    }

    @Test func cellAtPoint() {
        let c = CGSize(width: 588, height: 128)
        #expect(WidgetGrid.cell(at: CGPoint(x: 0, y: 0), in: c) == GridPosition(column: 0, row: 0))
        #expect(WidgetGrid.cell(at: CGPoint(x: 300, y: 100), in: c) == GridPosition(column: 2, row: 1))
        #expect(WidgetGrid.cell(at: CGPoint(x: 587, y: 127), in: c) == GridPosition(column: 3, row: 1))
        // Outside the grid clamps to the nearest cell.
        #expect(WidgetGrid.cell(at: CGPoint(x: -20, y: 500), in: c) == GridPosition(column: 0, row: 1))
    }

    @Test func clampedOriginKeepsWidgetsOnTheGrid() {
        #expect(WidgetGrid.clampedOrigin(GridPosition(column: 0, row: 1), for: .extraLarge) == GridPosition(column: 0, row: 0))
        #expect(WidgetGrid.clampedOrigin(GridPosition(column: 3, row: 1), for: .wide) == GridPosition(column: 2, row: 1))
        #expect(WidgetGrid.clampedOrigin(GridPosition(column: 3, row: 1), for: .small) == GridPosition(column: 3, row: 1))
        #expect(WidgetGrid.clampedOrigin(GridPosition(column: -1, row: -1), for: .small) == GridPosition(column: 0, row: 0))
    }

    @Test func cellOffsetWithinAWidget() {
        let c = CGSize(width: 588, height: 128)   // cells 141 x 60, 8 pt gaps
        #expect(WidgetGrid.cellOffset(at: CGPoint(x: 20, y: 20), of: .wide, in: c) == GridPosition(column: 0, row: 0))
        #expect(WidgetGrid.cellOffset(at: CGPoint(x: 200, y: 20), of: .wide, in: c) == GridPosition(column: 1, row: 0))
        #expect(WidgetGrid.cellOffset(at: CGPoint(x: 400, y: 100), of: .extraLarge, in: c) == GridPosition(column: 2, row: 1))
        // A point past the widget's own footprint stays on its last cell.
        #expect(WidgetGrid.cellOffset(at: CGPoint(x: 400, y: 100), of: .small, in: c) == GridPosition(column: 0, row: 0))
    }

    @Test func appsTruncatedToLimit() throws {
        var (l, id) = emptyPage()
        let w = try l.addWidget(.appShortcuts, size: .small, to: id)
        let apps = (0..<3).map { AppRef(bundleID: "b\($0)", path: "/p\($0)", name: "n\($0)") }
        l.setApps(apps, for: w)
        #expect(widgets(l, id)[0].apps == [apps[0]])
        try l.resizeWidget(w, to: .wide)
        #expect(widgets(l, id)[0].apps == [apps[0]])
    }

    @Test func shrunkWidgetKeepsHiddenAppsWhenOneIsRemoved() throws {
        var (l, id) = emptyPage()
        let w = try l.addWidget(.appShortcuts, size: .large, to: id)
        let apps = (0..<5).map { AppRef(bundleID: "b\($0)", path: "/p\($0)", name: "n\($0)") }
        l.setApps(apps, for: w)
        try l.resizeWidget(w, to: .small)
        // Removing the one visible app keeps the four hidden ones.
        l.setApps(Array(apps.dropFirst()), for: w)
        #expect(widgets(l, id)[0].apps == Array(apps.dropFirst()))
        // Adding to a shrunk widget can't grow it past what it holds.
        l.setApps(Array(apps.dropFirst()) + [apps[0]], for: w)
        #expect(widgets(l, id)[0].apps == Array(apps.dropFirst()))
        try l.resizeWidget(w, to: .large)
        #expect(widgets(l, id)[0].apps == Array(apps.dropFirst()))
    }

    @Test func normalizedKeepsAppsUpToTheLargestSize() throws {
        var (l, id) = emptyPage()
        let w = try l.addWidget(.appShortcuts, size: .large, to: id)
        let apps = (0..<20).map { AppRef(bundleID: "b\($0)", path: "/p\($0)", name: "n\($0)") }
        l.setApps(apps, for: w)
        #expect(widgets(l, id)[0].apps.count == 8)
        try l.resizeWidget(w, to: .small)
        #expect(widgets(l.normalized(), id)[0].apps == Array(apps.prefix(8)))
        // Hand-edited: more than any size holds is cut to the largest limit (Full's 16).
        l.pages[0].widgets[0].apps = apps
        #expect(widgets(l.normalized(), id)[0].apps == Array(apps.prefix(16)))
    }

    @Test func missingVersionDecodesAsOne() throws {
        let data = try JSONEncoder().encode(PageLayout.standard)
        var json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["version"] = nil
        let decoded = try JSONDecoder().decode(PageLayout.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded.version == 1)
        #expect(decoded.pages == PageLayout.standard.pages)
    }

    @Test func normalizedRepairs() {
        func item(_ k: WidgetKind, _ s: WidgetSize, _ c: Int, _ r: Int) -> WidgetItem {
            WidgetItem(id: UUID(), kind: k, size: s, position: GridPosition(column: c, row: r), apps: [])
        }
        let keep = item(.nowPlaying, .large, 0, 0)
        let ai = item(.askAI, .small, 3, 0)
        let layout = PageLayout(pages: [
            Page(name: "W", symbol: "star", widgets: [
                keep, item(.clock, .small, 1, 1), item(.battery, .small, 4, 0), item(.battery, .small, Int.max, Int.max), item(.clock, .small, -1, 0), item(.nextEvent, .wide, 3, 1), ai,
            ]),
            Page.fullPage(id: UUID(), kind: .shelf, name: "S1"),
            Page.fullPage(id: UUID(), kind: .shelf, name: "S2"),
            Page(name: "W2", symbol: "star", widgets: [item(.clock, .full, 0, 0)]),
        ])
        let n = layout.normalized()
        // A second Shelf is dropped (its page stays); an unsupported size too.
        #expect(n.pages.map(\.name) == ["W", "S1", "S2", "W2"])
        #expect(n.pages[0].widgets == [keep, ai])
        #expect(n.pages[1].widgets.map(\.kind) == [.shelf])
        #expect(n.pages[2].widgets.isEmpty)
        #expect(n.pages[3].widgets.isEmpty)
        #expect(PageLayout(pages: []).normalized().pages.map(\.name) == PageLayout.standard.pages.map(\.name))
    }

    @Test func duplicateIDsRepaired() {
        let shared = UUID()
        func w(_ k: WidgetKind) -> WidgetItem {
            WidgetItem(id: shared, kind: k, size: .small, position: GridPosition(column: 0, row: 0), apps: [])
        }
        let l = PageLayout(pages: [
            Page(id: shared, name: "A", symbol: "star", widgets: [w(.clock)]),
            Page(id: shared, name: "B", symbol: "star", widgets: [w(.battery)]),
        ]).normalized()
        #expect(l.pages.count == 2)
        #expect(l.pages[0].id == shared)
        #expect(l.pages[1].id != shared)
        #expect(widgets(l, l.pages[0].id)[0].id == shared)
        #expect(widgets(l, l.pages[1].id)[0].id != shared)
        #expect(PageLayout.standard.normalized() == .standard)
    }

    @Test func hugeAndNegativePositionsDoNotFit() {
        #expect(!WidgetGrid.fits(.extraLarge, at: GridPosition(column: Int.max, row: Int.max), among: []))
        #expect(!WidgetGrid.fits(.small, at: GridPosition(column: -1, row: 0), among: []))
        _ = WidgetGrid.cells(size: .large, at: GridPosition(column: Int.max, row: Int.max))
    }

    @Test func codableDropsUnknownWidgetKind() throws {
        let json = """
        {"version":1,"pages":[{"id":"00000000-0000-0000-0000-000000000001","name":"W","symbol":"star",
        "content":{"widgets":[
        {"id":"00000000-0000-0000-0000-000000000002","kind":"bogus","size":"small","position":{"column":0,"row":0},"apps":[]},
        {"id":"00000000-0000-0000-0000-000000000003","kind":"clock","size":"small","position":{"column":1,"row":0},"apps":[]}]}}]}
        """
        let l = try JSONDecoder().decode(PageLayout.self, from: Data(json.utf8))
        #expect(l.pages[0].widgets.map(\.kind) == [.clock])
        let standard = PageLayout.standard
        let round = try JSONDecoder().decode(PageLayout.self, from: JSONEncoder().encode(standard))
        #expect(round == standard)
    }

    @Test func temporaryShelfPage() {
        let p = Page.temporaryShelf()
        #expect(p.id == Page.temporaryShelfID)
        #expect(p.name == "Shelf" && p.symbol == "tray.full.fill")
        #expect(p.widgets.map(\.kind) == [.shelf])
        #expect(p.widgets.map(\.size) == [.full])
        #expect(Page.temporaryShelf() == p)
    }

    @Test func standardHomeFrames() {
        let w = PageLayout.standard.pages[0].widgets
        let c = CGSize(width: 588, height: 128)
        #expect(WidgetGrid.frame(for: w[0].size, at: w[0].position, in: c) == CGRect(x: 0, y: 0, width: 439, height: 128))
        #expect(WidgetGrid.frame(for: w[1].size, at: w[1].position, in: c) == CGRect(x: 447, y: 0, width: 141, height: 128))
    }
}
