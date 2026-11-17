# Notch

A macOS app that lives in the MacBook notch. Hover the notch and it expands into a panel.
On displays without a notch it shows a small pill at the top center.

## Requirements
- macOS 14+
- Xcode / Swift 6 toolchain

## Build & run
```sh
make run      # build debug .app and launch it
make release  # optimized build -> build/Notch.app
make stop     # quit the running app
make clean
```
Open `Package.swift` in Xcode to edit and debug.

## Layout
- `Sources/Notch/NotchController.swift` — panel placement and hover detection
- `Sources/Notch/NotchPanel.swift` — transparent window above the menu bar
- `Sources/Notch/NotchView.swift` — SwiftUI content (collapsed and expanded)
- `Sources/Notch/NotchShape.swift` — the animated notch silhouette
- `Sources/Notch/NotchGeometry.swift` — measures the physical notch
