# Contributing to Mochi

Thank you for your interest in contributing to **Mochi**! Whether you are fixing your first typo, improving VoiceOver accessibility, building a new widget, or tackling macOS windowing edge cases, your help is welcome.

---

## Table of Contents

- [Getting Started](#getting-started)
  - [Prerequisites](#prerequisites)
  - [Fork and Clone](#fork-and-clone)
  - [Open in Xcode or Build from Terminal](#open-in-xcode-or-build-from-terminal)
- [Development Workflow](#development-workflow)
  - [Running Mochi Locally](#running-mochi-locally)
  - [Useful Debug Environment Variables](#useful-debug-environment-variables)
  - [Running Tests](#running-tests)
- [How to Contribute](#how-to-contribute)
  - [Finding Something to Work On](#finding-something-to-work-on)
  - [Branching and Commits](#branching-and-commits)
  - [Pull Request Guidelines](#pull-request-guidelines)
  - [Reporting Bugs and Requesting Features](#reporting-bugs-and-requesting-features)
- [Code & Design Conventions](#code--design-conventions)
  - [Architecture Principles](#architecture-principles)
  - [Swift & SwiftUI Style](#swift--swiftui-style)
  - [Testing Expectations](#testing-expectations)
  - [Accessibility & Motion](#accessibility--motion)
  - [Documentation Expectations](#documentation-expectations)

---

## Getting Started

### Prerequisites

- **macOS 14.0 (Sonoma)** or newer to run the compiled app (`macOS 26+` is needed at runtime only for Apple Intelligence / `FoundationModels`).
- **Xcode 26+** with the **Swift 6.2+ / macOS 26 SDK** to build from source (`isolated deinit` and `NSGlassEffectView` require the macOS 26 SDK).
- **Command Line Tools** (`xcode-select --install` if needed).
- No third-party package managers are required — `Sparkle` is resolved automatically via Swift Package Manager, and `mediaremote-adapter` is vendored in `Vendor/mediaremote-adapter/`.

### Fork and Clone

1. Fork the repository on GitHub (`https://github.com/mufeezqadri/Mochi`).
2. Clone your fork and add the upstream remote:

```sh
git clone https://github.com/YOUR_USERNAME/Mochi.git
cd Mochi
git remote add upstream https://github.com/mufeezqadri/Mochi.git
```

### Open in Xcode or Build from Terminal

You can develop using Xcode or the terminal:

```sh
# Open in Xcode
open Package.swift

# Or build the .app bundle from the terminal
make build
```

Available `Makefile` targets:

| Command | Description |
|---|---|
| `make build` | Build a debug `build/Mochi.app` bundle (includes MediaRemote adapter, Sparkle, and `mochi-hook`) |
| `make run` | Build debug bundle, stop any running instance, and launch `build/Mochi.app` |
| `make release` | Build an optimized universal (`arm64` + `x86_64`) release bundle |
| `make test` | Run the Swift Testing suite (`swift test`) |
| `make dmg` | Package a universal release DMG (`build/Mochi-<version>.dmg`) |
| `make stop` | Quit the running Mochi process |
| `make clean` | Remove `.build/` and `build/` |

> **Tip for Keychain & Privacy Permissions during local development:**
> By default, `make build` ad-hoc signs the app (`-`). An ad-hoc signature changes on every build, so macOS treats each build as a new app and re-prompts for Keychain or privacy permissions. If you have a free local "Apple Development" certificate, pass it via:
> ```sh
> MOCHI_LOCAL_SIGN_IDENTITY="Apple Development: Your Name (TEAMID)" make run
> ```
> If you do not need universal Now Playing during quick UI iteration, you can skip building the adapter:
> ```sh
> MOCHI_SKIP_ADAPTER=1 make build
> ```

---

## Development Workflow

### Running Mochi Locally

```sh
make run
```

Because Mochi is an accessory app (`LSUIElement = true`), it appears in your MacBook notch (or as a floating island at the top of displays without a notch) and adds a capsule icon to the menu bar.

### Useful Debug Environment Variables

Debug builds support several environment variables (prefixed `NOTCH_` for historical reasons) to jump directly to a UI state without clicking around:

```sh
# Keep the notch panel open and jump straight to the Timer page
NOTCH_PIN_OPEN=1 NOTCH_TAB=timer build/Mochi.app/Contents/MacOS/Mochi

# Test the AI pill UI without interfering with another running Mochi instance
NOTCH_NO_ISLAND=1 NOTCH_PILL_DEMO=1 NOTCH_PILL_BACKDROP=dark build/Mochi.app/Contents/MacOS/Mochi

# Test the screen recorder UI without permissions using a stand-in capture engine
NOTCH_RECORDER_DEMO=1 build/Mochi.app/Contents/MacOS/Mochi
```

See [README.md](README.md#debug-environment-variables) for the full list of debug flags.

### Running Tests

Mochi uses **Swift Testing** (`import Testing`, `@Suite`, `@Test`, `#expect`).

```sh
# Run the full test suite
make test

# Run tests sequentially if your machine is under heavy load
swift test --no-parallel

# Run a specific suite or test
swift test --filter "PageLayoutTests"
swift test --filter "AIPillTests"

# Render all widgets offscreen to PNGs for visual inspection
MOCHI_WIDGET_RENDERS=/tmp/mochi-widgets swift test --filter "WidgetRenderTests"
```

> **Note:** Never write tests that hit the live network, modify `UserDefaults.standard`, or pollute `~/Library/Preferences`. Use `ScratchDefaults`, `makePrivatePasteboard()`, `makeTemporaryDirectory()`, and protocol fakes from `Tests/MochiTests/TestSupport.swift`.

---

## How to Contribute

### Finding Something to Work On

- Look for issues labeled **`good first issue`** or **`help wanted`** in the [GitHub Issues](https://github.com/mufeezqadri/Mochi/issues) tab.
- Many parts of Mochi are isolated and easy to approach without knowing the whole app:
  - **Widgets** (`Sources/Mochi/Views/Widgets/`) — self-contained SwiftUI cards with clear size variants (`small`, `wide`, `tall`, `large`, `extraLarge`, `full`). See the [Adding a Widget guide](docs/adding-a-widget.md) for a step-by-step walkthrough.
  - **Themes & Motion** (`Sources/Mochi/Design/`) — OKLCH color palettes, contrast checks, and animation tokens.
  - **Services** (`Sources/Mochi/Services/`) — protocol-backed services that are straightforward to unit-test.
  - **Documentation & Accessibility** — VoiceOver labels, keyboard navigation, and guides.

If you plan to work on a larger feature or architectural change, open an issue first to discuss the design before investing heavy implementation time.

### Branching and Commits

1. Sync your `main` branch with `upstream/main`:
   ```sh
   git checkout main
   git pull upstream main
   ```
2. Create a descriptive branch for your change:
   ```sh
   git checkout -b fix/widget-resize-clipping
   # or
   git checkout -b feat/world-clock-widget
   ```
3. Write clear, concise commit messages describing **what** changed and **why**:
   - Imperative subject line (e.g., `Add VoiceOver actions for moving widgets in edit mode` or `Fix parallel timing flake in BluetoothBatteryModelTests`).
   - Keep commits focused and logical.

### Pull Request Guidelines

Before opening a pull request:

1. Build the app bundle (`make build`) and verify there are no new warnings or errors.
2. Run the test suite (`make test`) and confirm all tests pass.
3. Add or update unit tests in `Tests/MochiTests/` for any new logic or bug fix.
4. Include screenshots or screen recordings for any UI, animation, or layout changes.
5. Update `README.md` or `CHANGELOG.md` (`[Unreleased]`) if you changed user-facing behavior, build flags, or permissions.
6. Keep third-party notices intact (`THIRD-PARTY-NOTICES.md`, `Vendor/mediaremote-adapter/LICENSE`).
7. Fill out the pull request template clearly and link any related issue (e.g., `Fixes #12`).

### Reporting Bugs and Requesting Features

- **Bugs:** Use the [Bug Report](.github/ISSUE_TEMPLATE/bug_report.yml) template. Include your macOS version, Mac model, Mochi version, reproduction steps, and logs (never include API keys, tokens, or personal files).
- **Feature Requests:** Use the [Feature Request](.github/ISSUE_TEMPLATE/feature_request.yml) template. Explain the problem you are solving and how it fits Mochi's notch workspace.
- **Security Issues:** Do **not** open a public issue for security vulnerabilities. See [.github/SECURITY.md](.github/SECURITY.md).

---

## Code & Design Conventions

### Architecture Principles

- **Pure, testable models:** Business logic, grid math, state machines, and parsing live in `Sources/Mochi/Model/` and `Sources/Mochi/Services/` as pure Swift types with injected dependencies (`defaults`, `now`, `LineTransport`, `WeatherFetching`, etc.) rather than inside SwiftUI views.
- **Permission minimalism:** Permissions (Calendar, Bluetooth, Microphone, Camera, Screen Recording, Location, Downloads) are requested **only** when the user explicitly triggers the feature that requires them — never at launch.
- **Zero third-party UI frameworks:** Mochi uses SwiftUI + AppKit directly, with OKLCH color math and design tokens in `Sources/Mochi/Design/`.

### Swift & SwiftUI Style

- Target **Swift 6** strict concurrency (`Sendable`, `@MainActor`, `@Observable` instead of `ObservableObject`).
- Keep functions small and readable, with shallow nesting and early returns.
- Preserve existing docstrings (`///`) and inline comments explaining *why* a workaround or invariant exists.
- Prefer protocol abstractions over concrete singletons when introducing I/O, timers, or network calls so unit tests stay fast and offline.
- Do not add new third-party dependencies without discussing the licensing and maintenance impact first.

### Testing Expectations

- Every new model rule, parser, state transition, or bug fix should ship with Swift Testing tests in `Tests/MochiTests/`.
- Tests must be deterministic under parallel execution (`swift test`). Avoid tight wall-clock `Task.sleep` assertions — inject a clock (`TestClock`) or await deterministic signals (`waitUntil` from `TestSupport.swift`).
- Ensure `ScratchDefaults.tearDown()` and temporary directories are cleaned up (`defer` or `isolated deinit`).

### Accessibility & Motion

- Respect `@Environment(\.accessibilityReduceMotion)` (and `Theme.Motion.reduceMotion` outside views): replace springs and continuous motion with gentle fades or static states.
- Respect `@Environment(\.colorSchemeContrast)` / `Increase Contrast`.
- Provide meaningful `.accessibilityLabel`, `.accessibilityValue`, `.accessibilityHint`, and `.accessibilityHidden(true)` for decorative elements.

### Documentation Expectations

- New widgets: follow [docs/adding-a-widget.md](docs/adding-a-widget.md).
- New user-facing strings: wrap them in `String(localized:bundle:)` and add them to the String Catalog — see [docs/localization.md](docs/localization.md).
- Document any new environment variables, permissions, shortcuts, or `Makefile` targets in `README.md`.
- Add concise `///` doc comments to new public/internal types and non-obvious helpers.

---

Thank you for helping make Mochi better for the macOS community!
