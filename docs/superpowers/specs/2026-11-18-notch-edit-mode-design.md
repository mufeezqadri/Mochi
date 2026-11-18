# Edit mode in the notch: picking, arranging and resizing widgets

Date: 2026-11-18 · Branch: `widget-pages`

## Why

The user wants "widget picking and arranging like NotchNook". Their complaints
about the current build were:

- The UI flow: everything is edited in a separate 860×520 Customize window.
- Clipboard, Shelf and Timer are fixed "feature pages", not widgets.
- They want to make widgets small or big themselves.
- Adding apps to App Shortcuts is hard to find.

What we know about NotchNook (used for ideas only, never its look, names or
assets): you edit its workspace by right-clicking the notch and dragging
widgets to add, reorder or remove them. Reviewers liked its springy
hover and press feedback. They also said its arranging was its weak spot,
because moving a widget took repeated arrow clicks in Settings. Direct drag,
drop and resize inside the notch is where Notch can clearly do better.

## The experience

1. **Entering edit mode.** You can start editing in any of these ways:
   - Right-click anywhere on the open panel and choose **Edit Widgets**.
   - Click the small **Edit** glyph in the header, next to the battery.
   - Choose **Edit Widgets…** in the menu bar item.
   - Click **Add Widgets** on an empty page, or **Add Apps** on an empty App
     Shortcuts widget. This selects that widget.

   The panel swells taller on the `flow` spring, and a tray rises beneath the
   page. Edit mode is sticky: moving the pointer away doesn't close it.

2. **The canvas is the real notch.** The page is drawn exactly as it normally
   is, on the same 4×2 grid. While editing:
   - Faint dashed cell guides appear.
   - Every widget sways gently (a still accent rim instead under Reduce
     Motion).
   - Each widget gets a ⊖ remove button.
   - Widgets stop reacting to clicks. A click selects a widget instead.

3. **Moving a widget.** Drag it anywhere. It lifts slightly and follows the
   pointer, and a ghost shows where it will land:
   - An accent ghost means the spot is free.
   - An accent ghost with a ⇄ glyph means the two widgets will swap places.
   - A warm warning ghost means it can't go there.

   Let go and it settles on the spring. Moving onto an occupied spot either
   swaps, or springs back and says "That spot is taken". The message no
   longer says the page is full.

4. **Resizing a widget.** A selected widget shows a grip in its bottom-trailing
   corner:
   - Drag the grip and a ghost snaps to the nearest size the widget comes in
     (Small 1×1, Wide 2×1, Tall 1×2, Large 2×2, Extra Large 3×2, Full 4×2).
   - The ghost turns to warning when there's no room for that size.
   - The tray also has size chips. A size with no room is dimmed, and
     clicking it explains why.

5. **The tray: a widget gallery or an inspector.**
   - **Gallery** (nothing selected): a horizontally scrolling strip with one
     card per widget kind. Each card shows live miniatures of the kind at
     every size it comes in. Drag a miniature onto the page to place that
     size where you drop it, or click it to drop it in the first free spot. Kinds that
     can appear only once (Shelf, Clipboard) say "On ‹page›" when they're
     already placed.
   - **Inspector** (a widget is selected): the widget's name, size chips,
     **Move to ‹page›**, and Remove. For App Shortcuts it also shows the
     widget's apps, each with ⊖, followed by one-click suggestions: the
     running apps first, then everything in /Applications. **Choose…** opens
     an Open panel. You can also drop `.app` files from Finder on the widget
     or the tray. A full widget grows to fit the new apps when the page has
     room, as before.

6. **Pages in edit mode.** The header keeps the page tabs. Clicking a tab
   switches pages. It also shows:
   - **+** to add a page.
   - A ⌄ menu on the current tab with Rename, Symbol ▸, Move Left, Move
     Right and Delete Page. Rename edits the title inline. The panel may
     become key while editing, so typing works.
   - **Done** on the right, a prominent accent button.

   Esc or a click outside the panel also finishes. Every change is saved
   immediately, so there's nothing to cancel.

7. **Empty states.**
   - An empty page in normal use shows a hint and an **Add Widgets** button.
   - The same page in edit mode says "Drag widgets here from below".
   - An empty App Shortcuts widget shows **Add Apps** in normal use and
     "Drop apps here" in edit mode. It never says "Customize".

## Data model

"Everything is a widget". The fixed feature pages go away.

- `WidgetKind` gains `.shelf` and `.clipboard`. `.timer` already exists.
- `WidgetSize` gains `.full` (4×2).
- Sizes per kind:
  - Timer: Small, Wide, Full. Full is the old Timer page.
  - Shelf: Large, Extra Large, Full.
  - Clipboard: Large, Extra Large, Full. Full keeps the transcript hero
    card; the smaller sizes drop it.
- `WidgetKind.isSingleton`: there can be at most one Shelf and one Clipboard
  in the whole layout. Two Shelf drop targets would make "drag a file to the
  notch" ambiguous. Timers may repeat, because they show the same service.
- `Page` becomes `{ id, name, symbol, widgets }`. `PageContent` and `Feature`
  are removed. There's no special page type left.
- **Temporary Shelf.** When no page holds a Shelf widget and the Shelf holds
  files, or a file drag summoned it, the header shows a temporary page with
  one Full Shelf widget. Its page ID is fixed, and so is its widget ID. Edit
  mode hides it, because it isn't part of the layout.
- **Page cap.** The cap is unchanged: 6 pages, or 5 when no page holds a
  Shelf.
- **Moving onto an occupied spot.** `PageLayout.moveWidget` now swaps when
  the target overlaps exactly one widget and each widget fits in the other's
  place. Otherwise it throws `.spotTaken`.
- **New layout operations:**
  - `moveWidget(_:toPage:)`
  - `canPlace` / `firstFree` for a given kind
  - `nearestSize(for:columns:rows:)`
  - `WidgetGrid.origin(near:for:in:)`, which turns a dragged frame into a
    grid origin.

  All of these are pure and covered by tests.

### Migration

The layout is now saved under `notch.layout.v2` with `version: 2`.

- On first launch, `LayoutStore` reads `notch.layout.v1` and migrates it:
  - Every `{"feature": "shelf"|"clipboard"|"timer"}` page becomes a page
    with the same ID, name and symbol, holding one Full widget of that kind
    at (0,0).
  - The widget's ID is derived from the page ID, so migrating twice gives
    the same result.
  - Widget pages are copied unchanged.
  - An unknown feature becomes an empty page, so it doesn't throw the whole
    layout away.
- It then writes v2 and **leaves v1 untouched** as a backup. A downgrade
  therefore still finds the old layout.
- Undecodable v1 or v2 data is copied to `<key>.unreadable` before falling
  back to `.standard`, as today.
- `PageLayout.standard` is the same Home page as before, followed by pages
  holding Full Shelf, Clipboard and Timer widgets. It looks identical to
  today's default.

## Approaches considered

1. **Keep the Customize window and polish it.** This is the least work, but
   it is the flow the user said they dislike: editing happens away from the
   thing being edited. Rejected.
2. **An editing overlay window floating over the desktop, with the notch as a
   preview.** It has room for a big gallery, but it's two surfaces again, and
   the preview can drift from the real notch. Rejected.
3. **Edit in place. The notch grows a tray, and all interaction happens in
   the panel with SwiftUI `DragGesture`.** Chosen. The real page is the
   canvas, so what you arrange is exactly what you get. A custom gesture,
   rather than system drag and drop, gives live ghosts, swap previews,
   snapping and a spring settle. It also avoids `NSDraggingSession` quirks in
   a non-activating panel. System drag and drop is kept only for what comes
   from outside, such as `.app` files from Finder.

**Customize window.** It is removed. Its abilities all move into edit mode:
- The gallery and placing widgets go to the tray.
- Size and apps go to the inspector.
- Rename, symbol, reorder and delete go to the header's page menu.

Keeping two editors would double the surface to maintain. The menu bar item
and ⌘, now open edit mode in the notch. `CustomizeModel` stays and is
reused as the edit session's model. Its tested intents (add, drop, move,
resize, remove, apps, pages) carry over.

## Controller and window

- `NotchViewModel.editor: CustomizeModel?` is non-nil while editing.
  `beginEditing(select:)` and `endEditing()` start and stop it.
- `expandedSize` grows by `NotchLayout.trayHeight` while editing, and the
  controller resizes the window to match.
- While editing, the controller:
  - doesn't close the panel on mouse exit;
  - ignores two-finger page swipes, so they don't fight the gallery's
    sideways scroll;
  - finishes on a click outside, unless a modal Open panel is up;
  - lets the panel become key, so the Rename field and Esc work.
- The travelling artwork hides in edit mode. The Now Playing widget draws a
  still copy of the artwork instead, as the old preview did, so dragging
  the widget carries its artwork with it.

## Testing

- **Model:**
  - Migration: every feature, unknown features, IDs, idempotence, and v1
    left intact.
  - Singletons, swap moves, `moveWidget(toPage:)`, `nearestSize`, `origin(near:)`.
  - The temporary Shelf with Shelf widgets.
  - The page cap counting Shelf widgets.
- **Store:** reads v2 first and falls back to migrating v1; unreadable data
  is kept.
- **Edit session:**
  - Begin and end, with the selected page synced.
  - Gallery placement at a size.
  - Drag outcomes (fits, swap, blocked).
  - Resize by the grip.
  - Adding apps from suggestions.
- **WidgetFitTests:** extended to the new kinds and sizes, including Full,
  and to gallery miniatures.
- **Live:** the installed app, driven with real mouse events, with a
  screenshot of each step.
