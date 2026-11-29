# Product Hunt Launch Copy — Mochi

## Name
Mochi

## Tagline (≤ 60 chars)
Turn your MacBook notch into a calm, open-source workspace.

*(Alternative: `Your MacBook notch: widgets, AI pill, clipboard & recorder.`)*

## Topics
- Mac
- Productivity
- Open Source
- Developer Tools
- Artificial Intelligence

## Short Description (≤ 260 chars)
Mochi is a free, open-source macOS app built in Swift and SwiftUI that transforms the MacBook notch into a customizable widget grid, file shelf, OCR clipboard history, on-demand AI pill, and screen recorder — with zero launch permissions.

## Maker's First Comment

Hey Product Hunt! 👋

I'm Mufeez, and I built **Mochi** because the MacBook notch sits right at the top center of our screens every day and rarely does anything useful.

I wanted something native, quiet, and open source — no Electron bloat, no subscription paywall, and no barrage of permission popups the moment you open the app.

**What Mochi does:**
- **Modular Widget Pages:** Up to 6 customizable pages on a 4×2 grid (`Now Playing`, `Glance` + 1-click meeting join, `Weather`, `Clock`, `Timers`, `Battery` + Bluetooth headphones, `App Shortcuts`, `Shelf`, `Clipboard`, `Ask AI`, `Record`) with live drag-and-drop editing inside the notch.
- **Shelf & Searchable Clipboard:** Drag files onto the notch to park or AirDrop them. Search your last 50 copied items — including text inside copied screenshots via on-device Vision OCR.
- **AI Pill (`⌥Space`):** Tap to type or hold to speak. Powered by Apple Intelligence on macOS 26+ or your own free Gemini API key stored in Keychain. Minimize it into a tiny reactive ball while you work.
- **Screen Recorder (`⌥⇧R`):** Capture a display, window, or selection with mic + system audio and a draggable camera bubble, then trim, export as a GIF, or transcribe on-device.
- **Built for macOS:** Native Swift 6 + SwiftUI, OKLCH themes, Reduce Motion & Increase Contrast support, and a floating island mode for displays without a notch.

Mochi is completely free and open source on GitHub:
- **Repo:** `https://github.com/mufeezqadri/Mochi`
- **Download:** `https://github.com/mufeezqadri/Mochi/releases/tag/v0.1.0` *(Note: ad-hoc signed for now — use System Settings → Privacy & Security → Open Anyway on first launch, or build directly from source)*

I'd love to hear what widgets you'd build next and welcome any Swift/macOS contributors who want to join in!

## Gallery Asset Checklist for Product Hunt
1. **Thumbnail (240×240):** `Resources/AppIcon-1024.png` (or animated GIF).
2. **Hero Video / GIF (30–45s):** Follow `launch/demo-video-script.md`.
3. **Slide 1:** Closed notch → expanded Home page with Now Playing + Glance.
4. **Slide 2:** In-notch Edit Mode showing widget gallery & resizing.
5. **Slide 3:** AI Pill streaming an answer + minimized reactive ball.
6. **Slide 4:** Screen Recorder setup panel + camera bubble + Shelf & Clipboard.
7. **Slide 5:** Open-source architecture / Swift + privacy-first highlights.
