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
        PageLayout.separateFeatures.save(to: scratch.defaults)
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
        #expect(last.widgets.map(\.kind) == [.shelf])
        #expect(last.widgets.map(\.size) == [.full])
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
        #expect(model.currentPage.contains(.shelf))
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
        let items = home.widgets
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

    // MARK: Shelf as a widget

    @Test("A Shelf widget on any page is the Shelf: no temporary page")
    func shelfWidgetOnAnotherPage() throws {
        try removeShelfPage()
        let home = page(named: "Home")
        try model.layout.update { layout in
            layout.removeWidget(home.widgets[1].id)          // Glance
            let page = try layout.addPage(name: "Desk", symbol: "star")
            _ = try layout.addWidget(.shelf, size: .large, at: GridPosition(column: 2, row: 0), to: page)
        }
        model.shelf.add([file])
        #expect(!hasTemporaryShelf)
        model.selectShelf()
        #expect(model.currentPage.name == "Desk")
    }

    @Test("Removing the Shelf widget brings back the temporary Shelf when files are parked")
    func removingShelfWidgetFallsBackToTemporaryPage() throws {
        let shelfPage = page(named: "Shelf")
        try model.layout.update { $0.removeWidget(shelfPage.widgets[0].id) }
        model.shelf.add([file])
        #expect(hasTemporaryShelf)
        // The emptied Shelf page is hidden in the notch; the temporary one shows.
        #expect(model.visiblePages.map(\.name) == ["Home", "Clipboard", "Timer", "Shelf"])
    }

    // MARK: Edit mode

    @Test("Edit mode starts on the page on screen and hides the temporary Shelf")
    func editModeStartsOnCurrentPage() throws {
        try removeShelfPage()
        model.shelf.add([file])
        model.isExpanded = true
        model.select(page(named: "Clipboard").id)
        model.beginEditing()
        #expect(model.isEditing)
        #expect(model.editor?.page?.name == "Clipboard")
        #expect(!hasTemporaryShelf)
        #expect(model.currentPage.name == "Clipboard")

        // Tabs switch the edited page.
        model.select(page(named: "Timer").id)
        #expect(model.editor?.page?.name == "Timer")
        #expect(model.currentPage.name == "Timer")

        // Done stays on the edited page.
        model.endEditing()
        #expect(!model.isEditing)
        #expect(model.currentPage.name == "Timer")
        #expect(hasTemporaryShelf)
        model.isExpanded = false
    }

    @Test("Editing from the temporary Shelf starts on the first page")
    func editModeFromTemporaryShelf() throws {
        try removeShelfPage()
        model.selectShelf()
        #expect(model.currentPage.id == Page.temporaryShelfID)
        model.beginEditing()
        #expect(model.currentPage.name == "Home")
        model.endEditing()
    }

    @Test("Edit mode grows the panel by the tray; the page area stays the same")
    func editModeGrowsThePanel() {
        let size = model.expandedSize
        let page = model.pageSize
        var changes: [Bool] = []
        model.onEditingChange = { changes.append($0) }
        model.beginEditing()
        #expect(model.expandedSize.height == size.height + NotchLayout.trayHeight)
        #expect(model.pageSize == page)
        model.beginEditing()                                   // already editing: no second session
        model.endEditing()
        #expect(model.expandedSize == size)
        #expect(changes == [true, false])
    }

    @Test("An empty App Shortcuts widget's Add Apps opens edit mode with it selected")
    func beginEditingSelectsWidget() throws {
        var widget: WidgetItem.ID?
        try model.layout.update { layout in
            let page = try layout.addPage(name: "Apps", symbol: "star")
            widget = try layout.addWidget(.appShortcuts, size: .small, to: page)
        }
        let id = try #require(widget)
        model.beginEditing(selecting: id)
        #expect(model.editor?.selectedWidget == id)
        #expect(model.editor?.page?.name == "Apps")
        #expect(model.currentPage.name == "Apps")
        model.endEditing()
    }
}
