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

    func resize(widget id: WidgetItem.ID, to size: WidgetSize) {
        edit { try $0.resizeWidget(id, to: size) }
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

    static func appLimitMessage(_ limit: Int) -> String {
        "This widget holds \(limit) app\(limit == 1 ? "" : "s") at this size. Make it bigger to add more."
    }

    /// Adds the `.app` bundles among `urls` (others and duplicates are
    /// skipped), up to the widget's limit for its size. A full widget
    /// refuses them with the limit message.
    func addApps(_ urls: [URL], to id: WidgetItem.ID) {
        message = nil
        guard let item = item(id) else { return }
        let limit = item.kind.appLimit(for: item.size)
        guard !Self.isFull(item) else {
            message = Self.appLimitMessage(limit)
            return
        }
        var apps = item.apps
        for url in urls {
            guard let ref = AppShortcuts.makeRef(for: url) else { continue }
            let duplicate = apps.contains { app in
                if let a = app.bundleID, let b = ref.bundleID { return a == b }
                return app.path == ref.path
            }
            if !duplicate { apps.append(ref) }
        }
        guard apps != item.apps else { return }
        edit { $0.setApps(apps, for: id) }
        if apps.count > limit { message = Self.appLimitMessage(limit) }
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
