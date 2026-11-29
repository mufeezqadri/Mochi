# Reddit Launch Announcements

> Note: Check each subreddit's self-promotion and Show-and-Tell rules before posting, attach the 30–45s demo video/GIF directly as native Reddit media where allowed, and reply actively to comments.

---

## Option 1: r/macapps

**Title:** I open-sourced Mochi — a free, native SwiftUI app that turns your MacBook notch into a widget workspace, AI pill, and screen recorder

**Body:**
Hey r/macapps!

I've been building **Mochi**, a free open-source macOS app (macOS 14+, Swift 6 + SwiftUI) that lives in your MacBook notch (or draws a small floating island on notchless displays). I just opened up the repo and put together a contributor guide so anyone can use it, inspect the code, or help shape it.

**What's inside:**
- **Customizable Widget Pages:** Build up to 6 pages on a 4×2 grid (`Now Playing`, `Glance` + next meeting join, `Weather`, `Clock`, `Timers`, `Battery` + Bluetooth headphone levels, `App Shortcuts`, `Shelf`, `Clipboard`, `Ask AI`, `Record`) with live drag-and-drop editing right inside the notch.
- **Shelf & Searchable Clipboard:** Drag files onto the notch to park or AirDrop them. Clipboard keeps your last 50 copies (skipping password managers), runs on-device OCR on copied images so you can search screenshots, and captures dictation transcripts.
- **AI Pill (`⌥Space`):** Tap to type or hold to speak. Uses Apple's on-device Foundation Models on macOS 26+ or Gemini with your own free Google AI Studio key (stored in Keychain). Minimizes into a tiny interactive ball on your screen until you close it.
- **Screen Recorder (`⌥⇧R`):** Record screen, window, or selection with mic + system audio and an optional camera bubble — plus built-in Trim, Export GIF, and on-device Transcript tools.
- **Wing Activities & Peeks:** Track changes, volume/brightness peeks, headphone battery popups, screenshot previews, and OKLCH themes (or Match Album Art).

**Privacy & Permissions:**
Mochi never asks for permissions at launch — Calendar, Microphone, Camera, Screen Recording, Location, Bluetooth, and Downloads are only requested if and when you turn on or click the feature that uses them.

- **GitHub:** `https://github.com/mufeezqadri/Mochi`
- **Download:** `https://github.com/mufeezqadri/Mochi/releases/tag/v0.1.0` *(Note: not Apple-notarized yet, so macOS requires "Open Anyway" in Privacy & Security on first launch, or you can build from source with `make run`)*

Would love to hear what workflows you'd want in the notch or what bugs you run into!

---

## Option 2: r/Swift & r/macOS

**Title:** [Open Source] Mochi — A native Swift 6 / SwiftUI macOS notch workspace (ScreenCaptureKit, FoundationModels, OKLCH theming, 1,000+ Swift Testing tests)

**Body:**
Sharing **Mochi**, an open-source macOS 14+ app written in Swift 6, SwiftUI, and AppKit that turns the MacBook notch into a modular widget workspace, AI pill, and screen recorder.

Repository: `https://github.com/mufeezqadri/Mochi`

A few implementation details Swift developers might find interesting:
- Pure SwiftPM package (`Package.swift`) with only one Swift dependency (`Sparkle`) plus a vendored BSD-3-Clause `mediaremote-adapter` (with automatic AppleScript fallback).
- State and layout math (`WidgetGrid`, `EditPlan`, `PageLayout`, `PillFlow`, `MochiReactions`) are separated into pure `@MainActor` / `Sendable` models tested offline with Swift Testing (`@Suite` / `@Test`).
- Custom `NotchShape`, OKLCH color math + contrast gating (`Sources/Mochi/Design/OKLCH.swift`), and `NSWorkspace` / `accessibilityReduceMotion` fallbacks.
- `ScreenCaptureKit` + `AVAssetWriter` + `AudioMixer` for recording, plus `Vision` OCR for clipboard images.
- Debug env flags (`NOTCH_PIN_OPEN=1`, `NOTCH_PILL_DEMO=1`, `NOTCH_RECORDER_DEMO=1`, `MOCHI_WIDGET_RENDERS`) for fast UI iteration without fighting permissions.

If you're looking for a SwiftUI macOS codebase to explore or contribute to, check out `CONTRIBUTING.md` and the open issues!
