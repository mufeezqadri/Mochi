# Mochi Demo Video Storyboard & Recording Guide (35–45 seconds)

A crisp, silent-friendly (or lightly narrated) 35–45 second walkthrough designed for GitHub README, X/LinkedIn, Reddit, and Product Hunt.

---

## Pre-Recording Setup (Clean Environment Checklist)

1. **Clean desktop & privacy:**
   - Enable **Do Not Disturb** / Focus mode so no banners appear.
   - Hide desktop icons or switch to a clean macOS wallpaper.
   - Close unrelated apps (Slack, Mail, Messages, browser tabs with personal info).
   - Populate safe sample items beforehand:
     - Play an album with colorful artwork (e.g., in Apple Music or Spotify) so Mochi's album-art theme and wing artwork look great.
     - Have 1–2 non-sensitive sample files ready on the Desktop (e.g., `Proposal.pdf`, `Mockup.png`) to drop onto the Shelf.
     - Copy 2–3 clean sample snippets into Clipboard (a link, a short note, and an image with readable text).
     - Ensure Calendar has a clean sample event (e.g., *"Design Sync"* in 15 min) or leave Glance in a clean state.
2. **Capture settings:**
   - Record on a **MacBook with a hardware notch** at native HiDPI resolution (crop to the upper ~45% of the screen or record 16:9 centered on the top edge so the notch details are large and legible on mobile).
   - Target **60 fps** so spring animations and page swipes look smooth.
   - Use **Mochi** built from `make release` (or `make build` with `NOTCH_PIN_OPEN` disabled).

---

## 40-Second Storyboard

| Time | Scene | Visual Action | On-Screen Caption / Voiceover |
|---|---|---|---|
| **0:00 – 0:04** | **1. The Closed Notch** | Show the top of a clean MacBook screen. The hardware notch sits quietly at top center, with subtle album art & animated bars tucked neatly inside the left/right wings. | *"Your MacBook notch sits at the top of your screen all day."* |
| **0:04 – 0:08** | **2. Hover & Reveal** | Move the cursor smoothly up into the notch. Mochi swells open on a soft spring into the Home page, with the album art gliding smoothly from the wing into the Now Playing card. | *"Hover to open Mochi."* |
| **0:08 – 0:15** | **3. Animated Interface, Music & Widgets** | Scrub the song track briefly, toggle play/pause, glance at Weather & Next Event, then two-finger swipe (or click header) across pages and briefly toggle **Edit Widgets…** (`⌘,`) to show the widget gallery & live drag/resize. | *"Customizable widgets, universal music controls, weather, timers, and calendar."* |
| **0:15 – 0:23** | **4. The AI Pill (`⌥Space`)** | Press `⌥Space`. The translucent AI pill drops smoothly out of the notch. Type a quick question (e.g. *"Give me 3 git commands to inspect recent commits"*) and watch the answer stream in. Click `–` to shrink it into the cute blinking **Ball** that hops slightly on hover. | *"Press ⌥Space for an instant AI pill — or tuck it into a mini companion."* |
| **0:23 – 0:31** | **5. Screen Recording (`⌥⇧R`)** | Press `⌥⇧R`. The recording setup panel drops below the notch. Select **Area** or **Window**, toggle the round **Camera bubble** on, click **Start**, show the `3-2-1` countdown and the collapsed red recording dot + timer in the notch wing, then stop to show the finished peek (`Copy` / `Show in Finder`). | *"Record your screen with mic, system audio, and a camera bubble in one shortcut."* |
| **0:31 – 0:37** | **6. Shelf & Clipboard** | Drag a sample file (`Mockup.png`) up toward the notch — Mochi opens straight to the **Shelf**, drops it in, and switches to **Clipboard** showing pinned items + searching text inside an image. | *"Park files on the Shelf and search everything you copy."* |
| **0:37 – 0:42** | **7. Outro & Open-Source Invite** | Panel closes back into the notch; fade in `Resources/AppIcon-1024.png`, the **Mochi** wordmark, and `github.com/mufeezqadri/Mochi — Free & Open Source for macOS`. | *"Mochi. Free, native, and open source."* |

---

## Exporting for Web & GitHub

1. Export a master **1080p / 60fps `.mp4`** (H.264) for LinkedIn, X, Reddit, and Product Hunt.
2. Convert a trimmed 30–35s cut (or two short clips) to a crisp **`.gif`** (e.g. via Mochi's own **Export GIF** tool or `ffmpeg` with `palettegen`/`paletteuse` at 1200px wide, 20–24 fps) under 10 MB for `README.md`.
3. Save into `docs/assets/mochi-demo.gif` and uncomment the demo line in `README.md`.

## Composed GIF (no screen recording)

`docs/assets/mochi-demo.gif` (and the `home-notch.png` still) are composed from
Mochi's offscreen preview renders by `launch/demo-gif.swift` — same scenes and
captions as the storyboard, except the dictation scene shows FreeFlow's
listening widget instead of live speech-to-text. Regenerate with:

```sh
MOCHI_WIDGET_RENDERS=/tmp/mochi-renders/widgets swift test --filter WidgetRenderTests
MOCHI_PILL_RENDERS=/tmp/mochi-renders/pill swift test --filter PillRenderTests
NOTCH_RENDER_RECORDER=/tmp/mochi-renders/recorder build/Mochi.app/Contents/MacOS/Mochi
swift launch/demo-gif.swift /tmp/mochi-renders docs/assets/mochi-demo.gif docs/assets/home-notch.png
```

A live capture following the storyboard above can replace it at any time.
