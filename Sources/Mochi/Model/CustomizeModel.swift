import Foundation
import Observation

/// One editing session in the notch (edit mode): which page and widget are
/// selected, and every edit intent. Every edit goes through
/// `LayoutStore.update`, so a rejected edit leaves the layout untouched and
/// shows its reason in `message` until the next action.
@MainActor
@Observable
final class CustomizeModel {
    static let shelfRemovedNote = "You can still drag files to the notch. The Shelf will appear while it holds files."
    static let newPageSymbol = "square.grid.2x2.fill"

    let store: LayoutStore
    /// The page being edited. Falls back to the first page (`page`).
    var selectedPage: Page.ID?
    var selectedWidget: WidgetItem.ID?
    /// Why the last edit was rejected. Cleared by the next action.
    private(set) var message: String?
    /// Said after the Shelf widget is removed (where dropped files go now).
    private(set) var note: String?
    /// Said after an add shrank other widgets to fit (shown even while the
    /// new widget is selected, unlike `note`). Cleared by the next action.
    private(set) var madeRoomNote: String?
    /// Set when the edited page is full and shrinking can't make room: the
    /// tray offers "Add to a new page" for this widget. Cleared by the next
    /// action.
    private(set) var newPageOffer: NewPageOffer?

    struct NewPageOffer: Equatable {
        var kind: WidgetKind
        var size: WidgetSize?
    }

    /// Starts on `page` when given (the page the notch was showing), else
    /// on the first page with room for a widget, else the first page.
    init(store: LayoutStore, page: Page.ID? = nil, widget: WidgetItem.ID? = nil) {
        self.store = store
        if let page, store.layout.page(page) != nil {
            selectedPage = page
        } else {
            let roomy = store.layout.pages.first { WidgetGrid.firstFree(.small, among: $0.widgets) != nil }
            selectedPage = (roomy ?? store.layout.pages.first)?.id
        }
        if let widget, let owner = store.layout.page(of: widget) {
            selectedPage = owner.id
            selectedWidget = widget
        }
        if !store.layout.contains(.shelf) { note = Self.shelfRemovedNote }
    }

    // MARK: Derived

    var pages: [Page] { store.layout.pages }

    /// The page being edited: the selected one, or the first.
    var page: Page? {
        pages.first { $0.id == selectedPage } ?? pages.first
    }

    /// The selected widget, if it is on the edited page.
    var widget: WidgetItem? {
        page?.widgets.first { $0.id == selectedWidget }
    }

    var galleryKinds: [WidgetKind] { WidgetKind.allCases.filter(\.isAvailable) }

    var canAddPage: Bool { store.layout.canAddPage }

    /// The page holding the widget that keeps `kind` out: the Shelf or
    /// Clipboard already placed, or Shelf & Clipboard, which counts as both
    /// (nil for kinds that may repeat, and while nothing blocks it).
    func placedPage(of kind: WidgetKind) -> Page? {
        store.layout.blocker(of: kind).flatMap { store.layout.page(of: $0.id) }
    }

    /// The gallery card's short note for a blocked one-per-layout kind:
    /// "on Home" for itself, "in Shelf & Clipboard" when that tile has its
    /// role, "Shelf on Home" when a separate one keeps Shelf & Clipboard out.
    func placedLabel(of kind: WidgetKind) -> String? {
        guard let blocker = store.layout.blocker(of: kind),
              let page = store.layout.page(of: blocker.id) else { return nil }
        if blocker.kind == kind { return "on \(page.name)" }
        if blocker.kind.roles.isSuperset(of: kind.roles) { return "in \(blocker.kind.title)" }
        return "\(blocker.kind.title) on \(page.name)"
    }

    /// Why `kind` can't be added anywhere (it is one per layout and it, or
    /// a widget sharing its role, is placed), or nil.
    func singletonReason(for kind: WidgetKind) -> String? {
        guard let blocker = store.layout.blocker(of: kind),
              let page = store.layout.page(of: blocker.id) else { return nil }
        if blocker.kind == kind {
            return "The \(kind.title) is already on \(page.name). Select it there to move it."
        }
        if blocker.kind.roles.isSuperset(of: kind.roles) {
            return "Shelf & Clipboard on \(page.name) already has the \(kind.title). Remove it first to add a separate one."
        }
        return "The \(blocker.kind.title) is on \(page.name). Remove it first to add \(kind.title)."
    }

    /// Whether `kind` at `size` can go on the edited page right now.
    func canAdd(_ kind: WidgetKind, size: WidgetSize) -> Bool {
        guard let page, store.layout.canAdd(kind), kind.sizes.contains(size) else { return false }
        return WidgetGrid.firstFree(size, among: page.widgets) != nil
    }

    // MARK: Pages

    func selectPage(_ id: Page.ID) {
        message = nil
        newPageOffer = nil
        madeRoomNote = nil
        guard selectedPage != id else { return }
        selectedPage = id
        selectedWidget = nil
    }

    /// Adds an empty page named "Page N" (the first N not already taken).
    func addWidgetPage() {
        let name = nextPageName()
        edit { layout in
            let id = try layout.addPage(name: name, symbol: Self.newPageSymbol)
            selectedPage = id
            selectedWidget = nil
        }
    }

    private func nextPageName() -> String {
        let names = Set(pages.map(\.name))
        let n = ((pages.count + 1)...).first { !names.contains("Page \($0)") } ?? pages.count + 1
        return "Page \(n)"
    }

    func removePage(_ id: Page.ID) {
        let hadShelf = store.layout.contains(.shelf)
        edit { try $0.removePage(id) }
        guard !pages.contains(where: { $0.id == id }) else { return }
        if hadShelf, !store.layout.contains(.shelf) { note = Self.shelfRemovedNote }
        if selectedPage == id || page == nil {
            selectedPage = pages.first?.id
            selectedWidget = nil
        }
    }

    func movePages(fromOffsets: IndexSet, toOffset: Int) {
        edit { $0.movePage(fromOffsets: fromOffsets, toOffset: toOffset) }
    }

    /// Moves the page one place left (-1) or right (+1).
    func shiftPage(_ id: Page.ID, by delta: Int) {
        edit { $0.shiftPage(id, by: delta) }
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

    /// Adds `kind` to the edited page at the cell `position`: in the largest
    /// size that fits with its origin clamped onto the grid (so a 2-row
    /// widget dropped on the bottom row starts on the top row), else
    /// wherever it fits on the page.
    func drop(kind: WidgetKind, at position: GridPosition) {
        guard let page else { return }
        let items = page.widgets
        addMakingRoom(kind, size: nil, to: page.id) { layout in
            for size in kind.sizes.reversed() {
                let origin = WidgetGrid.clampedOrigin(position, for: size)
                if WidgetGrid.fits(size, at: origin, among: items) {
                    return try layout.addWidget(kind, size: size, at: origin, to: page.id)
                }
            }
            return try layout.addWidget(kind, to: page.id)
        }
    }

    /// Adds `kind` wherever it fits on the edited page: at `size` when given
    /// (a click on one of the gallery's miniatures), else the largest size
    /// with room. A full page shrinks other widgets to make room when that
    /// works (see `PageLayout.makeRoomPlan`) and says so in `note`; when it
    /// can't, `newPageOffer` lets the tray add the widget to a new page.
    func add(kind: WidgetKind, size: WidgetSize? = nil) {
        guard let pageID = page?.id else { return }
        addMakingRoom(kind, size: size, to: pageID) { try $0.addWidget(kind, size: size, to: pageID) }
    }

    /// Runs `direct` (a plain add); when it throws `.pageFull`, falls back to
    /// making room in the same single edit. Singleton and size errors come
    /// out of `direct` first, so they still win.
    private func addMakingRoom(_ kind: WidgetKind, size: WidgetSize?, to pageID: Page.ID,
                               direct: (inout PageLayout) throws -> WidgetItem.ID) {
        var madeRoom: String?
        edit { layout in
            do {
                selectedWidget = try direct(&layout)
            } catch LayoutError.pageFull {
                let (id, plan) = try layout.addWidgetMakingRoom(kind, size: size, to: pageID)
                selectedWidget = id
                madeRoom = Self.madeRoomText(plan, adding: kind)
            }
        }
        if let madeRoom, message == nil {
            madeRoomNote = madeRoom
        } else if message == LayoutError.pageFull.message, canAddPage {
            newPageOffer = NewPageOffer(kind: kind, size: size)
        }
    }

    /// "Made Now Playing smaller to fit Clock."
    static func madeRoomText(_ plan: PageLayout.MakeRoomPlan, adding kind: WidgetKind) -> String {
        var names: [String] = []
        for title in plan.resizes.map(\.kind.title) where !names.contains(title) { names.append(title) }
        let list = names.count > 1 ? names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1] : names.first ?? ""
        return "Made \(list) smaller to fit \(kind.title)."
    }

    /// Takes the offer in `newPageOffer`: a new page holding the widget,
    /// selected. One edit, so a failure leaves everything as it was.
    func addToNewPage() {
        guard let offer = newPageOffer else { return }
        let name = nextPageName()
        edit { layout in
            let id = try layout.addPage(name: name, symbol: Self.newPageSymbol)
            selectedWidget = try layout.addWidget(offer.kind, size: offer.size, to: id)
            selectedPage = id
        }
    }

    /// Places `kind` at `size` with its origin at `origin` (a miniature
    /// dragged from the gallery onto the page).
    func place(kind: WidgetKind, size: WidgetSize, at origin: GridPosition) {
        guard let pageID = page?.id else { return }
        edit { layout in
            selectedWidget = try layout.addWidget(kind, size: size, at: origin, to: pageID)
        }
    }

    /// Moves the widget on its page, swapping with the widget already there
    /// when they fit in each other's place.
    func move(widget id: WidgetItem.ID, to position: GridPosition) {
        edit { try $0.moveWidget(id, to: position) }
    }

    /// One grid step, for VoiceOver's move actions. A blocked step leaves the
    /// layout alone and puts the reason in `message`.
    func nudge(widget id: WidgetItem.ID, _ direction: WidgetNudge) {
        guard let item = store.layout.widget(id) else { return }
        guard let target = direction.moved(item.position, size: item.size) else {
            message = direction.edgeMessage
            return
        }
        move(widget: id, to: target)
    }

    /// The next size the widget comes in (wrapping), for VoiceOver's resize
    /// action. A kind with one size says so.
    func cycleSize(widget id: WidgetItem.ID) {
        guard let item = store.layout.widget(id) else { return }
        let sizes = item.kind.sizes.sorted { $0.area < $1.area }
        guard sizes.count > 1 else {
            message = "This widget doesn't come in another size."
            return
        }
        let index = sizes.firstIndex(of: item.size) ?? 0
        resize(widget: id, to: sizes[(index + 1) % sizes.count])
    }

    /// Moves the widget to the next (+1) or previous (-1) page, for
    /// VoiceOver's page actions. Keeps the widget selected there.
    func moveToAdjacentPage(widget id: WidgetItem.ID, by offset: Int) {
        guard let owner = store.layout.page(of: id),
              let index = pages.firstIndex(where: { $0.id == owner.id }) else { return }
        let target = index + offset
        guard pages.indices.contains(target) else {
            message = offset > 0 ? "It's already on the last page." : "It's already on the first page."
            return
        }
        move(widget: id, toPage: pages[target].id)
    }

    /// Moves the widget to another page (shrinking it if that's what fits)
    /// and follows it there.
    func move(widget id: WidgetItem.ID, toPage target: Page.ID) {
        edit { try $0.moveWidget(id, toPage: target) }
        if store.layout.page(of: id)?.id == target {
            selectedPage = target
            selectedWidget = id
        }
    }

    /// Resizes the widget; it may move to the nearest spot with room for
    /// the new size (see `PageLayout.resizeWidget`).
    func resize(widget id: WidgetItem.ID, to size: WidgetSize) {
        edit { try $0.resizeWidget(id, to: size) }
    }

    /// Resizes the widget keeping `origin` (the resize grip).
    func resize(widget id: WidgetItem.ID, to size: WidgetSize, at origin: GridPosition) {
        edit { try $0.resizeWidget(id, to: size, at: origin) }
    }

    /// Whether the page has room for the widget at `size`. The size chips
    /// dim the sizes that have none.
    func canResize(widget id: WidgetItem.ID, to size: WidgetSize) -> Bool {
        store.layout.canResize(id, to: size)
    }

    /// Selects a widget on the edited page (nil for none). Like every
    /// action, it clears the last rejection's reason.
    func select(widget id: WidgetItem.ID?) {
        message = nil
        newPageOffer = nil
        madeRoomNote = nil
        selectedWidget = id
    }

    func remove(widget id: WidgetItem.ID) {
        let wasShelf = store.layout.widget(id)?.kind.serves(.shelf) == true
        edit { $0.removeWidget(id) }
        if selectedWidget == id { selectedWidget = nil }
        if wasShelf { note = Self.shelfRemovedNote }
    }

    /// Shows a reason that isn't a layout error (a drag let go off the grid).
    func say(_ text: String?) {
        message = text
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
            : "It holds \(apps) at this size and there's no room to make it bigger. Move or remove a widget beside it."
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
        guard let item = store.layout.widget(id) else { return false }
        if !Self.isFull(item) { return true }
        let grown = size(of: item, holding: item.apps.count + 1)
        return item.kind.appLimit(for: grown) > item.apps.count
    }

    /// Shows why the widget takes no more apps.
    func explainAppLimit(for id: WidgetItem.ID) {
        message = nil
        guard let item = store.layout.widget(id), !canAddApps(to: id) else { return }
        let limit = item.kind.appLimit(for: item.size)
        message = Self.appLimitMessage(limit, largest: limit >= item.kind.maxAppLimit)
    }

    /// Whether the widget already holds `app` (same bundle ID, else same path).
    func holds(_ app: AppRef, in id: WidgetItem.ID) -> Bool {
        store.layout.widget(id)?.apps.contains { Self.same($0, app) } ?? false
    }

    private static func same(_ a: AppRef, _ b: AppRef) -> Bool {
        if let x = a.bundleID, let y = b.bundleID { return x == y }
        return a.path == b.path
    }

    /// Adds the `.app` bundles among `urls` (others and duplicates are
    /// skipped). See `addApps(refs:to:)`.
    @discardableResult
    func addApps(_ urls: [URL], to id: WidgetItem.ID) -> Bool {
        addApps(refs: urls.compactMap(AppShortcuts.makeRef(for:)), to: id)
    }

    /// Adds `refs` (duplicates skipped). A widget already full at its size
    /// grows to the smallest size that holds them, when the page has room (a
    /// Small App Shortcuts widget holds one app, so it must grow to take a
    /// second). Apps beyond what it can hold are left out, with the reason
    /// in `message`. Returns whether any app was added.
    @discardableResult
    func addApps(refs: [AppRef], to id: WidgetItem.ID) -> Bool {
        message = nil
        guard let item = store.layout.widget(id) else { return false }
        var apps = item.apps
        for ref in refs where !apps.contains(where: { Self.same($0, ref) }) {
            apps.append(ref)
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
        return store.layout.widget(id)?.apps != item.apps
    }

    func removeApp(at index: Int, from id: WidgetItem.ID) {
        guard let item = store.layout.widget(id), item.apps.indices.contains(index) else { return }
        var apps = item.apps
        apps.remove(at: index)
        edit { $0.setApps(apps, for: id) }
    }

    // MARK: Helpers

    /// Runs `change` transactionally; a thrown `LayoutError` becomes `message`.
    private func edit(_ change: (inout PageLayout) throws -> Void) {
        message = nil
        newPageOffer = nil
        madeRoomNote = nil
        do {
            try store.update(change)
            if store.layout.contains(.shelf) { note = nil }
        } catch let error as LayoutError {
            message = error.message
        } catch {
            message = error.localizedDescription
        }
    }
}
