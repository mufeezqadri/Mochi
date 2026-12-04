# FreeFlow (vendored)

[FreeFlow](https://github.com/zachlatta/freeflow) is a free, open-source Mac
dictation app by Zach Latta and contributors: hold a key, talk, and the words
are transcribed, cleaned up and typed into whatever you were writing. Mochi
ships its engine so you can dictate from the notch.

- Upstream: https://github.com/zachlatta/freeflow
- Commit: see `UPSTREAM_COMMIT`
- Licence: MIT (`LICENSE`, Copyright (c) 2026 Zach Latta)

## Layout

| Path | What |
|---|---|
| `Sources/` | FreeFlow's engine, **unmodified**: audio capture, transcription and cleanup, context capture, the shortcut matcher, and `AppState`, which runs the whole pipeline. |
| `Mochi/` | Mochi-owned files compiled into the same module. |

The module is built in the Swift 5 language mode (`Package.swift`), because
the upstream sources are written for it. Mochi's own code never imports the
engine types directly; it goes through the `@MainActor` `FreeFlowBridge` in
`Mochi/FreeFlowBridge.swift`, which is the whole public surface.

### `Mochi/`

- `FreeFlowBridge.swift`: starts and stops the engine's global shortcuts and
  dictation, edits its settings, and reports what it is doing as a
  `Sendable` `FreeFlowSnapshot`.
- `RecordingOverlay+Mochi.swift`: a stand-in for upstream `RecordingOverlay.swift`.
  Upstream, that file owns a panel that drops down from the notch. Mochi owns
  the notch, so the panel is gone; the manager only keeps the state of the
  current dictation (phase, level, start time, trigger mode) for the bridge.
  Its method signatures and main-queue hops match upstream, so `AppState.swift`
  needs no changes. Mochi shows dictation in the notch's wings instead.
- `UpdateManager+Mochi.swift`: a stub for upstream `UpdateManager.swift`.
  Upstream checks FreeFlow's GitHub releases and installs a FreeFlow build in
  place; inside Mochi that would replace Mochi, so nothing is ever available.
  Mochi updates itself with Sparkle.

## Not vendored

FreeFlow's app shell and windows are left out. Nothing in `Sources/` references
them.

| File | Why |
|---|---|
| `App.swift`, `AppDelegate.swift` | Mochi's `AppDelegate` owns the lifecycle. |
| `MenuBarView.swift`, `VocabularyNotificationManager.swift` | Mochi's status item has FreeFlow's menu entries. |
| `RecordingOverlay.swift` | Replaced (see above). |
| `UpdateManager.swift` | Replaced (see above). |
| `SettingsView.swift`, `SetupView.swift`, `ModelDropdownView.swift`, `ShortcutComponents.swift`, `SetupTestHotkeyHarness.swift`, `AppState+AddVocabularyButton.swift` | FreeFlow's settings and setup windows. Mochi has its own FreeFlow Settings panel for the basics (key, model, language, shortcuts, vocabulary); the other options keep FreeFlow's defaults. |
| `PipelineDebugContentView.swift`, `PipelineDebugPanelView.swift`, `TestCaseExporter.swift` | FreeFlow's run log and debug panel. |

## Updating

1. Copy the new upstream files over `Sources/` (the same list of files), and
   update `UPSTREAM_COMMIT`.
2. Re-check that nothing in `Sources/` now references a type from a file in
   "Not vendored".
3. Re-check that `RecordingOverlayManager` and `UpdateManager` in `Mochi/`
   still cover every member `AppState.swift` uses.
4. `swift build`.

## What the engine keeps on disk

FreeFlow names its folders after the bundle, so inside Mochi they are under
`~/Library/Application Support/Mochi/`:

- `.settings`: the provider API key (owner-only permissions).
- `PipelineHistory.sqlite` and `audio/`: the last 20 dictations with their
  recordings, for FreeFlow's run log. Mochi's panel doesn't show the log, but
  the engine still trims and keeps it.
- `is-recording`: a flag file that exists while dictation is listening.

Settings other than the key are in Mochi's `UserDefaults`, under FreeFlow's
own unprefixed key names (`hold_shortcut`, `custom_vocabulary`, …), which
don't collide with Mochi's keys.
