<p align="center">
  <img src="Resources/AppIcon-1024.png" width="128" height="128" alt="Mochi App Icon">
</p>

<h1 align="center">Mochi</h1>

<p align="center">
  <strong>A free, community-driven macOS productivity app that turns the MacBook notch into a calm, customizable workspace.</strong>
</p>

<p align="center">
  <a href="https://mochi-ecru-nine.vercel.app">Website</a> •
  <a href="https://github.com/mufeezqadri/Mochi">Repository</a> •
  <a href="#features">Features</a> •
  <a href="#installation">Install</a> •
  <a href="#build--development">Build</a> •
  <a href="CONTRIBUTING.md">Contributing</a> •
  <a href="#permissions--privacy">Privacy</a> •
  <a href="LICENSE">MIT Licence</a>
</p>

---

Mochi lives in the MacBook notch. Hover over the notch and it swells open into a workspace panel, settles on a soft spring, and shifts its OKLCH color palette with the time of day, your chosen theme, or the album artwork currently playing. On displays without a hardware notch, Mochi draws a compact floating island along the top edge.

Built natively in **Swift 6** and **SwiftUI** for **macOS 14.0 (Sonoma)** and later, Mochi brings together customizable widget pages, universal music controls, a drag-and-drop file Shelf, a searchable clipboard history, an on-demand AI pill, and a built-in screen recorder — without forcing permissions at launch.

> [!NOTE]
> **Screenshots & Demo GIF:** Live screen-recorded walkthrough GIFs and full open-notch screenshots are being prepared for the public v0.1.0 launch (see [`launch/demo-video-script.md`](launch/demo-video-script.md)). Clean offscreen renders from Mochi's built-in preview generators are shown below.

## Previews

| Notch Workspace | AI Pill (`⌥Space`) | Screen Recorder (`⌥⇧R`) |
| :---: | :---: | :---: |
| ![Mochi Notch Preview](docs/assets/welcome-notch.png) | ![Mochi AI Pill Preview](docs/assets/welcome-ai-pill.png) | ![Mochi Screen Recorder Preview](docs/assets/welcome-recorder.png) |

| Now Playing Widget | Weather Widget |
| :---: | :---: |
| ![Now Playing Widget](docs/assets/widget-now-playing.png) | ![Weather Widget](docs/assets/widget-weather.png) |

<!-- Placeholder: add docs/assets/mochi-demo.gif here once recorded via launch/demo-video-script.md -->

---

## Why Mochi Exists

The top center of every modern MacBook screen has a hardware cutout that usually sits idle. Mochi turns that space into a quiet, fast-access surface for the tools you reach for dozens of times a day — media playback, timers, next calendar meeting, temporary file parking, recent clipboard items, quick AI questions, and short screen recordings — while staying invisible over fullscreen apps and respecting macOS accessibility settings.

Mochi is developed openly so Mac users and Swift developers can inspect every permission, customize its widgets, and help shape what comes next.

---

## Features

- **Customizable Pages**: Organize up to 6 pages (defaults: Home, Shelf, and Timer) instead of fixed tabs. Switch pages from the header or with a two-finger horizontal swipe inside the panel. Empty pages stay visible during editing so you can drop widgets onto them, and clean themselves up when you finish.
- **14 Widgets on a 4 × 2 Grid**: Place and resize widgets across `Small` (1×1), `Wide` (2×1), `Tall` (1×2), `Large` (2×2), `Extra Large` (3×2), and `Full` (4×2):
  - **Now Playing**: Universal playback info, artwork, scrubbing, and controls across media apps (plus optional synced lyrics).
  - **Glance**: Date, temperature, and your next calendar event with one-click meeting join links.
  - **Clock**: Time and weekday across compact and analog-face layouts.
  - **Next Event**: Dedicated upcoming calendar event view.
  - **Timer**: Presets (1, 5, 10, 25 min), custom durations (`+`/`−` or dial drag), multiple simultaneous timers, live wing countdowns, and a soft chime.
  - **Record**: Start, pause, and stop screen recordings directly from a widget.
  - **Battery**: Mac charge status plus connected Bluetooth audio device battery levels.
  - **App Shortcuts**: Launch your favorite apps right from the notch.
  - **Shelf & Clipboard** (combined or standalone): Files and clipboard history in one tile or dedicated full-width tiles.
  - **Ask AI**: Quick launch into the AI pill (with optional copied-text actions).
  - **Weather**: Current conditions, hourly outlook, and tomorrow's forecast via Open-Meteo (with system, °C, or °F units, and either typed city search or reduced-accuracy CoreLocation).
  - **FreeFlow**: Dictate into any app (see below).
- **In-Notch Edit Mode**: Right-click the open panel → **Edit Widgets…**, click the grid button beside the battery, or press `⌘,` from the menu bar item. Drag widgets to move or swap, drag the corner grip to resize, add from a gallery of live miniatures, and rename, reorder, or change page SF Symbols.
- **Shelf**: Drag files onto the notch to park them, then drag them out, open them, or AirDrop them. Dragging a file over the notch automatically jumps to the Shelf page (or creates a temporary Shelf page while holding files).
- **Clipboard History**: Tracks the last 50 copied items (text, links, images, and files) with pinning, search, and on-device Vision OCR text recognition for copied images. Password-manager items marked concealed or transient (`org.nspasteboard.ConcealedType`, `TransientType`, 1Password) are skipped. Dictation transcripts from Handy and Superwhisper are also captured cleanly.
- **Screen Recording (`⌥⇧R`)**: Powered by ScreenCaptureKit and AVAssetWriter. Pick whole display, one window, or a dragged area; mix microphone and system audio into a single H.264 + AAC `.mp4` saved to `~/Movies/Mochi Recordings/` and placed on the Shelf; optionally include a draggable camera bubble (double-click to resize). Includes post-recording **Trim**, **Export GIF**, and on-device **Transcript** tools.
- **Live Activities, Peeks & Themes**: Collapsed wings show live recording, music, timer, charging, and low-battery indicators, plus brief peeks for track changes, finished timers, volume, brightness, keyboard backlight, headphone connections (with battery), finished downloads, screenshots, and 1-minute meeting reminders. Choose from Daylight (`Automatic`), `Mochi Pink`, `Matcha`, `Ocean`, `Lavender`, `Sunset`, `Mono`, or `Match Album Art`, along with Mochi's notch personalities and reactions.
- **FreeFlow Dictation (Fn)**: Mochi ships the engine of [FreeFlow](https://github.com/zachlatta/freeflow), the open-source alternative to Wispr Flow. Hold `Fn` (or tap `⌘Fn` to start and stop) and whatever you say is transcribed, cleaned up, and typed where you were writing. On macOS 26+ with Apple Intelligence, **Cleanup & context → Apple Intelligence** cleans transcripts and uses optional text-only app context entirely on-device, with no cloud fallback; audio transcription still uses your provider. Cloud cleanup is also available. App context is off by default; when explicitly enabled for cloud cleanup it can include selected text, app/window details, and a screenshot (Apple mode never captures a screenshot). Dictation needs a free Groq key or any OpenAI-compatible transcription provider, set up in **FreeFlow Settings…** from the menu bar or the **FreeFlow** widget. Audio goes to that transcription provider; there is no Mochi or FreeFlow server. Completed Mochi dictations appear in Clipboard history, and FreeFlow Settings can delete its separate 20-item transcript/audio history.
- **AI Pill (`⌥Space`) & Minimized Ball**: Tap `⌥Space` to type or hold to speak (on-device speech recognition); answers stream into a translucent glass pill you can drag anywhere. Supports Apple's on-device model (macOS 26+ with Apple Intelligence) or Google Gemini using your own free Google AI Studio key stored in your Keychain, plus quick handoff to Claude or ChatGPT. Minimize (`–`) or leave idle for 25 seconds to shrink into an interactive floating ball that preserves the session until closed (`Esc` or `×`).
- **Multi-Display & Fullscreen Aware**: Pick a target screen in Menu Bar → **Display** (`Automatic` prefers the built-in notch display). Over fullscreen apps, the collapsed island steps aside and returns on top-edge hover or `⌥⌘N`. See [docs/multi-display.md](docs/multi-display.md) for hot-plug, wake and clamshell behavior.
- **Accessibility & System Integration**: Respects macOS **Reduce Motion** (replacing springs with gentle fades), **Increase Contrast**, VoiceOver labels, and optional **Launch at Login**.

### Optional Visual Features (on by default)

Menu bar item → **Features** holds two switches and their setup actions. Turn either of them off there:

- **Synced Lyrics**: Shows the current and next line in the Large, Extra Large, and Full Now Playing cards. Lines come from [LRCLIB](https://lrclib.net) for the track that is playing, and are cached at `~/Library/Caches/Mochi/Lyrics`. Only a playing track triggers a lookup.
- **Character Shadow Clones**: Shows one small floating ghost per running Claude Code subagent. Choose **Install Claude Hooks…** to add opt-in `SubagentStart`/`SubagentStop` hooks to `~/.claude/settings.json` (a backup is kept), then restart your Claude Code sessions. The `mochi-hook` helper strips tool output and transcripts before sending only the event to `~/Library/Application Support/Mochi/clones.sock`. It never changes a permission decision.

These adapt ideas and code from [Glance for Mac](https://github.com/glanceformac/glance) (MIT); see [`THIRD-PARTY-NOTICES.md`](THIRD-PARTY-NOTICES.md), which also ships inside the app.

---

## Requirements & Compatibility

- **Supported macOS (runtime):** macOS 14.0 (Sonoma) and later (`LSMinimumSystemVersion = 14.0`).
- **Architectures:** Universal binary (`arm64` Apple silicon and `x86_64` Intel).
- **On-device AI (`Apple Intelligence`):** Requires macOS 26+ on an Apple Intelligence-eligible Mac; Gemini with your own API key works on macOS 14+.
- **Build Toolchain:** Xcode 26+ / Swift 6.2+ with the macOS 26 SDK (uses Swift 6.2 `isolated deinit`, `NSGlassEffectView`, and `FoundationModels` guarded by `#available(macOS 26, *)`).

---

## Installation

1. Download the latest `Mochi-<version>.dmg` from [GitHub Releases](https://github.com/mufeezqadri/Mochi/releases) (or build from source below).
2. Open the DMG and drag **Mochi** into **Applications**.

Mochi isn't notarized by Apple yet, so the first time you open it macOS says it can't check it for malicious software. To open it anyway:

1. Open Mochi once and dismiss the warning.
2. Go to **System Settings › Privacy & Security**, scroll down, and click **Open Anyway** next to the message about Mochi. Confirm with your password.

You only do this once. (On macOS 15 and later, right-click › Open no longer skips the warning; use the steps above.) Or, from Terminal:

```sh
xattr -dr com.apple.quarantine /Applications/Mochi.app
```

### Coming from Notch

Mochi used to be called Notch (bundle id `io.github.mufeezqadri.notch`). The first time Mochi opens, if it has no page layout yet, it copies every setting from Notch (pages and widgets, Shelf, clipboard history, pill placement, AI and recorder settings, display choice) and, once, the Gemini key from Notch's Keychain item (macOS may ask you to allow that; if you don't, enter the key again in AI Settings). Notch's settings are left as they were, so you can delete `Notch.app` afterwards.

macOS asks again for each permission (Screen Recording, Microphone, Calendars, and so on), because Mochi is a new app to it. Turn **Launch at Login** on again from the menu bar item if you used it.

To restore settings from a backup instead (for example an exported `io.github.mufeezqadri.notch.plist`), quit Mochi, put the file at `~/Library/Application Support/Mochi/import-settings.plist`, and open Mochi. It is imported once (its page layout replaces the current one) and renamed to `import-settings.plist.imported`.

---

## Build & Development

Clone the repository and build with `make`:

```sh
git clone https://github.com/mufeezqadri/Mochi.git
cd Mochi
make build
```

Open `Package.swift` in Xcode to edit and debug.

### Makefile Commands

| Command | Description |
|---|---|
| `make build` | Debug `.app` bundle → `build/Mochi.app` (includes the MediaRemote adapter, Sparkle, and `mochi-hook`) |
| `make run` | Build debug bundle, stop any running Mochi instance, and launch `build/Mochi.app` |
| `make release` | Optimized universal release `.app` bundle (`arm64` + `x86_64`) |
| `make test` | Run the Swift Testing test suite (`swift test`) |
| `make dmg` | Universal release build packaged as `build/Mochi-<version>.dmg` |
| `make appcast NOTES=notes.md` | Generate `build/appcast.xml` Sparkle update feed for the built DMG |
| `make publish NOTES=notes.md` | Create a GitHub release with the DMG and `appcast.xml` (`gh release create`) |
| `make version V=0.2.0` | Set `CFBundleShortVersionString` and bump `CFBundleVersion` in `Resources/Info.plist` |
| `make stop` | Quit the running Mochi app |
| `make clean` | Remove `.build/` and `build/` |

### Build Options

Environment variables supported by `scripts/bundle.sh` and `scripts/make_dmg.sh`:

- `MOCHI_SKIP_ADAPTER=1`: Leave the MediaRemote adapter out (Now Playing falls back to Music and Spotify via AppleScript).
- `MOCHI_SCRATCH_PATH=<dir>`: Use a different SwiftPM scratch path (default `.build`).
- `MOCHI_ARCHS="arm64 x86_64"`: Architectures to build (release defaults to both; debug defaults to your Mac's architecture).
- `MOCHI_LOCAL_SIGN_IDENTITY=<identity or SHA-1>`: Sign with this certificate (for example a free `"Apple Development"` certificate) instead of ad-hoc, so macOS keeps Keychain and privacy grants across rebuilds.
- `MOCHI_SIGN_IDENTITY="Developer ID Application: Name (TEAMID)"`: Distribution signing with hardened runtime (`Resources/Mochi.entitlements`) and secure timestamp.
- `MOCHI_NOTARY_PROFILE=<profile>`: `notarytool` Keychain profile for notarizing and stapling the DMG.
- `MOCHI_DMG_PLAIN=1`: Skip Finder window styling when packaging the DMG.

The app used to be called Notch; every `NOTCH_*` build variable still works as a fallback.

### Release & Notarization

1. `make version V=x.y.z`
2. `make dmg` builds `build/Mochi-x.y.z.dmg`: a universal (Apple silicon + Intel) app in a styled drag-to-Applications window. The window styling scripts Finder, so the first run asks to let your terminal control Finder; if you decline, the DMG still builds as a plain folder (`MOCHI_DMG_PLAIN=1` skips styling).
3. Upload the DMG (and optionally `build/appcast.xml` via `make appcast`), for example:
   `gh release create vx.y.z build/Mochi-x.y.z.dmg` (or `make publish NOTES=notes.md`).

Without an Apple Developer Program membership, the app is ad-hoc signed, so users go through the **Open Anyway** step above. With one, create a **Developer ID Application** certificate (Xcode › Settings › Accounts › Manage Certificates), store notarization credentials once with `xcrun notarytool store-credentials mochi`, and build with:

```sh
MOCHI_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
MOCHI_NOTARY_PROFILE=mochi make dmg
```

That signs with the hardened runtime (`Resources/Mochi.entitlements`), notarizes, and staples the DMG so it opens with no warning.

### Debug Environment Variables

These kept their `NOTCH_` prefix (they are for development only):

- `NOTCH_PIN_OPEN=1`: Keep the panel open (design work, screenshots).
- `NOTCH_TAB=<page name>|<0-based index>`: Open on that page, for example `Timer` or `2` (debug builds only; pair with `NOTCH_PIN_OPEN=1`).
- `NOTCH_MEDIAREMOTE_ADAPTER_DIR=<dir>`: Folder holding `mediaremote-adapter.pl` and `MediaRemoteAdapter.framework`, for running outside the app bundle (`swift run`).
- **AI pill (debug builds only):**
  - `NOTCH_PILL_DEMO=1|long|listen|setup|settings|ball|ask:<question>`: Summons the pill with a sample answer, a long scrolling answer, the listening state, setup steps, AI Settings, the minimized ball, or a live question.
  - `NOTCH_PILL_AT=x,y`: Places the pill's top-center in screen points (not saved).
  - `NOTCH_PILL_BACKDROP=white|dark`: Lays a plain backdrop window behind it.
  - `NOTCH_PILL_DELAY=<s>` / `NOTCH_PILL_CLOSE_AFTER=<s>`: Controls demo timing.
  - `NOTCH_PILL_TRACE=1`: Logs window spring frames.
  - `NOTCH_NO_ISLAND=1`: Runs only the pill (no island, status item, or hotkeys).
  - `NOTCH_RENDER_ASKAI=<folder>` / `NOTCH_RENDER_BALL=<folder>` / `NOTCH_RENDER_WELCOME=<folder>`: Renders Ask AI widgets, ball faces, or Welcome Tour steps to PNGs and quits.
- **Screen recording (debug builds only):**
  - `NOTCH_RECORDER_DEMO=1`: Runs the recorder on a stand-in engine that captures nothing and needs no permission (to preview the panel, countdown, wings, header controls, and finished peek).
  - `NOTCH_RENDER_RECORDER=<folder>`: Renders the Record widget's states, header controls, countdown, and finished peek to PNGs and quits (pair with `NOTCH_NO_ISLAND=1`).
  - `NOTCH_RECORDER_LEGACY_MIC=1`: Records the microphone through `AVCaptureSession`, the macOS 14 path.
- **Widget gallery renders (tests):**
  - `MOCHI_WIDGET_RENDERS=<folder> swift test --filter "WidgetRenderTests"`: Renders every widget at every size and state to PNGs offscreen.

Example:

```sh
NOTCH_PIN_OPEN=1 NOTCH_TAB=timer build/Mochi.app/Contents/MacOS/Mochi
```

---

## Project Architecture

```text
Sources/
├── Mochi/
│   ├── App/           # Entry point, AppDelegate, MainMenu, NotchMigration, SettingsBackup, Sparkle Updater, Debug runners
│   ├── Window/        # NotchController, NotchPanel, PillController, RecorderController, FreeFlowController, DisplayPreference, FullscreenWatcher, HotKey, CameraBubble, TrimWindow
│   ├── Model/         # Observable state & pure logic: NotchViewModel, PageLayout, LayoutStore, WidgetGrid, EditPlan, CustomizeModel, PillModel, RecorderModel, FreeFlowModel, MochiReactions
│   ├── Views/         # Root NotchView, ShelfView, ClipboardView, TimerView, PeekViews
│   │   ├── Edit/      # In-notch edit canvas, header, gallery/inspector tray, SF Symbol picker
│   │   ├── Onboarding/# Welcome Tour views
│   │   ├── Pill/      # AI pill, glass surface, minimized ball, AI Settings, shortcut recorder
│   │   ├── Recorder/  # Recording setup panel, countdown, area picker, finished peek
│   │   ├── FreeFlow/  # FreeFlow Settings (access, transcription, Apple/cloud cleanup, context, shortcuts, history)
│   │   └── Widgets/   # WidgetPageView + all 14 widget implementations
│   ├── Services/      # Media (MediaRemote + AppleScript + LyricsService), AI (AppleBrain, GeminiBrain, SpeechListener, SecretStore), Recorder (ScreenCaptureKit + AVAssetWriter + AudioMixer + Trim/GIF/Transcript), Battery, Bluetooth, Calendar, Weather, Clipboard, Shelf, Downloads, Screenshots, Speech history, CharacterCloneService
│   └── Design/        # Theme tokens, OKLCH color math, NotchTheme, Motion, Surfaces, Components, NotchShape
└── MochiHook/         # Lightweight CLI helper for opt-in Claude Code subagent hooks
Tests/MochiTests/      # Swift Testing suite covering models, layout, AI pill, recorder, media, weather, and rendering
Vendor/mediaremote-adapter/ # Vendored BSD-3-Clause adapter sources + build.sh
Vendor/freeflow/       # FreeFlow's MIT engine + Mochi's bridge and on-device processing hooks; see its README
Resources/             # Info.plist, Mochi.entitlements, AppIcon.icns, AppIcon-1024.png
scripts/               # bundle.sh, make_dmg.sh, make_appcast.sh, publish_release.sh, set_version.sh, make_icon.swift, install-claude-hooks.sh
```

---

## Permissions & Privacy

A permission is asked for **only when a feature that needs it is used**, never at launch.

| Permission | When | Why |
|---|---|---|
| **Calendars** | You click **Connect Calendar** on the Glance widget | Show your next event |
| **Location** | You click **Use my location** on the Weather widget | Reduced-accuracy coordinates rounded to ~1 km before querying Open-Meteo (typing a city needs no permission) |
| **Bluetooth** | You turn on Peeks → **Headphones Connected** | Headphone connect/disconnect peeks and battery levels |
| **Downloads folder** | You turn on Peeks → **Download Finished** | Download-finished peeks |
| **Microphone & Speech Recognition** | The first time you hold the AI shortcut to talk | Hear your question; speech is turned into text on this Mac |
| **Screen & System Audio Recording** | The first time you start a screen recording (or list windows to record) | Record the screen and the Mac's sound. macOS asks once; after you turn Mochi on, quit and reopen it. If it's off, the panel explains where to turn it on with a button to System Settings |
| **Microphone** | The first time you turn on Microphone in the recording panel, start a recording with it on, or start FreeFlow dictation | Record your voice, or hear what you want to dictate |
| **Accessibility** | The first time you set up or start FreeFlow dictation | Type what you dictated into the app you were writing in, and see the `Fn` shortcut in every app. FreeFlow needs this; it's asked for from FreeFlow Settings, never at launch |
| **Screen Recording** | You enable **Use app context for cleanup** with Cloud cleanup | Optional window/desktop screenshot for context. App context is off by default. Apple Intelligence mode uses text-only context and never captures a screenshot |
| **Camera** | The first time you turn on the Camera bubble | Show you in the round bubble on screen |
| **Automation (Music, Spotify)** | Only if the MediaRemote adapter is unavailable and the AppleScript fallback is in use | Show and control Music/Spotify |

If the microphone or camera is refused, the recording panel explains it in plain words with a button that opens the right Privacy pane; you can still record without it. Volume, brightness, and keyboard-backlight peeks, the clipboard, fullscreen detection, and global hotkeys need no permission. Questions sent to Gemini go to Google using your own key (stored in Keychain); Apple's model answers on this Mac. FreeFlow audio always goes to the transcription provider shown in Settings. Apple Intelligence cleanup and text-only context stay on this Mac and never fall back to cloud cleanup; Cloud cleanup/context may send transcript text and the explicitly enabled context to that provider. FreeFlow's local 20-item transcript/audio history can be deleted from Settings.

---

## Troubleshooting

- **"Mochi cannot be opened because Apple cannot check it for malicious software"**: Follow the **Open Anyway** instructions under [Installation](#installation) or run `xattr -dr com.apple.quarantine /Applications/Mochi.app`.
- **Screen Recording stays blank or fails after granting permission**: macOS requires quitting and reopening Mochi once after toggling Screen & System Audio Recording in System Settings.
- **Now Playing only detects Apple Music or Spotify**: Check whether `Contents/Frameworks/MediaRemoteAdapter.framework` was built cleanly (note that Apple's private MediaRemote framework can change across macOS releases; Mochi falls back to AppleScript automatically).
- **macOS keeps asking for Keychain or permissions after every local rebuild**: Ad-hoc signatures change per build. Pass `MOCHI_LOCAL_SIGN_IDENTITY="Apple Development: ..."` when running `make build` or `make run`.
- **Tests fail sporadically when run in parallel**: Run `swift test --no-parallel` or target a single suite with `swift test --filter <SuiteName>`.

---

## Third-Party Notices

Mochi includes or adapts the following open-source components (see [`THIRD-PARTY-NOTICES.md`](THIRD-PARTY-NOTICES.md) for full details):

- **[mediaremote-adapter](https://github.com/ungive/mediaremote-adapter)** (`v0.7.7`, BSD-3-Clause, Copyright (c) 2025 Jonas van den Berg and contributors): Vendored unmodified under `Vendor/mediaremote-adapter/`, with its `LICENSE` and `VERSION` bundled at `Contents/Resources/mediaremote-adapter/`. It reads Apple's private MediaRemote framework via `/usr/bin/perl`; if a macOS update breaks it, Mochi falls back to AppleScript (Music and Spotify only) without errors.
- **[Sparkle](https://github.com/sparkle-project/Sparkle)** (`2.10.1`, BSD-3-Clause-style license): Automatic app updates via signed appcast and EdDSA verification, bundled in `Contents/Frameworks/Sparkle.framework`.
- **[FreeFlow](https://github.com/zachlatta/freeflow)** (MIT License, Copyright (c) 2026 Zach Latta): The dictation engine behind Mochi's FreeFlow Dictation, vendored in `Vendor/freeflow/` with its `LICENSE` bundled at `Contents/Resources/freeflow/`. Only the engine ships; FreeFlow's own windows, menu bar item and updater are not included (see [`Vendor/freeflow/README.md`](Vendor/freeflow/README.md)).
- **[Glance for Mac](https://github.com/glanceformac/glance)** (MIT License, Copyright (c) 2026 Glance for Mac contributors): Ideas and adapted code for Mochi's optional Synced Lyrics and Character Shadow Clones features.

---

## Contributing

Contributions of all sizes are warmly welcomed — from first-time macOS/SwiftUI fixes and accessibility improvements to new widgets and AI backends.

- Read [`CONTRIBUTING.md`](CONTRIBUTING.md) for setup, architecture conventions, and PR guidelines.
- Review [`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md) for community standards.
- Browse open issues (`good first issue` / `help wanted`) on [GitHub Issues](https://github.com/mufeezqadri/Mochi/issues).
- Report security issues privately via [`SECURITY.md`](.github/SECURITY.md).

---

## Licence

Mochi is released under the [MIT License](LICENSE). All third-party components retain their respective licences and copyright notices in [`THIRD-PARTY-NOTICES.md`](THIRD-PARTY-NOTICES.md) and [`Vendor/mediaremote-adapter/LICENSE`](Vendor/mediaremote-adapter/LICENSE).
