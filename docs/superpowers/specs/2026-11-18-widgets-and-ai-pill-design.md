# Customizable widget pages and the AI pill

Date: 2026-11-18 · Status: approved by owner 2026-11-18 (builder-checked)

Two projects, built in this order. Each is shippable on its own.

1. **Widget pages + Customize window**: the user decides what the notch shows.
2. **The AI pill**: a floating, see-through pill to talk to an AI, by typing or voice.

Read `HANDOFF.md` first. Its north star ("watery, flowy, elegant"), ground rules (Swift 6, macOS 14+, no third-party Swift dependencies, idle-cheap, permissions only on first use) and the existing design system (`Sources/Notch/Design/*`) all apply.

---

## Why

The notch's contents are fixed in code today: four tabs (Home, Shelf, Clipboard, Timer) in a fixed order, configured only through small status-menu submenus. The owner wants to make the notch their own: choose what's there, arrange it, add many apps, and have an AI one keystroke away that floats over their work instead of living in a browser tab.

The owner can't pay for API usage, so everything must work for free out of the box.

---

## Project 1: Widget pages and the Customize window

### What the user gets

- The open notch shows **pages** instead of fixed tabs. The header stays as today: compact icon capsules, and only the selected page unfurls its name. Each page has an SF Symbol icon: feature pages use today's tab icons; widget pages get one the user picks from a small curated set in the editor (default `square.grid.2x2.fill`; Home keeps `sparkles`). Swiping and clicking switch pages exactly as tabs do today.
- There are **two kinds of page** (the owner chose this over "everything is a widget"):
  - **Feature page**: one built-in feature, full size, exactly as today: Clipboard, Shelf, Timer. Each feature can appear on at most one page.
  - **Widget page**: a grid of smaller widgets the user arranges.
- A **Customize Notch** window, opened from the menu bar item ("Customize Notch…"), lets the user:
  - add, rename, reorder and delete pages; choose a page's kind when adding it;
  - on a widget page, drag widgets in from a gallery, rearrange them, resize them (where a widget offers sizes), and remove them (⊖);
  - see a live preview of the notch that matches what the notch will show.
- **Defaults look like today's notch**: Home (a widget page: Now Playing extra-large 3×2 + Glance 1×2, matching today's media card beside the clock/next-event card), Shelf, Clipboard, Timer. Someone who never opens Customize sees the same pages in the same order with near-identical layout; the Glance column is about 57 pt narrower than today's 208 pt card, and that is accepted.

Reference mockups (approved): `.superpowers/brainstorm/6686-1794949923/content/widgets-layout.html`, option A "Pages of widgets" for the notch, and the "Customize Notch" window below it (two-pane: widget gallery left, page chips + notch preview right). These are layout references, not pixel specs; the shipped look follows the existing design system.

### Widget grid

- The page area is 628 × 128 pt (660 pt panel minus 16 pt insets; 128 pt page height per `NotchLayout`). A widget page is a **4-column × 2-row** grid with 8 pt gaps.
- Sizes: **small** 1×1, **tall** 1×2, **wide** 2×1, **large** 2×2, **extra-large** 3×2. A widget declares which sizes it supports.
- Placement is on the grid; a page that's full rejects more widgets with a clear message in the editor.

### Widgets in the first version

Built from what already exists:

| Widget | Sizes | Notes |
|---|---|---|
| Now Playing | large, extra-large | Today's media card, including the travelling-artwork morph (see below) |
| Glance | tall | Today's right-hand Home card: date, clock and next event stacked ("Connect Calendar" when not authorised) |
| Clock | small, wide | Today's clock |
| Next Event | wide | Today's calendar line; "Connect Calendar" when not authorised |
| Timer (compact) | small, wide | Ring + start/pause; the full Timer stays a feature page |
| Battery | small | |
| App Shortcuts | small (1 app), wide (up to 4), large (up to 8) | User picks apps; click opens the app |
| Ask AI | small, wide | Opens the AI pill (Project 2). Ships disabled/hidden until Project 2 lands |

App Shortcuts: the user adds any installed app (picker over `/Applications`, `~/Applications`, `/System/Applications`, or drag an app from Finder onto the widget in the editor). Shows the app icon (and name in larger sizes). Several App Shortcuts widgets may exist.

### Persistence

- The layout is a versioned, Codable model stored in `UserDefaults` (e.g. `layout.v1`), saved on every change in the editor and applied live to the notch.
- Unknown widget types or a corrupt blob fall back to the default layout without crashing.
- Apps are stored by bundle identifier, with the last known path as a fallback; a missing app shows a dimmed icon and is removable.

### Interactions with existing behaviour

- **Shelf is always reachable by dragging** (owner decision). Dragging a file to the notch opens the Shelf feature page and shows a "Drop here to keep it" hint, whether or not the user has a Shelf page:
  - Shelf is in the default pages, so new users see it.
  - Removing the Shelf page in Customize shows a note: "You can still drag files to the notch. The Shelf will appear while it holds files."
  - If there's no Shelf page but the Shelf holds files, it appears as a **temporary last page** (with its count badge) until it's empty, then disappears. Files must never be stranded out of sight.
- **Live dot on Timer / Shelf count badge** in the header move onto the corresponding page chip.
- **Two-finger swipe and ⌥⌘N** keep working over pages.
- `NOTCH_TAB` (debug) should accept a page name or index.
- The travelling artwork (wing ↔ card morph) morphs to the Now Playing widget on the first page (the panel always reopens on the first page, `NotchController`). If the first page has no Now Playing, or it is on another page, it fades as it already does for non-Home tabs. The card slot (`NotchLayout`, `cardArtworkTop`) must be derived from the widget's actual grid frame, not today's constants.

### Non-goals

- Showing real macOS widgets from other apps (WidgetKit). macOS gives third-party apps no way to host them.
- Weather, Notes, Reminders and other new data widgets. The model must make them easy to add later.
- Syncing the layout between Macs.

### Anti-goals (failure even if it "works")

- The default notch looks or behaves worse than today for someone who never customises.
- Widgets that tick, poll or animate while the notch is collapsed or the page isn't visible.
- The editor preview disagreeing with the real notch.

---

## Project 2: The AI pill

### What the user gets

- **Summon**: a global shortcut (default ⌥Space, changeable in Customize) or the Ask AI widget.
  - **Tap** the shortcut (or click the widget): the pill swells out of the notch with a text cursor. Type, press Return.
  - **Hold** the shortcut and speak: the words appear in the pill as you talk; releasing sends them.
- **The pill**: look B from the approved mockup `.superpowers/brainstorm/6686-1794949923/content/pill-look-v2.html` ("Puffy cute pill"): rounded, slightly "inflated", a shiny top highlight and a pearly rim like the app icon, a slight tilt. **Smoky glass** (owner-approved in `pill-readability.html`, "Smoky glass"): a faint dark tint inside the pill (about 40% of a near-black ink) so white text reads on any background, including white web pages, while the desktop still shows through. No blur. **Only text inside**: the question (smaller, dimmer) and the answer, white with a soft shadow. No chat bubbles, no opaque panel behind the words.
- **Movement**: it emerges from the notch with the existing liquid springs, can be dragged anywhere on any screen, and stays where it's left. Closing (Esc or a small ×) drifts it back into the notch. The position is remembered for next time.
- **Answers stream in** word by word. The pill grows taller with the answer up to a maximum height, then the text scrolls.
- **Follow-ups**: the pill shows the latest question and answer, but keeps the conversation as context so follow-ups work. Context is cleared when the pill is closed. Nothing is saved to disk.
- **Brains** (free), switchable from a small label in the pill and in Customize:
  - **Gemini**, using the user's own free API key from Google AI Studio, entered in Customize and stored in the Keychain.
  - **Apple's on-device model** (Foundation Models), available on macOS 26+ on Macs with Apple Intelligence turned on. Hidden where unavailable.
  - **Priority**: Apple's model is the default wherever it's available (the owner's Mac supports it; at design time it reported `modelNotReady`, i.e. still downloading, so the pill must handle "not ready yet" gracefully). Gemini is the free option for everyone else.
  - If neither is set up, the pill explains how to set one up in a few plain steps (link to Google AI Studio, paste key) instead of failing. A one-time free Google sign-up for people without Apple Intelligence is accepted by the owner.
- **Open in Claude / Open in ChatGPT** buttons on the pill hand the current question to those services, so the user can continue with their own account there. (Desktop apps don't let other apps send them a question and read the answer, so answers from Claude/ChatGPT can't appear in the pill without paid API keys.)

### Permissions and privacy

- Microphone and Speech Recognition are requested the first time the user holds the shortcut to talk, never at launch. Speech recognition runs on-device.
- Customize states plainly that questions sent to Gemini go to Google.
- The Gemini key is stored in the Keychain, never in `UserDefaults` or logs.
- Release signing: `Resources/Notch.entitlements` will need `com.apple.security.device.audio-input` for the hardened-runtime (Developer ID) path; `Info.plist` needs microphone and speech-recognition usage strings.

### Non-goals

- Claude or ChatGPT answering inside the pill (needs paid API keys; can be added later as more brains).
- Speaking answers aloud.
- Saved chat history across launches.
- The Shortcuts "Use Model" route (possible later bonus, unverified).

### Anti-goals

- Text that's hard to read on a light or busy wallpaper. "See-through" must still be readable everywhere.
- The pill stealing focus or appearing when not summoned.
- Any cost to use it. (A free Google sign-up for Gemini is acceptable where Apple's model isn't available.)
- Blur materials or an opaque chat window. That's the look the owner explicitly rejected.

---

## Approaches considered

**Widget pages** (the owner picked B):
- A · Everything is a widget, with a "full page" size for Clipboard/Shelf/Timer. One concept everywhere.
- **B · Two kinds of page, feature pages and widget pages. Chosen.** Big features stay full-size as today, while small widgets mix freely on widget pages.
- C · Keep today's tabs and add one "Widgets" tab. Least work, but no reordering or removing of existing tabs; rejected as not what was asked.

**Widget arrangement** (owner picked A): pages of widgets in a grid, rather than one sideways-scrolling row.

**Pill look** (owner picked B): puffy cute pill, over a clear glass capsule, a glass cube, or bare floating text.

**Pill readability** (owner picked smoky glass): a faint dark tint inside the pill, over keeping it fully clear (unreadable on white) or a heavier text shadow (still faint on white). Auto-switching text colour was rejected because sampling the screen needs the Screen Recording permission.

**AI brains**: Gemini free tier + Apple on-device, with hand-off buttons to Claude/ChatGPT. Considered and rejected for now: paid Claude/OpenAI API keys (owner can't pay); driving the installed Claude/ChatGPT apps (no supported way to read answers back); embedding the ChatGPT website (brings its own opaque UI, fragile).

---

## Decisions made by the owner

Two kinds of page; pages of widgets in a grid; Customize window from the menu bar; puffy pill look with smoky glass; drag-anywhere pill; text only in the pill; type and talk; Gemini + Apple AI, free, with a Google sign-up acceptable for Gemini; Open in Claude/ChatGPT buttons; users decide widgets in the editor.

## Calls made by the designer (owner may override)

Grid size and widget sizes (incl. tall 1×2 and extra-large 3×2); the Glance widget and the default Home layout; icon-based header kept, with an icon picker for new widget pages; Apple's model as default brain; first-version widget list; ⌥Space default; tap-to-type / hold-to-talk; streaming answers; latest Q&A only with in-session context; no spoken answers; position remembered; defaults reproduce today's notch; each feature at most once; Shelf hint text.

## Left to the builder

Internal architecture and file layout (follow the existing module structure); exact visual values within the design system; how the pill window takes keyboard focus while staying out of the way; Gemini model choice and streaming API details; how hold-vs-tap is detected; editor drag-and-drop mechanics; page limit and header behaviour with many pages; tests (the project has a hermetic Swift Testing suite, so extend it in the same style).
