import CoreGraphics
import Foundation
import Testing
@testable import Mochi

/// The pure math behind edit mode's gestures: swaps, snapping a dragged
/// frame to the grid, the resize grip and gallery drops.
@Suite("Edit gestures")
struct EditPlanTests {
    /// The real page area: 604 x 128, cells 145 x 60, 8 pt gaps.
    let page = CGSize(width: 604, height: 128)

    private func item(_ kind: WidgetKind, _ size: WidgetSize, _ c: Int, _ r: Int) -> WidgetItem {
        WidgetItem(kind: kind, size: size, position: GridPosition(column: c, row: r))
    }

    // MARK: Placement

    @Test func freeSpotMoves() {
        let clock = item(.clock, .small, 0, 0)
        #expect(WidgetGrid.placement(moving: clock, to: GridPosition(column: 2, row: 1), among: [clock]) == .move)
    }

    @Test func sameSizeNeighbourSwaps() {
        let a = item(.clock, .small, 0, 0)
        let b = item(.battery, .small, 3, 1)
        #expect(WidgetGrid.placement(moving: a, to: b.position, among: [a, b]) == .swap(b.id, to: a.position))
    }

    @Test func differentSizesSwapWhenEachFits() {
        let wide = item(.clock, .wide, 0, 1)
        let small = item(.battery, .small, 2, 0)
        // The battery onto the clock: the clock takes the battery's old
        // origin, where its two cells are free.
        #expect(WidgetGrid.placement(moving: small, to: GridPosition(column: 0, row: 1), among: [wide, small])
                == .swap(wide.id, to: GridPosition(column: 2, row: 0)))
        // With a Glance in the last column the clock no longer fits there.
        let tall = item(.glance, .tall, 3, 0)
        #expect(WidgetGrid.placement(moving: small, to: GridPosition(column: 0, row: 1), among: [wide, small, tall]) == .blocked)
    }

    @Test func overTwoWidgetsIsBlocked() {
        let a = item(.battery, .small, 0, 0)
        let b = item(.battery, .small, 1, 0)
        let wide = item(.clock, .wide, 0, 1)
        #expect(WidgetGrid.placement(moving: wide, to: .origin, among: [a, b, wide]) == .blocked)
    }

    @Test func swapThatDoesNotFitIsBlocked() {
        // A Large widget can't go where a Small one was when its neighbours are in the way.
        let large = item(.appShortcuts, .large, 0, 0)
        let small = item(.battery, .small, 3, 1)
        let tall = item(.glance, .tall, 2, 0)
        #expect(WidgetGrid.placement(moving: small, to: GridPosition(column: 0, row: 0), among: [large, small, tall]) == .blocked)
    }

    @Test func offTheGridIsBlocked() {
        let wide = item(.clock, .wide, 0, 0)
        #expect(WidgetGrid.placement(moving: wide, to: GridPosition(column: 3, row: 0), among: [wide]) == .blocked)
        #expect(WidgetGrid.placement(moving: wide, to: GridPosition(column: -1, row: 0), among: [wide]) == .blocked)
    }

    @Test func layoutMoveSwapsAndThrowsWhenBlocked() throws {
        let a = item(.battery, .small, 0, 0)
        let b = item(.battery, .small, 1, 0)
        let wide = item(.clock, .wide, 0, 1)
        var layout = PageLayout(pages: [Page(name: "P", symbol: "star", widgets: [a, b, wide])])
        try layout.moveWidget(a.id, to: b.position)
        #expect(layout.widget(a.id)?.position == b.position)
        #expect(layout.widget(b.id)?.position == a.position)
        let before = layout
        #expect(throws: LayoutError.doesNotFit) { try layout.moveWidget(wide.id, to: .origin) }
        #expect(layout == before)
    }

    // MARK: Snapping

    @Test func draggedFrameSnapsToTheNearestOrigin() {
        // Cell pitch is 153 x 68.
        #expect(WidgetGrid.origin(near: CGPoint(x: 70, y: 30), for: .small, in: page, gap: 8) == GridPosition(column: 0, row: 0))
        #expect(WidgetGrid.origin(near: CGPoint(x: 80, y: 40), for: .small, in: page, gap: 8) == GridPosition(column: 1, row: 1))
        #expect(WidgetGrid.origin(near: CGPoint(x: 500, y: 90), for: .small, in: page, gap: 8) == GridPosition(column: 3, row: 1))
        // Clamped so the size stays on the grid.
        #expect(WidgetGrid.origin(near: CGPoint(x: 500, y: 90), for: .wide, in: page, gap: 8) == GridPosition(column: 2, row: 1))
        #expect(WidgetGrid.origin(near: CGPoint(x: -300, y: -300), for: .large, in: page, gap: 8) == .origin)
    }

    @Test func moveFollowsTheTranslation() {
        let clock = item(.clock, .small, 0, 0)
        let other = item(.battery, .small, 2, 0)
        let free = EditPlan.move(clock, by: CGSize(width: 160, height: 70), in: page, among: [clock, other], gap: 8)
        #expect(free == DropTarget(size: .small, origin: GridPosition(column: 1, row: 1), placement: .move))
        let swap = EditPlan.move(clock, by: CGSize(width: 300, height: 0), in: page, among: [clock, other], gap: 8)
        #expect(swap.placement == .swap(other.id, to: .origin))
        #expect(swap.isAllowed)
    }

    // MARK: Resize grip

    @Test func gripSnapsToTheNearestSupportedSize() {
        // A small App Shortcuts dragged out by about a cell each way is Large.
        #expect(WidgetGrid.nearestSize(of: .appShortcuts, width: 290, height: 128, in: page, gap: 8) == .large)
        // Only wider: Wide.
        #expect(WidgetGrid.nearestSize(of: .appShortcuts, width: 300, height: 62, in: page, gap: 8) == .wide)
        // Pulled in: Small.
        #expect(WidgetGrid.nearestSize(of: .appShortcuts, width: 100, height: 40, in: page, gap: 8) == .small)
        // Clipboard has no Small: pulled in, the nearest of Wide and Tall;
        // a long one-row drag is still nearest to Full.
        #expect(WidgetGrid.nearestSize(of: .clipboard, width: 604, height: 60, in: page, gap: 8) == .full)
        #expect(WidgetGrid.nearestSize(of: .clipboard, width: 220, height: 60, in: page, gap: 8) == .wide)
        #expect(WidgetGrid.nearestSize(of: .clipboard, width: 140, height: 128, in: page, gap: 8) == .tall)
        // Ties go to the smaller size.
        #expect(WidgetGrid.nearestSize(of: .clock, width: 220, height: 60, in: page, gap: 8) == .small)
    }

    @Test func gripKeepsTheOriginOrPullsItBack() {
        let apps = item(.appShortcuts, .small, 3, 1)
        let grown = EditPlan.resize(apps, by: CGSize(width: 150, height: 70), in: page, among: [apps], gap: 8)
        #expect(grown == DropTarget(size: .large, origin: GridPosition(column: 2, row: 0), placement: .move))
        let blocker = item(.battery, .small, 2, 0)
        let blocked = EditPlan.resize(apps, by: CGSize(width: 150, height: 70), in: page, among: [apps, blocker], gap: 8)
        #expect(!blocked.isAllowed)
    }

    // MARK: Gallery drops

    @Test func galleryDropNeedsThePointerOverTheGrid() {
        let away = EditPlan.place(.clock, size: .small, corner: .zero, pointer: CGPoint(x: 300, y: 200),
                                  in: page, among: [], canAdd: true, gap: 8)
        #expect(away == nil)
        let over = EditPlan.place(.clock, size: .wide, corner: CGPoint(x: 150, y: 70), pointer: CGPoint(x: 200, y: 90),
                                  in: page, among: [], canAdd: true, gap: 8)
        #expect(over == DropTarget(size: .wide, origin: GridPosition(column: 1, row: 1), placement: .move))
    }

    @Test func galleryDropOnAWidgetOrADuplicateIsBlocked() {
        let clock = item(.clock, .wide, 0, 0)
        let onIt = EditPlan.place(.battery, size: .small, corner: CGPoint(x: 10, y: 0), pointer: CGPoint(x: 50, y: 20),
                                  in: page, among: [clock], canAdd: true, gap: 8)
        #expect(onIt?.isAllowed == false)
        let singleton = EditPlan.place(.shelf, size: .large, corner: CGPoint(x: 306, y: 0), pointer: CGPoint(x: 400, y: 40),
                                       in: page, among: [clock], canAdd: false, gap: 8)
        #expect(singleton?.isAllowed == false)
    }
}

@Suite("App suggestions")
struct AppSuggestionTests {
    private func makeApp(_ name: String, id: String?, in dir: URL) throws {
        let contents = dir.appendingPathComponent("\(name).app/Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        var plist: [String: Any] = ["CFBundleName": name]
        if let id { plist["CFBundleIdentifier"] = id }
        try (plist as NSDictionary).write(to: contents.appendingPathComponent("Info.plist"))
    }

    @Test func installedAppsAreSortedAndUnique() throws {
        let a = try makeTemporaryDirectory(), b = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(a); removeTemporaryDirectory(b) }
        try makeApp("Zebra", id: "test.zebra", in: a)
        try makeApp("alpha", id: "test.alpha", in: a)
        try makeApp("Zebra Copy", id: "test.zebra", in: b)    // same bundle ID: the first folder wins
        try FileManager.default.createDirectory(at: a.appendingPathComponent("Folder"), withIntermediateDirectories: true)
        let apps = AppShortcuts.installedApps(in: [a, b, a.appendingPathComponent("missing")])
        #expect(apps.map(\.name) == ["alpha", "Zebra"])
    }

    @Test func suggestionsPutRunningAppsFirstWithoutRepeats() {
        func ref(_ id: String) -> AppRef { AppRef(bundleID: id, path: "/Applications/\(id).app", name: id) }
        let list = AppShortcuts.suggestions(
            running: [ref("mail"), ref("safari")],
            installed: [ref("calendar"), ref("mail"), ref("notes"), ref("safari")],
            excluding: [ref("notes")]
        )
        #expect(list.map(\.name) == ["mail", "safari", "calendar"])
    }
}

@Suite("Gallery arrows")
struct GalleryPagerTests {
    /// Cards 150pt wide, 8pt apart, scrolled left by `offset`.
    private func strip(_ count: Int, width: CGFloat = 150, offset: CGFloat = 0) -> [GalleryPager.Card<Int>] {
        (0..<count).map { index in
            let x = CGFloat(index) * (width + 8) - offset
            return GalleryPager.Card(id: index, span: x...(x + width))
        }
    }

    @Test("At the start: no back arrow; forward brings in the first card cut off")
    func start() {
        let cards = strip(8)
        #expect(GalleryPager.back(cards, width: 600) == nil)
        #expect(GalleryPager.forward(cards, width: 600) == 3)
    }

    @Test("At the end: no forward arrow; back brings in the last card cut off on the left")
    func end() {
        let total = CGFloat(8) * 158 - 8
        let cards = strip(8, offset: total - 600)
        #expect(GalleryPager.forward(cards, width: 600) == nil)
        #expect(GalleryPager.back(cards, width: 600) == 4)
    }

    @Test("Everything fits: no arrows; unmeasured: no arrows")
    func fits() {
        #expect(GalleryPager.forward(strip(3), width: 600) == nil)
        #expect(GalleryPager.back(strip(3), width: 600) == nil)
        #expect(GalleryPager.forward(strip(8), width: 0) == nil)
    }

    @Test("A card wider than the strip at the leading edge: forward moves past it")
    func wideCard() {
        let cards = [
            GalleryPager.Card(id: 0, span: 0...700),
            GalleryPager.Card(id: 1, span: 708...858),
        ]
        #expect(GalleryPager.forward(cards, width: 600) == 1)
    }

    @Test("Paging forward until the end reaches every card")
    func reachesEveryCard() {
        let width: CGFloat = 600, step: CGFloat = 158
        var offset: CGFloat = 0
        let total = CGFloat(10) * step - 8
        var seen = Set<Int>()
        for _ in 0..<20 {
            let cards = strip(10, offset: offset)
            cards.filter { $0.span.lowerBound >= -2 && $0.span.upperBound <= width + 2 }.forEach { seen.insert($0.id) }
            guard let next = GalleryPager.forward(cards, width: width) else { break }
            // Scroll so `next` sits at the leading edge, clamped at the end.
            offset = min(CGFloat(next) * step, total - width)
        }
        #expect(seen == Set(0..<10))
    }
}
