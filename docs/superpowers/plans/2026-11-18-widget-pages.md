# Widget Pages and Customize Notch Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the notch's four fixed tabs with user-defined pages (feature pages and widget-grid pages), editable in a new Customize Notch window, while the default notch looks like today's.

**Architecture:** A pure, Codable `PageLayout` value (pages → feature or widget grid) with grid math in `WidgetGrid`, persisted by an `@Observable LayoutStore`. `NotchViewModel` selects pages by ID instead of the `Tab` enum and adds a temporary Shelf page when needed. The open panel renders feature pages with today's views and widget pages with a `WidgetPageView` that the editor reuses for its live preview, so the preview can't disagree with the notch.

**Tech Stack:** Swift 6, SwiftUI + AppKit, Swift Testing, Swift Package (`swift build`, `swift test`).

**Spec:** `docs/superpowers/specs/2026-11-18-widgets-and-ai-pill-design.md` (Project 1 only). Also read `HANDOFF.md` (north star, ground rules, design-system API).

## Global Constraints

- Swift 6 strict concurrency, macOS 14+, no third-party Swift dependencies. `swift build -Xswiftc -warnings-as-errors` must pass: 0 errors, 0 warnings.
- Idle-cheap: no widget ticks, polls or animates while the panel is collapsed or its page isn't visible. Use `TimelineView` (pausable) as existing views do; no `Timer`s in widgets.
- Permissions only on first use (Calendar stays behind "Connect Calendar").
- Visuals use the design system only: `.card(accent:)`, `Theme.*` tokens, `Theme.Motion.*`, `flowIn(index:)`, `SurfaceButtonStyle`. No `white.opacity` fills, no blur materials. Reduce Motion is respected via existing helpers.
- Tests are hermetic: `ScratchDefaults` for `UserDefaults`, never `.standard`; never launch real apps in tests.
- Grid: 4 columns × 2 rows, 8 pt gaps (`Theme.grid`). Page area = panel width − 2 × (corner inset + `NotchLayout.pageInset`) by 128 pt. **Compute from the container, not a constant** (≈588 pt with a hardware notch, ≈604 pt as a floating island).
- Widget sizes (columns × rows): small 1×1, tall 1×2, wide 2×1, large 2×2, extraLarge 3×2.
- Default layout, in order: **Home** (widget page, symbol `sparkles`: Now Playing extraLarge at column 0 + Glance tall at column 3), **Shelf**, **Clipboard**, **Timer** (feature pages; symbols `tray.full.fill`, `doc.on.clipboard.fill`, `timer`).
- Each feature (Shelf, Clipboard, Timer) appears on at most one page. At least one page always exists. Max 6 pages (header room beside the notch).
- Persistence key: `notch.layout.v1` (JSON). Corrupt or unreadable data falls back to the default layout.
- Exact copy: removing Shelf note: **"You can still drag files to the notch. The Shelf will appear while it holds files."** Drag hint: **"Drop here to keep it"**. Full page: **"This page is full. Remove or shrink a widget, or add a page."**
- Ask AI widget kind exists in the model but `isAvailable == false` (hidden from the gallery) until Project 2.

## Review Focus

1. **Corrupt or hand-edited saved layout** (bad JSON, overlapping widgets, out-of-grid positions, duplicate feature pages, zero pages, unknown widget kind): the app opens with a sane layout instead of crashing or rendering garbage. Pinned in Task 2 (`LayoutStoreTests`).
2. **Deleting or reordering the page currently on screen while the panel is open**: selection lands on a valid page (the first), never a dangling ID. Pinned in Task 3 (`PageSelectionTests.selectionSurvivesRemoval`).
3. **Shelf page removed while files are parked**: the temporary Shelf page appears and disappears with the files, and file-drag still opens it. Pinned in Task 3 (`PageSelectionTests.temporaryShelf*`).
4. **An app in App Shortcuts gets deleted or moved**: the widget shows a dimmed icon and the app stays removable; a moved app is still found by bundle ID. Pinned in Task 5 (`AppShortcutTests.resolve*`).
5. **Dropping or resizing a widget where it doesn't fit** (page full, or growing into a neighbour or off the grid): rejected with the full-page message and the layout unchanged. Pinned in Task 1 (`PageLayoutTests.rejects*`).

---

## File map

| File | Responsibility |
|---|---|
| Create `Sources/Notch/Model/PageLayout.swift` | `Feature`, `WidgetKind`, `WidgetSize`, `GridPosition`, `AppRef`, `WidgetItem`, `PageContent`, `Page`, `PageLayout` (mutations, normalisation, default), `LayoutError` |
| Create `Sources/Notch/Model/WidgetGrid.swift` | Pure grid math: fit checks, first free cell, frames for a container size |
| Create `Sources/Notch/Model/LayoutStore.swift` | `@Observable` persistence of `PageLayout` |
| Modify `Sources/Notch/Model/NotchViewModel.swift` | Remove `Tab`; page selection by ID; visible pages incl. temporary Shelf |
| Create `Sources/Notch/Views/Widgets/*.swift` | One file per widget view + `WidgetPageView` + `WidgetView` dispatcher |
| Delete `Sources/Notch/Views/HomeView.swift` | Its `MediaCard`/`GlanceCard` move into widget files |
| Modify `Sources/Notch/Views/NotchView.swift` | Pages instead of tabs: header, `ExpandedView`, page turning, artwork card slot |
| Modify `Sources/Notch/Window/NotchController.swift` | Drag → `selectShelf()`, reset to first page, swipe, `NOTCH_TAB` |
| Create `Sources/Notch/Services/AppShortcuts.swift` | Resolve/launch/icon for `AppRef` |
| Create `Sources/Notch/Window/CustomizeWindowController.swift` | The editor's `NSWindow` |
| Create `Sources/Notch/Views/Customize/*.swift` | Editor UI: page list, gallery, preview, inspector, icon picker |
| Modify `Sources/Notch/App/AppDelegate.swift` | "Customize Notch…" menu item |
| Tests: `Tests/NotchTests/PageLayoutTests.swift`, `LayoutStoreTests.swift`, `PageSelectionTests.swift`, `AppShortcutTests.swift`, `CustomizeModelTests.swift`; modify `NotchViewModelTests.swift` | |

---

### Task 1: Layout model and grid math

**Files:**
- Create: `Sources/Notch/Model/PageLayout.swift`, `Sources/Notch/Model/WidgetGrid.swift`
- Test: `Tests/NotchTests/PageLayoutTests.swift`

**Interfaces:**
- Produces (all `Codable, Hashable, Sendable`):
  - `enum Feature: String, CaseIterable { case shelf, clipboard, timer }`, with `title: String` ("Shelf", "Clipboard", "Timer") and `symbol: String` (today's tab symbols).
  - `enum WidgetSize: String, CaseIterable { case small, tall, wide, large, extraLarge }`, with `columns: Int` and `rows: Int`.
  - `enum WidgetKind: String, CaseIterable { case nowPlaying, glance, clock, nextEvent, timer, battery, appShortcuts, askAI }`, with `title`, `symbol`, `sizes: [WidgetSize]` (smallest first), `isAvailable: Bool` (`askAI` false), and `appLimit(for: WidgetSize) -> Int` (appShortcuts: small 1, wide 4, large 8; others 0). Sizes per kind: nowPlaying [large, extraLarge]; glance [tall]; clock [small, wide]; nextEvent [wide]; timer [small, wide]; battery [small]; appShortcuts [small, wide, large]; askAI [small, wide].
  - `struct GridPosition { var column: Int; var row: Int }`
  - `struct AppRef { var bundleID: String?; var path: String; var name: String }`
  - `struct WidgetItem: Identifiable { var id: UUID; var kind: WidgetKind; var size: WidgetSize; var position: GridPosition; var apps: [AppRef] }`
  - `enum PageContent { case feature(Feature); case widgets([WidgetItem]) }`
  - `struct Page: Identifiable { var id: UUID; var name: String; var symbol: String; var content: PageContent }`, plus `static let temporaryShelfID: UUID` (a fixed literal UUID) and `static func temporaryShelf() -> Page`.
  - `enum LayoutError: Error, Equatable { case pageFull, doesNotFit, featureAlreadyPresent, lastPage, tooManyPages, unsupportedSize, notFound }`, with `message: String` (pageFull uses the Global Constraints copy).
  - `struct PageLayout { var version: Int = 1; var pages: [Page] }`:
    - `static let maxPages = 6`, `static var standard: PageLayout`
    - `mutating func addPage(name: String, symbol: String, content: PageContent) throws -> Page.ID`
    - `mutating func removePage(_ id: Page.ID) throws`
    - `mutating func movePage(fromOffsets: IndexSet, toOffset: Int)`
    - `mutating func renamePage(_ id: Page.ID, to name: String)`, `mutating func setSymbol(_ id: Page.ID, _ symbol: String)`
    - `func canAdd(_ feature: Feature) -> Bool`
    - `mutating func addWidget(_ kind: WidgetKind, size: WidgetSize? = nil, at position: GridPosition? = nil, to page: Page.ID) throws -> WidgetItem.ID`. If `size` is nil, it uses the largest supported size that fits at `position` (or anywhere when `position` is nil).
    - `mutating func removeWidget(_ id: WidgetItem.ID)`
    - `mutating func moveWidget(_ id: WidgetItem.ID, to: GridPosition) throws`
    - `mutating func resizeWidget(_ id: WidgetItem.ID, to: WidgetSize) throws`
    - `mutating func setApps(_ apps: [AppRef], for id: WidgetItem.ID)` (truncates to `appLimit`)
    - `func normalized() -> PageLayout`
  - `enum WidgetGrid { static let columns = 4; static let rows = 2 }`:
    - `static func cells(of: WidgetItem) -> Set<GridPosition>` (and the same for `(size:, at:)`)
    - `static func fits(_ size: WidgetSize, at: GridPosition, among: [WidgetItem], ignoring: WidgetItem.ID? = nil) -> Bool`
    - `static func firstFree(_ size: WidgetSize, among: [WidgetItem]) -> GridPosition?` (row-major scan)
    - `static func frame(for size: WidgetSize, at: GridPosition, in container: CGSize, gap: CGFloat = 8) -> CGRect`

- [ ] **Step 1: Write the failing tests** in `PageLayoutTests.swift` (`@Suite struct PageLayoutTests`):
```swift
@Test func standardLayoutMatchesToday() {
    let l = PageLayout.standard
    #expect(l.pages.map(\.name) == ["Home", "Shelf", "Clipboard", "Timer"])
    #expect(l.pages.map(\.symbol) == ["sparkles", "tray.full.fill", "doc.on.clipboard.fill", "timer"])
    guard case .widgets(let w) = l.pages[0].content else { Issue.record("Home must be widgets"); return }
    #expect(w.map(\.kind) == [.nowPlaying, .glance])
    #expect(w.map(\.size) == [.extraLarge, .tall])
    #expect(w.map(\.position) == [GridPosition(column: 0, row: 0), GridPosition(column: 3, row: 0)])
    #expect(l.pages[1...].map(\.content) == [.feature(.shelf), .feature(.clipboard), .feature(.timer)])
}
@Test func sizesSpanCells() { #expect(WidgetSize.allCases.map { [$0.columns, $0.rows] } == [[1,1],[1,2],[2,1],[2,2],[3,2]]) }
@Test func frameDividesContainer() {
    let f = WidgetGrid.frame(for: .wide, at: .init(column: 1, row: 1), in: CGSize(width: 588, height: 128))
    #expect(f == CGRect(x: 149, y: 68, width: 290, height: 60))   // cell 141 × 60, gap 8
}
@Test func addWidgetPicksLargestThatFits() // empty widget page: add nowPlaying (no size) → extraLarge at (0,0); then add clock → only column 3 is free, so small at (3,0)
@Test func rejectsWhenPageFull()          // fill with nowPlaying xl + glance tall; adding battery throws .pageFull, layout unchanged
@Test func rejectsMoveIntoNeighbour()     // moveWidget onto an occupied cell throws .doesNotFit; off-grid (column 3, size wide) throws .doesNotFit
@Test func rejectsResizeThatOverflows()   // resize clock at (3,0) to wide throws .doesNotFit; resize to unsupported size throws .unsupportedSize
@Test func featureAtMostOnce()            // addPage(.feature(.shelf)) on standard throws .featureAlreadyPresent; after removing Shelf it succeeds
@Test func cannotRemoveLastPage()         // remove until one left; last remove throws .lastPage
@Test func pageLimit()                    // standard + 2 pages ok; 7th throws .tooManyPages
@Test func appsTruncatedToLimit()         // appShortcuts small: setApps of 3 keeps 1; resize to wide keeps the stored 1
@Test func normalizedRepairs()            // duplicate shelf pages → second dropped; overlapping widget → later one dropped; out-of-grid → dropped; unavailable kind (askAI) kept; empty pages array → .standard
```

- [ ] **Step 2: Run:** `swift test --filter PageLayoutTests`. Expected: FAIL (types not defined).

- [ ] **Step 3: Implement** both files to the interfaces above. `PageContent`'s Codable must tolerate an unknown `WidgetKind` raw value by dropping that widget, not failing the whole decode: decode widgets through a lossy wrapper.

- [ ] **Step 4: Run:** `swift test --filter PageLayoutTests`. Expected: PASS.

- [ ] **Step 5: Commit:** `git commit -m "Add page layout model and widget grid math"`

---

### Task 2: LayoutStore persistence

**Files:**
- Create: `Sources/Notch/Model/LayoutStore.swift`
- Test: `Tests/NotchTests/LayoutStoreTests.swift`

**Interfaces:**
- Consumes: `PageLayout` (Task 1).
- Produces: `@MainActor @Observable final class LayoutStore { init(defaults: UserDefaults = .standard); var layout: PageLayout { didSet: save }; func update(_ change: (inout PageLayout) throws -> Void) throws; func reset() }`, with `static let key = "notch.layout.v1"`. `update` applies the change to a copy and commits only if it didn't throw.

- [ ] **Step 1: Write failing tests:**
```swift
@Test func firstLaunchIsStandard()          // empty defaults → layout == .standard
@Test func roundTrips()                      // update(add page) → new LayoutStore(same defaults).layout == store.layout
@Test func corruptDataFallsBack()            // defaults.set(Data("nope".utf8), forKey: LayoutStore.key) → .standard, no crash
@Test func repairsOnLoad()                   // save a layout with duplicate .feature(.timer) pages and overlapping widgets → loaded == saved.normalized()
@Test func unknownWidgetKindDropped()        // JSON with kind "weather" → loads, that widget absent, others intact
@Test func failedUpdateChangesNothing()      // update { try $0.removePage(...last...) } throws .lastPage; layout and stored data unchanged
```
- [ ] **Step 2: Run:** `swift test --filter LayoutStoreTests`. Expected: FAIL.
- [ ] **Step 3: Implement.** Load = decode → `normalized()`; on any error → `.standard`. Encode with `JSONEncoder` (sorted keys).
- [ ] **Step 4: Run:** `swift test --filter LayoutStoreTests`. Expected: PASS.
- [ ] **Step 5: Commit:** `git commit -m "Persist the page layout"`

---

### Task 3: Widget views

**Files:**
- Create in `Sources/Notch/Views/Widgets/`: `WidgetPageView.swift` (`WidgetPageView`, `WidgetView`), `NowPlayingWidget.swift` (today's `MediaCard`, moved verbatim and made internal), `GlanceWidget.swift` (today's `GlanceCard`; its event row extracted as `EventRow(calendar:accent:now:)`), `ClockWidget.swift`, `NextEventWidget.swift`, `TimerWidget.swift`, `BatteryWidget.swift`, `AppShortcutsWidget.swift` (placeholder icons only; launching is Task 5)
- Delete: `Sources/Notch/Views/HomeView.swift` (in Task 4, when nothing references it; this task copies from it)
- Test: extend `PageLayoutTests` (frames only; views aren't unit-tested in this project)

**Interfaces:**
- Consumes: `WidgetItem`, `WidgetGrid.frame` (Task 1); `NotchViewModel` services.
- Produces:
  - `struct WidgetPageView: View { init(model: NotchViewModel, widgets: [WidgetItem], editing: Binding<WidgetItem.ID?>? = nil, overlay: ((WidgetItem) -> AnyView)? = nil) }`. It lays out with `GeometryReader` + `WidgetGrid.frame` and staggers `flowIn(index: n + 1)` in row-major order. When `editing` is non-nil, widgets ignore hits and the overlay (Task 6) is drawn per widget.
  - `struct WidgetView: View { init(model: NotchViewModel, item: WidgetItem) }`, a switch over `item.kind`.
  - `NowPlayingWidget` keeps an empty 88 pt artwork placeholder at leading `Theme.cardPadding`, vertically centred, exactly as `MediaCard` does today (the travelling artwork lands there; Task 4).
  - Clock: small = time (`Theme.time(28)`) + weekday; wide = adds the date. Next Event: `EventRow` in a card. Timer: small = `LiquidRing` + `m:ss` of `service.primary`, tap toggles it; idle shows ▶ starting `service.customDuration`; wide adds the two smallest `TimerService.presets`. Battery: `battery.symbolName` + `level`%; hidden-state text "No battery" when `!hasBattery`. Ask AI: never rendered (unavailable).

- [ ] **Step 1: Write failing test:**
```swift
@Test func standardHomeFrames() {
    guard case .widgets(let w) = PageLayout.standard.pages[0].content else { return }
    let c = CGSize(width: 588, height: 128)
    #expect(WidgetGrid.frame(for: w[0].size, at: w[0].position, in: c) == CGRect(x: 0, y: 0, width: 439, height: 128))
    #expect(WidgetGrid.frame(for: w[1].size, at: w[1].position, in: c) == CGRect(x: 447, y: 0, width: 141, height: 128))
}
```
- [ ] **Step 2: Run:** `swift test --filter PageLayoutTests/standardHomeFrames`. Expected: PASS if Task 1's math is right (this guards the layout constants the views rely on), FAIL otherwise; fix Task 1 if it fails.
- [ ] **Step 3: Implement the views.** Each widget is a `.card(accent: model.accent)` surface filling its frame. No widget owns a `Timer`; time-based ones use `TimelineView(.everyMinute)` or the existing pattern in `TimerWingView`.
- [ ] **Step 4: Build:** `swift build -Xswiftc -warnings-as-errors`. Expected: `Build complete!`, 0 warnings.
- [ ] **Step 5: Commit:** `git commit -m "Add widget views and the widget page grid"`

---

### Task 4: Pages replace tabs in the notch

**Files:**
- Modify: `Sources/Notch/Model/NotchViewModel.swift` (remove `enum Tab`, `tab`, `switchTab`, `select(_ tab:)`), `Sources/Notch/Views/NotchView.swift`, `Sources/Notch/Window/NotchController.swift:99-107, 270-276, 318-326, 348`, `Sources/Notch/App/AppDelegate.swift` (`onTabSwipe` wiring → `switchPage`)
- Delete: `Sources/Notch/Views/HomeView.swift`
- Test: create `Tests/NotchTests/PageSelectionTests.swift`; in `NotchViewModelTests.swift` delete the "Tabs" tests (`tabs`, `switchForward`, and any `switchTab`/`select` tests) since this suite replaces them.

**Interfaces:**
- Consumes: `LayoutStore`, `Page`, `Feature` (Tasks 1–2); `WidgetPageView` (Task 3).
- Produces on `NotchViewModel`:
  - `let layout: LayoutStore` (built from the injected `defaults` in `init`)
  - `private(set) var pageID: Page.ID` (initially the first page)
  - `var visiblePages: [Page]`: `layout.layout.pages`, plus `Page.temporaryShelf()` appended when no page holds `.feature(.shelf)` and (`!shelf.items.isEmpty` or `shelfSummoned`)
  - `var currentPage: Page`: the page with `pageID`, falling back to `visiblePages[0]` when the ID is gone
  - `func select(_ id: Page.ID)` (animated `Theme.Motion.gentle`; no-op if same or unknown)
  - `func switchPage(by delta: Int)` (wraps over `visiblePages`)
  - `func selectShelf()`: sets `shelfSummoned = true` and selects the Shelf feature page or the temporary one
  - `func resetToFirstPage()`: `shelfSummoned = false`; `pageID = visiblePages[0].id` without animation
  - `var shelfSummoned: Bool` (private(set))
- Controller: drag zone → `model.selectShelf()`; on close → `model.resetToFirstPage()`; fallback swipe → `model.switchPage(by:)`; `NOTCH_TAB` matches a page name (case-insensitive) or a 0-based index.
- NotchView:
  - `@State page: Page.ID`, with `turnPage` using indices in `model.visiblePages`.
  - Header `ForEach(model.visiblePages)`: `TabButton(title:symbol:selected:badge:live:…)`, badge = shelf item count on the Shelf page, live = `timers.isActive` on the Timer page.
  - `ExpandedView(model:page:direction:)` renders `.feature(.shelf/.clipboard/.timer)` with today's views and `.widgets` with `WidgetPageView`. The drop destination calls `model.selectShelf()`, and while `isDropTargeted` the Shelf page shows the "Drop here to keep it" hint (add it to `ShelfView`'s drop-target state if not present).
  - Artwork: "onHome" becomes `artworkPage`: the first visible page, when it has a `.nowPlaying` widget. The card slot comes from that widget's `WidgetGrid.frame` in the page container: leading = inset + `NotchLayout.pageInset` + frame.minX + `Theme.cardPadding`; top = notch height + `NotchLayout.headerGap` + frame.minY + (frame.height − `NotchLayout.artworkSide`) / 2. If there's no such widget, the artwork follows today's off-Home behaviour (fades at the card slot).

- [ ] **Step 1: Write failing tests** (`@MainActor @Suite struct PageSelectionTests`, model built with `ScratchDefaults` + private pasteboard as in `NotchViewModelTests`):
```swift
@Test func startsOnFirstPage()                 // currentPage.name == "Home"
@Test func switchPageWraps()                   // by 1 ×5 → names ["Shelf","Clipboard","Timer","Home","Shelf"]; by -1 from Home → "Timer"
@Test func selectionSurvivesRemoval()          // select Timer page; layout.update { removePage(timer) } → currentPage.name == "Home"
@Test func selectionSurvivesReorder()          // select Clipboard; move it to index 0 → currentPage still Clipboard
@Test func temporaryShelfHiddenWhenEmpty()     // remove Shelf page; shelf empty → visiblePages has no temporaryShelfID
@Test func temporaryShelfAppearsWithFiles()    // remove Shelf page; shelf.add([tempFile]) → last visible page id == Page.temporaryShelfID, symbol "tray.full.fill"
@Test func temporaryShelfLeavesWhenEmptied()   // …then remove the item → gone; if it was selected, currentPage == first
@Test func selectShelfSummonsTemporaryPage()   // remove Shelf page; selectShelf() → current is temporary shelf; resetToFirstPage() → gone again (shelf empty)
@Test func selectShelfUsesRealPage()           // standard layout: selectShelf() → currentPage.content == .feature(.shelf), no temporary page
```
- [ ] **Step 2: Run:** `swift test --filter PageSelectionTests`. Expected: FAIL.
- [ ] **Step 3: Implement** the model, view and controller changes above, and delete `HomeView.swift`.
- [ ] **Step 4: Run all:** `swift test` → all pass; then `swift build -Xswiftc -warnings-as-errors` → 0 warnings.
- [ ] **Step 5: Look at it:** `make build && NOTCH_PIN_OPEN=1 build/Notch.app/Contents/MacOS/Notch`, and screenshot each page (`NOTCH_TAB=0…3`). Expected: Home looks like `build/screens/home.png` except a slightly narrower right card; Shelf, Clipboard and Timer are unchanged. Quit with `make stop`.
- [ ] **Step 6: Commit:** `git commit -m "Show user-defined pages instead of fixed tabs"`

---

### Task 5: App Shortcuts

**Files:**
- Create: `Sources/Notch/Services/AppShortcuts.swift`
- Modify: `Sources/Notch/Views/Widgets/AppShortcutsWidget.swift`
- Test: `Tests/NotchTests/AppShortcutTests.swift`

**Interfaces:**
- Produces: `enum AppShortcuts`:
  - `static func resolve(_ app: AppRef, urlForBundleID: (String) -> URL? = { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }, exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> URL?`. Bundle ID first, then the stored path, else nil.
  - `static func makeRef(for url: URL) -> AppRef?`. Reads `Bundle(url:)` for the identifier and display name; nil for non-`.app`.
  - `@MainActor static func open(_ app: AppRef)`. `NSWorkspace.shared.openApplication(at:configuration:)`; does nothing if unresolved.
  - `@MainActor static func icon(for app: AppRef) -> NSImage?`. Cached per path; reuse `AppIconCache` from `Services/Speech/SpeechApps.swift` if its API fits.
- Widget: a grid of icons (small 1, wide 4 in a row, large 8 as 4 × 2) with names under icons in large size. An unresolved app shows its icon at 35% opacity with `.help("\(name) can't be found")`. Clicking opens the app and calls `model.onRequestCollapse?()`. Empty state: "Add apps in Customize".

- [ ] **Step 1: Write failing tests:**
```swift
@Test func resolvePrefersBundleID()       // urlForBundleID returns /Apps/New.app though path is /Old.app → /Apps/New.app
@Test func resolveFallsBackToPath()       // no bundle match, exists(path) true → path URL
@Test func resolveMissingIsNil()          // neither → nil
@Test func makeRefReadsBundle()           // build a minimal .app in a temp dir (Contents/Info.plist with CFBundleIdentifier "test.app", CFBundleName "Tester") → AppRef(bundleID: "test.app", path:…, name: "Tester"); a plain folder → nil
```
- [ ] **Step 2: Run:** `swift test --filter AppShortcutTests`. Expected: FAIL.
- [ ] **Step 3: Implement** the service and the widget.
- [ ] **Step 4: Run:** `swift test --filter AppShortcutTests` → PASS; `swift build -Xswiftc -warnings-as-errors` → clean.
- [ ] **Step 5: Commit:** `git commit -m "Add App Shortcuts widget"`

---

### Task 6: Customize Notch window

**Files:**
- Create: `Sources/Notch/Window/CustomizeWindowController.swift`; in `Sources/Notch/Views/Customize/`: `CustomizeView.swift`, `CustomizeModel.swift`, `PageListView.swift`, `WidgetGalleryView.swift`, `PagePreviewView.swift`, `WidgetInspectorView.swift`, `SymbolPicker.swift`
- Modify: `Sources/Notch/App/AppDelegate.swift` (menu item "Customize Notch…", key `,` with ⌘, inserted after "Open Notch")
- Test: `Tests/NotchTests/CustomizeModelTests.swift`

**Interfaces:**
- Consumes: `LayoutStore` (via `model.layout`), `WidgetPageView`, `AppShortcuts`, `PageLayout` mutations.
- Produces:
  - `@MainActor @Observable final class CustomizeModel { init(store: LayoutStore); var selectedPage: Page.ID?; var selectedWidget: WidgetItem.ID?; private(set) var message: String?; private(set) var note: String?` plus intents that call `store.update` and turn a thrown `LayoutError` into `message = error.message`:
    - `addWidgetPage()` (name "Page N", symbol `square.grid.2x2.fill`)
    - `addFeaturePage(_:)`
    - `removePage(_:)` (removing Shelf sets `note` to the Shelf copy in Global Constraints)
    - `rename(_:to:)`, `setSymbol(_:_:)`
    - `drop(kind: WidgetKind, at: GridPosition)`, `move(widget:to:)`, `resize(widget:to:)`, `remove(widget:)`
    - `addApps(_ urls: [URL], to widget:)` (via `AppShortcuts.makeRef`)
    - `removeApp(at:from:)`
    - `galleryKinds: [WidgetKind]` (available kinds only)
    - `addableFeatures: [Feature]`
  - `SymbolPicker.choices: [String]`: `sparkles, square.grid.2x2.fill, briefcase.fill, house.fill, star.fill, heart.fill, bolt.fill, book.fill, gamecontroller.fill, music.note, paintbrush.fill, leaf.fill`.
  - `final class CustomizeWindowController: NSWindowController { init(model: NotchViewModel); func show() }`. A titled, closable 860 × 520 window, reused if already open. `show()` calls `NSApp.activate()` (the app is `LSUIElement`) and `makeKeyAndOrderFront`.
- Layout (mockup `.superpowers/brainstorm/6686-1794949923/content/widgets-layout.html`, settings window):
  - **Left column:** the widget gallery (`.draggable(kind.rawValue)`) and a "Pages" list: reorderable `List` with `.onMove`, rename inline, ⊖ delete, a symbol button that opens the `SymbolPicker` popover, and an "Add Page" menu (Widgets / Shelf / Clipboard / Timer, disabled when present or at 6 pages).
  - **Right column:** page chips, then the preview: a black, bottom-rounded panel at the notch's real page size hosting `WidgetPageView(…, editing:, overlay:)`. Each grid cell is a `.dropDestination(for: String.self)` accepting a gallery kind or `"move:<uuid>"` (existing widgets are draggable with that payload). The overlay shows ⊖ and selection.
  - **Inspector** (below the preview, for the selected widget): a size picker limited to `kind.sizes`, and for App Shortcuts the app list with "Add App…" (`NSOpenPanel`, `.application`, multiple, starting in `/Applications`) plus drop of `.app` URLs.
  - Feature pages preview as the real feature view, non-interactive.
  - `message` shows as an inline caption that clears on the next action; `note` shows under the page list.

- [ ] **Step 1: Write failing tests** (`@MainActor`, store on `ScratchDefaults`):
```swift
@Test func dropAddsWidget()            // new widget page; drop(.clock, at (0,0)) → page has clock wide at (0,0)
@Test func dropOnFullPageShowsMessage() // on Home: drop(.battery,(0,0)) → message == LayoutError.pageFull.message, layout unchanged
@Test func removingShelfShowsNote()    // removePage(shelf) → note == "You can still drag files to the notch. The Shelf will appear while it holds files."
@Test func addableFeaturesTracksPages() // standard → []; remove Timer → [.timer]
@Test func galleryHidesAskAI()         // !galleryKinds.contains(.askAI)
@Test func addAppsRespectsLimit()      // small appShortcuts; addApps(two temp .app bundles) → 1 app
@Test func editsPersist()              // rename Home → "Main"; new LayoutStore(same defaults).layout.pages[0].name == "Main"
```
- [ ] **Step 2: Run:** `swift test --filter CustomizeModelTests`. Expected: FAIL.
- [ ] **Step 3: Implement** the model, views, window controller and menu item.
- [ ] **Step 4: Run:** `swift test` → all pass; `swift build -Xswiftc -warnings-as-errors` → clean.
- [ ] **Step 5: Look at it:** `make run`, then menu bar item → Customize Notch…. Check each of these:
  - Add a widget page and drag Clock, App Shortcuts and Battery in; add two apps; resize Clock.
  - Delete Shelf and see the note; reorder pages.
  - Open the notch and confirm it matches the preview.
  - Drag a file to the notch, see the temporary Shelf, then empty it and see it leave.
  - Quit and relaunch, and confirm the layout persisted.
- [ ] **Step 6: Commit:** `git commit -m "Add the Customize Notch window"`

---

### Task 7: Docs and wrap-up

**Files:** Modify `README.md` (Features: pages, widgets, Customize; `NOTCH_TAB` now accepts a page name or index), `HANDOFF.md` (append a section in the existing log format: built, public API, known issues).

- [ ] **Step 1:** Update the docs as above.
- [ ] **Step 2: Verify:** `swift test` (all pass, count reported) and `make dmg` (builds).
- [ ] **Step 3: Commit:** `git commit -m "Document widget pages and Customize Notch"`
