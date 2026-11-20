import Foundation
import Testing
@testable import Mochi

/// The combined Shelf & Clipboard widget: one tile that counts as both the
/// Shelf and the Clipboard.
@Suite("Shelf & Clipboard widget")
struct ShelfClipboardTests {
    private func item(_ kind: WidgetKind, _ size: WidgetSize, _ column: Int = 0, _ row: Int = 0, id: UUID = UUID()) -> WidgetItem {
        WidgetItem(id: id, kind: kind, size: size, position: GridPosition(column: column, row: row))
    }

    private func layout(_ pages: [[WidgetItem]]) -> PageLayout {
        PageLayout(pages: pages.enumerated().map { i, widgets in Page(name: "P\(i)", symbol: "star", widgets: widgets) })
    }

    @Test func kind() {
        let kind = WidgetKind.shelfAndClipboard
        #expect(kind.rawValue == "shelfAndClipboard")
        #expect(kind.title == "Shelf & Clipboard")
        #expect(kind.sizes == [.wide, .tall, .large, .extraLarge, .full])
        #expect(kind.isSingleton)
        #expect(kind.roles == [.shelf, .clipboard])
        #expect(WidgetKind.shelf.roles == [.shelf])
        #expect(WidgetKind.clipboard.roles == [.clipboard])
        #expect(WidgetKind.timer.roles.isEmpty && !WidgetKind.timer.isSingleton)
    }

    /// The gallery lists the combined tile ahead of the Shelf, the Clipboard
    /// and the Timer, so it reads as the obvious choice.
    @Test func galleryOrder() throws {
        let kinds = WidgetKind.allCases.filter(\.isAvailable)
        let combined = try #require(kinds.firstIndex(of: .shelfAndClipboard))
        for other in [WidgetKind.shelf, .clipboard, .timer] {
            #expect(combined < kinds.firstIndex(of: other)!)
        }
    }

    @Test func countsAsShelfAndClipboard() {
        let page = Page(name: "S", symbol: "star", widgets: [item(.shelfAndClipboard, .full)])
        #expect(page.contains(.shelf))
        #expect(page.contains(.clipboard))
        #expect(page.contains(.shelfAndClipboard))
        #expect(!page.contains(.timer))
        let l = PageLayout(pages: [page])
        #expect(l.page(containing: .shelf)?.id == page.id)
        #expect(l.page(containing: .clipboard)?.id == page.id)
        #expect(l.pageLimit == PageLayout.maxPages)
    }

    @Test func blocksTheSeparateOnes() throws {
        var l = layout([[item(.shelfAndClipboard, .large)], []])
        let other = l.pages[1].id
        for kind in [WidgetKind.shelf, .clipboard, .shelfAndClipboard] {
            #expect(!l.canAdd(kind))
            #expect(l.blocker(of: kind)?.kind == .shelfAndClipboard)
        }
        #expect(throws: LayoutError.included(.shelf, in: .shelfAndClipboard)) { try l.addWidget(.shelf, to: other) }
        #expect(throws: LayoutError.included(.clipboard, in: .shelfAndClipboard)) { try l.addWidget(.clipboard, to: other) }
        #expect(throws: LayoutError.onlyOne(.shelfAndClipboard)) { try l.addWidget(.shelfAndClipboard, to: other) }
        #expect(l.canAdd(.timer))
        _ = try l.addWidget(.timer, to: other)
    }

    @Test(arguments: [WidgetKind.shelf, .clipboard])
    func eitherSeparateOneBlocksTheCombined(kind: WidgetKind) throws {
        var l = layout([[item(kind, .large)], []])
        #expect(!l.canAdd(.shelfAndClipboard))
        #expect(l.blocker(of: .shelfAndClipboard)?.kind == kind)
        #expect(throws: LayoutError.blocked(.shelfAndClipboard, by: kind)) {
            try l.addWidget(.shelfAndClipboard, to: l.pages[1].id)
        }
        // The other separate one is still free to add.
        let otherKind: WidgetKind = kind == .shelf ? .clipboard : .shelf
        #expect(l.canAdd(otherKind))
        _ = try l.addWidget(otherKind, to: l.pages[1].id)
    }

    @Test func messagesSayWhy() {
        #expect(LayoutError.included(.shelf, in: .shelfAndClipboard).message
            == "Your Shelf & Clipboard widget already has the Shelf. Remove it first to add a separate one.")
        #expect(LayoutError.blocked(.shelfAndClipboard, by: .clipboard).message
            == "You already have a Clipboard widget. Remove it first to add Shelf & Clipboard.")
    }

    @Test func normalizedDropsOverlappingRoles() {
        let combined = item(.shelfAndClipboard, .large)
        let l = layout([[combined], [item(.shelf, .full)], [item(.clipboard, .large)]]).normalized()
        #expect(l.pages.map { $0.widgets.map(\.kind) } == [[.shelfAndClipboard], [], []])

        let shelf = item(.shelf, .large)
        let later = layout([[shelf], [item(.shelfAndClipboard, .full)], [item(.clipboard, .large)]]).normalized()
        #expect(later.pages.map { $0.widgets.map(\.kind) } == [[.shelf], [], [.clipboard]])
    }

    // MARK: Migration (version 3)

    @Test func combinesInPlaceAtTheLargestSizeThatFits() {
        let shelf = item(.shelf, .large)
        let clip = item(.clipboard, .large)
        let l = layout([[shelf], [clip]]).combiningShelfAndClipboard()
        let combined = l.pages[0].widgets
        #expect(combined.map(\.kind) == [.shelfAndClipboard])
        #expect(combined.map(\.size) == [.full])
        #expect(combined.map(\.position) == [.origin])
        #expect(combined.first?.id == shelf.id)
        #expect(l.pages[1].widgets.isEmpty)
    }

    @Test func combiningRespectsNeighbours() {
        let shelf = item(.shelf, .large, 2)
        let clock = item(.clock, .small, 1)
        let clip = item(.clipboard, .large, 2)
        let l = layout([[clock, shelf], [item(.battery, .small), clip]]).combiningShelfAndClipboard()
        #expect(l.pages[0].widgets.map(\.kind) == [.clock, .shelfAndClipboard])
        #expect(l.pages[0].widgets[1].size == .large)
        #expect(l.pages[0].widgets[1].position == GridPosition(column: 2, row: 0))
        #expect(l.pages[1].widgets.map(\.kind) == [.battery])

        // Room to the right but not at its own origin: grows only in place.
        let wide = layout([[item(.shelf, .extraLarge)], [clip]]).combiningShelfAndClipboard()
        #expect(wide.pages[0].widgets.map(\.size) == [.full])
        let blocked = layout([[item(.shelf, .extraLarge), item(.clock, .small, 3)], [clip]]).combiningShelfAndClipboard()
        #expect(blocked.pages[0].widgets.map(\.size) == [.extraLarge, .small])
    }

    @Test func combiningOnTheSamePage() {
        let shelf = item(.shelf, .large)
        let clip = item(.clipboard, .large, 2)
        let l = layout([[shelf, clip]]).combiningShelfAndClipboard()
        // The Clipboard goes first, so the combined tile can take its room.
        #expect(l.pages[0].widgets.map(\.kind) == [.shelfAndClipboard])
        #expect(l.pages[0].widgets[0].size == .full)
    }

    @Test func combiningNeedsBothSeparateOnes() {
        let onlyShelf = layout([[item(.shelf, .large)], [item(.clock, .small)]])
        #expect(onlyShelf.combiningShelfAndClipboard() == onlyShelf)
        let onlyClip = layout([[item(.clipboard, .full)]])
        #expect(onlyClip.combiningShelfAndClipboard() == onlyClip)
        let neither = layout([[item(.clock, .small)]])
        #expect(neither.combiningShelfAndClipboard() == neither)
    }

    // MARK: Empty pages

    @Test func emptyPagesArePruned() {
        let l = layout([[item(.clock, .small)], [], [item(.battery, .small)], []])
        #expect(l.removingEmptyPages().pages.map(\.name) == ["P0", "P2"])
        #expect(l.emptyPageIDs == [l.pages[1].id, l.pages[3].id])
    }

    @Test func theFirstPageStaysWhenAllAreEmpty() {
        let l = layout([[], [], []])
        #expect(l.removingEmptyPages().pages.map(\.name) == ["P0"])
        // A later page with widgets wins over an empty first one.
        let later = layout([[], [item(.clock, .small)]])
        #expect(later.removingEmptyPages().pages.map(\.name) == ["P1"])
    }

    @Test func standardUsesTheCombinedTile() {
        let l = PageLayout.standard
        #expect(l.pages.map(\.name) == ["Home", "Shelf", "Timer"])
        #expect(l.pages[1].widgets.map(\.kind) == [.shelfAndClipboard])
        #expect(l.pages[1].widgets.map(\.size) == [.full])
        #expect(l.page(containing: .shelf)?.id == l.pages[1].id)
        #expect(l.pages[1].widgets[0].id == l.pages[1].id.derived())
        #expect(PageLayout.currentVersion == 3)
    }
}
