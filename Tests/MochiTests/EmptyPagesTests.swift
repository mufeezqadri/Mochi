import AppKit
import Foundation
import Testing
@testable import Mochi

/// Empty pages never show in the notch and are deleted when edit mode ends;
/// Shelf & Clipboard is the Shelf for file drops.
@Suite("Empty pages and Shelf & Clipboard routing")
@MainActor
final class EmptyPagesTests {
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

    private var store: LayoutStore { model.layout }
    private var names: [String] { model.visiblePages.map(\.name) }
    private var savedNames: [String] { store.layout.pages.map(\.name) }

    private func page(named name: String) -> Page {
        store.layout.pages.first { $0.name == name }!
    }

    // MARK: In the notch

    @Test("The notch never shows an empty page")
    func notchHidesEmptyPages() throws {
        try store.update { try $0.addPage(name: "Empty", symbol: "star") }
        #expect(savedNames == ["Home", "Shelf", "Timer", "Empty"])
        #expect(names == ["Home", "Shelf", "Timer"])
        // Swiping never lands on it either.
        for _ in 0..<4 { model.switchPage(by: 1); #expect(model.currentPage.name != "Empty") }
        model.select(page(named: "Empty").id)
        #expect(model.currentPage.name != "Empty")
    }

    @Test("When every page is empty the first stays, alone")
    func allEmptyKeepsFirstPage() throws {
        try store.update { layout in
            for page in layout.pages { for item in page.widgets { layout.removeWidget(item.id) } }
        }
        #expect(names == ["Home"])
        #expect(model.currentPage.name == "Home")
        #expect(model.currentPage.widgets.isEmpty)
    }

    // MARK: Edit mode

    @Test("A page emptied in edit mode stays until Done, then goes")
    func emptiedPageStaysWhileEditing() throws {
        let timer = page(named: "Timer")
        model.isExpanded = true
        model.select(timer.id)
        model.beginEditing()
        let editor = try #require(model.editor)
        editor.remove(widget: timer.widgets[0].id)
        // Still there while editing, and still the page being edited.
        #expect(names == ["Home", "Shelf", "Timer"])
        #expect(model.currentPage.name == "Timer")
        editor.add(kind: .clock)
        editor.remove(widget: try #require(model.currentPage.widgets.first).id)

        model.endEditing()
        #expect(savedNames == ["Home", "Shelf"])
        #expect(names == ["Home", "Shelf"])
        // The edited page is gone, so the notch falls back to the first.
        #expect(model.currentPage.name == "Home")
        model.isExpanded = false
    }

    @Test("A page made with + stays while editing and goes at Done if still empty")
    func newPageStaysWhileEditing() throws {
        model.beginEditing()
        let editor = try #require(model.editor)
        editor.addWidgetPage()
        let added = try #require(editor.page)
        #expect(added.widgets.isEmpty)
        #expect(names.contains(added.name))
        #expect(model.currentPage.id == added.id)
        model.endEditing()
        #expect(!savedNames.contains(added.name))
        #expect(model.currentPage.name == "Home")
    }

    @Test("A page filled in edit mode is kept and stays on screen")
    func filledNewPageIsKept() throws {
        model.beginEditing()
        let editor = try #require(model.editor)
        editor.addWidgetPage()
        editor.add(kind: .battery)
        let added = try #require(editor.page)
        model.endEditing()
        #expect(savedNames.last == added.name)
        #expect(model.currentPage.id == added.id)
    }

    @Test("Done with every page empty keeps the first page")
    func doneWithEverythingEmpty() throws {
        model.beginEditing()
        let editor = try #require(model.editor)
        for page in store.layout.pages { for item in page.widgets { editor.remove(widget: item.id) } }
        #expect(savedNames == ["Home", "Shelf", "Timer"])
        model.endEditing()
        #expect(savedNames == ["Home"])
        #expect(names == ["Home"])
    }

    @Test("Ending edit mode without empty pages changes nothing")
    func doneWithoutEmptyPages() {
        let before = store.layout
        model.beginEditing()
        model.endEditing()
        #expect(store.layout == before)
    }

    @Test("The temporary Shelf still appears when no page holds a Shelf")
    func temporaryShelfStays() throws {
        model.beginEditing()
        let editor = try #require(model.editor)
        editor.remove(widget: page(named: "Shelf").widgets[0].id)
        model.endEditing()
        #expect(names == ["Home", "Timer"])
        model.shelf.add([file])
        #expect(names == ["Home", "Timer", "Shelf"])
        #expect(model.visiblePages.last?.id == Page.temporaryShelfID)
    }

    // MARK: Shelf & Clipboard

    @Test("A file drag opens the page holding Shelf & Clipboard, on Files")
    func fileDragOpensCombinedTile() {
        let shelfPage = page(named: "Shelf")
        #expect(shelfPage.widgets.map(\.kind) == [.shelfAndClipboard])
        model.shelfClipboardPane = .clipboard
        model.selectShelf()
        #expect(model.currentPage.id == shelfPage.id)
        #expect(model.shelfClipboardPane == .files)
        model.shelf.add([file])
        // It is the Shelf, so no temporary Shelf page joins it.
        #expect(!model.visiblePages.contains { $0.id == Page.temporaryShelfID })
        #expect(names == ["Home", "Shelf", "Timer"])
    }

    @Test("The Large switch starts on Clipboard while the Shelf is empty, Files once it holds files")
    func paneDefaults() {
        #expect(model.shelfClipboardPane == .clipboard)
        model.shelf.add([file])
        #expect(model.shelfClipboardPane == .files)
        // A choice sticks.
        model.shelfClipboardPane = .clipboard
        #expect(model.shelfClipboardPane == .clipboard)
        model.shelf.clear()
        #expect(model.shelfClipboardPane == .clipboard)
        model.shelfClipboardPane = .files
        #expect(model.shelfClipboardPane == .files)
    }

    @Test("Shelf & Clipboard's tab carries the Shelf's file count")
    func combinedPageCountsAsShelf() {
        let shelfPage = page(named: "Shelf")
        #expect(shelfPage.contains(.shelf))
        #expect(shelfPage.contains(.clipboard))
        #expect(store.layout.pageLimit == PageLayout.maxPages)
    }

    @Test("The gallery says why the separate Shelf and Clipboard are out")
    func gallerySaysWhy() throws {
        model.beginEditing()
        let editor = try #require(model.editor)
        editor.addWidgetPage()
        for kind in [WidgetKind.shelf, .clipboard] {
            #expect(!editor.canAdd(kind, size: .large))
            #expect(editor.placedPage(of: kind)?.name == "Shelf")
            #expect(editor.placedLabel(of: kind) == "in Shelf & Clipboard")
            #expect(editor.singletonReason(for: kind)
                == "Shelf & Clipboard on Shelf already has the \(kind.title). Remove it first to add a separate one.")
            editor.add(kind: kind, size: .large)
            #expect(editor.message == LayoutError.included(kind, in: .shelfAndClipboard).message)
        }
        #expect(editor.placedLabel(of: .shelfAndClipboard) == "on Shelf")
        #expect(editor.singletonReason(for: .shelfAndClipboard) == "The Shelf & Clipboard is already on Shelf. Select it there to move it.")
        #expect(editor.placedLabel(of: .timer) == nil)
        #expect(editor.singletonReason(for: .timer) == nil)

        // Swap it for the separate Clipboard: now the combined tile is out.
        editor.remove(widget: page(named: "Shelf").widgets[0].id)
        #expect(editor.note == CustomizeModel.shelfRemovedNote)
        editor.add(kind: .clipboard, size: .large)
        #expect(editor.message == nil)
        let at = try #require(editor.page?.name)
        #expect(!editor.canAdd(.shelfAndClipboard, size: .large))
        #expect(editor.placedLabel(of: .shelfAndClipboard) == "Clipboard on \(at)")
        #expect(editor.singletonReason(for: .shelfAndClipboard) == "The Clipboard is on \(at). Remove it first to add Shelf & Clipboard.")
        #expect(editor.canAdd(.shelf, size: .large))
        model.endEditing()
    }
}
