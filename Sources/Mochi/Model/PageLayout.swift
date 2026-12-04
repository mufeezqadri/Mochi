import Foundation

/// Grid footprint of a widget (columns x rows).
enum WidgetSize: String, CaseIterable, Codable, Hashable, Sendable {
    case small, tall, wide, large, extraLarge, full

    var columns: Int {
        switch self {
        case .small, .tall: 1
        case .wide, .large: 2
        case .extraLarge: 3
        case .full: 4
        }
    }

    var rows: Int {
        switch self {
        case .small, .wide: 1
        case .tall, .large, .extraLarge, .full: 2
        }
    }

    /// Cells covered.
    var area: Int { columns * rows }

    /// Smallest first; a one-row size before the two-row one of the same
    /// area. Every kind lists its sizes in this order (the gallery shows
    /// them so, and growing picks the first that holds enough).
    static let galleryOrder: [WidgetSize] = [.small, .wide, .tall, .large, .extraLarge, .full]
}

/// Everything on a page is a widget, including the Shelf, the Clipboard and
/// the Timer (which used to be whole pages of their own). The case order is
/// the gallery's order: Shelf & Clipboard leads the feature widgets so it
/// reads as the obvious choice. Stored by raw value, so reordering is safe.
enum WidgetKind: String, CaseIterable, Codable, Hashable, Sendable {
    case nowPlaying, glance, clock, nextEvent, shelfAndClipboard, shelf, clipboard, timer, record, battery, appShortcuts, askAI, weather, freeFlow

    var title: String {
        switch self {
        case .nowPlaying: "Now Playing"
        case .glance: "Glance"
        case .clock: "Clock"
        case .nextEvent: "Next Event"
        case .timer: "Timer"
        case .record: "Record"
        case .battery: "Battery"
        case .appShortcuts: "App Shortcuts"
        case .shelf: "Shelf"
        case .clipboard: "Clipboard"
        case .shelfAndClipboard: "Shelf & Clipboard"
        case .askAI: "Ask AI"
        case .weather: "Weather"
        case .freeFlow: "FreeFlow"
        }
    }

    var symbol: String {
        switch self {
        case .nowPlaying: "music.note"
        case .glance: "rectangle.grid.1x2.fill"
        case .clock: "clock.fill"
        case .nextEvent: "calendar"
        case .timer: "timer"
        case .record: "record.circle"
        case .battery: "battery.100"
        case .appShortcuts: "square.grid.2x2.fill"
        case .shelf: "tray.full.fill"
        case .clipboard: "doc.on.clipboard.fill"
        case .shelfAndClipboard: "tray.2.fill"
        case .askAI: "sparkles"
        case .weather: "cloud.sun.fill"
        case .freeFlow: "waveform"
        }
    }

    /// One line for the gallery.
    var blurb: String {
        switch self {
        case .nowPlaying: "Artwork and controls"
        case .glance: "Date and next event"
        case .clock: "The time and day"
        case .nextEvent: "Your next event"
        case .timer: "Countdowns"
        case .record: "Record your screen"
        case .battery: "Charge level"
        case .appShortcuts: "Open your apps"
        case .shelf: "Park files here"
        case .clipboard: "What you copied"
        case .shelfAndClipboard: "Files and copies in one"
        case .askAI: "Type or talk to AI"
        case .weather: "Temperature and the next few hours"
        case .freeFlow: "Dictate anywhere"
        }
    }

    /// Supported sizes, smallest first.
    var sizes: [WidgetSize] {
        switch self {
        case .nowPlaying: [.small, .wide, .tall, .large, .extraLarge, .full]
        case .glance: [.small, .wide, .tall, .large]
        case .clock: [.small, .wide, .tall, .large]
        case .nextEvent: [.small, .wide, .tall, .large]
        case .timer: [.small, .wide, .tall, .large, .full]
        case .record: [.small, .wide, .tall]
        case .battery: [.small, .wide, .tall]
        case .appShortcuts: [.small, .wide, .tall, .large, .extraLarge, .full]
        case .shelf: [.wide, .tall, .large, .extraLarge, .full]
        case .clipboard: [.wide, .tall, .large, .extraLarge, .full]
        case .shelfAndClipboard: [.wide, .tall, .large, .extraLarge, .full]
        case .askAI: [.small, .wide, .tall, .large]
        case .weather: [.small, .wide, .tall, .large]
        case .freeFlow: [.small, .wide, .tall]
        }
    }

    /// Hidden from the gallery while false. Every kind is available now; the
    /// switch stays for kinds that need a later project.
    var isAvailable: Bool { true }

    /// The one-per-layout roles this kind fills: `.shelf`, `.clipboard`, or
    /// both for Shelf & Clipboard. Two Shelves would make "drag a file to the
    /// notch" ambiguous; two Clipboards would show the same history. So no
    /// two placed widgets may share a role.
    var roles: Set<WidgetKind> {
        switch self {
        case .shelf: [.shelf]
        case .clipboard: [.clipboard]
        case .shelfAndClipboard: [.shelf, .clipboard]
        default: []
        }
    }

    /// At most one in the whole layout (it fills a role; see `roles`).
    var isSingleton: Bool { !roles.isEmpty }

    /// Whether a widget of this kind does the job of `kind`: the same kind,
    /// or Shelf & Clipboard standing in for the Shelf or the Clipboard.
    func serves(_ kind: WidgetKind) -> Bool { self == kind || roles.contains(kind) }

    /// The most apps this kind holds at any of its sizes. Stored apps are
    /// kept up to this, so shrinking a widget only hides its extra apps.
    var maxAppLimit: Int { sizes.map(appLimit(for:)).max() ?? 0 }

    /// How many apps an App Shortcuts widget holds at `size`.
    func appLimit(for size: WidgetSize) -> Int {
        guard self == .appShortcuts else { return 0 }
        switch size {
        case .small: return 1
        case .wide, .tall: return 4
        case .large: return 8
        case .extraLarge: return 12
        case .full: return 16
        }
    }
}

struct GridPosition: Codable, Hashable, Sendable {
    var column: Int
    var row: Int

    static let origin = GridPosition(column: 0, row: 0)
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

    init(id: UUID = UUID(), kind: WidgetKind, size: WidgetSize, position: GridPosition, apps: [AppRef] = []) {
        self.id = id
        self.kind = kind
        self.size = size
        self.position = position
        self.apps = apps
    }
}

/// Decodes one element or yields nil, so a single bad widget can't fail the array.
private struct LossyWidget: Decodable {
    var item: WidgetItem?
    init(from decoder: Decoder) throws {
        item = try? WidgetItem(from: decoder)
    }
}

struct Page: Codable, Hashable, Sendable, Identifiable {
    var id: UUID
    var name: String
    var symbol: String
    var widgets: [WidgetItem]

    init(id: UUID = UUID(), name: String, symbol: String, widgets: [WidgetItem] = []) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.widgets = widgets
    }

    /// Fixed ID of the temporary Shelf page shown while files are parked.
    static let temporaryShelfID = UUID(uuidString: "5E1F0000-0000-4000-8000-000000000001")!

    static func temporaryShelf() -> Page {
        fullPage(id: temporaryShelfID, kind: .shelf)
    }

    /// A page holding one Full widget of `kind`, named after it. The widget's
    /// ID is derived from the page's, so building it twice gives equal pages.
    static func fullPage(id: UUID, kind: WidgetKind, name: String? = nil, symbol: String? = nil) -> Page {
        Page(id: id, name: name ?? kind.title, symbol: symbol ?? kind.symbol, widgets: [
            WidgetItem(id: id.derived(), kind: kind, size: .full, position: .origin),
        ])
    }

    /// Whether a widget on the page serves `kind`: Shelf & Clipboard counts
    /// as the Shelf and as the Clipboard.
    func contains(_ kind: WidgetKind) -> Bool { widgets.contains { $0.kind.serves(kind) } }

    // MARK: Coding

    private enum CodingKeys: String, CodingKey { case id, name, symbol, widgets, content }
    /// Version 1 stored `content: {feature: "shelf"}` or `content: {widgets: [...]}`.
    private enum LegacyContentKeys: String, CodingKey { case feature, widgets }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        symbol = try c.decode(String.self, forKey: .symbol)
        if c.contains(.widgets) {
            widgets = try c.decode([LossyWidget].self, forKey: .widgets).compactMap(\.item)
        } else if c.contains(.content) {
            widgets = try Self.migrated(c.nestedContainer(keyedBy: LegacyContentKeys.self, forKey: .content), pageID: id)
        } else {
            widgets = []
        }
    }

    /// A version 1 page's content as widgets. A feature page becomes one
    /// Full widget of that kind (ID derived from the page, so migrating twice
    /// gives the same layout); an unknown feature becomes an empty page
    /// rather than failing the whole layout.
    private static func migrated(_ content: KeyedDecodingContainer<LegacyContentKeys>, pageID: UUID) throws -> [WidgetItem] {
        if content.contains(.feature) {
            let raw = try content.decode(String.self, forKey: .feature)
            let kind: WidgetKind? = switch raw {
            case "shelf": .shelf
            case "clipboard": .clipboard
            case "timer": .timer
            default: nil
            }
            guard let kind else { return [] }
            return [WidgetItem(id: pageID.derived(), kind: kind, size: .full, position: .origin)]
        }
        return try content.decodeIfPresent([LossyWidget].self, forKey: .widgets)?.compactMap(\.item) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(symbol, forKey: .symbol)
        try c.encode(widgets, forKey: .widgets)
    }
}

extension UUID {
    /// A stable second ID made from this one (the last byte flipped), for
    /// the widget a migrated page holds.
    func derived() -> UUID {
        var bytes = uuid
        bytes.15 ^= 0x5A
        return UUID(uuid: bytes)
    }
}

enum LayoutError: Error, Equatable, Sendable {
    case pageFull, doesNotFit, noRoomForSize, onlyOne(WidgetKind), lastPage, tooManyPages, unsupportedSize, notFound
    /// A separate Shelf or Clipboard while Shelf & Clipboard already has it.
    case included(WidgetKind, in: WidgetKind)
    /// Shelf & Clipboard while a separate Shelf or Clipboard is placed.
    case blocked(WidgetKind, by: WidgetKind)

    var message: String {
        switch self {
        case .pageFull: "This page is full. Remove or shrink a widget, or add a page."
        case .doesNotFit: "That spot is taken. Drop it on an empty spot, or onto a widget it can swap with."
        case .noRoomForSize: "There's no room for that size on this page. Move, shrink or remove another widget first."
        case .onlyOne(let kind): "You already have a \(kind.title) widget. Move that one instead."
        case .included(let kind, let owner): "Your \(owner.title) widget already has the \(kind.title). Remove it first to add a separate one."
        case .blocked(let kind, let other): "You already have a \(other.title) widget. Remove it first to add \(kind.title)."
        case .lastPage: "At least one page is required."
        case .tooManyPages: "You can have up to \(PageLayout.maxPages) pages, counting the Shelf."
        case .unsupportedSize: "That widget doesn't come in that size."
        case .notFound: "That item no longer exists."
        }
    }
}

/// The user's ordered pages. All mutations keep the layout valid: no overlaps,
/// nothing off-grid, no two widgets sharing the Shelf's or the Clipboard's
/// role (Shelf & Clipboard has both), between 1 and
/// `maxPages` pages.
struct PageLayout: Codable, Hashable, Sendable {
    /// 3: a separate Shelf and Clipboard were combined into Shelf & Clipboard.
    static let currentVersion = 3

    var version: Int = PageLayout.currentVersion
    var pages: [Page]

    /// Tabs that fit in the header beside the notch.
    static let maxPages = 6

    /// How many pages may be added: `maxPages`, or one fewer without a Shelf
    /// widget so the temporary Shelf still has a tab when files are parked.
    var pageLimit: Int { contains(.shelf) ? Self.maxPages : Self.maxPages - 1 }

    /// Fixed IDs so the default layout is deterministic (two calls are equal).
    private static func fixedID(_ n: Int) -> UUID {
        UUID(uuidString: String(format: "D0C0FFEE-0000-4000-8000-%012d", n))!
    }

    /// Home (Now Playing and Glance), then a Shelf page holding a Full
    /// Shelf & Clipboard and a Timer page holding a Full Timer. Equal to the
    /// version 1 and 2 defaults once migrated (the Shelf page keeps its ID,
    /// name and symbol; the emptied Clipboard page is removed).
    static var standard: PageLayout {
        let home = Page(id: fixedID(1), name: "Home", symbol: "sparkles", widgets: [
            WidgetItem(id: fixedID(101), kind: .nowPlaying, size: .extraLarge, position: .origin),
            WidgetItem(id: fixedID(102), kind: .glance, size: .tall, position: GridPosition(column: 3, row: 0)),
        ])
        return PageLayout(pages: [
            home,
            Page.fullPage(id: fixedID(2), kind: .shelfAndClipboard, name: WidgetKind.shelf.title, symbol: WidgetKind.shelf.symbol),
            Page.fullPage(id: fixedID(4), kind: .timer),
        ])
    }

    // MARK: Queries

    func contains(_ kind: WidgetKind) -> Bool { pages.contains { $0.contains(kind) } }

    /// The first page holding a widget of `kind`.
    func page(containing kind: WidgetKind) -> Page? { pages.first { $0.contains(kind) } }

    func page(_ id: Page.ID) -> Page? { pages.first { $0.id == id } }

    func widget(_ id: WidgetItem.ID) -> WidgetItem? {
        locate(id).map { $0.items[$0.index] }
    }

    /// The page holding the widget.
    func page(of widget: WidgetItem.ID) -> Page? {
        locate(widget).map { pages[$0.page] }
    }

    /// The placed widget that keeps `kind` from being added: one sharing a
    /// role with it (a second Shelf, a Shelf beside Shelf & Clipboard…).
    func blocker(of kind: WidgetKind) -> WidgetItem? {
        guard kind.isSingleton else { return nil }
        for page in pages {
            if let item = page.widgets.first(where: { !$0.kind.roles.isDisjoint(with: kind.roles) }) { return item }
        }
        return nil
    }

    /// Whether another `kind` may be added (no two widgets share a role).
    func canAdd(_ kind: WidgetKind) -> Bool {
        kind.isAvailable && blocker(of: kind) == nil
    }

    /// Why `kind` can't be added because of `blocker`.
    static func singletonError(adding kind: WidgetKind, blocker: WidgetKind) -> LayoutError {
        if blocker == kind { return .onlyOne(kind) }
        if blocker.roles.isSuperset(of: kind.roles) { return .included(kind, in: blocker) }
        return .blocked(kind, by: blocker)
    }

    var canAddPage: Bool { pages.count < pageLimit }

    // MARK: Pages

    @discardableResult
    mutating func addPage(name: String, symbol: String, widgets: [WidgetItem] = []) throws -> Page.ID {
        guard canAddPage else { throw LayoutError.tooManyPages }
        let page = Page(id: UUID(), name: name, symbol: symbol, widgets: widgets)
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

    /// Moves a page one place left (-1) or right (+1); no-op at the ends.
    mutating func shiftPage(_ id: Page.ID, by delta: Int) {
        guard let i = pages.firstIndex(where: { $0.id == id }) else { return }
        let j = i + delta
        guard pages.indices.contains(j) else { return }
        pages.swapAt(i, j)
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
    /// when nothing fits anywhere, `.doesNotFit` for an explicit position
    /// that doesn't, and `.onlyOne` for a second Shelf or Clipboard. The
    /// layout is unchanged on failure.
    @discardableResult
    mutating func addWidget(_ kind: WidgetKind, size: WidgetSize? = nil, at position: GridPosition? = nil, to page: Page.ID) throws -> WidgetItem.ID {
        guard let pi = pages.firstIndex(where: { $0.id == page }) else { throw LayoutError.notFound }
        if let size, !kind.sizes.contains(size) { throw LayoutError.unsupportedSize }
        if let blocker = blocker(of: kind) { throw Self.singletonError(adding: kind, blocker: blocker.kind) }
        let items = pages[pi].widgets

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
        let item = WidgetItem(kind: kind, size: finalSize, position: finalPosition)
        pages[pi].widgets.append(item)
        return item.id
    }

    /// What making room for a new widget on a full page does: some widgets
    /// drop to a smaller size (each keeps its top-left origin) and the new
    /// one takes the freed cells.
    struct MakeRoomPlan: Equatable, Sendable {
        struct Resize: Equatable, Sendable {
            var id: WidgetItem.ID
            var kind: WidgetKind
            var from: WidgetSize
            var to: WidgetSize
        }
        var resizes: [Resize]
        var size: WidgetSize
        var position: GridPosition
    }

    /// The smallest change that makes room for `kind` on the page by
    /// shrinking others to sizes their kind supports, or nil when even
    /// shrinking everything leaves no room. A shrunk widget keeps its
    /// top-left origin and only gives up cells (never needs to move). Fewest
    /// widgets shrunk first, then the fewest cells given up, then the new
    /// widget at its smallest size (`size` when given), so the page is
    /// disturbed least; ties go to the earliest spot, then to the earlier
    /// widgets staying larger. Doesn't check singleton rules.
    func makeRoomPlan(adding kind: WidgetKind, size: WidgetSize? = nil, on page: Page.ID) -> MakeRoomPlan? {
        guard let items = self.page(page)?.widgets else { return nil }
        if let size, !kind.sizes.contains(size) { return nil }
        let wanted = size.map { [$0] } ?? kind.sizes.sorted { $0.area < $1.area }
        // Per widget: its own size first, then each smaller size whose
        // cells lie inside the current ones.
        let options: [[WidgetSize]] = items.map { item in
            [item.size] + item.kind.sizes
                .filter { $0.columns <= item.size.columns && $0.rows <= item.size.rows && $0.area < item.size.area }
                .sorted { $0.area > $1.area }
        }
        var best: (key: [Int], plan: MakeRoomPlan)?
        var chosen = items.map(\.size)
        func search(_ i: Int) {
            if i == items.count {
                var trial = items
                var shrunk = 0, lost = 0
                for (n, size) in chosen.enumerated() {
                    trial[n].size = size
                    if size != items[n].size { shrunk += 1; lost += items[n].size.area - size.area }
                }
                for candidate in wanted {
                    guard let spot = WidgetGrid.firstFree(candidate, among: trial) else { continue }
                    let key = [shrunk, lost, candidate.area, spot.row, spot.column] + chosen.map { -$0.area }
                    if best.map({ key.lexicographicallyPrecedes($0.key) }) ?? true {
                        let resizes = items.indices.filter { chosen[$0] != items[$0].size }.map {
                            MakeRoomPlan.Resize(id: items[$0].id, kind: items[$0].kind, from: items[$0].size, to: chosen[$0])
                        }
                        best = (key, MakeRoomPlan(resizes: resizes, size: candidate, position: spot))
                    }
                    break
                }
                return
            }
            for option in options[i] {
                chosen[i] = option
                search(i + 1)
            }
        }
        search(0)
        return best?.plan
    }

    /// Adds `kind` the way `makeRoomPlan` says, resizing and placing in one
    /// change. Throws `.pageFull` when there is no plan and the singleton
    /// error first, like `addWidget`; the layout is unchanged on failure.
    @discardableResult
    mutating func addWidgetMakingRoom(_ kind: WidgetKind, size: WidgetSize? = nil, to page: Page.ID) throws -> (id: WidgetItem.ID, plan: MakeRoomPlan) {
        guard let pi = pages.firstIndex(where: { $0.id == page }) else { throw LayoutError.notFound }
        if let size, !kind.sizes.contains(size) { throw LayoutError.unsupportedSize }
        if let blocker = blocker(of: kind) { throw Self.singletonError(adding: kind, blocker: blocker.kind) }
        guard let plan = makeRoomPlan(adding: kind, size: size, on: page) else { throw LayoutError.pageFull }
        for resize in plan.resizes {
            if let wi = pages[pi].widgets.firstIndex(where: { $0.id == resize.id }) { pages[pi].widgets[wi].size = resize.to }
        }
        let item = WidgetItem(kind: kind, size: plan.size, position: plan.position)
        pages[pi].widgets.append(item)
        return (item.id, plan)
    }

    mutating func removeWidget(_ id: WidgetItem.ID) {
        for pi in pages.indices where pages[pi].widgets.contains(where: { $0.id == id }) {
            pages[pi].widgets.removeAll { $0.id == id }
        }
    }

    /// Moves the widget on its page. When `position` overlaps exactly one
    /// other widget and each fits in the other's place, the two swap
    /// (see `WidgetGrid.placement`); otherwise throws `.doesNotFit`.
    mutating func moveWidget(_ id: WidgetItem.ID, to position: GridPosition) throws {
        guard let (pi, items, wi) = locate(id) else { throw LayoutError.notFound }
        switch WidgetGrid.placement(moving: items[wi], to: position, among: items) {
        case .move:
            pages[pi].widgets[wi].position = position
        case .swap(let other, let otherPosition):
            pages[pi].widgets[wi].position = position
            if let oi = items.firstIndex(where: { $0.id == other }) {
                pages[pi].widgets[oi].position = otherPosition
            }
        case .blocked:
            throw LayoutError.doesNotFit
        }
    }

    /// Moves the widget to another page, in the first free spot at its own
    /// size, else at the largest smaller size its kind comes in. Throws
    /// `.pageFull` when the page has no room for any of them.
    mutating func moveWidget(_ id: WidgetItem.ID, toPage target: Page.ID) throws {
        guard let (pi, items, wi) = locate(id) else { throw LayoutError.notFound }
        guard let ti = pages.firstIndex(where: { $0.id == target }) else { throw LayoutError.notFound }
        guard ti != pi else { return }
        var item = items[wi]
        let sizes = [item.size] + item.kind.sizes.filter { $0.area < item.size.area }.reversed()
        for size in sizes {
            if let free = WidgetGrid.firstFree(size, among: pages[ti].widgets) {
                item.size = size
                item.position = free
                pages[pi].widgets.remove(at: wi)
                pages[ti].widgets.append(item)
                return
            }
        }
        throw LayoutError.pageFull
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
        pages[pi].widgets[wi].size = size
        pages[pi].widgets[wi].position = origin
    }

    /// Resizes the widget at an explicit origin (the resize grip keeps the
    /// top-leading corner put). Throws `.noRoomForSize` when it doesn't fit.
    mutating func resizeWidget(_ id: WidgetItem.ID, to size: WidgetSize, at origin: GridPosition) throws {
        guard let (pi, items, wi) = locate(id) else { throw LayoutError.notFound }
        guard items[wi].kind.sizes.contains(size) else { throw LayoutError.unsupportedSize }
        guard WidgetGrid.fits(size, at: origin, among: items, ignoring: id) else { throw LayoutError.noRoomForSize }
        pages[pi].widgets[wi].size = size
        pages[pi].widgets[wi].position = origin
    }

    /// Stores `apps`, capped at the size's limit or at the number already
    /// stored, whichever is larger: a shrunk widget keeps the apps it hides
    /// (removing one doesn't drop the rest), and only new apps over the
    /// limit are refused.
    mutating func setApps(_ apps: [AppRef], for id: WidgetItem.ID) {
        guard let (pi, items, wi) = locate(id) else { return }
        let cap = max(items[wi].kind.appLimit(for: items[wi].size), items[wi].apps.count)
        pages[pi].widgets[wi].apps = Array(apps.prefix(cap))
    }

    private func locate(_ id: WidgetItem.ID) -> (page: Int, items: [WidgetItem], index: Int)? {
        for (pi, page) in pages.enumerated() {
            if let wi = page.widgets.firstIndex(where: { $0.id == id }) {
                return (pi, page.widgets, wi)
            }
        }
        return nil
    }

    // MARK: Empty pages

    /// Pages with no widgets, in order.
    var emptyPageIDs: [Page.ID] { pages.filter(\.widgets.isEmpty).map(\.id) }

    /// A copy without empty pages. When every page is empty, the first stays
    /// (a layout always has a page; the notch hints how to fill it).
    func removingEmptyPages() -> PageLayout {
        var copy = self
        let kept = pages.filter { !$0.widgets.isEmpty }
        copy.pages = kept.isEmpty ? Array(pages.prefix(1)) : kept
        return copy
    }

    // MARK: Migration

    /// Version 3: a layout holding both a separate Shelf and a separate
    /// Clipboard gets one Shelf & Clipboard instead. It takes the Shelf's
    /// place (and ID) at the largest size that fits at the Shelf's origin
    /// once the Clipboard is gone; the Clipboard widget is removed (its page
    /// stays, perhaps empty, for `removingEmptyPages`). Any other layout is
    /// returned unchanged.
    func combiningShelfAndClipboard() -> PageLayout {
        guard let shelf = locate(kind: .shelf), let clip = locate(kind: .clipboard) else { return self }
        var copy = self
        copy.pages[clip.page].widgets.remove(at: clip.index)
        let si = copy.pages[shelf.page].widgets.firstIndex { $0.id == shelf.item.id }!
        let items = copy.pages[shelf.page].widgets
        let sizes = WidgetKind.shelfAndClipboard.sizes.reversed()
        let size = sizes.first { WidgetGrid.fits($0, at: shelf.item.position, among: items, ignoring: shelf.item.id) }
            ?? shelf.item.size
        copy.pages[shelf.page].widgets[si].kind = .shelfAndClipboard
        copy.pages[shelf.page].widgets[si].size = size
        return copy
    }

    private func locate(kind: WidgetKind) -> (page: Int, index: Int, item: WidgetItem)? {
        for (pi, page) in pages.enumerated() {
            if let wi = page.widgets.firstIndex(where: { $0.kind == kind }) { return (pi, wi, page.widgets[wi]) }
        }
        return nil
    }

    // MARK: Repair

    /// A sane copy of a possibly hand-edited or corrupt layout: overlapping or
    /// off-grid widgets (and sizes their kind doesn't support) are dropped
    /// keeping the first, a widget sharing a role with an earlier one (a
    /// second Shelf, a Clipboard after Shelf & Clipboard) is dropped, apps beyond
    /// the kind's largest limit are dropped (not its current size's:
    /// shrinking only hides apps), pages are capped at `maxPages`, an empty
    /// result becomes `.standard`, and a repeated page or widget ID gets a
    /// fresh one (the first keeps its ID). Never drops a page for the
    /// temporary Shelf's sake: that only limits adding pages.
    func normalized() -> PageLayout {
        var roles = Set<WidgetKind>()
        var pageIDs = Set<Page.ID>()
        var widgetIDs = Set<WidgetItem.ID>()
        var result: [Page] = []
        for var page in pages {
            var kept: [WidgetItem] = []
            for var item in page.widgets {
                guard item.kind.sizes.contains(item.size),
                      WidgetGrid.fits(item.size, at: item.position, among: kept) else { continue }
                guard roles.isDisjoint(with: item.kind.roles) else { continue }
                roles.formUnion(item.kind.roles)
                // Capped at the kind's largest size, not the current one,
                // so apps hidden by shrinking survive a relaunch.
                item.apps = Array(item.apps.prefix(item.kind.maxAppLimit))
                if !widgetIDs.insert(item.id).inserted {
                    item.id = UUID()
                    widgetIDs.insert(item.id)
                }
                kept.append(item)
            }
            page.widgets = kept
            if !pageIDs.insert(page.id).inserted {
                page.id = UUID()
                pageIDs.insert(page.id)
            }
            result.append(page)
            if result.count == Self.maxPages { break }
        }
        guard !result.isEmpty else { return .standard }
        var copy = self
        copy.version = Self.currentVersion
        copy.pages = result
        return copy
    }
}

extension PageLayout {
    private enum CodingKeys: String, CodingKey { case version, pages }

    /// A missing `version` (a hand-edited file) means version 1 rather than
    /// a decoding failure that would reset the whole layout. Version 1 pages
    /// are migrated as they decode (see `Page.init(from:)`).
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        pages = try c.decode([Page].self, forKey: .pages)
    }
}
