import Foundation

/// A built-in feature that owns a whole page. Each appears on at most one page.
enum Feature: String, CaseIterable, Codable, Hashable, Sendable {
    case shelf, clipboard, timer

    var title: String {
        switch self {
        case .shelf: "Shelf"
        case .clipboard: "Clipboard"
        case .timer: "Timer"
        }
    }

    var symbol: String {
        switch self {
        case .shelf: "tray.full.fill"
        case .clipboard: "doc.on.clipboard.fill"
        case .timer: "timer"
        }
    }
}

/// Grid footprint of a widget (columns x rows).
enum WidgetSize: String, CaseIterable, Codable, Hashable, Sendable {
    case small, tall, wide, large, extraLarge

    var columns: Int {
        switch self {
        case .small, .tall: 1
        case .wide, .large: 2
        case .extraLarge: 3
        }
    }

    var rows: Int {
        switch self {
        case .small, .wide: 1
        case .tall, .large, .extraLarge: 2
        }
    }
}

enum WidgetKind: String, CaseIterable, Codable, Hashable, Sendable {
    case nowPlaying, glance, clock, nextEvent, timer, battery, appShortcuts, askAI

    var title: String {
        switch self {
        case .nowPlaying: "Now Playing"
        case .glance: "Glance"
        case .clock: "Clock"
        case .nextEvent: "Next Event"
        case .timer: "Timer"
        case .battery: "Battery"
        case .appShortcuts: "App Shortcuts"
        case .askAI: "Ask AI"
        }
    }

    var symbol: String {
        switch self {
        case .nowPlaying: "music.note"
        case .glance: "rectangle.grid.1x2.fill"
        case .clock: "clock.fill"
        case .nextEvent: "calendar"
        case .timer: "timer"
        case .battery: "battery.100"
        case .appShortcuts: "square.grid.2x2.fill"
        case .askAI: "sparkles"
        }
    }

    /// Supported sizes, smallest first.
    var sizes: [WidgetSize] {
        switch self {
        case .nowPlaying: [.large, .extraLarge]
        case .glance: [.tall]
        case .clock: [.small, .wide]
        case .nextEvent: [.wide]
        case .timer: [.small, .wide]
        case .battery: [.small]
        case .appShortcuts: [.small, .wide, .large]
        case .askAI: [.small, .wide]
        }
    }

    /// Hidden from the gallery while false. Ask AI arrives in a later project.
    var isAvailable: Bool { self != .askAI }

    /// The most apps this kind holds at any of its sizes. Stored apps are
    /// kept up to this, so shrinking a widget only hides its extra apps.
    var maxAppLimit: Int { sizes.map(appLimit(for:)).max() ?? 0 }

    /// How many apps an App Shortcuts widget holds at `size`.
    func appLimit(for size: WidgetSize) -> Int {
        guard self == .appShortcuts else { return 0 }
        switch size {
        case .small: return 1
        case .wide: return 4
        case .large: return 8
        default: return 0
        }
    }
}

struct GridPosition: Codable, Hashable, Sendable {
    var column: Int
    var row: Int
}

/// A launchable app. The bundle ID is preferred when resolving, so a moved app is still found.
struct AppRef: Codable, Hashable, Sendable {
    var bundleID: String?
    var path: String
    var name: String
}

struct WidgetItem: Codable, Hashable, Sendable, Identifiable {
    var id: UUID
    var kind: WidgetKind
    var size: WidgetSize
    var position: GridPosition
    var apps: [AppRef]
}

enum PageContent: Hashable, Sendable {
    case feature(Feature)
    case widgets([WidgetItem])
}

extension PageContent: Codable {
    private enum CodingKeys: String, CodingKey { case feature, widgets }

    /// Decodes one element or yields nil, so a single bad widget can't fail the array.
    private struct Lossy: Decodable {
        var item: WidgetItem?
        init(from decoder: Decoder) throws {
            item = try? WidgetItem(from: decoder)
        }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let feature = try c.decodeIfPresent(Feature.self, forKey: .feature) {
            self = .feature(feature)
        } else {
            let lossy = try c.decodeIfPresent([Lossy].self, forKey: .widgets) ?? []
            self = .widgets(lossy.compactMap(\.item))
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .feature(let f): try c.encode(f, forKey: .feature)
        case .widgets(let w): try c.encode(w, forKey: .widgets)
        }
    }
}

struct Page: Codable, Hashable, Sendable, Identifiable {
    var id: UUID
    var name: String
    var symbol: String
    var content: PageContent

    /// Fixed ID of the temporary Shelf page shown while files are parked.
    static let temporaryShelfID = UUID(uuidString: "5E1F0000-0000-4000-8000-000000000001")!

    static func temporaryShelf() -> Page {
        Page(id: temporaryShelfID, name: Feature.shelf.title, symbol: Feature.shelf.symbol, content: .feature(.shelf))
    }
}

enum LayoutError: Error, Equatable, Sendable {
    case pageFull, doesNotFit, noRoomForSize, featureAlreadyPresent, lastPage, tooManyPages, unsupportedSize, notFound

    var message: String {
        switch self {
        case .pageFull, .doesNotFit: "This page is full. Remove or shrink a widget, or add a page."
        case .noRoomForSize: "There's no room for that size on this page. Move, shrink or remove another widget first."
        case .featureAlreadyPresent: "That feature is already on another page."
        case .lastPage: "At least one page is required."
        case .tooManyPages: "You can have up to \(PageLayout.maxPages) pages, counting the Shelf."
        case .unsupportedSize: "That widget doesn't come in that size."
        case .notFound: "That item no longer exists."
        }
    }
}

/// The user's ordered pages. All mutations keep the layout valid: no overlaps,
/// nothing off-grid, each feature at most once, between 1 and `pageLimit` pages.
struct PageLayout: Codable, Hashable, Sendable {
    var version: Int = 1
    var pages: [Page]

    /// Tabs that fit in the header beside the notch.
    static let maxPages = 6

    /// How many pages the layout may hold: `maxPages`, or one fewer without a
    /// Shelf page so the temporary Shelf still has a tab when files are parked.
    var pageLimit: Int { canAdd(.shelf) ? Self.maxPages - 1 : Self.maxPages }

    /// Fixed IDs so the default layout is deterministic (two calls are equal).
    private static func fixedID(_ n: Int) -> UUID {
        UUID(uuidString: String(format: "D0C0FFEE-0000-4000-8000-%012d", n))!
    }

    static var standard: PageLayout {
        func widget(_ n: Int, _ kind: WidgetKind, _ size: WidgetSize, _ column: Int) -> WidgetItem {
            WidgetItem(id: fixedID(n), kind: kind, size: size, position: GridPosition(column: column, row: 0), apps: [])
        }
        var pages = [Page(id: fixedID(1), name: "Home", symbol: "sparkles", content: .widgets([
            widget(101, .nowPlaying, .extraLarge, 0),
            widget(102, .glance, .tall, 3),
        ]))]
        for (i, feature) in Feature.allCases.enumerated() {
            pages.append(Page(id: fixedID(2 + i), name: feature.title, symbol: feature.symbol, content: .feature(feature)))
        }
        return PageLayout(pages: pages)
    }

    // MARK: Pages

    func canAdd(_ feature: Feature) -> Bool {
        !pages.contains { $0.content == .feature(feature) }
    }

    /// True when a page with `content` can be added: its feature isn't on
    /// another page and the page cap allows it. Adding the Shelf may use the
    /// tab otherwise kept for the temporary Shelf.
    func canAddPage(_ content: PageContent) -> Bool {
        if case .feature(let f) = content, !canAdd(f) { return false }
        let limit = content == .feature(.shelf) ? Self.maxPages : pageLimit
        return pages.count < limit
    }

    @discardableResult
    mutating func addPage(name: String, symbol: String, content: PageContent) throws -> Page.ID {
        if case .feature(let f) = content, !canAdd(f) { throw LayoutError.featureAlreadyPresent }
        guard canAddPage(content) else { throw LayoutError.tooManyPages }
        let page = Page(id: UUID(), name: name, symbol: symbol, content: content)
        pages.append(page)
        return page.id
    }

    mutating func removePage(_ id: Page.ID) throws {
        guard let index = pages.firstIndex(where: { $0.id == id }) else { throw LayoutError.notFound }
        guard pages.count > 1 else { throw LayoutError.lastPage }
        pages.remove(at: index)
    }

    mutating func movePage(fromOffsets: IndexSet, toOffset: Int) {
        let moving = fromOffsets.filter { pages.indices.contains($0) }.map { pages[$0] }
        let before = fromOffsets.filter { $0 < toOffset }.count
        for index in fromOffsets.sorted(by: >) where pages.indices.contains(index) { pages.remove(at: index) }
        let target = min(max(toOffset - before, 0), pages.count)
        pages.insert(contentsOf: moving, at: target)
    }

    mutating func renamePage(_ id: Page.ID, to name: String) {
        guard let i = pages.firstIndex(where: { $0.id == id }) else { return }
        pages[i].name = name
    }

    mutating func setSymbol(_ id: Page.ID, _ symbol: String) {
        guard let i = pages.firstIndex(where: { $0.id == id }) else { return }
        pages[i].symbol = symbol
    }

    // MARK: Widgets

    /// Adds a widget. With no `size`, uses the largest supported size that fits
    /// at `position` (or anywhere when `position` is nil). Throws `.pageFull`
    /// when nothing fits anywhere and `.doesNotFit` for an explicit position
    /// that doesn't. The layout is unchanged on failure.
    @discardableResult
    mutating func addWidget(_ kind: WidgetKind, size: WidgetSize? = nil, at position: GridPosition? = nil, to page: Page.ID) throws -> WidgetItem.ID {
        guard let pi = pages.firstIndex(where: { $0.id == page }) else { throw LayoutError.notFound }
        guard case .widgets(var items) = pages[pi].content else { throw LayoutError.doesNotFit }
        if let size, !kind.sizes.contains(size) { throw LayoutError.unsupportedSize }

        let candidates = size.map { [$0] } ?? Array(kind.sizes.reversed())
        var chosen: (WidgetSize, GridPosition)?
        for candidate in candidates {
            if let position {
                if WidgetGrid.fits(candidate, at: position, among: items) { chosen = (candidate, position); break }
            } else if let free = WidgetGrid.firstFree(candidate, among: items) {
                chosen = (candidate, free)
                break
            }
        }
        guard let (finalSize, finalPosition) = chosen else {
            throw position == nil ? LayoutError.pageFull : LayoutError.doesNotFit
        }
        let item = WidgetItem(id: UUID(), kind: kind, size: finalSize, position: finalPosition, apps: [])
        items.append(item)
        pages[pi].content = .widgets(items)
        return item.id
    }

    mutating func removeWidget(_ id: WidgetItem.ID) {
        mutateWidgets { items in items.removeAll { $0.id == id } }
    }

    mutating func moveWidget(_ id: WidgetItem.ID, to position: GridPosition) throws {
        guard let (pi, items, wi) = locate(id) else { throw LayoutError.notFound }
        guard WidgetGrid.fits(items[wi].size, at: position, among: items, ignoring: id) else { throw LayoutError.doesNotFit }
        var updated = items
        updated[wi].position = position
        pages[pi].content = .widgets(updated)
    }

    /// True when `resizeWidget(id, to: size)` would succeed: the widget's
    /// kind comes in `size` and the page has room for it.
    func canResize(_ id: WidgetItem.ID, to size: WidgetSize) -> Bool {
        guard let (_, items, wi) = locate(id), items[wi].kind.sizes.contains(size) else { return false }
        return WidgetGrid.origin(resizing: items[wi], to: size, among: items) != nil
    }

    /// Resizes the widget, in place when the new size fits at its origin.
    /// When it doesn't (the widget sits against the grid's edge or a
    /// neighbour), the widget moves to the nearest spot with room
    /// (`WidgetGrid.origin(resizing:to:among:)`); other widgets never move.
    /// Throws `.noRoomForSize` only when the page has no room for `size`
    /// anywhere. Stored apps are kept, so shrinking then growing doesn't
    /// lose them (apps beyond the size's limit are only hidden).
    mutating func resizeWidget(_ id: WidgetItem.ID, to size: WidgetSize) throws {
        guard let (pi, items, wi) = locate(id) else { throw LayoutError.notFound }
        guard items[wi].kind.sizes.contains(size) else { throw LayoutError.unsupportedSize }
        guard let origin = WidgetGrid.origin(resizing: items[wi], to: size, among: items) else {
            throw LayoutError.noRoomForSize
        }
        var updated = items
        updated[wi].size = size
        updated[wi].position = origin
        pages[pi].content = .widgets(updated)
    }

    /// Stores `apps`, capped at the size's limit or at the number already
    /// stored, whichever is larger: a shrunk widget keeps the apps it hides
    /// (removing one doesn't drop the rest), and only new apps over the
    /// limit are refused.
    mutating func setApps(_ apps: [AppRef], for id: WidgetItem.ID) {
        mutateWidgets { items in
            guard let i = items.firstIndex(where: { $0.id == id }) else { return }
            let cap = max(items[i].kind.appLimit(for: items[i].size), items[i].apps.count)
            items[i].apps = Array(apps.prefix(cap))
        }
    }

    private func locate(_ id: WidgetItem.ID) -> (page: Int, items: [WidgetItem], index: Int)? {
        for (pi, page) in pages.enumerated() {
            if case .widgets(let items) = page.content, let wi = items.firstIndex(where: { $0.id == id }) {
                return (pi, items, wi)
            }
        }
        return nil
    }

    private mutating func mutateWidgets(_ body: (inout [WidgetItem]) -> Void) {
        for pi in pages.indices {
            if case .widgets(var items) = pages[pi].content {
                let before = items
                body(&items)
                if items != before { pages[pi].content = .widgets(items) }
            }
        }
    }

    // MARK: Repair

    /// A sane copy of a possibly hand-edited or corrupt layout: overlapping or
    /// off-grid widgets (and sizes their kind doesn't support) are dropped
    /// keeping the first, apps beyond the kind's largest limit are dropped
    /// (not its current size's: shrinking only hides apps), repeated feature
    /// pages are dropped, pages are capped
    /// at `pageLimit`, an empty result becomes `.standard`, and a repeated page
    /// or widget ID gets a fresh one (the first keeps its ID).
    func normalized() -> PageLayout {
        var seen = Set<Feature>()
        var pageIDs = Set<Page.ID>()
        var widgetIDs = Set<WidgetItem.ID>()
        var result: [Page] = []
        for var page in pages {
            switch page.content {
            case .feature(let f):
                guard seen.insert(f).inserted else { continue }
            case .widgets(let items):
                var kept: [WidgetItem] = []
                for var item in items {
                    guard item.kind.sizes.contains(item.size),
                          WidgetGrid.fits(item.size, at: item.position, among: kept) else { continue }
                    // Capped at the kind's largest size, not the current one,
                    // so apps hidden by shrinking survive a relaunch.
                    item.apps = Array(item.apps.prefix(item.kind.maxAppLimit))
                    if !widgetIDs.insert(item.id).inserted {
                        item.id = UUID()
                        widgetIDs.insert(item.id)
                    }
                    kept.append(item)
                }
                page.content = .widgets(kept)
            }
            if !pageIDs.insert(page.id).inserted {
                page.id = UUID()
                pageIDs.insert(page.id)
            }
            result.append(page)
            if result.count == Self.maxPages { break }
        }
        guard !result.isEmpty else { return .standard }
        if !result.contains(where: { $0.content == .feature(.shelf) }), result.count > Self.maxPages - 1 {
            result.removeLast(result.count - (Self.maxPages - 1))
        }
        var copy = self
        copy.pages = result
        return copy
    }
}

extension PageLayout {
    private enum CodingKeys: String, CodingKey { case version, pages }

    /// A missing `version` (a hand-edited file) means version 1 rather than
    /// a decoding failure that would reset the whole layout.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        pages = try c.decode([Page].self, forKey: .pages)
    }
}
