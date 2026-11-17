import Foundation
import Testing
@testable import Notch

@Suite("Customize model")
@MainActor
final class CustomizeModelTests {
    let scratch = ScratchDefaults()
    let store: LayoutStore
    let model: CustomizeModel

    init() {
        store = LayoutStore(defaults: scratch.defaults)
        model = CustomizeModel(store: store)
    }

    isolated deinit { scratch.tearDown() }

    private func page(named name: String) -> Page {
        store.layout.pages.first { $0.name == name }!
    }

    private func widgets(on id: Page.ID?) -> [WidgetItem] {
        guard let page = store.layout.pages.first(where: { $0.id == id }),
              case .widgets(let items) = page.content else { return [] }
        return items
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
        try store.update { _ = try $0.addPage(name: "Later", symbol: "star.fill", content: .widgets([])) }
        try store.update { _ = try $0.addPage(name: "Extra", symbol: "star.fill", content: .widgets([])) }
        let reopened = CustomizeModel(store: store)
        #expect(reopened.page?.name == "Later")
    }

    @Test func opensOnFirstPageWhenNoneHasRoom() {
        // The standard Home is full and the rest are feature pages.
        #expect(model.page?.name == "Home")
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
        #expect(items.first?.size == .wide)
        #expect(items.first?.position == GridPosition(column: 0, row: 0))
        #expect(model.message == nil)
    }

    @Test func dropOnFullPageShowsMessage() {
        model.selectedPage = page(named: "Home").id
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
        #expect(!store.layout.pages.contains { $0.content == .feature(.shelf) })

        // Bringing the Shelf back clears the note.
        model.addFeaturePage(.shelf)
        #expect(model.note == nil)
    }

    @Test func addableFeaturesTracksPages() {
        #expect(model.addableFeatures == [])
        model.removePage(page(named: "Timer").id)
        #expect(model.addableFeatures == [.timer])
    }

    @Test func galleryHidesAskAI() {
        #expect(!model.galleryKinds.contains(.askAI))
        #expect(model.galleryKinds == WidgetKind.allCases.filter(\.isAvailable))
    }

    @Test func addAppsRespectsLimit() throws {
        let dir = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(dir) }
        model.addWidgetPage()
        model.drop(kind: .appShortcuts, at: GridPosition(column: 0, row: 0))
        let widget = try #require(widgets(on: model.selectedPage).first)
        model.resize(widget: widget.id, to: .small)
        #expect(widgets(on: model.selectedPage).first?.size == .small)

        let a = try makeApp("Alpha", id: "test.alpha", in: dir)
        let b = try makeApp("Beta", id: "test.beta", in: dir)
        model.addApps([a, b], to: widget.id)
        let apps = widgets(on: model.selectedPage).first?.apps ?? []
        #expect(apps.count == 1)
        #expect(apps.first?.bundleID == "test.alpha")

        model.removeApp(at: 0, from: widget.id)
        #expect(widgets(on: model.selectedPage).first?.apps == [])
    }

    @Test func addAppsIgnoresNonAppsAndDuplicates() throws {
        let dir = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(dir) }
        model.addWidgetPage()
        model.drop(kind: .appShortcuts, at: GridPosition(column: 0, row: 0))
        let widget = try #require(widgets(on: model.selectedPage).first)
        #expect(widget.size == .large)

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
        model.drop(kind: .clock, at: GridPosition(column: 0, row: 0))
        let clock = try #require(widgets(on: model.selectedPage).first)
        model.selectedWidget = clock.id

        model.move(widget: clock.id, to: GridPosition(column: 2, row: 1))
        #expect(widgets(on: model.selectedPage).first?.position == GridPosition(column: 2, row: 1))

        model.resize(widget: clock.id, to: .small)
        #expect(widgets(on: model.selectedPage).first?.size == .small)

        // Growing off the grid is rejected with the full-page message.
        model.move(widget: clock.id, to: GridPosition(column: 3, row: 1))
        let before = store.layout
        model.resize(widget: clock.id, to: .wide)
        #expect(model.message == LayoutError.pageFull.message)
        #expect(store.layout == before)

        model.remove(widget: clock.id)
        #expect(widgets(on: model.selectedPage).isEmpty)
        #expect(model.selectedWidget == nil)
    }

    @Test func dropPayloads() throws {
        model.addWidgetPage()
        #expect(model.handleDrop("clock", at: GridPosition(column: 1, row: 0)))
        let clock = try #require(widgets(on: model.selectedPage).first)
        #expect(clock.position == GridPosition(column: 1, row: 0))

        // A move payload; the cell is clamped so the widget stays on the grid.
        #expect(model.handleDrop("move:\(clock.id.uuidString)", at: GridPosition(column: 3, row: 1)))
        #expect(widgets(on: model.selectedPage).first?.position == GridPosition(column: 2, row: 1))

        #expect(!model.handleDrop("bogus", at: GridPosition(column: 0, row: 0)))
        #expect(!model.handleDrop("askAI", at: GridPosition(column: 0, row: 0)))
        #expect(!model.handleDrop("move:not-a-uuid", at: GridPosition(column: 0, row: 0)))
    }

    @Test func galleryDropClampsOntoTheGrid() throws {
        model.addWidgetPage()
        // Bottom-left cell: Now Playing is 2 rows tall, so it starts on row 0.
        model.drop(kind: .nowPlaying, at: GridPosition(column: 0, row: 1))
        let item = try #require(widgets(on: model.selectedPage).first)
        #expect(item.position == GridPosition(column: 0, row: 0))
        #expect(item.size == .extraLarge)
        #expect(model.message == nil)
    }

    @Test func galleryDropOnTheRightColumnClamps() throws {
        model.addWidgetPage()
        model.drop(kind: .clock, at: GridPosition(column: 3, row: 1))
        let item = try #require(widgets(on: model.selectedPage).first)
        #expect(item.size == .wide)
        #expect(item.position == GridPosition(column: 2, row: 1))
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

    @Test func moveKeepsTheGrabbedCellUnderThePointer() throws {
        model.addWidgetPage()
        model.drop(kind: .clock, at: GridPosition(column: 0, row: 0))
        let clock = try #require(widgets(on: model.selectedPage).first)
        #expect(clock.size == .wide)
        // Grabbed by its right half (cell 1), dropped on column 2: origin 1.
        model.hover(widget: clock.id, offset: GridPosition(column: 1, row: 0))
        #expect(model.handleDrop("move:\(clock.id.uuidString)", at: GridPosition(column: 2, row: 0)))
        #expect(widgets(on: model.selectedPage).first?.position == GridPosition(column: 1, row: 0))
        // Grabbed by its left half: origin is the drop cell.
        model.hover(widget: clock.id, offset: GridPosition(column: 0, row: 0))
        #expect(model.handleDrop("move:\(clock.id.uuidString)", at: GridPosition(column: 2, row: 1)))
        #expect(widgets(on: model.selectedPage).first?.position == GridPosition(column: 2, row: 1))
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

        model.resize(widget: widget.id, to: .small)
        let extra = try makeApp("Extra", id: "test.extra", in: dir)
        model.addApps([extra], to: widget.id)
        #expect(model.message == CustomizeModel.appLimitMessage(1))
        #expect(widgets(on: model.selectedPage).first?.apps.map(\.bundleID) == ["test.app0", "test.app1", "test.app2"])

        // Removing the visible app keeps the hidden ones.
        model.removeApp(at: 0, from: widget.id)
        #expect(widgets(on: model.selectedPage).first?.apps.map(\.bundleID) == ["test.app1", "test.app2"])
    }

    @Test func galleryClickAddsWhereItFits() {
        model.addWidgetPage()
        model.add(kind: .nowPlaying)
        model.add(kind: .clock)
        let items = widgets(on: model.selectedPage)
        #expect(items.map(\.kind) == [.nowPlaying, .clock])
        #expect(items.map(\.size) == [.extraLarge, .small])
        #expect(model.selectedWidget == items.last?.id)
        model.add(kind: .glance)
        #expect(model.message == LayoutError.pageFull.message)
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
        #expect(model.canAddWidgetPage)
        model.addWidgetPage()
        model.addWidgetPage()
        #expect(store.layout.pages.count == 6)
        #expect(!model.canAddWidgetPage)

        // Without a Shelf page only 5 fit (the temporary Shelf makes 6),
        // but the Shelf itself may come back.
        model.removePage(page(named: "Shelf").id)
        #expect(store.layout.pages.count == 5)
        #expect(!model.canAddWidgetPage)
        #expect(model.canAdd(.shelf))
        model.addWidgetPage()
        #expect(model.message == LayoutError.tooManyPages.message)
        #expect(store.layout.pages.count == 5)
    }
}
