import Foundation
import Testing
@testable import Mochi

@Suite("Customize model")
@MainActor
final class CustomizeModelTests {
    let scratch = ScratchDefaults()
    let store: LayoutStore
    let model: CustomizeModel

    init() {
        PageLayout.separateFeatures.save(to: scratch.defaults)
        store = LayoutStore(defaults: scratch.defaults)
        model = CustomizeModel(store: store)
    }

    isolated deinit { scratch.tearDown() }

    private func page(named name: String) -> Page {
        store.layout.pages.first { $0.name == name }!
    }

    private func widgets(on id: Page.ID?) -> [WidgetItem] {
        store.layout.pages.first { $0.id == id }?.widgets ?? []
    }

    /// A minimal `.app` bundle in `dir` (never launched).
    private func makeApp(_ name: String, id: String, in dir: URL) throws -> URL {
        let app = dir.appendingPathComponent("\(name).app", isDirectory: true)
        let contents = app.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let plist: [String: Any] = ["CFBundleIdentifier": id, "CFBundleName": name]
        try (plist as NSDictionary).write(to: contents.appendingPathComponent("Info.plist"))
        return app
    }

    @Test func opensOnFirstWidgetPageWithRoom() throws {
        try store.update { _ = try $0.addPage(name: "Later", symbol: "star.fill", widgets: []) }
        try store.update { _ = try $0.addPage(name: "Extra", symbol: "star.fill", widgets: []) }
        let reopened = CustomizeModel(store: store)
        #expect(reopened.page?.name == "Later")
    }

    @Test func opensOnFirstPageWhenNoneHasRoom() {
        // The standard Home is full and the rest hold one Full widget each.
        #expect(model.page?.name == "Home")
    }

    @Test func opensOnTheGivenPageAndWidget() throws {
        let clipboard = page(named: "Clipboard")
        #expect(CustomizeModel(store: store, page: clipboard.id).page?.name == "Clipboard")
        // An unknown page falls back to the usual choice.
        #expect(CustomizeModel(store: store, page: UUID()).page?.name == "Home")
        let timer = page(named: "Timer").widgets[0]
        let session = CustomizeModel(store: store, page: clipboard.id, widget: timer.id)
        #expect(session.page?.name == "Timer")
        #expect(session.widget?.id == timer.id)
    }

    @Test func dropAddsWidget() {
        model.addWidgetPage()
        let added = store.layout.pages.last!
        #expect(added.name == "Page 5")
        #expect(added.symbol == "square.grid.2x2.fill")
        #expect(model.selectedPage == added.id)

        model.drop(kind: .clock, at: GridPosition(column: 0, row: 0))
        let items = widgets(on: added.id)
        #expect(items.count == 1)
        #expect(items.first?.kind == .clock)
        #expect(items.first?.size == .large)
        #expect(items.first?.position == GridPosition(column: 0, row: 0))
        #expect(model.message == nil)
    }

    @Test func dropOnFullPageShowsMessage() throws {
        model.selectedPage = page(named: "Home").id
        // Nothing here can shrink, so there is no room to make.
        try store.update { layout in layout.pages[0].widgets = packedSmallWidgets() }
        let before = store.layout
        model.drop(kind: .battery, at: GridPosition(column: 0, row: 0))
        #expect(model.message == LayoutError.pageFull.message)
        #expect(store.layout == before)

        // The caption clears on the next action.
        model.rename(page(named: "Home").id, to: "Main")
        #expect(model.message == nil)
    }

    @Test func removingShelfShowsNote() {
        #expect(model.note == nil)
        model.removePage(page(named: "Shelf").id)
        #expect(model.note == "You can still drag files to the notch. The Shelf will appear while it holds files.")
        #expect(!store.layout.contains(.shelf))

        // Bringing the Shelf back clears the note.
        model.addWidgetPage()
        model.add(kind: .shelf)
        #expect(store.layout.contains(.shelf))
        #expect(model.note == nil)
    }

    @Test func removingTheShelfWidgetShowsNote() throws {
        let shelf = try #require(page(named: "Shelf").widgets.first)
        model.remove(widget: shelf.id)
        #expect(model.note == CustomizeModel.shelfRemovedNote)
        #expect(!store.layout.contains(.shelf))
    }

    @Test func singletonsSayWhereTheyAre() {
        #expect(model.placedPage(of: .shelf)?.name == "Shelf")
        #expect(model.placedPage(of: .clipboard)?.name == "Clipboard")
        #expect(model.placedPage(of: .timer) == nil)
        model.addWidgetPage()
        #expect(!model.canAdd(.shelf, size: .large))
        #expect(model.canAdd(.timer, size: .full))
        model.add(kind: .clipboard, size: .large)
        #expect(model.message == LayoutError.onlyOne(.clipboard).message)
    }

    @Test func galleryOffersAskAI() {
        #expect(model.galleryKinds.contains(.askAI))
        #expect(model.galleryKinds == WidgetKind.allCases.filter(\.isAvailable))
    }

    /// Fills every free cell of the previewed page with a Battery, so no
    /// widget on it can grow.
    private func fillPage() {
        while let items = model.page?.widgets, WidgetGrid.firstFree(.small, among: items) != nil {
            let keep = model.selectedWidget
            model.add(kind: .battery)
            model.select(widget: keep)
        }
    }

    /// The reported dead end: a Small App Shortcuts widget holds one app, and
    /// with one stored nothing more could be added. It now grows to hold them.
    @Test func addAppsGrowsAFullWidget() throws {
        let dir = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(dir) }
        model.addWidgetPage()
        model.drop(kind: .appShortcuts, at: GridPosition(column: 0, row: 0))
        let widget = try #require(widgets(on: model.selectedPage).first)
        model.resize(widget: widget.id, to: .small)
        #expect(widgets(on: model.selectedPage).first?.size == .small)

        let a = try makeApp("Alpha", id: "test.alpha", in: dir)
        let b = try makeApp("Beta", id: "test.beta", in: dir)
        model.addApps([a], to: widget.id)
        #expect(widgets(on: model.selectedPage).first?.size == .small)
        #expect(widgets(on: model.selectedPage).first?.apps.map(\.bundleID) == ["test.alpha"])
        #expect(model.canAddApps(to: widget.id))

        // One more than Small holds: the widget becomes Wide (4 apps).
        model.addApps([b], to: widget.id)
        #expect(widgets(on: model.selectedPage).first?.size == .wide)
        #expect(widgets(on: model.selectedPage).first?.apps.map(\.bundleID) == ["test.alpha", "test.beta"])
        #expect(model.message == nil)

        model.removeApp(at: 0, from: widget.id)
        #expect(widgets(on: model.selectedPage).first?.apps.map(\.bundleID) == ["test.beta"])
    }

    /// The smallest size that shows them all is chosen, not the largest.
    @Test func addAppsGrowsToTheSmallestSizeThatHoldsThem() throws {
        let dir = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(dir) }
        model.addWidgetPage()
        model.drop(kind: .appShortcuts, at: GridPosition(column: 3, row: 1))
        let widget = try #require(widgets(on: model.selectedPage).first)
        model.resize(widget: widget.id, to: .small)
        let urls = try (0..<5).map { try makeApp("App\($0)", id: "test.app\($0)", in: dir) }

        model.addApps(Array(urls.prefix(3)), to: widget.id)
        #expect(widgets(on: model.selectedPage).first?.size == .wide)
        model.addApps(Array(urls.suffix(2)), to: widget.id)
        let grown = try #require(widgets(on: model.selectedPage).first)
        #expect(grown.size == .large)
        #expect(grown.apps.count == 5)
        #expect(model.message == nil)
    }

    /// With no room to grow, a full widget refuses apps and says why.
    @Test func addAppsRefusedWhenTheWidgetCannotGrow() throws {
        let dir = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(dir) }
        model.addWidgetPage()
        model.drop(kind: .appShortcuts, at: GridPosition(column: 0, row: 0))
        let widget = try #require(widgets(on: model.selectedPage).first)
        model.resize(widget: widget.id, to: .small)
        fillPage()
        let a = try makeApp("Alpha", id: "test.alpha", in: dir)
        let b = try makeApp("Beta", id: "test.beta", in: dir)

        model.addApps([a], to: widget.id)
        #expect(!model.canAddApps(to: widget.id))
        model.addApps([b], to: widget.id)
        let item = try #require(widgets(on: model.selectedPage).first { $0.id == widget.id })
        #expect(item.size == .small)
        #expect(item.apps.map(\.bundleID) == ["test.alpha"])
        #expect(model.message == CustomizeModel.appLimitMessage(1, largest: false))

        // Asking again (the Add App… button) repeats the reason.
        model.select(widget: widget.id)
        #expect(model.message == nil)
        model.explainAppLimit(for: widget.id)
        #expect(model.message == CustomizeModel.appLimitMessage(1, largest: false))
    }

    /// More apps than the biggest size with room holds: it grows as far as
    /// it can, keeps what fits and says so.
    @Test func addAppsKeepsWhatFitsAtTheLargestSize() throws {
        let dir = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(dir) }
        model.addWidgetPage()
        model.drop(kind: .appShortcuts, at: GridPosition(column: 0, row: 0))
        let widget = try #require(widgets(on: model.selectedPage).first)
        model.resize(widget: widget.id, to: .small)
        let urls = try (0..<20).map { try makeApp("App\($0)", id: "test.app\($0)", in: dir) }
        model.addApps(urls, to: widget.id)
        let item = try #require(widgets(on: model.selectedPage).first)
        #expect(item.size == .full)
        #expect(item.apps.count == 16)
        #expect(model.message == CustomizeModel.appLimitMessage(16, largest: true))
        #expect(!model.canAddApps(to: widget.id))
    }

    /// Past Large's eight, it grows to Extra Large (twelve), then Full.
    @Test func addAppsGrowsPastLarge() throws {
        let dir = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(dir) }
        model.addWidgetPage()
        model.add(kind: .appShortcuts, size: .large)
        let widget = try #require(widgets(on: model.selectedPage).first)
        let urls = try (0..<13).map { try makeApp("App\($0)", id: "test.app\($0)", in: dir) }
        model.addApps(Array(urls.prefix(9)), to: widget.id)
        #expect(widgets(on: model.selectedPage).first?.size == .extraLarge)
        model.addApps(Array(urls.suffix(4)), to: widget.id)
        #expect(widgets(on: model.selectedPage).first?.size == .full)
        #expect(widgets(on: model.selectedPage).first?.apps.count == 13)
        #expect(model.message == nil)
    }

    @Test func appLimitMessagesNameTheReason() {
        #expect(CustomizeModel.appLimitMessage(8, largest: true) == "An App Shortcuts widget holds up to 8 apps.")
        #expect(CustomizeModel.appLimitMessage(1, largest: false)
            == "It holds 1 app at this size and there's no room to make it bigger. Move or remove a widget beside it.")
        #expect(CustomizeModel.appLimitMessage(4, largest: false).contains("4 apps"))
    }

    // MARK: Resize

    /// The reported page: the small clock in the last column becomes Wide.
    @Test func resizeFindsRoomBesideTheEdge() throws {
        model.addWidgetPage()
        model.place(kind: .clock, size: .small, at: GridPosition(column: 3, row: 1))
        let clock = try #require(widgets(on: model.selectedPage).first)
        #expect(clock.position == GridPosition(column: 3, row: 1))
        #expect(model.canResize(widget: clock.id, to: .wide))

        model.resize(widget: clock.id, to: .wide)
        let item = try #require(widgets(on: model.selectedPage).first)
        #expect(item.size == .wide)
        #expect(item.position == GridPosition(column: 2, row: 1))
        #expect(model.message == nil)
    }

    @Test func resizeWithNoRoomSaysSo() throws {
        model.addWidgetPage()
        model.drop(kind: .clock, at: GridPosition(column: 0, row: 0))
        let clock = try #require(widgets(on: model.selectedPage).first)
        model.resize(widget: clock.id, to: .small)
        fillPage()
        #expect(!model.canResize(widget: clock.id, to: .wide))
        #expect(model.canResize(widget: clock.id, to: .small))
        model.resize(widget: clock.id, to: .wide)
        #expect(widgets(on: model.selectedPage).first { $0.id == clock.id }?.size == .small)
        #expect(model.message == LayoutError.noRoomForSize.message)
        // Selecting something is a new action: the stale reason goes away.
        model.select(widget: clock.id)
        #expect(model.message == nil)
        #expect(model.selectedWidget == clock.id)
    }

    @Test func addAppsIgnoresNonAppsAndDuplicates() throws {
        let dir = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(dir) }
        model.addWidgetPage()
        model.drop(kind: .appShortcuts, at: GridPosition(column: 0, row: 0))
        let widget = try #require(widgets(on: model.selectedPage).first)
        #expect(widget.size == .full)

        let a = try makeApp("Alpha", id: "test.alpha", in: dir)
        let folder = dir.appendingPathComponent("Plain", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        model.addApps([a, folder, a], to: widget.id)
        #expect(widgets(on: model.selectedPage).first?.apps.map(\.bundleID) == ["test.alpha"])
    }

    @Test func editsPersist() {
        model.rename(page(named: "Home").id, to: "Main")
        #expect(LayoutStore(defaults: scratch.defaults).layout.pages[0].name == "Main")
    }

    @Test func blankRenameIsIgnored() {
        model.rename(page(named: "Home").id, to: "   ")
        #expect(store.layout.pages[0].name == "Home")
    }

    @Test func setSymbolChangesPage() {
        model.setSymbol(page(named: "Home").id, "star.fill")
        #expect(store.layout.pages[0].symbol == "star.fill")
    }

    @Test func moveResizeAndRemoveWidget() throws {
        model.addWidgetPage()
        model.add(kind: .clock, size: .wide)
        let clock = try #require(widgets(on: model.selectedPage).first)
        model.selectedWidget = clock.id

        model.move(widget: clock.id, to: GridPosition(column: 2, row: 1))
        #expect(widgets(on: model.selectedPage).first?.position == GridPosition(column: 2, row: 1))

        model.resize(widget: clock.id, to: .small)
        #expect(widgets(on: model.selectedPage).first?.size == .small)

        // In the last column it can't grow to the right, so it grows left
        // (this used to be refused with the full-page message).
        model.move(widget: clock.id, to: GridPosition(column: 3, row: 1))
        model.resize(widget: clock.id, to: .wide)
        #expect(model.message == nil)
        #expect(widgets(on: model.selectedPage).first?.size == .wide)
        #expect(widgets(on: model.selectedPage).first?.position == GridPosition(column: 2, row: 1))

        model.remove(widget: clock.id)
        #expect(widgets(on: model.selectedPage).isEmpty)
        #expect(model.selectedWidget == nil)
    }

    @Test func placeAtAChosenSizeAndSpot() throws {
        model.addWidgetPage()
        model.place(kind: .timer, size: .wide, at: GridPosition(column: 1, row: 1))
        let timer = try #require(widgets(on: model.selectedPage).first)
        #expect(timer.size == .wide)
        #expect(timer.position == GridPosition(column: 1, row: 1))
        #expect(model.selectedWidget == timer.id)
        // On top of it: refused with the "spot taken" reason, nothing added.
        model.place(kind: .clock, size: .small, at: GridPosition(column: 2, row: 1))
        #expect(model.message == LayoutError.doesNotFit.message)
        #expect(widgets(on: model.selectedPage).count == 1)
        // A click on a miniature adds that size wherever it fits.
        model.add(kind: .timer, size: .full)
        #expect(model.message == LayoutError.pageFull.message)
        model.add(kind: .timer, size: .small)
        #expect(widgets(on: model.selectedPage).last?.size == .small)
    }

    @Test func movingOntoAWidgetSwapsThem() throws {
        model.addWidgetPage()
        model.place(kind: .clock, size: .small, at: GridPosition(column: 0, row: 0))
        model.place(kind: .battery, size: .small, at: GridPosition(column: 3, row: 1))
        let items = widgets(on: model.selectedPage)
        let clock = try #require(items.first { $0.kind == .clock })
        let battery = try #require(items.first { $0.kind == .battery })
        model.move(widget: clock.id, to: GridPosition(column: 3, row: 1))
        #expect(model.message == nil)
        let after = widgets(on: model.selectedPage)
        #expect(after.first { $0.id == clock.id }?.position == GridPosition(column: 3, row: 1))
        #expect(after.first { $0.id == battery.id }?.position == GridPosition(column: 0, row: 0))
    }

    @Test func movingToAnotherPageFollowsTheWidget() throws {
        model.addWidgetPage()
        let first = try #require(model.selectedPage)
        model.place(kind: .nowPlaying, size: .extraLarge, at: .origin)
        let np = try #require(model.selectedWidget)
        model.addWidgetPage()
        let second = try #require(model.selectedPage)
        model.place(kind: .clock, size: .wide, at: .origin)
        model.selectPage(first)
        // The second page has room for Large only: it shrinks to fit.
        model.move(widget: np, toPage: second)
        #expect(model.selectedPage == second)
        #expect(model.selectedWidget == np)
        let moved = try #require(widgets(on: second).first { $0.id == np })
        #expect(moved.size == .large)
        #expect(widgets(on: first).isEmpty)
    }

    @Test func gripResizeKeepsTheOrigin() throws {
        model.addWidgetPage()
        model.place(kind: .appShortcuts, size: .small, at: GridPosition(column: 1, row: 0))
        let apps = try #require(model.selectedWidget)
        model.resize(widget: apps, to: .large, at: GridPosition(column: 1, row: 0))
        #expect(widgets(on: model.selectedPage).first?.size == .large)
        #expect(widgets(on: model.selectedPage).first?.position == GridPosition(column: 1, row: 0))
        model.place(kind: .battery, size: .small, at: GridPosition(column: 3, row: 0))
        model.resize(widget: apps, to: .wide, at: GridPosition(column: 3, row: 0))
        #expect(model.message == LayoutError.noRoomForSize.message)
    }

    @Test func newPagesGetUnusedNames() {
        model.rename(page(named: "Timer").id, to: "Page 5")
        model.addWidgetPage()
        #expect(store.layout.pages.last?.name == "Page 6")
    }

    @Test func shiftPageMovesOnePlace() {
        let timer = page(named: "Timer").id
        model.shiftPage(timer, by: -1)
        #expect(store.layout.pages.map(\.name) == ["Home", "Shelf", "Timer", "Clipboard"])
        model.shiftPage(store.layout.pages[0].id, by: -1)          // already first
        #expect(store.layout.pages.map(\.name) == ["Home", "Shelf", "Timer", "Clipboard"])
    }

    @Test func suggestedAppsAreAddedByReference() throws {
        model.addWidgetPage()
        model.place(kind: .appShortcuts, size: .small, at: .origin)
        let id = try #require(model.selectedWidget)
        let safari = AppRef(bundleID: "com.apple.Safari", path: "/Applications/Safari.app", name: "Safari")
        let notes = AppRef(bundleID: "com.apple.Notes", path: "/System/Applications/Notes.app", name: "Notes")
        #expect(model.addApps(refs: [safari], to: id))
        #expect(model.holds(safari, in: id))
        #expect(!model.addApps(refs: [safari], to: id))          // already there
        #expect(model.addApps(refs: [notes], to: id))
        // A Small widget holds one: adding the second grew it.
        #expect(widgets(on: model.selectedPage).first?.size == .wide)
    }

    @Test func galleryDropClampsOntoTheGrid() throws {
        model.addWidgetPage()
        // Bottom-left cell: its largest size, Full, is 2 rows tall, so it starts on row 0.
        model.drop(kind: .nowPlaying, at: GridPosition(column: 0, row: 1))
        let item = try #require(widgets(on: model.selectedPage).first)
        #expect(item.position == GridPosition(column: 0, row: 0))
        #expect(item.size == .full)
        #expect(model.message == nil)
    }

    @Test func galleryDropOnTheRightColumnClamps() throws {
        model.addWidgetPage()
        model.drop(kind: .clock, at: GridPosition(column: 3, row: 1))
        let item = try #require(widgets(on: model.selectedPage).first)
        #expect(item.size == .large)
        #expect(item.position == GridPosition(column: 2, row: 0))
    }

    @Test func galleryDropFallsBackToAFreeSpot() throws {
        model.addWidgetPage()
        model.drop(kind: .clock, at: GridPosition(column: 0, row: 0))   // wide, (0,0)-(1,0)
        // Over the clock: nothing fits there, so it goes where it fits.
        model.drop(kind: .battery, at: GridPosition(column: 0, row: 0))
        let battery = try #require(widgets(on: model.selectedPage).first { $0.kind == .battery })
        #expect(battery.position == GridPosition(column: 2, row: 0))
        #expect(model.message == nil)
    }

    @Test func fullWidgetRefusesAppsButKeepsHiddenOnes() throws {
        let dir = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(dir) }
        model.addWidgetPage()
        model.drop(kind: .appShortcuts, at: GridPosition(column: 0, row: 0))
        let widget = try #require(widgets(on: model.selectedPage).first)
        let urls = try (0..<3).map { try makeApp("App\($0)", id: "test.app\($0)", in: dir) }
        model.addApps(urls, to: widget.id)
        #expect(widgets(on: model.selectedPage).first?.apps.count == 3)

        // Shrunk to Small with the rest of the page taken: it can't grow back.
        model.resize(widget: widget.id, to: .small)
        fillPage()
        let extra = try makeApp("Extra", id: "test.extra", in: dir)
        model.addApps([extra], to: widget.id)
        #expect(model.message == CustomizeModel.appLimitMessage(1, largest: false))
        func stored() -> [String?] {
            widgets(on: model.selectedPage).first { $0.id == widget.id }?.apps.map(\.bundleID) ?? []
        }
        #expect(stored() == ["test.app0", "test.app1", "test.app2"])

        // Removing the visible app keeps the hidden ones.
        model.removeApp(at: 0, from: widget.id)
        #expect(stored() == ["test.app1", "test.app2"])
    }

    /// A shrunk widget with hidden apps grows back to show them and the new one.
    @Test func addingToAShrunkWidgetRevealsItsHiddenApps() throws {
        let dir = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(dir) }
        model.addWidgetPage()
        model.drop(kind: .appShortcuts, at: GridPosition(column: 0, row: 0))
        let widget = try #require(widgets(on: model.selectedPage).first)
        let urls = try (0..<3).map { try makeApp("App\($0)", id: "test.app\($0)", in: dir) }
        model.addApps(urls, to: widget.id)
        model.resize(widget: widget.id, to: .small)

        let extra = try makeApp("Extra", id: "test.extra", in: dir)
        model.addApps([extra], to: widget.id)
        let item = try #require(widgets(on: model.selectedPage).first)
        #expect(item.size == .wide)
        #expect(item.apps.map(\.bundleID) == ["test.app0", "test.app1", "test.app2", "test.extra"])
        #expect(model.message == nil)
    }

    @Test func galleryClickAddsWhereItFits() {
        model.addWidgetPage()
        model.add(kind: .nowPlaying)
        #expect(widgets(on: model.selectedPage).map(\.size) == [.full])
        // Full, but Now Playing can shrink to Extra Large to make room.
        model.add(kind: .clock)
        let items = widgets(on: model.selectedPage)
        #expect(items.map(\.kind) == [.nowPlaying, .clock])
        #expect(items.map(\.size) == [.extraLarge, .small])
        #expect(model.madeRoomNote == "Made Now Playing smaller to fit Clock.")
        #expect(model.selectedWidget == items.last?.id)
        // The cell under the Clock is free: no shrinking.
        model.add(kind: .glance)
        #expect(model.message == nil)
        #expect(model.madeRoomNote == nil)
        #expect(widgets(on: model.selectedPage).map(\.kind) == [.nowPlaying, .clock, .glance])
        #expect(widgets(on: model.selectedPage).last?.position == GridPosition(column: 3, row: 1))
    }

    @Test func removingSelectedPageSelectsFirst() {
        let timer = page(named: "Timer")
        model.selectedPage = timer.id
        model.removePage(timer.id)
        #expect(model.selectedPage == store.layout.pages[0].id)
        #expect(model.page?.name == "Home")
    }

    @Test func removingLastPageShowsMessage() {
        for name in ["Shelf", "Clipboard", "Timer"] { model.removePage(page(named: name).id) }
        model.removePage(page(named: "Home").id)
        #expect(model.message == LayoutError.lastPage.message)
        #expect(store.layout.pages.count == 1)
    }

    @Test func movePagesReorders() {
        model.movePages(fromOffsets: IndexSet(integer: 3), toOffset: 0)
        #expect(store.layout.pages.map(\.name) == ["Timer", "Home", "Shelf", "Clipboard"])
    }

    @Test func addPageMenuFollowsTheCap() {
        // Standard has a Shelf: 6 pages fit.
        #expect(model.canAddPage)
        model.addWidgetPage()
        model.addWidgetPage()
        #expect(store.layout.pages.count == 6)
        #expect(!model.canAddPage)

        // Without a Shelf widget only 5 fit (the temporary Shelf makes 6),
        // but the Shelf itself may come back on a page with room.
        model.removePage(page(named: "Shelf").id)
        #expect(store.layout.pages.count == 5)
        #expect(!model.canAddPage)
        model.selectPage(store.layout.pages[4].id)
        #expect(model.canAdd(.shelf, size: .full))
        model.addWidgetPage()
        #expect(model.message == LayoutError.tooManyPages.message)
        #expect(store.layout.pages.count == 5)
    }

    @Test func nudgingMovesAndSwapsWidgets() throws {
        model.addWidgetPage()
        model.add(kind: .clock, size: .small)
        model.add(kind: .weather, size: .small)
        let clock = try #require(model.page?.widgets.first { $0.kind == .clock })
        let weather = try #require(model.page?.widgets.first { $0.kind == .weather })
        #expect(clock.position == GridPosition(column: 0, row: 0))
        #expect(weather.position == GridPosition(column: 1, row: 0))

        model.nudge(widget: clock.id, .right)
        #expect(model.message == nil)
        #expect(store.layout.widget(clock.id)?.position == GridPosition(column: 1, row: 0))
        #expect(store.layout.widget(weather.id)?.position == GridPosition(column: 0, row: 0))

        model.nudge(widget: clock.id, .up)
        #expect(model.message == WidgetNudge.up.edgeMessage)
        #expect(store.layout.widget(clock.id)?.position == GridPosition(column: 1, row: 0))
    }

    @Test func accessibilityResizeCyclesThroughSupportedSizes() throws {
        model.addWidgetPage()
        model.add(kind: .clock, size: .small)
        let clock = try #require(model.page?.widgets.first)

        model.cycleSize(widget: clock.id)
        #expect(store.layout.widget(clock.id)?.size == .wide)
        model.cycleSize(widget: clock.id)
        #expect(store.layout.widget(clock.id)?.size == .tall)
        model.cycleSize(widget: clock.id)
        #expect(store.layout.widget(clock.id)?.size == .large)
        model.cycleSize(widget: clock.id)
        #expect(store.layout.widget(clock.id)?.size == .small)
    }

    @Test func accessibilityActionsMoveWidgetsBetweenPages() throws {
        let pageScratch = ScratchDefaults()
        defer { pageScratch.tearDown() }
        let clockID = UUID()
        let timerID = UUID()
        let layout = PageLayout(pages: [
            Page(name: "One", symbol: "star", widgets: [
                WidgetItem(id: clockID, kind: .clock, size: .small, position: .origin),
            ]),
            Page(name: "Two", symbol: "star", widgets: [
                WidgetItem(id: timerID, kind: .timer, size: .small, position: .origin),
            ]),
        ])
        pageScratch.defaults.set(try JSONEncoder().encode(layout), forKey: LayoutStore.key)
        let pageStore = LayoutStore(defaults: pageScratch.defaults)
        let editor = CustomizeModel(store: pageStore, page: pageStore.layout.pages[0].id, widget: clockID)

        editor.moveToAdjacentPage(widget: clockID, by: 1)
        #expect(pageStore.layout.page(of: clockID)?.name == "Two")
        #expect(editor.selectedPage == pageStore.layout.pages[1].id)

        editor.moveToAdjacentPage(widget: clockID, by: -1)
        #expect(pageStore.layout.page(of: clockID)?.name == "One")
        #expect(editor.selectedPage == pageStore.layout.pages[0].id)

        editor.say(nil)
        editor.moveToAdjacentPage(widget: clockID, by: -1)
        #expect(editor.message == "It's already on the first page.")
    }
}
