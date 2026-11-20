import AppKit
import SwiftUI
import Testing
@testable import Mochi

/// Which sizes each widget comes in, and the pieces that depend on them: the
/// Now Playing artwork's resting place and the inspector's size chips.
@Suite("Widget sizes")
@MainActor
final class WidgetSizesTests {
    let scratch = ScratchDefaults()
    let pasteboard = makePrivatePasteboard()
    let model: NotchViewModel

    init() {
        model = NotchViewModel(defaults: scratch.defaults, pasteboard: pasteboard, calendarAccess: .denied)
    }

    isolated deinit {
        pasteboard.releaseGlobally()
        scratch.tearDown()
    }

    @Test func nowPlayingComesInEverySize() {
        #expect(WidgetKind.nowPlaying.sizes == [.small, .wide, .tall, .large, .extraLarge, .full])
    }

    /// Smallest first, and one-row sizes before two-row ones of the same area.
    @Test(arguments: WidgetKind.allCases)
    func sizesAreOrderedSmallestFirst(kind: WidgetKind) {
        let order = WidgetSize.galleryOrder
        let indices = kind.sizes.map { order.firstIndex(of: $0)! }
        #expect(indices == indices.sorted(), "\(kind): \(kind.sizes)")
        #expect(Set(kind.sizes).count == kind.sizes.count)
    }

    @Test(arguments: [WidgetKind.glance, .clock, .nextEvent])
    func timeAndCalendarWidgetsComeInFourSizes(kind: WidgetKind) {
        #expect(kind.sizes == [.small, .wide, .tall, .large])
    }

    @Test func timerAndRecordSizes() {
        #expect(WidgetKind.timer.sizes == [.small, .wide, .tall, .large, .full])
        #expect(WidgetKind.record.sizes == [.small, .wide, .tall])
    }

    @Test func batterySizes() {
        #expect(WidgetKind.battery.sizes == [.small, .wide, .tall])
    }

    /// More icons at each size; Wide and Tall hold the same four.
    @Test func appShortcutsHoldMoreAppsAtEachSize() {
        let kind = WidgetKind.appShortcuts
        #expect(kind.sizes == [.small, .wide, .tall, .large, .extraLarge, .full])
        #expect(kind.sizes.map(kind.appLimit(for:)) == [1, 4, 4, 8, 12, 16])
        #expect(kind.maxAppLimit == 16)
    }

    /// A strip (Wide) and a list (Tall) below the Large tile.
    @Test(arguments: [WidgetKind.shelf, .clipboard, .shelfAndClipboard])
    func shelfAndClipboardSizes(kind: WidgetKind) {
        #expect(kind.sizes == [.wide, .tall, .large, .extraLarge, .full])
    }

    // MARK: Ask AI

    @Test func askAIComesInFourSizes() {
        #expect(WidgetKind.askAI.sizes == [.small, .wide, .tall, .large])
    }

    private func clip(_ text: String, _ kind: ClipboardStore.Kind) -> ClipboardStore.Item {
        ClipboardStore.Item(id: UUID(), kind: kind, text: text, thumbnail: nil, imageData: nil, pinned: false,
                            date: .now, key: "t:" + text)
    }

    /// Large suggests the clipboard actions for the newest copied text;
    /// links, images and files don't get them.
    @Test func askAISuggestsForTheNewestText() {
        let items = [clip("https://example.com", .link), clip("/tmp/a.pdf", .file), clip("Newest words", .text),
                     clip("Older words", .text)]
        #expect(AskAIWidget.suggestion(in: items)?.text == "Newest words")
        #expect(AskAIWidget.suggestion(in: [clip("https://example.com", .link)]) == nil)
        #expect(AskAIWidget.suggestion(in: []) == nil)
        #expect(AskAIWidget.suggestedActions.map(\.title) == ["Summarize", "Explain", "Translate", "Fix Grammar"])
    }

    // MARK: Clock

    /// How much of the day has gone, for the Large Clock's bar.
    @Test func dayProgressRunsFromMidnightToMidnight() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let midnight = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 20)))
        #expect(ClockWidget.dayProgress(midnight, calendar: calendar) == 0)
        #expect(ClockWidget.dayProgress(midnight.addingTimeInterval(12 * 3600), calendar: calendar) == 0.5)
        #expect(abs(ClockWidget.dayProgress(midnight.addingTimeInterval(86_399), calendar: calendar) - 1) < 0.001)
        #expect(ClockWidget.dayLeft(midnight.addingTimeInterval(15 * 3600 + 20 * 60), calendar: calendar) == "8h 40m left today")
        #expect(ClockWidget.dayLeft(midnight.addingTimeInterval(23 * 3600 + 30 * 60), calendar: calendar) == "30m left today")
    }

    // MARK: Now Playing artwork

    /// The travelling artwork rests inside the Now Playing card at every
    /// size, clear of its rounded corners, on the first page.
    @Test(arguments: WidgetKind.nowPlaying.sizes)
    func artworkRestsInsideTheCard(size: WidgetSize) throws {
        let position = GridPosition(column: 4 - size.columns, row: 2 - size.rows)
        try model.layout.update { layout in
            layout.pages[0].widgets = [WidgetItem(kind: .nowPlaying, size: size, position: position)]
        }
        let card = WidgetGrid.frame(for: size, at: position, in: model.pageSize, gap: Theme.grid)
        let page = CGPoint(x: model.expandedContentInset + NotchLayout.pageInset,
                           y: model.headerHeight + NotchLayout.headerGap)
        let cardInPanel = card.offsetBy(dx: page.x, dy: page.y)
        let artwork = model.cardArtworkFrame
        #expect(cardInPanel.insetBy(dx: 8, dy: 8).contains(artwork), "\(size): \(artwork) in \(cardInPanel)")
        // The same rect the widget leaves for it (card coordinates).
        let slot = NowPlayingLayout.artworkRect(for: size, in: card.size)
        #expect(artwork == slot.offsetBy(dx: cardInPanel.minX, dy: cardInPanel.minY))
        #expect(artwork.width == artwork.height)
    }

    /// The artwork grows with the card: never larger on a smaller card.
    @Test func artworkGrowsWithTheCard() {
        let sides = WidgetKind.nowPlaying.sizes.map(NowPlayingLayout.artworkSide(for:))
        #expect(sides == sides.sorted(), "\(sides)")
        #expect(NowPlayingLayout.artworkSide(for: .large) == NotchLayout.artworkSide)
    }

    // MARK: Inspector

    /// Every kind's size chips fit the inspector's left column on one line.
    @Test(arguments: WidgetKind.allCases.filter(\.isAvailable))
    func sizeChipsFitTheInspector(kind: WidgetKind) throws {
        model.beginEditing()
        defer { model.endEditing() }
        let editor = try #require(model.editor)
        let widget = WidgetItem(kind: kind, size: kind.sizes[0], position: .origin)
        let chips = NSHostingController(rootView: SizeChips(editor: editor, widget: widget, accent: model.accent)
            .environment(\.colorScheme, .dark))
            .sizeThatFits(in: CGSize(width: WidgetInspector.columnWidth, height: 1000))
        let oneLine = NSHostingController(rootView: SizeChips(editor: editor, widget: WidgetItem(kind: .battery, size: .small, position: .origin),
                                                             accent: model.accent).environment(\.colorScheme, .dark))
            .sizeThatFits(in: CGSize(width: 1000, height: 1000))
        #expect(chips.width <= WidgetInspector.columnWidth + 0.5, "\(kind): \(chips.width) pt")
        #expect(chips.height <= oneLine.height + 0.5, "\(kind): \(chips.height) pt tall")
    }
}
