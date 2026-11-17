# Notch

A macOS app that lives in the MacBook notch. Hover the notch and it swells open
into a panel, settles on a soft spring, and its colors drift with the time of
day or the artwork that is playing. On displays without a notch it floats as a
small rounded island just below the top edge.

## Requirements
- macOS 14+
- Xcode / Swift 6 toolchain (Swift Package, no third-party Swift dependencies)

## Build & run
```sh
make build    # debug .app -> build/Notch.app (includes the MediaRemote adapter)
make run      # build and launch
make release  # optimized build
make test     # run the test suite (Swift Testing, 208 tests)
make dmg      # release build packaged as build/Notch-<version>.dmg
make stop     # quit the running app
make clean
```
Open `Package.swift` in Xcode to edit and debug.

Build options (environment variables for `scripts/bundle.sh`):
- `NOTCH_SKIP_ADAPTER=1`: leave the MediaRemote adapter out (now playing falls back to Music and Spotify via AppleScript)
- `NOTCH_SCRATCH_PATH=<dir>`: use a different SwiftPM scratch path (default `.build`)

## Features
- **Home**: now playing from any app (browsers, YouTube, Podcasts, Music, Spotify…) with artwork, scrubbing and controls; clock; your next calendar event
- **Shelf**: drag files onto the notch to park them, then drag them out, open them, or AirDrop them
- **Clipboard**: history of copied text, links, images and files (the last 50; pin, re-copy, delete, clear). Password-manager copies marked concealed or transient are skipped. Text, links and files persist; images last for the session
- **Timer**: presets (1, 5, 10, 25 min), a custom duration (+/−, or drag the dial), several timers at once, a live countdown in the wings and a soft chime when done
- **Live activities** in the collapsed wings: music, timer, charging, low battery
- **Peeks** (short swells of the wings): track change, timer done, volume change, headphones connected or disconnected, download finished. Toggle them in the menu bar item → Peeks
- **Displays**: menu bar item → Display picks the screen (Automatic prefers the built-in notch). Over a fullscreen app the island steps aside; hover the top for a moment or press ⌥⌘N to bring it back
- **Shortcuts**: ⌥⌘N opens or closes the panel; two-finger swipe left/right inside the open panel changes tabs
- Respects Reduce Motion (springs become gentle fades) and Increase Contrast
- Launch at Login from the menu bar item

## Permissions
Each one is asked for only when the feature is first used, never at launch.

| Permission | When | Why |
|---|---|---|
| Calendars | You click **Connect Calendar** on Home | Show your next event |
| Bluetooth | You turn on Peeks → Headphones Connected | Headphone connect/disconnect peeks |
| Downloads folder | You turn on Peeks → Download Finished | Download-finished peeks |
| Automation (Music, Spotify) | Only if the MediaRemote adapter is unavailable and the AppleScript fallback is in use | Show and control Music/Spotify |

Volume peeks, the clipboard, fullscreen detection and the hotkey need no permission.

## Debug environment variables
- `NOTCH_PIN_OPEN=1`: keep the panel open (design work, screenshots)
- `NOTCH_TAB=home|shelf|clipboard|timer`: open on that tab (debug builds only; pair with `NOTCH_PIN_OPEN=1`)
- `NOTCH_MEDIAREMOTE_ADAPTER_DIR=<dir>`: folder holding `mediaremote-adapter.pl` and `MediaRemoteAdapter.framework`, for running outside the app bundle (`swift run`)

Example: `NOTCH_PIN_OPEN=1 NOTCH_TAB=timer build/Notch.app/Contents/MacOS/Notch`

## Layout
- `Sources/Notch/App/`: entry point and app delegate (menu bar item, Display and Peeks menus, launch at login, hotkey)
- `Sources/Notch/Window/`: panel placement, hover/drag detection, notch measurement, display preference, fullscreen watcher, ⌥⌘N hotkey
- `Sources/Notch/Model/NotchViewModel.swift`: expanded state, tabs, live activities and peeks, daylight colors
- `Sources/Notch/Views/`: root notch view (header, wings, travelling artwork), Home, Shelf, Clipboard, Timer, peek views
- `Sources/Notch/Services/`: now playing (`Media/`: MediaRemote adapter plus AppleScript fallback), battery (IOKit), calendar (EventKit), shelf, clipboard, timers, volume (CoreAudio), Bluetooth (IOBluetooth), downloads (FSEvents)
- `Sources/Notch/Design/`: theme tokens, OKLCH color math, motion, surfaces, shared components, the animated notch shape
- `Vendor/mediaremote-adapter/`: vendored adapter sources and `build.sh`
- `scripts/bundle.sh`: builds the app bundle

## Third-party notice
Now playing from any app uses [ungive/mediaremote-adapter](https://github.com/ungive/mediaremote-adapter)
v0.7.7, BSD-3-Clause, Copyright (c) 2025 Jonas van den Berg and contributors. Its
sources are vendored unmodified under `Vendor/mediaremote-adapter/`, and its `LICENSE`
and `VERSION` ship inside the app at `Contents/Resources/mediaremote-adapter/`. It
reads Apple's private MediaRemote framework through `/usr/bin/perl`, so a macOS update
may break it; Notch then falls back to AppleScript (Music and Spotify only) without
any error.
