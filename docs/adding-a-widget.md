# Adding a Widget

Mochi's pages are a 4 × 2 grid of self-contained SwiftUI widgets. A widget is
one view plus a few enum entries; the grid, edit mode, gallery and persistence
come for free. This guide walks through adding one end to end, using the Clock
widget as the reference.

## 1. Register the kind

Open `Sources/Mochi/Model/PageLayout.swift` and add a case to `WidgetKind`:

```swift
enum WidgetKind: String, CaseIterable, Codable, Hashable, Sendable {
    case clock
    case myWidget
}
```

Then fill in every `switch` over `WidgetKind` in that file:

- **`title`** — the name shown in the gallery and VoiceOver.
- **`symbol`** — an SF Symbol, also used for the page tab.
- **`blurb`** — one line for the gallery tooltip.
- **`sizes`** — the `WidgetSize`s it supports, smallest first, e.g.
  `[.small, .wide, .tall, .large]`. `sizes` drives the gallery miniatures,
  resize actions and page layout, so only list sizes that actually look good.
- **`roles`** — usually `[]`. Return a role only for a one-per-layout widget
  such as the Shelf, Clipboard or Shelf & Clipboard.
- **`isAvailable`** — `true`; the existing switch stays for future widgets.
- **`appLimit(for:)`** — only relevant to App Shortcuts–style widgets.

Sizes are declared in the same file; each has `columns` and `rows` on the
grid (`Small` is 1 × 1, `Full` is 4 × 2, and so on). If you need a new size,
add it to `WidgetSize` and update `galleryOrder`.

## 2. Draw the widget

Create `Sources/Mochi/Views/Widgets/MyWidget.swift`. Follow the neighbours:

```swift
import SwiftUI

struct MyWidget: View {
    let size: WidgetSize
    let accent: Accent

    var body: some View {
        // Use the shared card surface and type tokens.
        MyContent()
            .card(accent: accent)        // or .padding + Theme...
            .accessibilityElement(children: .combine)
            .accessibilityLabel("My widget")
    }
}
```

Guidelines:

- Take only the data you need as parameters (`size`, models, services and
  `accent`). Do not reach for singletons.
- Use `Theme` fonts, spacing and colors, and the `Accent` passed in, so the
  widget follows the active theme.
- Give every size a deliberate layout. A `Small` widget that simply clips a
  larger layout is a bug.
- Keep the view cheap; it is redrawn as the notch animates.

## 3. Add it to the page switch

In `Sources/Mochi/Views/Widgets/WidgetPageView.swift`, add a case to
`WidgetView.content`:

```swift
case .myWidget:
    MyWidget(size: item.size, accent: model.accent)
```

`WidgetView` is used in both the live page and edit mode; the gallery
miniature is the same view scaled down.

## 4. Check the gallery

No registration is needed: `EditTray` iterates `WidgetKind.allCases` and shows
one `Miniature` per supported size. If a size is missing from `sizes`, it won't
appear there.

## 5. Accessibility and motion

- Provide `.accessibilityLabel`, `.accessibilityValue` and
  `.accessibilityHint` where the visual alone isn't clear. Decorative parts
  get `.accessibilityHidden(true)`.
- Every interactive control needs a label and, where useful, a hint.
- Respect Reduce Motion:
  ```swift
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  ```
  Use `Theme.Motion.reduceMotion` in non-view code. Replace springs and
  continuous movement with a fade or a static state.
- Never encode meaning only in color; pair it with a symbol or text.
- Widgets placed in edit mode automatically get VoiceOver move, resize and
  page actions from `EditCanvas`; make sure the content itself still reads
  sensibly when it is a child of that element.

## 6. Test it

Add tests in `Tests/MochiTests/`:

- Pure layout/formatting logic belongs in the model layer so it can be tested
  without a window. Look at `PageLayoutTests` and `WidgetFitTests`.
- Add the widget to `Tests/MochiTests/WidgetRenderTests.swift` so every size
  is rendered offscreen (include the widget in the render helpers there).
- Cover persistence if the widget stores a choice (see `ClockWidget`'s
  timezone setting once you add one).

Run the suite:

```sh
make test
# or, on a busy machine:
swift test --no-parallel
```

## 7. Inspect the renders

```sh
MOCHI_WIDGET_RENDERS=/tmp/mochi-widgets swift test --filter "WidgetRenderTests"
open /tmp/mochi-widgets
```

The PNGs show each widget at each size against the real card surface. Check
small sizes first: that's where crowding shows up.

## 8. Build the app

```sh
make build
make run
```

Open edit mode (right-click the notch, or **Edit Widgets…** in the menu bar),
find the widget in the tray, and try every size, the accessibility actions,
and VoiceOver (⌘F5).

## Checklist

- [ ] `WidgetKind` case with title, symbol, blurb and supported sizes
- [ ] View in `Sources/Mochi/Views/Widgets/`
- [ ] Case in `WidgetPageView`
- [ ] Gallery miniature appears at every supported size
- [ ] VoiceOver labels, values and hints
- [ ] Reduce Motion respected
- [ ] Unit tests for any logic
- [ ] `MOCHI_WIDGET_RENDERS` checked at every size
- [ ] `make test` and `make build` pass
