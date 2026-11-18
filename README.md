# Mochi

Mochi is a macOS app that lives in the MacBook notch. Hover the notch and it swells open
into a panel, settles on a soft spring, and its colors drift with the time of
day or the artwork that is playing. On displays without a notch it draws a
small notch of its own, hanging from the top edge.

## Requirements
- macOS 14+
- Xcode / Swift 6 toolchain (Swift Package, no third-party Swift dependencies)

## Build & run
```sh
make build    # debug .app -> build/Mochi.app (includes the MediaRemote adapter)
make run      # build and launch
make release  # optimized build
make test     # run the test suite (Swift Testing, 650 tests)
make dmg      # universal release build packaged as build/Mochi-<version>.dmg
make version V=0.2.0   # set the version and bump the build number
make stop     # quit the running app
make clean
```
Open `Package.swift` in Xcode to edit and debug.

Build options (environment variables for `scripts/bundle.sh`):
- `MOCHI_SKIP_ADAPTER=1`: leave the MediaRemote adapter out (now playing falls back to Music and Spotify via AppleScript)
- `MOCHI_SCRATCH_PATH=<dir>`: use a different SwiftPM scratch path (default `.build`)
- `MOCHI_ARCHS="arm64 x86_64"`: architectures to build (release defaults to both, debug to this Mac's)
- `MOCHI_LOCAL_SIGN_IDENTITY=<identity or SHA-1>`: sign with this certificate (for example a free "Apple Development" one) instead of ad-hoc, so macOS keeps Keychain and privacy grants across builds

The app used to be called Notch; every `NOTCH_*` build variable still works as a fallback.

## Install
Download `Mochi-<version>.dmg`, open it and drag Mochi into Applications.

Mochi isn't notarized by Apple yet, so the first time you open it macOS says it
can't check it for malicious software. To open it anyway:

1. Open Mochi once and dismiss the warning.
2. Go to **System Settings › Privacy & Security**, scroll down, and click
   **Open Anyway** next to the message about Mochi. Confirm with your password.

You only do this once. (On macOS 15 and later, right-click › Open no longer
skips the warning; use the steps above.) Or, from Terminal:
`xattr -dr com.apple.quarantine /Applications/Mochi.app`

## Coming from Notch
Mochi used to be called Notch (bundle id `io.github.mufeezqadri.notch`). The first
time Mochi opens, if it has no page layout yet, it copies every setting from Notch
(pages and widgets, Shelf, clipboard history, pill placement, AI and recorder
settings, display choice) and, once, the Gemini key from Notch's Keychain item
(macOS may ask you to allow that; if you don't, enter the key again in AI Settings).
Notch's settings are left as they were, so you can delete Notch.app afterwards.

macOS asks again for each permission (Screen Recording, Microphone, Calendars and so
on), because Mochi is a new app to it. Turn Launch at Login on again from the menu
bar item if you used it.

To restore settings from a backup instead (for example an exported
`io.github.mufeezqadri.notch.plist`), quit Mochi, put the file at
`~/Library/Application Support/Mochi/import-settings.plist` and open Mochi. It is
imported once (its page layout replaces the current one) and renamed to
`import-settings.plist.imported`.

## Release
1. `make version V=x.y.z`
2. `make dmg` builds `build/Mochi-x.y.z.dmg`: a universal (Apple silicon + Intel)
   app in a styled drag-to-Applications window. The window styling scripts Finder,
   so the first run asks to let your terminal control Finder; if you decline, the
   DMG still builds, as a plain folder (`MOCHI_DMG_PLAIN=1` skips styling).
3. Upload the DMG, for example to a GitHub release:
   `gh release create vx.y.z build/Mochi-x.y.z.dmg`

Without an Apple Developer Program membership the app is ad-hoc signed, so users
go through the Open Anyway step above. With one, create a **Developer ID
Application** certificate (Xcode › Settings › Accounts › Manage Certificates),
store notarization credentials once with
`xcrun notarytool store-credentials mochi`, and build with:

```sh
MOCHI_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
MOCHI_NOTARY_PROFILE=mochi make dmg
```

That signs with the hardened runtime (`Resources/Mochi.entitlements`), notarizes,
and staples the DMG, so it opens with no warning.

## Features
- **Pages**: the panel shows pages you define instead of fixed tabs. The default set is Home, Shelf (holding Shelf & Clipboard) and Timer. Switch with the header or a two-finger swipe. Up to 6 pages. A page with nothing on it never shows: it stays while you edit (so you can drop something on it) and is deleted when you finish. If every page is empty, the first stays with a "Right-click to add widgets" hint
- **Widgets**: everything on a page is a widget on a 4 × 2 grid, in the sizes it comes in (Small 1×1, Wide 2×1, Tall 1×2, Large 2×2, Extra Large 3×2, Full 4×2): Now Playing (any app, with artwork, scrubbing and controls), Glance, Clock, Next Event, Timer (Small, Wide or the full timer), Record (Small or Wide: a big record button, then the time, Pause and Stop), Battery, App Shortcuts (launch your apps from the notch), Shelf & Clipboard (both in one tile: Large has a Files | Clipboard switch, Extra Large and Full show both side by side), Shelf and Clipboard on their own (Large, Extra Large or Full; one of each, and not alongside Shelf & Clipboard), and Ask AI (Small or Wide; click to ask the AI pill)
- **Edit mode, in the notch**: right-click the open panel → Edit Widgets…, click the grid button beside the battery, or menu bar item → Edit Widgets… (⌘,). The panel grows a tray and the page becomes the canvas: drag widgets to move them (dropping one on another swaps them), drag the corner grip to resize, ⊖ to remove. The tray is a gallery of live miniatures at every size (click to add, drag to place) or, for the selected widget, its sizes, Move to page and, for App Shortcuts, its apps with one-click suggestions (running and installed apps), Choose… and drops from Finder. The header's page menu renames, changes the symbol, reorders and deletes pages; + adds one. Done, Esc or a click outside finishes; every change is saved at once
- **Shelf**: drag files onto the notch to park them, then drag them out, open them, or AirDrop them. Dragging a file over the notch jumps to the page with the Shelf (or Shelf & Clipboard, switched to Files); if you removed the Shelf widget, a temporary Shelf page appears while it holds files
- **Clipboard**: history of copied text, links, images and files (the last 50; pin, re-copy, delete, clear). Password-manager copies marked concealed or transient are skipped. Text, links and files persist; images last for the session
- **Timer**: presets (1, 5, 10, 25 min), a custom duration (+/−, or drag the dial), several timers at once, a live countdown in the wings and a soft chime when done
- **Screen recording, like Loom**: press ⌥⇧R, choose Record Screen… from the menu bar item, or click the Record widget. A small panel under the notch asks what to record (the whole screen, one window, or an area you drag out), whether to include your microphone (pick which one), the Mac's sound, and a round camera bubble you can drag anywhere (double-click it for a bigger one); the bubble is part of the recording, the rest of Mochi never is. Start (or ⌥⇧R again) counts 3-2-1 and records. The collapsed notch shows a red dot and the time; hover it for Pause/Resume, Stop and Discard (which asks first). ⌥⇧R or the menu item also stops. You get an H.264 + AAC .mp4 with your voice and the Mac's sound mixed into one track, saved to ~/Movies/Mochi Recordings/ with a dated name and put on the Shelf (drag it anywhere, AirDrop it). A small peek offers Show in Finder and Copy (paste the movie straight into Slack, Mail or Messages). If the display is unplugged or the disk is nearly full, the recording stops and keeps what it has. The shortcut can be changed in the panel
- **Live activities** in the collapsed wings: screen recording, music, timer, charging, low battery
- **Peeks** (short swells of the wings): track change, timer done, volume change, headphones connected or disconnected, download finished. Toggle them in the menu bar item → Peeks
- **Displays**: menu bar item → Display picks the screen (Automatic prefers the built-in notch). Over a fullscreen app the island steps aside; hover the top for a moment or press ⌥⌘N to bring it back
- **AI pill**: press ⌥Space anywhere. Tap it to type a question; hold it and speak, and the words appear as you talk, then let go to send. A puffy, see-through pill swells out of the notch, the answer streams in, and you can drag the pill anywhere (it remembers where). It keeps the conversation for follow-ups until you close it (Esc or ×), then forgets it; nothing is saved to disk. Answers come from Apple's on-device model (macOS 26+ with Apple Intelligence) or Gemini with your own free Google AI Studio key. The label in the pill switches between them; Claude ↗ and ChatGPT ↗ hand the question to those services. Menu bar item → AI Settings… (or the gear in the pill) holds the choice, the Gemini key (kept in your Keychain) and the shortcut
- **The ball**: click – in the pill (or leave it alone for 25 seconds: nothing typed, no answer coming, pointer elsewhere, AI Settings closed) and it shrinks into a small round ball with a face, right where the pill was, keeping the conversation. The ball blinks now and then, watches the pointer when it's near and does a happy hop when you point at it (with Reduce Motion on, its face stays still). Click it, press ⌥Space or choose Ask AI to bring the pill back with your last question and answer; drag it anywhere (the pill then opens from there too). Right-click → Close sends it back into the notch and forgets the conversation; Esc and × on the pill still do that too
- **Shortcuts**: ⌥⌘N opens or closes the panel; ⌥⇧R starts and stops a screen recording; two-finger swipe left/right inside the open panel changes pages
- Respects Reduce Motion (springs become gentle fades) and Increase Contrast
- Launch at Login from the menu bar item

## Permissions
Each one is asked for only when the feature is first used, never at launch.

| Permission | When | Why |
|---|---|---|
| Calendars | You click **Connect Calendar** on the Glance widget | Show your next event |
| Bluetooth | You turn on Peeks → Headphones Connected | Headphone connect/disconnect peeks |
| Downloads folder | You turn on Peeks → Download Finished | Download-finished peeks |
| Microphone and Speech Recognition | The first time you hold the AI shortcut to talk | Hear your question; speech is turned into text on this Mac |
| Screen & System Audio Recording | The first time you start a screen recording (or list windows to record) | Record the screen and the Mac's sound. macOS asks once; after you turn Mochi on, quit and reopen it. If it's off, the panel says where to turn it on and has a button to that System Settings pane |
| Microphone | The first time you turn on Microphone in the recording panel (or start a recording with it on) | Record your voice |
| Camera | The first time you turn on Camera bubble | Show you in the round bubble on screen |
| Automation (Music, Spotify) | Only if the MediaRemote adapter is unavailable and the AppleScript fallback is in use | Show and control Music/Spotify |

If the microphone or camera is refused, the recording panel explains it in plain words with a button that opens the right Privacy pane; you can still record without it. Volume peeks, the clipboard, fullscreen detection and the hotkeys need no permission. Questions sent to Gemini go to Google; Apple's model answers on this Mac.

## Debug environment variables
These kept their `NOTCH_` prefix (they are for development only).
- `NOTCH_PIN_OPEN=1`: keep the panel open (design work, screenshots)
- `NOTCH_TAB=<page name>|<0-based index>`: open on that page, for example `Timer` or `2` (debug builds only; pair with `NOTCH_PIN_OPEN=1`)
- `NOTCH_MEDIAREMOTE_ADAPTER_DIR=<dir>`: folder holding `mediaremote-adapter.pl` and `MediaRemoteAdapter.framework`, for running outside the app bundle (`swift run`)

- AI pill (debug builds only): `NOTCH_PILL_DEMO=1|long|listen|setup|settings|ball|ask:<question>` summons it with a sample answer, a long one, the listening state, the setup steps, AI Settings, the sample answer minimized to the ball, or a real question; `NOTCH_PILL_AT=x,y` places it (top-centre, screen points, not saved); `NOTCH_PILL_BACKDROP=white|dark` lays a plain window behind it; `NOTCH_PILL_DELAY=<s>` and `NOTCH_PILL_CLOSE_AFTER=<s>` time it; `NOTCH_PILL_TRACE=1` logs the window springs; `NOTCH_NO_ISLAND=1` runs only the pill (no island, status item or hotkeys); `NOTCH_RENDER_ASKAI=<folder>` renders the Ask AI widget to PNGs and quits; `NOTCH_RENDER_BALL=<folder>` renders the ball's faces to PNGs and quits

- Screen recording (debug builds only): `NOTCH_RECORDER_DEMO=1` runs the recorder on a stand-in engine that captures nothing and needs no permission (to see the panel, countdown, wings, header controls and finished peek); `NOTCH_RENDER_RECORDER=<folder>` renders the Record widget's states, the header controls, the countdown and the finished peek to PNGs and quits (pair with `NOTCH_NO_ISLAND=1`); `NOTCH_RECORDER_LEGACY_MIC=1` records the microphone through AVCaptureSession, the macOS 14 path

Example: `NOTCH_PIN_OPEN=1 NOTCH_TAB=timer build/Mochi.app/Contents/MacOS/Mochi`

## Layout
- `Sources/Mochi/App/`: entry point, app delegate and minimal main menu (menu bar item, Display and Peeks menus, launch at login, hotkey), and `NotchMigration` (settings, import file and Gemini key from the app's old name)
- `Sources/Mochi/Window/`: panel placement, hover/drag detection, edit-mode window handling, notch measurement, display preference, fullscreen watcher, ⌥⌘N hotkey
- `Sources/Mochi/Model/`: `NotchViewModel` (expanded state, pages, edit mode, live activities and peeks, daylight colors), `PageLayout` (pages, widgets, validation, migrations), `LayoutStore` (persistence under `notch.layout.v3`; older keys are kept as a backup), `WidgetGrid` and `EditPlan` (grid and drag math), `CustomizeModel` (the edit session's intents)
- `Sources/Mochi/Views/`: root notch view (header, wings, travelling artwork), Shelf, Clipboard, Timer, peek views
- `Sources/Mochi/Views/Widgets/`: the widget page grid and each widget
- `Sources/Mochi/Views/Pill/`: the AI pill and its ball (surface, view, ball, AI Settings, shortcut recorder); `Window/PillController.swift`, `PillPanel.swift` and `WindowSpring.swift` place and move them; `Model/PillModel.swift`, `PillFlow.swift` (notch, pill or ball), `IdleCollapse.swift`, `PillSettings.swift`, `TapHold.swift` and `PillPlacement.swift` hold their state
- Screen recording: `Model/Recording.swift` (phases, clock, file names, video size), `Model/RecorderSettings.swift`, `Model/RecorderModel.swift` (the state machine); `Services/Recorder/` (ScreenCaptureKit + AVAssetWriter engine, pause timeline, audio conversion and mixing, permissions and devices); `Views/Recorder/` (Record widget, wings, header controls, setup panel, countdown, area picker, finished peek); `Window/RecorderController.swift` and `Window/CameraBubble.swift`
- `Sources/Mochi/Services/AI/`: the brains (Gemini over REST, Apple's Foundation Models), brain choice, the Keychain store, on-device speech, Open in Claude/ChatGPT
- `Sources/Mochi/Views/Edit/`: edit mode (canvas, header, tray with gallery and inspector, symbol choices)
- `Sources/Mochi/Services/`: now playing (`Media/`: MediaRemote adapter plus AppleScript fallback), battery (IOKit), calendar (EventKit), shelf, clipboard, timers, app shortcuts, volume (CoreAudio), Bluetooth (IOBluetooth), downloads (FSEvents)
- `Sources/Mochi/Design/`: theme tokens, OKLCH color math, motion, surfaces, shared components, the animated notch shape
- `Vendor/mediaremote-adapter/`: vendored adapter sources and `build.sh`
- `scripts/bundle.sh`: builds the app bundle
- `scripts/make_dmg.sh`, `scripts/make_dmg_background.swift`: the DMG and its window background
- `scripts/set_version.sh`: version bump

## Third-party notice
Now playing from any app uses [ungive/mediaremote-adapter](https://github.com/ungive/mediaremote-adapter)
v0.7.7, BSD-3-Clause, Copyright (c) 2025 Jonas van den Berg and contributors. Its
sources are vendored unmodified under `Vendor/mediaremote-adapter/`, and its `LICENSE`
and `VERSION` ship inside the app at `Contents/Resources/mediaremote-adapter/`. It
reads Apple's private MediaRemote framework through `/usr/bin/perl`, so a macOS update
may break it; Mochi then falls back to AppleScript (Music and Spotify only) without
any error.
