import CoreGraphics
import Testing
@testable import Mochi

@Suite("Header metrics")
struct HeaderMetricsTests {
    /// Beside a 185 pt hardware notch in the 620 pt panel.
    private let hardware = HeaderMetrics.available(panelWidth: 620, notchWidth: 185, contentInset: 20, island: false)
    /// Beside the 150 pt notch Mochi draws on a Mac without one.
    private let drawn = HeaderMetrics.available(panelWidth: 620, notchWidth: 150, contentInset: 20, island: false)
    private let island = HeaderMetrics.available(panelWidth: 620, notchWidth: 185, contentInset: 12, island: true)
    /// "Clipboard", the widest default page title, measured in `Theme.caption`.
    private let clipboard: CGFloat = 53

    @Test func availableBesideTheNotch() {
        #expect(hardware == 217.5 - (20 + 14 + 3) - 2)   // 178.5
        #expect(drawn == 235.0 - (20 + 14 + 3) - 2)      // 196
        #expect(island > hardware)
    }

    @Test func threePagesKeepTodaysLookBesideAnyNotch() {
        for title in [clipboard, 32] {
            #expect(HeaderMetrics.fit(pageCount: 3, selectedTitleWidth: title, available: hardware) == .standard)
            #expect(HeaderMetrics.fit(pageCount: 4, selectedTitleWidth: title, available: drawn) == .standard)
        }
        // Today's widths: 30 pt per unselected tab, 39 pt plus title selected, 4 pt gaps.
        #expect(HeaderMetrics.width(pageCount: 4, padding: 8, titleWidth: clipboard) == 3 * 30 + 39 + clipboard + 3 * 4)
    }

    @Test func fourPagesBesideACameraKeepTheirTitle() {
        let fit = HeaderMetrics.fit(pageCount: 4, selectedTitleWidth: clipboard, available: hardware)
        #expect(fit.titleMaxWidth == nil)
        #expect(fit.tabPadding >= HeaderMetrics.minPadding)
    }

    @Test func sixPagesFitBesideTheNotch() {
        for title: CGFloat in [37, clipboard, 120] {
            let fit = HeaderMetrics.fit(pageCount: 6, selectedTitleWidth: title, available: hardware)
            #expect(fit != .standard)
            let shown = fit.titleMaxWidth.map { min($0, title) } ?? title
            #expect(HeaderMetrics.width(pageCount: 6, padding: fit.tabPadding, titleWidth: shown) <= hardware)
        }
    }

    @Test func fivePagesTightenPaddingBeforeTruncating() {
        let fit = HeaderMetrics.fit(pageCount: 5, selectedTitleWidth: 32, available: hardware)
        #expect(fit.tabPadding < HeaderMetrics.defaultPadding)
        #expect(fit.titleMaxWidth == nil)
    }

    @Test func titleHiddenWhenNoRoomIsLeft() {
        let tight = HeaderMetrics.width(pageCount: 6, padding: HeaderMetrics.minPadding, titleWidth: 0) + 10
        let fit = HeaderMetrics.fit(pageCount: 6, selectedTitleWidth: 60, available: tight)
        #expect(fit.titleMaxWidth == 0)
        #expect(!fit.showsTitle)
    }

    @Test func islandKeepsTodaysLook() {
        for count in 1...6 {
            #expect(HeaderMetrics.fit(pageCount: count, selectedTitleWidth: clipboard, available: island) == .standard)
        }
    }

    /// The selected tab's icon starts where the cards' content does, so the
    /// header and the page share one left edge.
    @Test func selectedTabLinesUpWithTheCards() {
        let icon = NotchLayout.pageInset + HeaderMetrics.headerPadding
            + HeaderMetrics.defaultPadding + HeaderMetrics.selectedExtraPadding
        #expect(icon == NotchLayout.pageInset + Theme.cardPadding)
    }

    @Test @MainActor func measuresTitles() {
        #expect(HeaderMetrics.titleWidth("Clipboard") <= clipboard)
        #expect(HeaderMetrics.titleWidth("Clipboard") > HeaderMetrics.titleWidth("Home"))
    }
}
