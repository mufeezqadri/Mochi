import AppKit
import Foundation
import Testing
@testable import Notch

@Suite("Page selection")
@MainActor
final class PageSelectionTests {
    let scratch = ScratchDefaults()
    let pasteboard = makePrivatePasteboard()
    let dir: URL
    let file: URL
    let model: NotchViewModel

    init() throws {
        dir = try makeTemporaryDirectory()
        file = dir.appendingPathComponent("parked.txt")
        try "parked".write(to: file, atomically: true, encoding: .utf8)
        model = NotchViewModel(defaults: scratch.defaults, pasteboard: pasteboard, calendarAccess: .denied)
    }

    isolated deinit {
        model.timers.cancelAll()
        pasteboard.releaseGlobally()
        removeTemporaryDirectory(dir)
        scratch.tearDown()
    }

    private func page(named name: String) -> Page {
        model.layout.layout.pages.first { $0.name == name }!
    }

    private func removeShelfPage() throws {
        let shelf = page(named: "Shelf")
        try model.layout.update { try $0.removePage(shelf.id) }
    }

    private var hasTemporaryShelf: Bool {
        model.visiblePages.contains { $0.id == Page.temporaryShelfID }
    }

    @Test("Starts on the first page")
    func startsOnFirstPage() {
        #expect(model.currentPage.name == "Home")
        #expect(model.pageID == model.visiblePages[0].id)
    }

    @Test("switchPage wraps both ways")
    func switchPageWraps() {
        var seen: [String] = []
        for _ in 0..<5 {
            model.switchPage(by: 1)
            seen.append(model.currentPage.name)
        }
        #expect(seen == ["Shelf", "Clipboard", "Timer", "Home", "Shelf"])

        model.select(page(named: "Home").id)
        model.switchPage(by: -1)
        #expect(model.currentPage.name == "Timer")
    }

    @Test("Removing the selected page falls back to the first")
    func selectionSurvivesRemoval() throws {
        let timer = page(named: "Timer")
        model.select(timer.id)
        #expect(model.currentPage.name == "Timer")
        try model.layout.update { try $0.removePage(timer.id) }
        #expect(model.currentPage.name == "Home")
    }

    @Test("Reordering keeps the selected page")
    func selectionSurvivesReorder() {
        let clipboard = page(named: "Clipboard")
        model.select(clipboard.id)
        let index = model.layout.layout.pages.firstIndex { $0.id == clipboard.id }!
        try? model.layout.update { $0.movePage(fromOffsets: IndexSet(integer: index), toOffset: 0) }
        #expect(model.layout.layout.pages[0].id == clipboard.id)
        #expect(model.currentPage.id == clipboard.id)
    }

    @Test("No temporary Shelf while the shelf is empty")
    func temporaryShelfHiddenWhenEmpty() throws {
        try removeShelfPage()
        #expect(model.shelf.items.isEmpty)
        #expect(!hasTemporaryShelf)
        #expect(model.visiblePages.map(\.name) == ["Home", "Clipboard", "Timer"])
    }

    @Test("Parked files bring the temporary Shelf")
    func temporaryShelfAppearsWithFiles() throws {
        try removeShelfPage()
        model.shelf.add([file])
        let last = try #require(model.visiblePages.last)
        #expect(last.id == Page.temporaryShelfID)
        #expect(last.symbol == "tray.full.fill")
        #expect(last.content == .feature(.shelf))
    }

    @Test("The temporary Shelf leaves with the last file")
    func temporaryShelfLeavesWhenEmptied() throws {
        try removeShelfPage()
        model.shelf.add([file])
        model.select(Page.temporaryShelfID)
        #expect(model.currentPage.id == Page.temporaryShelfID)

        model.shelf.remove(model.shelf.items[0])
        #expect(!hasTemporaryShelf)
        #expect(model.currentPage.id == model.visiblePages[0].id)
    }

    @Test("selectShelf summons the temporary Shelf until reset")
    func selectShelfSummonsTemporaryPage() throws {
        try removeShelfPage()
        model.selectShelf()
        #expect(model.shelfSummoned)
        #expect(model.currentPage.id == Page.temporaryShelfID)

        model.resetToFirstPage()
        #expect(!model.shelfSummoned)
        #expect(!hasTemporaryShelf)
        #expect(model.currentPage.name == "Home")
    }

    @Test("selectShelf uses the real Shelf page when there is one")
    func selectShelfUsesRealPage() {
        model.selectShelf()
        #expect(model.currentPage.content == .feature(.shelf))
        #expect(model.currentPage.id != Page.temporaryShelfID)
        #expect(!hasTemporaryShelf)
    }

    @Test("select ignores unknown pages")
    func selectUnknown() {
        model.select(UUID())
        #expect(model.currentPage.name == "Home")
    }

    @Test("Edits while collapsed re-anchor on the first page")
    func collapsedEditsReanchor() {
        let clipboard = page(named: "Clipboard")
        model.select(clipboard.id)
        #expect(model.pageID == clipboard.id)
        // Customize moves Timer to the front while the panel is closed: the
        // next open starts on the first visible page, not on Clipboard.
        try? model.layout.update { $0.movePage(fromOffsets: IndexSet(integer: 3), toOffset: 0) }
        #expect(model.pageID == model.visiblePages[0].id)
        #expect(model.currentPage.name == "Timer")
    }

    @Test("Edits while open keep the selection")
    func openEditsKeepSelection() {
        model.isExpanded = true
        let clipboard = page(named: "Clipboard")
        model.select(clipboard.id)
        try? model.layout.update { $0.movePage(fromOffsets: IndexSet(integer: 3), toOffset: 0) }
        #expect(model.pageID == clipboard.id)
        model.isExpanded = false
    }

    @Test("select repairs a dangling page ID")
    func selectRepairsDanglingID() throws {
        model.isExpanded = true
        let timer = page(named: "Timer")
        model.select(timer.id)
        try model.layout.update { try $0.removePage(timer.id) }
        // The removed page is still named; the view falls back to Home.
        #expect(model.pageID == timer.id)
        #expect(model.currentPage.name == "Home")
        let home = page(named: "Home")
        model.select(home.id)
        #expect(model.pageID == home.id)
        model.isExpanded = false
    }

    @Test("The artwork rests only on the first page's Now Playing widget")
    func artworkWidgetIsOnFirstPage() throws {
        let home = page(named: "Home")
        guard case .widgets(let items) = home.content else { Issue.record("Home must be widgets"); return }
        let nowPlaying = try #require(items.first { $0.kind == .nowPlaying })
        #expect(model.artworkWidget?.page == home.id)
        #expect(model.artworkWidget?.widget.id == nowPlaying.id)

        // Moved off the first page: no resting place (the notch shows an empty slot).
        let index = model.layout.layout.pages.firstIndex { $0.id == home.id }!
        try model.layout.update { $0.movePage(fromOffsets: IndexSet(integer: index), toOffset: 2) }
        #expect(model.artworkWidget == nil)
    }

    @Test("Layout is read from the injected defaults")
    func layoutPersistence() throws {
        try model.layout.update { try $0.removePage($0.pages[3].id) }
        let again = NotchViewModel(defaults: scratch.defaults, pasteboard: pasteboard, calendarAccess: .denied)
        #expect(again.visiblePages.map(\.name) == ["Home", "Shelf", "Clipboard"])
    }
}
