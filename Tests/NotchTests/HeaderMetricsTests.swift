import CoreGraphics
import Testing
@testable import Notch

@Suite("Header metrics")
struct HeaderMetricsTests {
    /// Beside a 185 pt hardware notch in the 660 pt panel.
    private let hardware = HeaderMetrics.available(panelWidth: 660, notchWidth: 185, contentInset: 20, island: false)
    private let island = HeaderMetrics.available(panelWidth: 660, notchWidth: 185, contentInset: 12, island: true)
    /// "Clipboard", the widest default page title, measured in `Theme.caption`.
    private let clipboard: CGFloat = 53

    @Test func availableBesideTheNotch() {
        #expect(hardware == 237.5 - (20 + 16 + 4) - 2)   // 195.5
        #expect(island > hardware)
    }

    @Test func fourPagesKeepTodaysLook() {
        for title in [clipboard, 32] {
            #expect(HeaderMetrics.fit(pageCount: 4, selectedTitleWidth: title, available: hardware) == .standard)
        }
        // Today's widths: 30 pt per unselected tab, 39 pt plus title selected, 4 pt gaps.
        #expect(HeaderMetrics.width(pageCount: 4, padding: 8, titleWidth: clipboard) == 3 * 30 + 39 + clipboard + 3 * 4)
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

    @Test @MainActor func measuresTitles() {
        #expect(HeaderMetrics.titleWidth("Clipboard") <= clipboard)
        #expect(HeaderMetrics.titleWidth("Clipboard") > HeaderMetrics.titleWidth("Home"))
    }
}
