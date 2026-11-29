# Hacker News — Show HN Draft

## Title Options

1. `Show HN: Mochi – Open-source macOS notch workspace in Swift and SwiftUI`
2. `Show HN: Mochi – Turn the MacBook notch into a widget grid, AI pill, and recorder`

---

## Body Text

Hi HN,

I've open-sourced **Mochi**, a free native macOS app (Swift 6 + SwiftUI + AppKit, macOS 14+) that turns the MacBook notch into a customizable productivity workspace (and renders a compact floating island on displays without a hardware notch).

Repository: `https://github.com/mufeezqadri/Mochi`
Release DMG: `https://github.com/mufeezqadri/Mochi/releases/tag/v0.1.0`

### What it does
- **Multi-page 4 × 2 widget grid** with in-notch edit mode (drag, swap, resize across Small/Wide/Tall/Large/XL/Full): Now Playing (universal via `mediaremote-adapter` with AppleScript fallback), Calendar/Glance with one-click meeting joins, Weather (Open-Meteo, coordinates rounded to 2 decimals), Timers, Clock, Battery + Bluetooth device levels, and App Shortcuts.
- **File Shelf & Clipboard History**: Drop files onto the notch to park/AirDrop them; searchable 50-item clipboard history with on-device Vision OCR for images and concealed/transient pasteboard filtering.
- **AI Pill (`⌥Space`)**: Tap to type or hold to talk (on-device speech recognition), streaming responses from Apple's `FoundationModels` (macOS 26+) or Gemini with your own Keychain-stored API key. Conversation stays in memory until closed, and shrinks into a small interactive ball after 25s idle.
- **Screen Recorder (`⌥⇧R`)**: ScreenCaptureKit + AVAssetWriter capture (display, window, or area) with mixed mic + system audio, draggable camera bubble, and post-recording Trim, GIF export, and on-device transcription.
- **Wing live activities & peeks**: Subtle wing indicators for recording, music, timers, volume/brightness/backlight changes, headphone battery, downloads, and screenshots.

### Engineering notes
- Zero third-party UI frameworks — pure SwiftUI/AppKit with OKLCH color math, daylight palette shifting, Reduce Motion support, and Carbon `RegisterEventHotKey` global shortcuts (no Accessibility permission required).
- Permissions are strictly lazy: nothing is prompted on launch; each permission is requested only when you trigger the feature that needs it.
- Note on packaging: Mochi isn't Apple-notarized yet (ad-hoc signed DMG), so first launch uses System Settings → Privacy & Security → Open Anyway (or building directly from `Package.swift` / `make build`).

I'd genuinely appreciate code review, architecture feedback, macOS edge-case reports (especially multi-display and notchless screens), and contributions. There's a `CONTRIBUTING.md` and a set of starter issues if you'd like to poke around.
