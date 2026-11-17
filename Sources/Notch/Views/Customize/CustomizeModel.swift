import Foundation
import Observation

/// The Customize Notch editor's state and intents. Every edit goes through
/// `LayoutStore.update`, so a rejected edit leaves the layout untouched and
/// shows its reason in `message` until the next action.
@MainActor
@Observable
final class CustomizeModel {
    static let shelfRemovedNote = "You can still drag files to the notch. The Shelf will appear while it holds files."
    static let newPageSymbol = "square.grid.2x2.fill"
    /// Prefix of the drag payload for a widget already on the page.
    static let movePrefix = "move:"

    let store: LayoutStore
    /// The page shown in the preview. Falls back to the first page (`page`).
    var selectedPage: Page.ID?
    var selectedWidget: WidgetItem.ID?
    /// Why the last edit was rejected. Cleared by the next action.
    private(set) var message: String?
    /// Shown under the page list after the Shelf page is removed.
    private(set) var note: String?
    /// The widget cell last under the pointer (set by hovering a placed
    /// widget, so it holds the grab point when a drag starts). A move drop
    /// subtracts it so the widget keeps the cell it was grabbed by.
    @ObservationIgnored private(set) var grab: (widget: WidgetItem.ID, offset: GridPosition)?

    init(store: LayoutStore) {
        self.store = store
        // Open where a widget can actually be added (the standard Home is
        // full), else on the first page.
        let roomy = store.layout.pages.first { page in
            guard case .widgets(let items) = page.content else { return false }
            return WidgetGrid.firstFree(.small, among: items) != nil
        }
        selectedPage = (roomy ?? store.layout.pages.first)?.id
        // Opened with the Shelf page already gone: say where the Shelf went.
        if store.layout.canAdd(.shelf) { note = Self.shelfRemovedNote }
    }

    // MARK: Derived

    var pages: [Page] { store.layout.pages }

    /// The page in the preview: the selected one, or the first.
    var page: Page? {
        pages.first { $0.id == selectedPage } ?? pages.first
    }

    /// The selected widget, if it is on the previewed page.
    var widget: WidgetItem? {
        guard let page, case .widgets(let items) = page.content else { return nil }
        return items.first { $0.id == selectedWidget }
    }

    var galleryKinds: [WidgetKind] { WidgetKind.allCases.filter(\.isAvailable) }

    /// Features without a page of their own.
    var addableFeatures: [Feature] { Feature.allCases.filter { store.layout.canAdd($0) } }

    var canAddWidgetPage: Bool { store.layout.canAddPage(.widgets([])) }

    /// The feature has no page and the page cap leaves room for it.
    func canAdd(_ feature: Feature) -> Bool { store.layout.canAddPage(.feature(feature)) }

    // MARK: Pages

    func selectPage(_ id: Page.ID) {
        message = nil
        guard selectedPage != id else { return }
        selectedPage = id
        selectedWidget = nil
    }

    func addWidgetPage() {
        let name = "Page \(pages.count + 1)"
        edit { layout in
            let id = try layout.addPage(name: name, symbol: Self.newPageSymbol, content: .widgets([]))
            selectedPage = id
            selectedWidget = nil
        }
    }

    func addFeaturePage(_ feature: Feature) {
        edit { layout in
            let id = try layout.addPage(name: feature.title, symbol: feature.symbol, content: .feature(feature))
            selectedPage = id
            selectedWidget = nil
        }
        if feature == .shelf, !store.layout.canAdd(.shelf) { note = nil }
    }

    func removePage(_ id: Page.ID) {
        let wasShelf = pages.first { $0.id == id }?.content == .feature(.shelf)
        edit { try $0.removePage(id) }
        guard !pages.contains(where: { $0.id == id }) else { return }
        if wasShelf { note = Self.shelfRemovedNote }
        if selectedPage == id || page == nil {
            selectedPage = pages.first?.id
            selectedWidget = nil
        }
    }

    func movePages(fromOffsets: IndexSet, toOffset: Int) {
        edit { $0.movePage(fromOffsets: fromOffsets, toOffset: toOffset) }
    }

    /// A blank name is ignored (the page keeps its name).
    func rename(_ id: Page.ID, to name: String) {
        message = nil
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let current = pages.first(where: { $0.id == id })?.name,
              current != trimmed else { return }
        edit { $0.renamePage(id, to: trimmed) }
    }

    func setSymbol(_ id: Page.ID, _ symbol: String) {
        edit { $0.setSymbol(id, symbol) }
    }

    // MARK: Widgets

    /// Adds `kind` to the previewed page at the cell `position`: in the
    /// largest size that fits with its origin clamped onto the grid (so a
    /// 2-row widget dropped on the bottom row starts on the top row), else
    /// wherever it fits on the page.
    func drop(kind: WidgetKind, at position: GridPosition) {
        guard let pageID = page?.id, case .widgets(let items)? = page?.content else { return }
        edit { layout in
            for size in kind.sizes.reversed() {
                let origin = WidgetGrid.clampedOrigin(position, for: size)
                if WidgetGrid.fits(size, at: origin, among: items) {
                    selectedWidget = try layout.addWidget(kind, size: size, at: origin, to: pageID)
                    return
                }
            }
            selectedWidget = try layout.addWidget(kind, to: pageID)
        }
    }

    /// Adds `kind` wherever it fits on the previewed page (a gallery click).
    func add(kind: WidgetKind) {
        guard let pageID = page?.id else { return }
        edit { layout in
            selectedWidget = try layout.addWidget(kind, to: pageID)
        }
    }

    func move(widget id: WidgetItem.ID, to position: GridPosition) {
        edit { try $0.moveWidget(id, to: position) }
    }

    /// Resizes the widget; it may move to the nearest spot with room for
    /// the new size (see `PageLayout.resizeWidget`).
    func resize(widget id: WidgetItem.ID, to size: WidgetSize) {
        edit { try $0.resizeWidget(id, to: size) }
    }

    /// Whether the page has room for the widget at `size`. The size control
    /// dims the sizes that have none.
    func canResize(widget id: WidgetItem.ID, to size: WidgetSize) -> Bool {
        store.layout.canResize(id, to: size)
    }

    /// Selects a widget on the previewed page (nil for none). Like every
    /// action, it clears the last rejection's reason.
    func select(widget id: WidgetItem.ID?) {
        message = nil
        selectedWidget = id
    }

    func remove(widget id: WidgetItem.ID) {
        edit { $0.removeWidget(id) }
        if selectedWidget == id { selectedWidget = nil }
    }

    /// Records which of `widget`'s cells is under the pointer (see `grab`).
    func hover(widget id: WidgetItem.ID, offset: GridPosition) {
        grab = (id, offset)
    }

    /// A drop on the preview's grid: a gallery kind's raw value, or
    /// `"move:<uuid>"` for a widget already on the page. A moved widget keeps
    /// the cell it was grabbed by under the drop cell (`grab`), and its
    /// origin is clamped so it stays on the grid. Returns whether the payload
    /// was understood (a rejected edit still shows its `message`).
    @discardableResult
    func handleDrop(_ payload: String, at cell: GridPosition) -> Bool {
        if payload.hasPrefix(Self.movePrefix) {
            guard let id = UUID(uuidString: String(payload.dropFirst(Self.movePrefix.count))),
                  case .widgets(let items)? = page?.content,
                  let item = items.first(where: { $0.id == id }) else { return false }
            let offset = grab.flatMap { $0.widget == id ? $0.offset : nil } ?? GridPosition(column: 0, row: 0)
            let origin = WidgetGrid.clampedOrigin(
                GridPosition(column: cell.column - offset.column, row: cell.row - offset.row),
                for: item.size
            )
            selectedWidget = id
            if origin != item.position { move(widget: id, to: origin) }
            return true
        }
        guard let kind = WidgetKind(rawValue: payload), kind.isAvailable else { return false }
        drop(kind: kind, at: cell)
        return true
    }

    // MARK: App Shortcuts

    /// Whether `item` already holds as many apps as its size shows (a shrunk
    /// widget may hold more, hidden).
    static func isFull(_ item: WidgetItem) -> Bool {
        item.apps.count >= item.kind.appLimit(for: item.size)
    }

    /// Why a widget holding `limit` apps takes no more: it is already the
    /// largest size (`largest`), or the page has no room to grow it.
    static func appLimitMessage(_ limit: Int, largest: Bool) -> String {
        let apps = "\(limit) app\(limit == 1 ? "" : "s")"
        return largest
            ? "An App Shortcuts widget holds up to \(apps)."
            : "This widget holds \(apps) at this size, and the page has no room to make it bigger. Move or remove a widget next to it."
    }

    /// The size `item` takes to show `count` apps: its own when they fit,
    /// else the smallest bigger size with room on the page that holds them
    /// all, else the biggest with room (its own when it can't grow).
    private func size(of item: WidgetItem, holding count: Int) -> WidgetSize {
        let kind = item.kind
        let current = kind.appLimit(for: item.size)
        guard count > current else { return item.size }
        let bigger = kind.sizes
            .filter { kind.appLimit(for: $0) > current && store.layout.canResize(item.id, to: $0) }
            .sorted { kind.appLimit(for: $0) < kind.appLimit(for: $1) }
        return bigger.first { kind.appLimit(for: $0) >= count } ?? bigger.last ?? item.size
    }

    /// Whether the widget can take one more app: it has a free slot, or the
    /// page has room to grow it to a size that does.
    func canAddApps(to id: WidgetItem.ID) -> Bool {
        guard let item = item(id) else { return false }
        if !Self.isFull(item) { return true }
        let grown = size(of: item, holding: item.apps.count + 1)
        return item.kind.appLimit(for: grown) > item.apps.count
    }

    /// Shows why the widget takes no more apps (the Add App… button on a
    /// widget that can't; a disabled button would give no reason).
    func explainAppLimit(for id: WidgetItem.ID) {
        message = nil
        guard let item = item(id), !canAddApps(to: id) else { return }
        let limit = item.kind.appLimit(for: item.size)
        message = Self.appLimitMessage(limit, largest: limit >= item.kind.maxAppLimit)
    }

    /// Adds the `.app` bundles among `urls` (others and duplicates are
    /// skipped). A widget already full at its size grows to the smallest
    /// size that holds them, when the page has room (a Small App Shortcuts
    /// widget holds one app, so it must grow to take a second). Apps beyond
    /// what it can hold are left out, with the reason in `message`. Returns
    /// whether any app was added.
    @discardableResult
    func addApps(_ urls: [URL], to id: WidgetItem.ID) -> Bool {
        message = nil
        guard let item = item(id) else { return false }
        var apps = item.apps
        for url in urls {
            guard let ref = AppShortcuts.makeRef(for: url) else { continue }
            let duplicate = apps.contains { app in
                if let a = app.bundleID, let b = ref.bundleID { return a == b }
                return app.path == ref.path
            }
            if !duplicate { apps.append(ref) }
        }
        guard apps != item.apps else { return false }
        let target = size(of: item, holding: apps.count)
        let limit = item.kind.appLimit(for: target)
        let reason = Self.appLimitMessage(limit, largest: limit >= item.kind.maxAppLimit)
        // Full and unable to grow: nothing new would be stored.
        guard limit > item.apps.count else {
            message = reason
            return false
        }
        edit { layout in
            if target != item.size { try layout.resizeWidget(id, to: target) }
            layout.setApps(apps, for: id)
        }
        if message == nil, apps.count > limit { message = reason }
        return self.item(id)?.apps != item.apps
    }

    func removeApp(at index: Int, from id: WidgetItem.ID) {
        guard let item = item(id), item.apps.indices.contains(index) else { return }
        var apps = item.apps
        apps.remove(at: index)
        edit { $0.setApps(apps, for: id) }
    }

    // MARK: Helpers

    private func item(_ id: WidgetItem.ID) -> WidgetItem? {
        for page in pages {
            if case .widgets(let items) = page.content, let item = items.first(where: { $0.id == id }) {
                return item
            }
        }
        return nil
    }

    /// Runs `change` transactionally; a thrown `LayoutError` becomes `message`.
    private func edit(_ change: (inout PageLayout) throws -> Void) {
        message = nil
        do {
            try store.update(change)
        } catch let error as LayoutError {
            message = error.message
        } catch {
            message = error.localizedDescription
        }
    }
}
