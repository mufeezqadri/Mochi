# Changelog

All notable changes to Mochi will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- **FreeFlow Dictation**: The [FreeFlow](https://github.com/zachlatta/freeflow) dictation engine is vendored (`Vendor/freeflow`, MIT) and runs inside Mochi. Hold `Fn` (or tap `⌘Fn`) to dictate into any app; the words are transcribed, cleaned up and typed where you were writing. While listening, the notch's wings show a live microphone indicator and the time; a click on the closed notch stops a tap-to-toggle dictation. A new **FreeFlow** widget (Small, Wide, Tall) starts and stops dictation, the menu bar has **Dictate…** and **FreeFlow Settings…**, and a Mochi-styled settings panel covers the basics: Accessibility and microphone access, the Groq (or OpenAI-compatible) API key, URL, model, language, the two shortcuts and a custom vocabulary.
- **CI Workflow**: Added GitHub Actions workflow (`.github/workflows/ci.yml`) for running `swift test --no-parallel` and `scripts/bundle.sh debug` on `macos-26`.
- **Apple Intelligence Dictation Cleanup**: FreeFlow can clean transcripts, Edit Mode selections, translations, and optional text-only app context with Apple's on-device Foundation Model on macOS 26+. Apple mode never captures screenshots or falls back to cloud cleanup; audio still uses the chosen transcription provider.

### Fixed
- **FreeFlow reliability and privacy**: Provider URLs are validated and empty values correctly use Groq; removing the effective transcription key disables dictation; hidden transcription overrides are reconciled with the visible provider. Done saves every pending field, rejected shortcuts revert, and permissions refresh while Settings is open. App context is opt-in, local transcript/audio history can be cleared, first-party dictations reach Clipboard history, raw cleanup fallbacks are warnings rather than failures, and delayed paste work cannot leak into a newer dictation.

## [0.1.0] - 2026-11-29

Initial public open-source release (`CFBundleShortVersionString` `0.1.0`, build `1`).

### Added
- **Notch Workspace & Pages**: Customizable multi-page notch panel (up to 6 pages) with two-finger swipe navigation, `⌥⌘N` global shortcut, hover-intent reveal, fullscreen suppression, multi-display support, and a floating island mode on displays without a hardware notch.
- **Widgets & In-Notch Edit Mode**: 4 × 2 widget grid supporting 13 widgets (`Now Playing`, `Glance`, `Clock`, `Next Event`, `Timer`, `Record`, `Battery`, `App Shortcuts`, `Shelf & Clipboard`, `Shelf`, `Clipboard`, `Ask AI`, `Weather`) across responsive grid sizes (`Small`, `Wide`, `Tall`, `Large`, `Extra Large`, `Full`), drag-to-move/swap, corner resize, and page management.
- **Shelf & Clipboard**: Drag-and-drop file Shelf with AirDrop and Finder integration; 50-item Clipboard history supporting text, links, images (with on-device Vision OCR search), files, pins, concealed/transient password-manager filtering, and dictation transcript capture (Handy and Superwhisper).
- **AI Pill & Minimized Ball**: Global `⌥Space` tap-to-type / hold-to-talk AI pill with streaming answers from Apple Intelligence on-device Foundation Models (macOS 26+) or Gemini (user-provided Keychain-stored API key), handoff to Claude/ChatGPT, clipboard AI actions, and an interactive minimized ball with idle collapse.
- **Screen Recorder & Post-Recording Tools**: `⌥⇧R` ScreenCaptureKit + AVAssetWriter recorder (display, window, or area capture, microphone + system audio mixing, draggable camera bubble, countdown, collapsed live activity wings, finished peek) plus Trim, Export GIF, and on-device Transcript tools.
- **Peeks, Themes & Personalities**: Collapsed wing live activities and transient peeks (track changes, volume, brightness, keyboard backlight, Bluetooth headphone battery, downloads, screenshots, upcoming meetings), OKLCH daylight/album-art/custom themes, and Mochi notch personalities/reactions.
- **Optional Visual Features**: Synced Lyrics via LRCLIB in Now Playing cards and Character Shadow Clones (`mochi-hook` + `install-claude-hooks.sh` for Claude Code subagent tracking), both toggleable from the menu bar `Features` menu.
- **App Distribution & Updates**: Universal (`arm64` + `x86_64`) DMG packaging, Sparkle 2.10.1 automatic update integration, and one-time settings/Keychain migration from the previous `Notch` bundle identifier.
- **Open-Source Community Infrastructure**: Added `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, `CHANGELOG.md`, `THIRD-PARTY-NOTICES.md`, GitHub issue/PR templates, `.github/SECURITY.md`, `.github/labels.yml`, and launch documentation.
