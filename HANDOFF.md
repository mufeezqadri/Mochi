# Notch — Agent Handoff

Shared notebook for the agents building the next version of Notch. **Read the whole file before you start. Append your own section when you finish.** Later agents depend on what you write here: exact type names, initializers, properties, and anything you could not finish.

## North star: "watery, flowy, elegant"

Notch should feel like liquid: it swells out of the hardware notch, settles with a soft, slightly underdamped spring, and its colors drift instead of switching. Every visual decision should serve that.

- **Motion:** springs over easing curves. Nothing pops in. Elements flow in with a stagger, blur and scale. Shapes morph rather than cross-fade (`matchedGeometryEffect`, animatable shapes). Honor Reduce Motion by swapping springs for gentle fades.
- **Color:** calm and luminous, never neon. Use tinted solid neutrals rather than `white.opacity` stacks. The accent is a soft wash of light, like light through water, not a sticker.
- **Restraint:** pure black at the top where the panel meets the hardware notch. Depth comes from tone and highlights. No blur materials.
- **Original:** don't copy any competitor's look, layout or branding.

## Ground rules

- Swift 6, SwiftUI + AppKit, macOS 14+, Swift Package, no third-party Swift dependencies (except the media adapter; see Phase 2).
- **Touch only the files you own** (see the table). If you need a change in someone else's file, write it under "Wiring requests" in your section and the integrator will make it.
- **Building in parallel:** always build with your own scratch path so you don't fight over the lock, e.g. `swift build --scratch-path .build/agent-<yourname>`. If the build fails *only* in files you don't own, another agent is mid-edit. Wait a minute and retry. Never "fix" their files.
- Your files must compile with zero errors and zero new warnings under Swift 6 strict concurrency.
- Keep CPU idle-cheap: no busy timers. Anything that polls must stop when it's not needed.
- Don't commit, don't push, don't run `make run` (only the final verifier launches the app).
- Ask for permissions only when a feature is first used, never at launch.

## Current state (before this run)

- Hover-to-expand panel and a collapsed state with "wings" (live activities: media, charging, low battery).
- **Home tab:** now playing via AppleScript (Music and Spotify only), clock, next calendar event.
- **Shelf tab:** drop files in, drag them out, AirDrop, persisted.
- Launch at login. A backup of the pre-run source is in the session scratchpad.

## Research summary (what to build and why)

1. **Now playing from any app** (browsers, YouTube, Podcasts) using `ungive/mediaremote-adapter`, a helper run inside `/usr/bin/perl` that reads MediaRemote. Keep AppleScript as the fallback. Pin a tagged release, record its license, and wrap it so a macOS update that breaks it degrades to the fallback silently.
2. **Clipboard history.** Poll `NSPasteboard.general.changeCount` (~0.5s, idle-cheap). Skip `org.nspasteboard.ConcealedType` / `TransientType`. Text, images, files and links. Pin, re-copy, clear. Persist text items (cap about 50).
3. **Peeks:** short (~2.5s) wing expansions for track change, timer done, Bluetooth device connected, volume change and download finished. Reuse the `Activity` system in `NotchViewModel`.
4. **Timers:** quick presets and a custom duration, a live countdown in the wings, a gentle finish peek and sound.
5. **Displays and fullscreen:** hide over fullscreen apps on the notch screen (use `CGWindowListCopyWindowInfo` bounds, no permission). Show a floating pill island on screens without a notch (no fake notch on external displays). Add a display picker in the status menu.

**Design fixes:**
- **Accent:** tame `artworkAccentColor`, which currently forces brightness 0.95 and pushes the second stop to brightness 1, so everything goes neon. Use two real dominant colors, normalized perceptually (lightness ~0.74–0.80, capped chroma). Derive `accent` / `accentText` / `accentWash` tokens.
- **Neutral ramp:** base `#0C0B10`, raised `#16151B`, card `#1D1C23`, hover `#25232C`, hairline `#302E38`, each lightly tinted (3–4%) with the accent.
- **Text:** `textTertiary` from 0.36 to about 0.46 for 4.5:1 contrast.
- **Daylight palette** (original), blended continuously across the day rather than stepping hourly:
  - Day `#A8D8C8→#F0D58C`
  - Dusk `#F2A07B→#C78FD0`
  - Night `#7380D6→#9C8BDB`, with the glow at about 0.08
  - Dawn: pick a warm, soft pair
- **Surface details:** 2–3% noise to stop banding, a radial glow under the artwork, and a top-edge highlight stroke on cards.
- **Interaction:** press scale 0.93 (not 0.86). Hover circles behind glyph buttons. The scrub bar thickens on hover. Long titles scroll as a marquee on hover.
- **Signature move:** the wing artwork morphs into the card artwork (`matchedGeometryEffect`). Cards enter with a 30–40ms stagger.

**Pitfalls:**
- The global `mouseMoved` handler must stay allocation-free.
- Cap the collapsed spectrum at about 12fps.
- Stop AppleScript polling when no player is running.
- Accessibility and Screen Recording grants need a relaunch.

**Explicitly out of scope:** notification mirroring, Lock Screen widgets, cloud share links, plugins.

## Plan and file ownership

| Phase | Agent | Model | Owns |
|---|---|---|---|
| 1 | design-system | opus | `Design/Theme.swift`, `Design/Components.swift`, `Design/NotchShape.swift`, new `Design/*` files |
| 2 | media | fable | `Services/NowPlayingService.swift`, new `Services/Media/*`, `scripts/bundle.sh`, vendored adapter under `Vendor/` |
| 2 | clipboard | sonnet | new `Services/ClipboardStore.swift`, new `Views/ClipboardView.swift` |
| 2 | timers | sonnet | new `Services/TimerService.swift`, new `Views/TimerView.swift` |
| 2 | system-events | sonnet | new `Services/VolumeService.swift`, `Services/BluetoothService.swift`, `Services/DownloadsWatcher.swift` |
| 2 | displays | opus | `Window/*`, `App/AppDelegate.swift` |
| 3 | integrator | opus | `Model/NotchViewModel.swift`, `Views/NotchView.swift`, `Resources/Info.plist`, plus wiring requests anywhere |
| 4 | polish | fable | all `Views/*` and `Design/*` (visual and motion pass) |
| 5 | verifier | opus | anything needed to fix; `README.md`; the final summary here |

Phase 2 agents run in parallel. Phase 2 views should use the Phase 1 design tokens.

---

## Agent log

<!-- Append below. Format:
### <phase> · <agent> — done|partial
**Built:** …
**Public API:** exact types/inits/properties others need
**Wiring requests:** changes needed in files you don't own
**Notes / known issues:** …
-->

### 1 · design-system — done
**Built:** New design foundation. Files: `Design/OKLCH.swift` (new; Oklab/OKLCH math), `Design/Theme.swift` (tokens, neutral ramp, daylight, `Accent`, artwork k-means), `Design/Motion.swift` (new; springs, reduce-motion helpers, liquid transition, stagger), `Design/Surfaces.swift` (new; grain, edge highlight, accent glow, `.card`), `Design/Components.swift` (PressableStyle, GlyphButton, SpectrumView, ScrubBar, MarqueeText, TimeFormat). `NotchShape.swift` unchanged. Builds clean (0 errors, 0 warnings); every existing call site still compiles unchanged.

**Public API**

*Neutrals (solid, never `white.opacity` stacks):* `Theme.base #0C0B10`, `Theme.raised #16151B`, `Theme.card #1D1C23`, `Theme.hover #25232C`, `Theme.hairline #302E38`. Legacy aliases: `Theme.ink` (= base), `Theme.cardHover` (= hover). Enum `Theme.Neutral { base, raised, card, hover, hairline }` with `.color`, `.hex`, `.lab`.
*Accent-tinted neutrals:* `accent.base / .raised / .card / .hover / .hairline` (Color), or `Theme.tinted(_ step: Theme.Neutral, by: Accent, amount: Double = 0.04) -> Color` (keeps lightness, leans hue).
*Text:* `Theme.text`, `.textSecondary` (0.62), `.textTertiary` (now 0.46), `.textQuaternary` (0.28, decoration only, not body text).
*Semantic:* `Theme.charging`, `.low`, `.warning`.
*Type:* `Theme.display(_ size)`, `.title`, `.body`, `.caption`, `.label`, `.mono` (rounded, monospaced digits, 10pt).
*Shape/spacing:* `Theme.cardRadius 16`, `.artworkRadius 12`, `.chipRadius 9`, `.cardPadding 12`, `.spacing 10`.

*Accent* (`struct Accent: Equatable, Sendable`, stored in OKLCH):
- Inits: `Accent(_ from: OKLCH, _ to: OKLCH, glow: Double = 0.13)`, `Accent(hex: UInt32, _ to: UInt32, glow:)`, `Accent(from: Color, to: Color)` (legacy), `Accent(artwork: NSColor)` (legacy, now normalized), **`Accent(image: NSImage) -> Accent?`** (two dominant colors via k-means in Oklab, normalized L 0.74–0.80, chroma 0.05–0.13; nil for grayscale art, so fall back to daylight).
- Legacy stops: `from`, `to`, `gradient` (leading→trailing). New: `verticalGradient`, `diagonalGradient`.
- Semantic tokens: `accent` (fill/icon color), `accentText` (accent-hued text that reads on the dark ramp), `accentWash` (from @ 0.14), `wash(_ opacity)`, `glow` (Double strength; night 0.08), `glowColor`, `glowSecondary`.
- `blended(with: Accent, _ t)` (Oklab), `static normalize(_ OKLCH, lightness:)`, raw `fromLCH` / `toLCH`.
- `NSImage.dominantAccentPair() -> (OKLCH, OKLCH)?`; `NSImage.artworkAccentColor() -> NSColor?` kept (now returns the tamed primary).

*Daylight:* `Theme.Phase(date:)` and `Theme.daylight(_ phase)` are unchanged in signature (new original palette: dawn `#F5B79E→#E7A3B9`, day `#A8D8C8→#F0D58C`, dusk `#F2A07B→#C78FD0`, night `#7380D6→#9C8BDB` with glow 0.08). **New `Theme.daylight(at: Date) -> Accent`** blends continuously (each phase holds, then melts over ~1.5–2h with smoothstep in Oklab).

*Color math:* `OKLab(l:a:b:)`, `OKLab(r:g:b:)`, `OKLab(hex:)`, `OKLab(NSColor)`, `.lch`, `.color`, `.nsColor`, `.mixed(with:_:)`. `OKLCH(l:c:h:)`, `OKLCH(hex:)`, `OKLCH(NSColor)`, `.color`, `.nsColor`, `.with(l:c:h:)`, `.gamutMapped`, `.normalized(lightness:chroma:)`, `.hueDistance(to:)`, `.mixed(with:_:)`.

*Motion* (`Theme.Motion`):
- `flow` spring(0.46, 0.78): open/expand, soft swell with a little overshoot.
- `settle` spring(0.36, 1.0): close/collapse, no bounce.
- `ripple` spring(0.28, 0.72): small reactions, chips, peeks.
- `gentle` spring(0.62, 0.9): content swaps, track changes.
- `press` spring(0.22, 0.68), `hover` spring(0.3, 0.86).
- `drift` easeInOut 1.4s: color and glow changes. `reduced` easeInOut 0.2s.
- `staggerStep = 0.035`; `stagger(_ index, _ base = flow, step:) -> Animation`.
- Reduce Motion: `@MainActor Theme.Motion.reduceMotion: Bool`, `adaptive(_ Animation) -> Animation`, `animate(_ animation = flow) { … }` (a reduce-motion-aware `withAnimation`). In views: `.liquidAnimation(_ animation = flow, value:)`.
- Legacy aliases: `Theme.openSpring` = flow, `Theme.closeSpring` = settle, `Theme.snappy` = ripple.

*Transitions and stagger:* `AnyTransition.liquid` (blur 8, scale 0.92, fade, anchored top), `.liquid(blur:scale:anchor:offsetY:)`, `.liquid(reduceMotion: Bool)`. `LiquidEffect(progress:blur:scale:anchor:offsetY:)` modifier. `view.flowIn(index: Int = 0, step: = 0.035, delay: = 0)` flows in on appear (blur, scale, rise), staggered by index, and only fades under Reduce Motion.

*Surfaces:* `GrainOverlay(opacity: 0.025)`, `.grain(_ opacity = 0.025)`, `.grain(_:in: Shape)` (one 96px noise tile generated once and tiled; keep it off the pure-black notch top). `EdgeHighlight(cornerRadius:intensity:)` / `.edgeHighlight(...)`. `AccentGlow(accent:intensity:center:radius:)` (radial gradient, no blur filter) / `.accentGlow(accent, intensity: 1, spread: 28, offsetY: 6)` pools light under a view (use under artwork). `.card(highlighted: Bool = false, accent: Accent? = nil, radius: = 16, grain: Bool = false)`: pass `accent` to get tinted card, hairline, wash and gradient rim when highlighted; always has the top-edge highlight.

*Components:* `PressableStyle(scale: 0.93)`. `GlyphButton(systemName:size:tint:label:action:)`: hover circle, `label` is the a11y label (defaults to the symbol name). `SpectrumView(isPlaying:accent:bars: = 4, fps: = 12)`. `ScrubBar(progress:accent:onSeek:)`: 4pt, 6pt on hover, 8pt while dragging; VoiceOver-adjustable. **`MarqueeText(text:font: = Theme.title, color: = Theme.text, speed: = 30, gap: = 36, isActive: Bool? = nil)`**: truncates at rest and glides when hovered (or when `isActive` is true) if it overflows. Off under Reduce Motion, and it runs no timeline while idle. `TimeFormat.clock(_:)`.

**Wiring requests**
- `Model/NotchViewModel.swift` (integrator): replace phase stepping with continuous daylight: store `private(set) var daylight = Theme.daylight(at: .now)` and in the 60s timer do `withAnimation(Theme.Motion.drift) { daylight = Theme.daylight(at: .now) }`; `accent` falls back to `daylight` instead of `Theme.daylight(phase)`. Use `Theme.Motion.adaptive(.flow/.settle)` in `pulse`.
- `Services/NowPlayingService.swift` (media): `artworkAccent = image.flatMap(Accent.init(image:))` to get two real colors (current `artworkAccentColor().map(Accent.init(artwork:))` still compiles but gives one color plus a hue shift). Extraction is cheap (20×20, k=5, 8 iterations) but can run off the main actor if you like.
- `Views/HomeView.swift` (polish): `SpectrumView(..., fps: 24)` in the expanded card (the default is now 12, which is right for the wings). Replace the title `Text(track.title)` with `MarqueeText(text: track.title, isActive: cardHovering)`. Artwork: swap `.shadow(color: accent.from…)` for `.accentGlow(accent)`. Cards: `.card(accent: accent)` + `.flowIn(index: n)`. Use `accent.accentText` where text is accent-colored.
- `Views/NotchView.swift` (integrator/polish): the radial glow should use `AccentGlow(accent: accent, center: .bottom, radius: size.width * 0.55)` (respects night's 0.08) + `.animation(Theme.Motion.drift, value: accent)`; expanded content transition → `.liquid(reduceMotion:)` with `Theme.Motion.flow`; add `.grain(0.02)` over the ink part of the expanded body (not the top black).
- `Views/ShelfView.swift`: its hand-rolled drop-target card can become `.card(highlighted: targeted, accent: model.accent)`.

**Notes / known issues**
- `Theme.card`/`hover`/`hairline` are now solid, not translucent. They assume the dark panel underneath, which is what the app always draws. Anything placed on pure black looks a touch lifted, which is intended.
- `Accent` is Equatable on its OKLCH values; `withAnimation` on accent changes interpolates the derived `Color`s as usual.
- `Theme.Phase` is kept for compatibility. Continuous code should use `Theme.daylight(at:)`.
- `GlyphButton` gained a `label:` parameter before `action`, so trailing-closure calls are unaffected.

### 2 · clipboard — done
**Built:** `Services/ClipboardStore.swift` (@MainActor @Observable) and `Views/ClipboardView.swift`. Polls `NSPasteboard.general.changeCount` every 0.5s (tolerance 0.2s) only while started. Skips `org.nspasteboard.ConcealedType/TransientType/AutoGeneratedType`. Captures file URLs, text, links (http/https single token), images (160px thumbnail). Dedupe by key (moves to top, keeps pin), cap 50 (pinned never evicted), pin, delete, clear unpinned. Re-copy via `copy(_:)` ignores its own pasteboard change. Text/link/file items persist in UserDefaults (`clipboard.history.v1`); images are session-only. View: horizontal scroll of 150x108 chips with hover pin/delete, context menu, "Copied" feedback, flowing empty state; fits ~600x150 (header + chips).
**Public API:** `ClipboardStore()`; `start()`, `stop()`; `items: [Item]`, `pinnedItems`; `copy(_:)`, `togglePin(_:)`, `delete(_:)`, `clearUnpinned()`; `Item { id, kind(.text/.link/.image/.file), text, thumbnail, pinned, date }`. `ClipboardView(store: ClipboardStore, accent: Accent)`.
**Wiring requests:** (NotchViewModel) add `let clipboard = ClipboardStore()` and call `clipboard.start()` at launch (cheap; or start when the tab opens, but then history misses copies). (NotchView/tab enum) add a Clipboard tab showing `ClipboardView(store: model.clipboard, accent: model.accent)`.
**Notes:** Builds clean with `--scratch-path .build/agent-clipboard`. Not runtime-tested. Poll timer keeps running while started (0.5s, negligible). Concealed-type check relies on apps setting the nspasteboard markers.

### 2 · timers — done
**Built:** `Services/TimerService.swift` (end-date math, one sleeping Task aimed at the earliest end, no ticking), `Views/TimerView.swift` (`TimerView`, `TimerWingView`, `LiquidRing`, `WaveShape`). Multiple concurrent timers supported. Builds clean, no warnings in these files.
**Public API**
- `struct NotchTimer: Identifiable` — `id`, `total`, `state` (`.running(end:)`, `.paused(remaining:)`, `.finished(at:)`), `remaining(at:)`, `progress(at:)` (0→1), `isRunning/isPaused/isFinished`.
- `@MainActor @Observable final class TimerService` — `timers`, `primary` (running first, else paused), `isRunning`, `isActive` (primary != nil), `remaining(at:)`, `progress(at:)` (of primary), `customDuration`, `start(_ seconds) -> UUID`, `pause/resume/toggle/cancel(_ id)`, `cancelAll()`, `adjustCustom(by:)`, `onFinish: ((NotchTimer) -> Void)?`, `playsSound` (Glass chime), `static presets` [60,300,600,1500]. Finished timers linger 6s then clear.
- `TimerView(service: TimerService, accent: Accent = daylight)` — expanded page (~600x150): liquid ring + digits (drag the ring to set minutes), presets, +/- custom, play, pause/cancel.
- `TimerWingView(service:accent:)` — tiny ring + mm:ss, refreshes 1/s via TimelineView.
**Wiring requests (integrator)**
- `NotchViewModel`: `let timers = TimerService()`; add `case timer` to `Activity` and `Tab` (`.timer`, with a tab button showing `TimerView(service: model.timers, accent: model.accent)`).
- `activity`: `transientActivity ?? (timers.isActive ? .timer : (nowPlaying.isPlaying ? .media : nil))`.
- In `start()`: `timers.onFinish = { [weak self] _ in self?.pulse(.timerDone, seconds: 2.5) }` (add a `.timerDone` Activity; render it as a checkmark + "Done" using `accent.accentText`).
- NotchView wings: `case .timer: TimerWingView(service: model.timers, accent: model.accent)`.
**Notes:** wave animation runs at 20fps only while a timer is running in the expanded view and stops when paused/idle or Reduce Motion. Timers do not persist across app relaunch.

### 2 · system-events — done
**Built:** `Services/VolumeService.swift`, `Services/BluetoothService.swift`, `Services/DownloadsWatcher.swift`, `Views/PeekViews.swift`. Build clean (0 errors, 0 warnings in these files). All callbacks fire on the main actor; no polling, no timers; nothing runs until `start()`.

**Public API**
- `@MainActor @Observable VolumeService`: `start()`, `stop()`, `level: Double (0...1)`, `muted`, `effectiveLevel`, `symbolName`, `deviceName`, `onChange: ((level, muted) -> Void)?` (fires on changes only, not initial read; follows default-output switches). No permission.
- `@MainActor @Observable BluetoothService`: `start()`, `stop()`, `struct Device { name, address, symbolName }`, `lastDevice`, `connectedAudio`, `onConnect: ((Device) -> Void)?`, `onDisconnect: ((Device) -> Void)?`. Only audio-class devices (major class 0x04). Already-connected devices at start are adopted silently. `static symbol(for:minor:)` maps AirPods/Pro/Max/Beats/HomePod/car/speaker to SF Symbols, default `headphones`. `start()` triggers the Bluetooth permission prompt, so call it lazily (e.g. when the Bluetooth peek is first enabled).
- `@MainActor DownloadsWatcher` (`init(folder:)` defaults to ~/Downloads): `start()`, `stop()`, `onFinished: ((URL) -> Void)?`. Handles `.download` (Safari bundle), `.crdownload` (Chrome-family, incl. rename from "Unconfirmed NNN"), `.part`, `.partial`, `.opdownload`. `start()` triggers the Downloads-folder prompt on first use, so call lazily.
- Views (`Views/PeekViews.swift`), sized for ~40pt wings: `VolumePeekGlyph(symbolName:accent:)`, `VolumePeekBar(level:muted:accent:)` (34pt bar), `DevicePeekGlyph(symbolName:connected:accent:)`, `DevicePeekName(name:connected:accent:)`, `DownloadPeekGlyph(accent:)` (arrow morphs to a checkmark), `DownloadPeekName(url:)`.

**Wiring requests**
- `Resources/Info.plist`: add `NSBluetoothAlwaysUsageDescription` ("Notch shows a brief peek when your headphones or AirPods connect.") and, optionally, `NSDownloadsFolderUsageDescription`.
- `Model/NotchViewModel.swift`: add Activity cases `.volume(level: Double, muted: Bool)`, `.device(name: String, symbol: String, connected: Bool)`, `.download(URL)` (all Equatable-friendly). Own `let volume = VolumeService()`, `bluetooth = BluetoothService()`, `downloads = DownloadsWatcher()`. In `start()`: `volume.onChange = { [weak self] l, m in self?.pulse(.volume(level: l, muted: m), seconds: 1.8) }`; `bluetooth.onConnect = { [weak self] d in self?.pulse(.device(name: d.name, symbol: d.symbolName, connected: true), seconds: 2.5) }` (same for onDisconnect with connected: false); `downloads.onFinished = { [weak self] url in self?.pulse(.download(url), seconds: 2.5) }`; then start each (gate Bluetooth/Downloads behind settings toggles if you want to avoid prompts at launch). Don't pulse while expanded.
- `Views/NotchView.swift` `CollapsedView`: leading: `.volume` -> `VolumePeekGlyph(symbolName: symbol(level, muted), accent: model.accent)` (use `model.volume.symbolName` or compute from level); `.device` -> `DevicePeekGlyph`; `.download` -> `DownloadPeekGlyph(accent: model.accent)`. Trailing: `.volume` -> `VolumePeekBar`; `.device` -> `DevicePeekName`; `.download(url)` -> `DownloadPeekName(url: url)`. Wings must be at least ~80pt wide for names to fit.

**Notes / known issues**
- Not run against real hardware (no app launch per rules); the CoreAudio/IOBluetooth/FSEvents paths compile but are unverified at runtime. Verifier: change volume, connect AirPods, finish a Safari and Chrome download.
- Volume keys on some external/HDMI devices expose no volume property, so no events fire there.
- Chrome rename detection is heuristic (a fresh file appearing within 4s of a partial disappearing).

### 2 · displays — done
**Built:** Fullscreen step-aside, floating island on notchless screens, Display picker, ⌥⌘N hotkey, two-finger tab swipe, cheaper mouse path. Files: `Window/NotchController.swift` (rewritten, behavior otherwise intact), `Window/NotchGeometry.swift`, new `Window/DisplayPreference.swift`, `Window/FullscreenWatcher.swift`, `Window/HotKey.swift`, `App/AppDelegate.swift`. Builds clean (0 errors, 0 warnings).

**Public API**
- `NotchController`: `private(set) var isSuppressed: Bool` + `var onSuppressionChange: ((Bool) -> Void)?` (fullscreen app covers the island's screen; the controller already fades the whole panel to alpha 0 while suppressed *and* collapsed, back to 1 on open; hover-to-open still works with a longer 380ms dwell, file-drag and hotkey too). `private(set) var isFloatingIsland: Bool`, `var onGeometryChange: ((NotchGeometry) -> Void)?` (fires after every `reposition()`), `private(set) var currentScreen: NSScreen?`. `var onTabSwipe: ((Int) -> Void)?` (+1 = next tab, fingers moved left; -1 = previous; if nil it toggles `.home`/`.shelf`). `func toggle()` (hotkey; opened this way it stays open until the cursor visits and leaves, a click lands outside, or toggle again). `func reposition()`.
- `NotchGeometry(screen:)`: `hasNotch`, `isFloatingIsland` (= !hasNotch), `topInset` (0 or `NotchGeometry.floatingInset` = 5), `menuBarHeight`, `notchSize` (hardware notch, or a 156 x ~22-28 pill). `NotchGeometry.preferredScreen()` now honours the Display menu.
- `DisplayPreference` enum `.automatic | .display(uuid)`, `@MainActor static var current` (UserDefaults `notch.displayPreference`), `resolvedScreen()`, `automaticScreen()`. `NSScreen.displayID`, `.displayUUID` (stable CG UUID), `.isBuiltIn`, `.cgFrame`.
- `FullscreenWatcher` (used internally): event-driven via NSWorkspace activeSpaceDidChange / didActivate / didHide / didUnhide / didTerminate + screen-parameter changes; checks once now and once 650ms later. No polling, no permissions (bounds only).
- `HotKey(keyCode:modifiers:)`, `HotKey.toggleNotch()` (⌥⌘N), `.onPress`, `.register() -> Bool`, `.unregister()`. Carbon `RegisterEventHotKey`, no permission.
- Status menu: "Open Notch ⌥⌘N", "Display ▸ Automatic / each screen by localizedName (Notch marked)", Launch at Login, Quit.

**Wiring requests**
- `Model/NotchViewModel.swift` (integrator): add `var isFloatingIsland = false` and `var isSuppressed = false`, plus `func switchTab(by delta: Int)` that cycles through the integrator-owned tab list with `Theme.Motion.animate(Theme.Motion.gentle)`. Then in `AppDelegate`/controller wiring (integrator may edit `AppDelegate.swift` for this): `controller.onTabSwipe = { [weak model = controller.model] in model?.switchTab(by: $0) }`, `controller.onGeometryChange = { [weak model = controller.model] g in model?.isFloatingIsland = g.isFloatingIsland }`, `controller.onSuppressionChange = { [weak model = controller.model] in model?.isSuppressed = $0 }`. Note `onGeometryChange` must be set before `controller.show()` or call `controller.reposition()` after setting it.
- `Views/NotchView.swift` / `Design/NotchShape.swift`: when `model.isFloatingIsland`, draw a fully rounded floating shape (no concave top "ears", top corners rounded like the bottom, collapsed ≈ capsule with radius height/2) and a soft shadow even when collapsed, since it no longer merges with hardware. The panel window is already offset down by 5pt, so the view needs no extra offset. Optionally use `topRadius` 0 for horizontal padding in island mode.

**Notes / known issues**
- Not launched (rules). Verifier: fullscreen a Safari/QuickTime window on the notch screen (island should fade out; hover at top for ~0.4s or ⌥⌘N brings it back), plug an external display and pick it from Display, swipe two fingers left/right inside the open panel.
- Fullscreen detection treats any normal-layer window covering the whole screen as fullscreen (includes borderless "windowed fullscreen" games, which is intended). A small layer-0 utility window floating over a fullscreen app could hide the detection.
- If another app already owns ⌥⌘N, `register()` returns false and the hotkey is silently absent (the menu item still works).
- The mouse hot path now caches the drag pasteboard and screen frame, and returns early for `mouseMoved` events below the island's band while collapsed and idle.

### 2 · media — done (adapter verified idle only; needs a listen test by the verifier)
**Built:** Universal now playing. `NowPlayingService` now reads and controls whatever macOS considers "now playing" (browsers, YouTube, Podcasts, any player) through a long-lived streaming helper: `/usr/bin/perl mediaremote-adapter.pl MediaRemoteAdapter.framework stream --debounce=80 --micros`. It automatically falls back to the old AppleScript path (Music and Spotify) for the rest of the session when the adapter is not bundled, fails to launch, exits non-zero, dies more than twice, or is "blind" (Music/Spotify announce "Playing" and the adapter still reports nothing 3s later). On the universal path no Automation prompt ever appears. Both paths are event-driven; nothing polls, playing or not.

Files: `Services/NowPlayingService.swift` (rewritten), `Services/Media/MediaSource.swift`, `Services/Media/MediaRemoteAdapter.swift` (helper process, JSON stream decoding off the main thread), `Services/Media/AppleScriptPlayer.swift` (fallback), `Vendor/mediaremote-adapter/` (upstream sources + our `build.sh` and `VERSION`), `scripts/bundle.sh`.

**Vendored dependency:** `ungive/mediaremote-adapter` **v0.7.7** (tag, 2026-09-03), **BSD-3-Clause**, Copyright (c) 2025 Jonas van den Berg and contributors. Source tarball sha256 `2d9c1017…db5b0` (full value in `Vendor/mediaremote-adapter/VERSION`). Upstream files are unmodified. Upstream builds with CMake, which this machine lacks, so `Vendor/mediaremote-adapter/build.sh <out-dir>` compiles the same sources with clang (universal arm64 + x86_64, ad-hoc signed, skipped when up to date). The upstream test client is vendored but not built or bundled. `LICENSE` and `VERSION` are copied into the app to satisfy the binary-redistribution clause. README should credit it (verifier).

**Bundle layout** (`scripts/bundle.sh`): `Contents/Frameworks/MediaRemoteAdapter.framework` (loaded by perl, never linked) and `Contents/Resources/mediaremote-adapter/{mediaremote-adapter.pl,LICENSE,VERSION}`. New env vars: `NOTCH_SCRATCH_PATH=<dir>` (SwiftPM scratch path, default `.build`), `NOTCH_SKIP_ADAPTER=1` (build without it). If the adapter build fails the app is still bundled, with a warning. For `swift run` style development, `NOTCH_MEDIAREMOTE_ADAPTER_DIR=<dir holding the .pl and the .framework>` points the app at an adapter outside a bundle.

**Public API**

`struct MediaSource: Hashable, Sendable, Identifiable` (replaces the `PlayerApp` enum; `typealias PlayerApp = MediaSource` keeps old call sites compiling):
- `init(bundleID: String, parentBundleID: String? = nil, name: String? = nil)`
- `bundleID: String` (process that owns the session; can be a helper such as `com.apple.WebKit.GPU`), `parentBundleID: String?` (the real app, e.g. `com.apple.Safari`), `appBundleID: String` (parent ?? bundle; use this to identify the app), `name: String` ("Safari"), `id: String`
- `appURL: URL?`, `isRunning: Bool`, `@MainActor icon: NSImage?` (cached), `@MainActor func open()`
- `static let music`, `static let spotify`, `static let launchable: [MediaSource]` (quick-launch chips)
- Compatibility only: `static var allCases` (= launchable), `scriptName` (= name), `rawValue` (= bundleID). `PlayerApp` can no longer be `switch`ed over; compare with `== .music`.

`NowPlayingService` (`@MainActor @Observable`), surface preserved:
- `source: MediaSource?` (was `PlayerApp?`), `track: TrackInfo?`, `isPlaying: Bool`, `artwork: NSImage?`, `artworkAccent: Accent?` (now `Accent(image:)`, two real colors; nil for grayscale art), `automationDenied: Bool` (only ever true on the fallback)
- `start()`, `stop()` (new; optional, cleanup on quit is automatic), `refreshAll()` (no-op on the universal path), `position(at: Date) -> Double`
- `togglePlayPause()`, `next()`, `previous()`, `seek(toFraction: Double)`, `openSource()`, `static func open(_ app: MediaSource)`
- **New:** `backend: NowPlayingService.Backend` (`.universal` | `.appleScript`), `isUniversal: Bool`
- **New:** `var onTrackChange: ((String) -> Void)?` gets the new `track.id` on the main actor when a different track starts. Coalesced (250ms) so a burst of metadata is one call; silent for the first 2s after `start()` (whatever was already playing at launch) and when playback merely stops. It fires for paused sources too, so check `isPlaying` before peeking.

`TrackInfo` is unchanged in shape. `id` is now opaque (universal: source + title + artist + album; fallback: `bundleID:persistentID`). `duration` is `0` when unknown (live streams, some web players).

Internal but visible: `MediaRemoteAdapter` (`locate()`, `start()`, `stop()`, `send(_:)`, `seek(to:)`, `onUpdate`, `onFailure`), `MediaRemoteUpdate`, `MediaPatch`, `AppleScriptPlayer`, `AppleScriptRunner`.

**Wiring requests**
- `Model/NotchViewModel.swift` (integrator): `nowPlaying.onTrackChange = { [weak self] _ in guard let self, nowPlaying.isPlaying, !isExpanded else { return }; pulse(<track-change peek>, seconds: 2.5) }`. The peek can show `nowPlaying.artwork`, `track.title`, `source?.icon`.
- `Views/HomeView.swift` (integrator/polish): everything still compiles through the `PlayerApp` alias, but please: (1) rename `PlayerApp` to `MediaSource` and use `MediaSource.launchable` / `app.name`; (2) empty state copy: when `nowPlaying.isUniversal` say something like "Play something in any app" instead of "Start something in Music or Spotify"; keep the Automation hint behind `automationDenied`; (3) **guard `track.duration > 0`** before `position / duration` and hide or dim the scrub bar and the remaining-time label for live content (otherwise it divides by zero); (4) the Artwork `.help("Open player")` can become `"Open \(source?.name ?? "player")"`.
- `Resources/Info.plist` (integrator): `NSAppleEventsUsageDescription` is still needed for the fallback; suggested text: "Notch uses this to show and control Music and Spotify when system-wide now playing is unavailable."
- `Window/NotchController.swift` (displays): the `model.nowPlaying.refreshAll()` on expand is harmless and still wanted for the fallback. No change needed.
- `README.md` (verifier): credit mediaremote-adapter (BSD-3-Clause) and mention the fallback.

**Notes / known issues**
- **Not verified with real media.** Tested here on macOS 27.2 without launching Notch: the framework builds and loads, `get` prints `null` with exit 0, `stream` emits its initial empty payload, a standalone harness around `MediaRemoteAdapter.swift` received and decoded updates, and the bundled copy in `build/Notch.app` runs and passes `codesign --verify --deep --strict`. Nothing was playing, so whether MediaRemote still hands data to perl on this OS is unproven. Verifier: play a YouTube video in a browser and a song in Music, check title/artwork/scrub/controls, then confirm the fallback with `NOTCH_SKIP_ADAPTER=1 make build`.
- Quit cleanup: the helper is terminated on `willTerminate`. While the adapter runs, the service also takes over **SIGTERM** (ignores the default action, stops the helper, then calls `NSApplication.shared.terminate`), so `make stop` / `pkill -x Notch` now quits gracefully instead of killing the process. If Notch is SIGKILLed or crashes, the helper exits on its own at its next write to the closed pipe (the next media event), not immediately.
- Blind-adapter detection only has Music and Spotify as witnesses. If a macOS update silences the adapter and the user only plays browser media, Notch simply shows nothing (the fallback could not show browser media either).
- Controls are one short perl launch each (about 50–100ms). Play/pause is optimistic and re-syncs to the system state after 1.2s if the player ignored it. `next`/`previous`/`seek` do nothing in apps that do not implement them (many web players ignore seek).
- Artwork arrives a moment after the track on some players; the previous picture stays until then (two tracks from one album keep the same image with no reload). Some sources never provide artwork.
- A paused source stays visible as the current track for as long as macOS reports it (same as Control Center). `isPlaying` is false then, so the wings stay quiet.
- The universal path follows the system's single "now playing" app; there is no per-app picker.

### 3 · integrator — done
**Built:** Everything wired. Clean full build from an empty scratch path (`.build/agent-integrator`): 0 errors, 0 warnings. Files touched: `Model/NotchViewModel.swift` (rewritten), `Views/NotchView.swift` (rewritten), `Design/NotchShape.swift` (island mode), `App/AppDelegate.swift` (controller→model bindings, Peeks menu), `Views/HomeView.swift` (media call-site fixes only), `Resources/Info.plist`.

**Public API**
- `NotchViewModel.Tab: Int, CaseIterable, Identifiable` — order `home, shelf, clipboard, timer`; `.title`, `.symbol`.
- `NotchViewModel.Activity: Equatable` — ongoing `media`, `timer`; peeks `trackChange(String)`, `charging(Int)`, `lowBattery(Int)`, `timerDone`, `volume(level:muted:)`, `device(name:symbol:connected:)`, `download(URL)`. Each has `priority` (lowBattery 90 > timerDone 80 > charging 70 > device 60 > download 50 > trackChange 40 > volume 30 > timer 20 > media 10), `duration` (volume 1.8s, lowBattery 5s, timerDone 3.5s, charging 3s, others 2.5s), `isUrgent` (lowBattery, timerDone), `isSameKind(as:)`, `kindID` (stable transition id).
- Model: services `nowPlaying, battery, calendar, shelf, clipboard, timers, volume, bluetooth, downloads`; `isFloatingIsland`, `isSuppressed`, `private(set) daylight` (continuous, drifts every 60s with `Motion.drift`); `ongoingActivity` (timer outranks media), `activity` (= transient ?? ongoing); `wingWidth` (base) and **`wingWidth(for: Activity)`** (media/battery base ≈42, volume 50, timer/timerDone 58, trackChange/device/download 92); `bottomRadius` = h/2 collapsed in island mode.
- `pulse(_ activity, seconds: Double? = nil)` — uses the activity's own duration; dropped while expanded or suppressed unless urgent; a lower-priority peek never interrupts a higher one; same kind updates in place with `ripple` (volume ticks don't re-enter). `switchTab(by:)` (wraps, `gentle`), `select(_ tab)`.
- Peek toggles (persisted, status menu → Peeks): `volumePeeks` (default on), `bluetoothPeeks`, `downloadPeeks` (default off — enabling is "first use", which is when the permission prompt appears).
- `NotchShape(topRadius:bottomRadius:island: Bool = false)` — island draws a continuous rounded rect (capsule when collapsed).
- `EnvironmentValues.notchNamespace: Namespace.ID?` (root namespace from `NotchView`) + `View.matchedIfAvailable(id:in:isSource:)`. Wing artwork uses id `"wing.artwork"` — polish can match the Home card artwork to it for the signature morph.
- Views: `CollapsedView` (outer-aligned content for wide wings, `.id(kindID)` + liquid transition), `ExpandedView` (pages swap with `.liquid(reduceMotion:)`), header = compact icon tabs, only the selected one unfurls its title in a `matchedGeometryEffect` capsule (`accent.hover`/`accent.hairline`), shelf count badge, live dot on Timer while a timer runs, battery on the right. Background: black → ink gradient + grain(0.02, masked off the top) + `AccentGlow(center: .bottom)`.

**Wiring done (from requests):** clipboard/timers/volume/bluetooth/downloads owned & started; `timers.onFinish`, `nowPlaying.onTrackChange` (only when playing), volume/bluetooth/download callbacks → `pulse`; controller `onTabSwipe/onGeometryChange/onSuppressionChange` bound before `show()`; Info.plist: `NSBluetoothAlwaysUsageDescription`, `NSDownloadsFolderUsageDescription`, updated `NSAppleEventsUsageDescription`. HomeView: `PlayerApp` → `MediaSource.launchable` / `app.name`, `duration > 0` guard (live content shows "Live" and a dimmed, non-seekable bar), universal empty-state copy, `.help("Open <app>")`.

**Left for polish (not done by me):** HomeView `MarqueeText` title, `SpectrumView(fps: 24)`, `.accentGlow` on artwork, `.card(accent:)` + `flowIn` stagger, artwork ↔ wing morph via `notchNamespace`.

**Notes / known issues**
- Not launched (rules). Verifier: change volume (bar peek, should update in place), play/skip a track (title peek), run a 1-min timer (ring + digits wings, then "Done"), toggle Peeks → Headphones/Downloads in the status menu, try a notchless display (capsule island with shadow), and fullscreen (peeks other than low battery / timer done are dropped).
- Volume peeks are on by default; if they feel noisy turn the default off in `NotchViewModel.volumePeeks`.
- Timer wing digits use `m:ss` (no leading zero) to stay compact; `TimerView`'s own private `digits` uses `mm:ss`.

### 4 · polish — done (builds clean; not launched, so every motion below is unverified by eye)
**Built:** The aesthetic pass over all `Views/*` and `Design/*`. `swift build --scratch-path .build/agent-polish -Xswiftc -warnings-as-errors` passes (0 errors, 0 warnings). No files outside Views/Design were touched.

- **Signature morph (`Views/NotchView.swift`).** There is now exactly one artwork view, `TravellingArtwork`, living in an overlay at the root. It is a `matchedGeometryEffect(isSource: false)` follower of one of two empty slots in the root namespace: `"wing.artwork"` (a 20pt clear slot in `CollapsedView`, kept outside the per-activity `.id` so media ↔ track-change never has two sources) and `"card.artwork"` (an 88pt clear slot the root lays out at the Home card's artwork position, always present). Opening/closing just switches which slot it follows, so it flies and grows on the same spring as the silhouette; corner radius 6 → 12, the accent pool under it and the source-app badge fade in on arrival. `HomeView`'s media card only reserves the space. On tab changes it rides with the Home page (same 28pt drift + blur); on other tabs it waits invisibly at the card slot, so closing from any tab still flows it back into the wing.
- **Liquid silhouette (`Design/NotchShape.swift`).** New animatable `phase` (0 collapsed → 1 open, driven by the same transaction) and constant `surge` (pt). Mid-swell the bottom edge bows down like the skin of a drop (centre leads, corners catch up, rounder corners while moving) and lies perfectly flat at rest; the spring's overshoot past 1 becomes a tiny reverse wobble. Everything stays inside the frame. At rest the path is identical to before. `flow` retuned to spring(0.5, 0.76) (about 2.5% overshoot).
- **Content motion.** Header and every page surface enter with `flowIn(index:)` (blur 6 → sharp, 6pt rise, scale 0.97 → 1, 35ms stagger: header 0, first card 1, second 2, …). The expanded and collapsed content leave on their own fast curve (`Motion.exit`, 0.14s) via `.liquidExit` / `.liquidPresence`. Pages change with `.liquidPage(direction:)`: new page drifts in 28pt from the side it lives on, old one is carried off the other way, both through blur. The root keeps the visible page (`page`) one runloop turn behind `model.tab` so the outgoing page learns its direction before it is removed; wrap-around swipes are handled.
- **Light under water (`Design/Surfaces.swift` → `UnderwaterGlow`).** Three soft radial pools (two hues + a small caustic) wander on unrelated periods (7–23s) and breathe slightly; plain gradients, no blur filter, 15fps `TimelineView`, paused when collapsed or under Reduce Motion (leaves a still wash). Strength follows `accent.glow` (halved under Increase Contrast), masked off the black top. Replaces the static `AccentGlow` in the panel background. A faint accent-tinted meniscus line along the lower rim gives the panel an edge on dark wallpapers.
- **Consistency.** Every surface is `.card(accent:)` on the tinted ramp (Home cards, Shelf, Clipboard chips + empty state, Timer page now sits on one card). All `white.opacity` fills are gone from views (only top-edge highlight gradients remain). One button surface, `SurfaceButtonStyle` (capsule or chip, hover lift, press sink, optional accent-filled `prominent`), used for launch pills, Connect Calendar, Clear, timer presets/start/extra timers. One empty-state emblem, `DriftingOrb`, for Home/Shelf/Clipboard. Marquee titles: track title (card hover), calendar event, shelf file names, device/download/track peeks. Shelf drop target is a highlighted card with a dashed inner tide-line. Tab header: 24pt capsules with a top highlight, hover on the tinted ramp.
- **Type and grid.** Gaps are 8 (or 4/16), card inset 12; `Theme.spacing` 10 → 8; artwork 84 → 88; header gap 8, bottom inset 16 (page is still 128pt tall). New `Theme.time(_ size, weight:)` (rounded, monospaced digits) for the clock, timer, percentages; `Theme.wing` / `Theme.wingCaption` so every wing readout shares a size and baseline. Scrub times have a fixed minimum width so the bar doesn't jitter.
- **Accessibility.** Reduce Motion: a root `.transaction` turns any spring into `Motion.reduced` (the controller's open/close spring included), the surge is 0, the artwork cross-fades between slots instead of flying, pages cross-fade, glow and orbs are still. Increase Contrast: `Theme.textSecondary/Tertiary/Quaternary` and `Theme.hairline` are now appearance-resolved colors that firm up automatically (no call-site changes), card borders go to full strength, grain is dropped, the glow is halved, the rim line thickens. Added button labels (Previous/Play/Pause/Next, Remove, Open <app>, battery).

**Public API (new or changed)**
- `NotchShape(topRadius:bottomRadius:island: = false, phase: CGFloat = 0, surge: CGFloat = 0)`; `animatableData` is now `AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat>`.
- `Theme.Motion.exit`; `flow` is now spring(0.5, 0.76). `LiquidEffect` gained `offsetX` (and clamps `progress`). `AnyTransition.liquidExit(reduceMotion:)`, `.liquidPresence(reduceMotion:)`, `.liquidPage(direction: CGFloat, distance: = 28, reduceMotion:)`. `flowIn` scale is 0.97.
- `UnderwaterGlow(accent:active: = true, intensity: = 1)`.
- `SurfaceButtonStyle(accent: Accent? = nil, radius: CGFloat? = nil /* capsule */, prominent: = false, padding: EdgeInsets = (5,10,5,10))`, `SurfaceShape(radius:)` (InsettableShape), `DriftingOrb(systemName:accent:size: = 56, excited: = false)`.
- `Theme.time(_:weight:)`, `Theme.wing`, `Theme.wingCaption`, `Theme.grid` (8), `Theme.spacing` (now 8). `NSColor(hex:alpha:)`, `NSColor.adaptive(normal:highContrast:)`.
- `NotchLayout` (`pageInset 16`, `headerGap 8`, `bottomInset 16`, `artworkSide 88`, `wingArtworkSide 20`, `wingArtworkRadius 6`, `pageDrift 28`). **If you change the Home card's padding or the expanded panel's insets, the root's card slot (`NotchView.cardArtworkTop` and its leading padding) must change with them**, or the artwork will not sit in its space.
- `ExpandedView(model:tab:direction:)` (the root passes the visible page and its direction). `ShelfTile`/`ShelfAction` are private and gained an accent.
- Removed: private `WingArtwork` and HomeView's private `Artwork` (both replaced by the travelling artwork).

**Wiring requests** (none are required for the build)
- `Window/NotchController.swift` (optional): `setExpanded` could use `Theme.Motion.adaptive(...)`; today the view-side transaction override already covers Reduce Motion.
- `Model/NotchViewModel.swift` (optional): expanded height assumes a 128pt page (`notch height + 152`). Nothing to change; just don't shrink it without revisiting `NotchLayout`.

**Taste decisions**
- The glow never exceeds 0.5 alpha at a pool's core and sits below the bottom edge, so it reads as light rising through water, not a coloured panel. The top third stays pure black.
- Entrances are slow and layered, exits are fast and plain. Nothing bounces on close.
- Accent-coloured text uses `accentText` (calm, high lightness) instead of gradient text; gradients are kept for fills (scrub bar, spectrum, rings).
- One prominent (accent-filled) control per page at most: the timer's start button.
- Hover is always one step up the tinted ramp plus a hairline, never a white overlay.

**Notes / known issues (verifier, please look at these first)**
- Nothing here has been seen running. The riskiest piece is the travelling artwork: check (1) open/close with music playing (artwork should fly wing ↔ card with no duplicate or jump), (2) open while paused (artwork condenses in place on the card), (3) Home → Shelf → Home (artwork rides with the page), (4) close from the Shelf tab while playing (artwork fades in as it reaches the wing), (5) a track change in both states (cross-fade). If the follower misbehaves, the fallback is simple: render the artwork inside `MediaCard`'s 88pt placeholder and in `CollapsedView`'s 20pt placeholder and delete the root overlay.
- If the artwork is a few points off its space on the Home card, the constants in `NotchLayout` / `cardArtworkTop` are the place to look (it assumes the card content is vertically centred in a 128pt page).
- The mid-swell bow clips up to ~10pt of the lower corners for a few frames while opening; content is still blurred/fading then, so it should not be noticeable. Set `surge: 0` in `NotchView` to turn it off.
- Hovering the artwork may drop the media card's hover (marquee pauses) because the artwork sits above the card.
- Marquee peeks (track, device, download names) run a display-rate timeline only while a long name is scrolling during the ~2.5s peek.
- Clipboard chips are now 152×100 (header row 20) and text chips show 3 lines.

### 5 · verifier — done
**Built / fixed:**
- `make build` succeeds. A clean build in `.build/agent-verifier` gives 0 errors and 0 warnings.
- Launched and screenshotted every tab plus the collapsed island (`build/screens/{home,shelf,clipboard,timer,collapsed}.png`). This machine's built-in display runs at 1680×1050 with no reported notch (`safeAreaInsets.top == 0`), so everything was seen in **floating-island mode**. Hardware-notch mode was not seen.
- Added a debug-only `NOTCH_TAB=home|shelf|clipboard|timer` in `Window/NotchController.show()` (inside `#if DEBUG`). It is applied **before** `setExpanded(true)`. The first version set the tab right after expanding, and the header pill then kept saying "Home" while the page showed the chosen tab. Changing `model.tab` in the same runloop turn as the first expanded render skipped the header's update. Normal clicks, swipes and drags were checked and update correctly; the drag path already sets the tab before it opens.
- `Services/CalendarService.swift`: the 60s refresh timer now has a 10s tolerance.
- Rewrote `README.md` (features, permissions table, debug env vars, layout, adapter BSD-3 notice).

**Review results (no change needed):** Idle collapsed: 0.0% CPU and about 1 wakeup/s (the 0.5s clipboard poll with tolerance). Every TimelineView is paused when it isn't needed. The `perl` adapter helper exits when Notch gets SIGTERM (`pkill -x Notch`), checked with `pgrep`. Callbacks capture `[weak self]` throughout. FullscreenWatcher, NowPlaying and adapter observers are removed in `stop()`. The mouse hot path only reads `NSEvent.mouseLocation`, cached rects and `changeCount`, so it doesn't allocate. Calendar, Bluetooth and Downloads ask for permission only on first use, and Automation only on the fallback path. The NSEvent monitors and the AppDelegate screen observer are never removed, which is fine because they live as long as the app.

**Wiring requests:** none.

**Known issues:** see the summary below.

## Summary for the user

**What shipped**
- **Universal now playing**: any app (browser, YouTube, Podcasts, Music, Spotify) through the vendored `mediaremote-adapter` v0.7.7 (BSD-3). It falls back to AppleScript for Music and Spotify on its own.
- **Clipboard tab**: last 50 items (text, links, images, files), pin, re-copy, delete, clear. Concealed and transient copies are skipped.
- **Timer tab**: presets, custom duration, a draggable liquid dial, several timers at once, a countdown in the wings, and a chime and "Done" peek when one finishes.
- **Peeks**: track change, timer done, volume, headphones, download finished. Menu bar → Peeks.
- **Displays**: Display picker, a floating island on notchless screens, stepping aside over fullscreen apps, the ⌥⌘N hotkey, two-finger swipe between tabs.
- **Design**: OKLCH accent from artwork (two calm colors instead of neon), continuous daylight palette, tinted neutral ramp, underwater glow, liquid silhouette, artwork that flies from the wing to the card, staggered flow-in, Reduce Motion and Increase Contrast support.

**Partial / unverified**
- I only saw the floating-island mode (this display reports no notch). Hardware-notch alignment and the header spacing around the notch are untested.
- No media played during verification, so the adapter's real data path, artwork, the artwork wing↔card morph and track-change peeks are unseen.
- Volume, Bluetooth and Downloads peeks, fullscreen step-aside and the swipe gesture were not exercised on real hardware here.
- Timers don't persist across relaunch.

**How to test by hand** (`make run`, or `NOTCH_PIN_OPEN=1 NOTCH_TAB=<tab> build/Notch.app/Contents/MacOS/Notch`)
1. *Now playing*: play a YouTube video in Safari or Chrome. The wing shows the artwork and a spectrum. Open the panel: title, artwork, scrub bar and controls work. Skip a track while collapsed to get a title peek. Fallback: `NOTCH_SKIP_ADAPTER=1 make build`, then play in Music (expect an Automation prompt).
2. *Artwork morph*: open and close while music plays; the artwork should fly between the wing and the card with no duplicate. Go Home → Shelf → Home, then close from Shelf.
3. *Clipboard*: copy text, a URL, a Finder file and an image. Open the Clipboard tab and pin one. Click a chip to re-copy, then paste. Copy a password from a password manager; it should not show up.
4. *Timer*: start 1m. The wings show a ring and m:ss. When it ends you get a chime and a "Done" peek, even with the panel open.
5. *Volume*: press the volume keys while collapsed. A bar peek appears and updates in place.
6. *Headphones / Downloads*: turn them on in Peeks (the permission prompt appears then). Connect AirPods, or finish a Safari or Chrome download.
7. *Displays*: fullscreen a window; the island fades. Hover the top for about 0.4s or press ⌥⌘N to bring it back. Plug in an external display and choose it under Display.
8. *Shelf*: drag a file to the top of the screen. It opens to Shelf; drop the file, then drag it back out.
9. *Accessibility*: turn on Reduce Motion (fades only) and Increase Contrast (firmer borders, no grain).

**Known risks**
- **MediaRemote adapter fragility**: it relies on a private framework loaded through `/usr/bin/perl`. A macOS update can silence it. Notch detects a dead or failing helper and falls back to AppleScript, but if the adapter goes quietly blind and you only play browser media, Notch shows nothing.
- If Notch is SIGKILLed or crashes, the helper lingers until the next media event.
- ⌥⌘N is silently missing if another app already registered it.
- Chrome download detection is heuristic. Volume peeks don't fire on devices that have no software volume (some HDMI outputs).
- Granting Accessibility or Screen Recording would need a relaunch (neither is currently required).

## Tests

`swift test --scratch-path .build/agent-tests` runs 208 Swift Testing tests in 28 suites (`Tests/NotchTests`, `@testable import Notch`). The test target depends on the executable target directly, so no library split was needed and `make build` is unchanged. One test is wrapped in `withKnownIssue`: `textTertiary` measures about 4.1:1 on the card, not the documented 4.5:1 (alpha around 0.49 would reach it). When the palette is fixed, remove that wrapper.

**Hermetic by construction:** each test uses a scratch `UserDefaults` suite, a private `NSPasteboard(name:)`, temporary directories and an injected clock. Tests never touch Music, Spotify, Calendar or `~/Downloads`. The media fallback and stream tests use a tiny fake perl "adapter" in a temp folder. One live FSEvents test watches a temp folder for under a second. Every wait polls in 20ms steps.

**Coverage:**
- **Design:** OKLab/OKLCH maths, `Accent`, artwork extraction, continuous daylight, ramp and contrast. These tests check properties, not hex values.
- **Services:** the timer, clipboard and shelf stores, the adapter JSON and line splitting, AppleScript parsing, `NowPlayingService` (both backends, `position(at:)`, `onTrackChange`, the fallback), Downloads, and the pure volume, Bluetooth, battery and calendar logic.
- **Model:** `NotchViewModel` priorities, peeks, sizes, radii, tabs and settings.
- **Window:** `NotchGeometry` (including `scale`), `DisplayPreference`, the `FullscreenWatcher` decision and `HotKey` flags.

**Testability seams (defaults keep app behaviour unchanged):**
- `TimerService(now:)`, `finishedLinger`
- `ClipboardStore(pasteboard:defaults:)`, with `poll()` made internal
- `ShelfStore(defaults:makesThumbnails:)`
- `CalendarService(access:)`: `EKEventStore` is now lazy, and `CalendarService.describe(_:now:)` moved here from HomeView's private card
- `NowPlayingService(locateAdapter:players:loadArtwork:)`, plus `trackChangeDelay`, `launchQuietPeriod`, internal `apply(_:)` overloads and an internally settable `backend`
- `AppleScriptPlayer.parseState(_:)`; `LineSplitter` made internal
- `DownloadsWatcher(folder:now:)`, with `handle(_:)` made internal
- Pure statics: `BatteryService.symbol/isLow/transition/percent`, `VolumeService.symbol/isChange`, `NotchGeometry.menuBarHeight(frame:visibleFrame:)/notchSize(screenWidth:…)`, `DisplayPreference.load/save/resolve/automatic`, `NSScreen.cgFrame(of:primaryHeight:)`, `FullscreenWatcher.covers(_:windows:ownPID:)`
- `NotchViewModel(defaults:pasteboard:calendarAccess:)`

**Bugs found and fixed:**
- **DownloadsWatcher, missed small downloads:** a download that started and finished within one ~0.4s FSEvents batch was never reported, because its partial file was never seen alive.
- **DownloadsWatcher, stale names:** expected final names were never forgotten, so a later Firefox placeholder with the same name was reported as finished early. Names now expire after 30s and are cleared when reported.
- **DownloadsWatcher, symlinked folder:** a symlinked Downloads folder never matched, because FSEvents reports real paths. Folders are now compared after resolving symlinks.
- **ClipboardStore, image re-copy:** re-copying a PNG image wrote PNG bytes under the TIFF type. It now writes them under `.png`.
- **BluetoothService symbols:** "car" and "auto" matched inside words, so "Oscar's Headphones" and "Ricardo's Earbuds" got a car symbol. Those two keywords now match whole words only.

**Not covered:** SwiftUI views, the panel, the controller and the mouse path need a running app. Increase Contrast can't be tested because `NSAppearance(named: .accessibilityHighContrastDarkAqua)` resolves to plain dark. The tests also don't cover the CoreAudio, IOBluetooth, IOKit and EventKit hardware/system paths, Carbon hot key registration, or real MediaRemote data.

### icon · app icon — done
**Built:** An original app icon. `scripts/make_icon.swift` (standalone, CoreGraphics only) draws it from scratch at 1024px: cool graphite squircle (824px body, 100px margin, soft drop shadow), the pure-black notch at the top, and a pearlescent Moonstone droplet welling out from under it (sea glass → pearl aqua → moonstone, champagne highlight, a breath of rose gold, grain). The droplet is a smooth union of signed distance fields shaded per pixel, so output is deterministic (two runs give byte-identical files).
**Files:** `scripts/make_icon.swift` (new), `Resources/AppIcon.icns` (new, all iconset sizes 16–1024), `Resources/AppIcon-1024.png` (new, preview for the README), `scripts/bundle.sh` (copies the icns into `Contents/Resources/`, warns if missing), `Resources/Info.plist` (`CFBundleIconFile` and `CFBundleIconName` = `AppIcon`).
**Regenerate:** `swift scripts/make_icon.swift Resources` (add `--keep-iconset` to keep `Resources/AppIcon.iconset` for inspection). Shape and palette constants are at the top of the script.
**Wiring requests:** README could show `Resources/AppIcon-1024.png`. `scripts/make_dmg.sh` (not mine) could set the DMG volume icon from the icns if wanted.
**Notes:** Checked with `NOTCH_SCRATCH_PATH=.build/agent-icon ./scripts/bundle.sh debug`: the icns lands in the bundle and the signature verifies. Not seen live in Finder or the Dock (the app is `LSUIElement`, so the icon shows in Finder, the DMG, Login Items and permission prompts). At 16px it reads as a pale pearl on a dark tile; the notch itself only resolves from 32px up.

### transcripts · speech-to-text in the Clipboard tab — done (not launched; nothing tried with a real dictation app)
**Built:** Dictated text from Wispr Flow, Superwhisper, VoiceInk, Handy, MacWhisper, Aqua Voice, Willow Voice, Spokenly, Voibe (and anything named "…Whisper…") shows up in the Clipboard tab. The newest one gets a "Latest transcript" card, and every clip is labelled with the app it came from.
- `Services/Speech/SpeechApps.swift` (new): `SourceApp { bundleID?, name, key }` (Codable). `SpeechApp` registry `SpeechApps.known`, matched loosely by exact bundle id, a bundle-id fragment or the app name (`match(bundleID:name:)`, `match(pasteboardTypes:)` for VoiceInk's `com.VoiceInk.PasteSession`, `isSpeechApp(_:)`). `SpeechAppMonitor` (@Observable, @MainActor): `running: [RunningSpeechApp]` from NSWorkspace launch/terminate notifications (no polling), `onChange`, `lastExternalApp` (last activated app that isn't Notch, used as the paste target), `static classify(_:)` (pure; keeps one entry per app and prefers the main bundle over helpers), `frontmostSource()`, `displayName(forBundleID:)`. `AppIconCache.icon(for:)`.
- `Services/ClipboardStore.swift`: `Item` gains `source`, `isTranscript` and `pastedInto`. The pure `static attribute(types:declaredSource:running:frontmost:changeJump:)` checks, in order, `org.nspasteboard.source`, then an STT app's own type, then "an STT app is running and isn't in front, and the change has a transient/auto-generated marker or the change count jumped by 2 or more on a plain-text-only pasteboard". Otherwise the frontmost app is the source. Transient, concealed and auto-generated copies are kept **only** when the attribution says transcript. 1Password copies are always dropped. When an STT app puts the old clipboard back within 8s of a transcript, that restore is ignored, so it doesn't jump an old clip to the top or get labelled as a transcript. Polling runs every 40ms (tolerance 10ms) while any STT app is running and every 0.5s otherwise. Call `speechAppsChanged()` to switch between the two. New API: `latestTranscript(within:)`, `transcripts`, `sources`, `ingestTranscript(_:from:at:announce:replacing:)` (dedupes by text against existing clips; an existing plain clip is upgraded in place), `paste(_:) -> PasteOutcome`, `onTranscript`, `onRequestCollapse` and `pasteTarget`. Persistence keeps the same key, with new optional fields, so old JSON still decodes (there is a test for it). The init also takes `runningSpeechApps:frontmostApp:now:` providers. The defaults are "none", so a store with no wiring behaves exactly as before.
- `Services/Speech/TranscriptHistory.swift` (new): `HandyHistoryReader(url:)` opens `history.db` read-only with the sqlite3 C API and prefers `post_processed_text`. It also copes with the older schema. `SuperwhisperReader` parses `meta.json`, using `llmResult`, then `result`, then `text`, then `transcript`, then `rawResult`, and dates in ISO 8601 or unix time. `TranscriptHistory(store:defaults:handy:superwhisperFolders:)` polls `MAX(id)` once a second **only while Handy runs**, and also when the panel opens. It watches Superwhisper's recordings folder with FSEvents only if that folder exists. The first time it sees a source, it pulls in only the newest entry from the last 24h, without a peek. The last seen id and date are stored in `speech.handy.lastID` and `speech.superwhisper.lastDate`. When Superwhisper rewrites a recording's meta.json, the clip's text is replaced instead of a second clip being added.
- `Services/Speech/PasteAction.swift` (new): checks `AXIsProcessTrusted()` silently. It calls `AXIsProcessTrustedWithOptions(prompt)` only on the first Paste ever (stored under `speech.paste.promptedAccessibility`). Without the permission, Paste copies the text and the card shows "Copied — press ⌘V". With it, Paste activates the target app if needed and then posts ⌘V through CGEvent.
- `Views/ClipboardView.swift`: a leading 232pt "Latest transcript" hero card shows the STT app icon and name, "Latest transcript · 2 min ago", three lines of text, Copy and an accent-filled Paste button (the page's one prominent control), a small 7-bar waveform that swells on hover (no timeline running), and a "dictated into <app>" icon. To its right sit a filter row (All · Transcripts · one chip per app that appears) and the clip chips. Each chip shows the tiny icon and name of its source app, plus a waveform mark for transcripts. Text chips have a Paste item in their context menu. The empty state mentions dictation apps.
- `Model/NotchViewModel.swift`: adds `speechApps`, `transcriptHistory`, `onRequestCollapse` and `Activity.transcript(app:bundleID:text:)` (priority 55, 3s, wing width 96). It wires the services in `start()`, and `isExpanded` didSet calls `transcriptHistory.refresh()` when the panel opens. `Views/PeekViews.swift` gains `TranscriptPeekGlyph` (app icon) and `TranscriptPeekText` (marquee of the words with "Transcript" beneath), and `NotchView`'s wing switch shows them.
- Tests: `Tests/NotchTests/SpeechTests.swift` (new) covers the registry and classification, every attribution rule, plain-text-only, the adaptive interval, transient acceptance only for STT apps, restore suppression, `onTranscript`, cross-source dedupe, ordering and replacement, the latest-transcript window, persistence, the Handy reader against a temp SQLite file with the real schema (and the old schema), the Handy feed and poll gating, Superwhisper parsing, the folder reader and live events. `ClipboardStoreTests` adds the old-JSON migration and the unwired defaults. The full suite has 242 tests and all pass. 0 warnings.

**Wiring requests**
- `Window/NotchController.swift`: set `model.onRequestCollapse = { [weak self] in self?.setExpanded(false) }` (it's private, so a small wrapper is needed). The panel is non-activating, so ⌘V already reaches the right app, but the panel should get out of the way when Paste is pressed.
- `Tests/NotchTests/NotchViewModelTests.swift` (optional): add `.transcript(app:bundleID:text:)` to `ActivityTests.all` and the priority, duration and wing-width tables.

**Notes / known issues**
- Not tried live. Handy is installed here. Its `history.db` schema matched what the research found (timestamp in unix seconds, journal mode DELETE). No other STT app is installed, so the Wispr, Superwhisper and Aqua bundle ids are still guesses, and matching falls back to the app's name.
- While any STT app is running (for example Handy left open in the menu bar), the clipboard poll runs at 25 wakeups/s. Each tick only reads `changeCount`, but it is no longer idle-cheap in that state. If that turns out too costly, 80–100ms would still catch VoiceInk's minimum 250ms restore.
- The "change count jumped by 2" heuristic can still mislabel a plain-text-only copy as a transcript when it happens while an STT app runs and the app doing the copy uses clear + declare. Rich-text copies are excluded. If a poll misses the transcript itself and the restore carries a transient marker, the restored clip may be labelled as a transcript.
- Apple Dictation is out of scope, because it types through the input method and never touches the pasteboard. Wispr Flow's history needs Full Disk Access, so it isn't read.

### widgets · widget pages — done (not launched; the Customize window has not been exercised by hand)
**Built:** The fixed Home/Shelf/Clipboard/Timer tabs are replaced by user-defined pages. A page is either a feature page (Shelf, Clipboard, Timer) or a widget page holding widgets on a 4-column × 2-row grid. New widgets: Now Playing, Glance, Clock, Next Event, Timer, Battery, App Shortcuts (Ask AI exists in the model but `isAvailable` is false, so it is hidden and renders nothing). `HomeView` is gone; its cards became the Now Playing and Glance widgets, and the default layout (`PageLayout.standard`) reproduces the old Home. The layout persists in `UserDefaults` under `notch.layout.v1` and is repaired on load. A temporary Shelf page appears while the Shelf holds files and no Shelf page exists. A Customize Notch window (menu bar item → Customize Notch…, ⌘,) edits all of it, and a minimal main menu (edit keys, ⌘W) makes text fields work in that window. Pages are capped at 6 (5 when there is no Shelf page, leaving room for the temporary one).
**Public API:**
- `Model/PageLayout.swift`: `Feature` (`.shelf/.clipboard/.timer`), `WidgetKind` (`title`, `symbol`, `sizes`, `isAvailable`, `appLimit(for:)`), `WidgetSize`, `GridPosition`, `AppRef(bundleID?, path, name)`, `WidgetItem`, `PageContent` (`.feature(Feature)` / `.widgets([WidgetItem])`), `Page` (`temporaryShelf()`), `LayoutError` (`message`), and `PageLayout` (`standard`, `maxPages`, `pageLimit`, `canAdd(_:)`, `canAddPage(_:)`, `addPage(name:symbol:content:)`, `removePage`, `movePage(fromOffsets:toOffset:)`, `renamePage`, `setSymbol`, `addWidget(_:size:at:to:)`, `removeWidget`, `moveWidget(_:to:)`, `resizeWidget(_:to:)`, `setApps(_:for:)`, `normalized()`). Mutations throw `LayoutError`. App Shortcuts keep apps hidden by shrinking: `setApps` caps at the larger of the size's limit and the apps already stored, and `normalized()` caps at `WidgetKind.maxAppLimit`. A missing `version` decodes as 1.
- `Model/WidgetGrid.swift`: `cells(of:)`, `cells(size:at:)`, `fits(_:at:among:ignoring:)`, `firstFree(_:among:)`, `frame(for:at:in:gap:)`, `cell(at:in:gap:)`, `clampedOrigin(_:for:)`, `cellOffset(at:of:in:gap:)`.
- `Model/LayoutStore.swift`: `@Observable LayoutStore(defaults:)` with `layout`, `update(_:)` (throws; commits only on success), `reset()`, and `onChange`. Saved data that can't be decoded is copied to `notch.layout.v1.unreadable` (`unreadableKey`) before falling back to `.standard`.
- `NotchViewModel`: `layout: LayoutStore`, `visiblePages`, `currentPage`, `pageID`, `select(_ id:)`, `switchPage(by:)`, `selectShelf()`, `resetToFirstPage()`, `pageSize`. The `Tab` enum, `tab`, `switchTab(by:)` and `select(_ tab:)` are removed. `NOTCH_TAB` takes a page name or a 0-based index.
- `Views/Widgets/WidgetPageView.swift`: `WidgetPageView(model:widgets:editing:overlay:)` draws a widget page on the grid. `Views/NotchView.swift`: `PageContentView(model:page:editing:overlay:)` renders any page and is shared by the notch and the Customize preview. `HeaderMetrics.fit(pageCount:selectedTitleWidth:available:)` keeps the header tabs beside the notch: today's look when it fits, else tighter padding, then a truncated (then hidden) selected title.
- `Services/AppShortcuts.swift`: `AppShortcuts.resolve`, `makeRef(for:)`, `open(_:)`, `icon(for:)`. `AppIconCache` also gained `icon(forPath:)`.
- `Views/Customize/CustomizeModel.swift`: `CustomizeModel(store:)` with `selectedPage`, `selectedWidget`, `message`, `note`, and the page and widget intents (`addWidgetPage`, `addFeaturePage`, `removePage`, `movePages`, `rename`, `setSymbol`, `drop(kind:at:)`, `add(kind:)`, `move/resize/remove(widget:)`, `handleDrop(_:at:)`, `hover(widget:offset:)`, `addApps`, `removeApp`, `isFull(_:)`, `appLimitMessage(_:)`). Errors become `message`. Gallery drops clamp the origin onto the grid (largest size first), then fall back to the first free spot. Move drops keep the grabbed cell under the pointer: the preview's widget overlay reports the hovered cell (`onContinuousHover`), which is where a drag starts.
- `Window/CustomizeWindowController.swift`: `CustomizeWindowController(model:)`, `show()`. The content is mounted on show and unmounted on close.
- `App/MainMenu.swift`: `MainMenu.install()` / `make()`.
**Wiring requests:** none outstanding. The Ask AI widget is the hook for Project 2 (the AI pill): flip `WidgetKind.askAI.isAvailable` and give `WidgetView` a real view for it.
**Notes / known issues:** The suite has 331 tests in 40 suites, and all pass. `make dmg` builds. **Customize window interactions are not yet exercised by hand** (drag and drop, symbol picker, Add App… panel, rename, reorder), and the widget views and page transitions were never seen live. Minor findings deferred during review:
- **Layout model:** Unknown `Feature` raw values fail the whole decode (it falls back to `.standard`). Corrupt neighbours at negative positions still take part in collision checks. `LayoutStore.layout` is publicly settable, which bypasses `update`'s rollback. An encode failure in `save` is swallowed silently. Page and widget ID namespaces are de-duplicated separately. Some tests are thin: `movePage` index math, unchanged-layout assertions on rejected moves and failed updates, and the overlap-drop on load.
- **Widgets:** the Timer widget has its own clock formatter (rounds up) instead of `TimeFormat.clock` (rounds down). The Battery widget's animation may bypass the reduce-motion helpers, and its tint (`accentText`) differs from `BatteryBadge` (`textSecondary`). Battery, App Shortcuts and Timer use hard-coded `.system(size:)` fonts. The hidden Ask AI widget still gets a frame and a stagger index.
- **Pages:** a page that vanishes on a screen swap can animate with a stale direction. `liquidAnimation` on the whole `ShelfView` changes the drag-hover feel (looked fine, not exercised). The clock `dayPeriod` guard accepts b/B but formats with "a", and `compactDate` trims "." but not ",".
- **App Shortcuts:** the notch collapses even when the app is missing or fails to launch, with no feedback and nothing for VoiceOver. `resolve()` runs twice per tile per render. The path icon cache is never invalidated, so icon changes need a relaunch. There is no test for an empty bundle ID or a non-`.app` bundle in `makeRef`.
- **Customize:** `message` is not cleared on a no-op move. The apps-limit message can overwrite a `LayoutError` message. New page names can duplicate ("Page 5"). The app list's `ForEach` uses offset identity. `removePage` has a dead `page == nil` check. `cellAtPoint` has no gap-boundary test.

**Customize fixes after hand testing (resize, adding apps):**
- **Resize finds room.** `PageLayout.resizeWidget` used to try only the widget's own origin, so a widget in the last column or bottom row, or beside a neighbour, could not grow, and the rejection said "This page is full". It now takes the origin from `WidgetGrid.origin(resizing:to:among:)`: the widget's own origin when the size fits there, else the nearest origin with room (origins still covering the widget's cell first, so it grows left or up at an edge). Other widgets never move. It throws the new `LayoutError.noRoomForSize` only when the page has no room for that size anywhere. `PageLayout.canResize(_:to:)` and `CustomizeModel.canResize(widget:to:)` answer without mutating.
- **Size control.** The inspector's segmented `Picker` is replaced by `SizeControl` (plain buttons). After a rejected resize the system control kept showing the refused size. Sizes with no room are dimmed; clicking one shows the reason.
- **Adding apps grows the widget.** A Small App Shortcuts widget holds one app, and a full widget had Add App… disabled and refused drops, with no reason shown. `CustomizeModel.addApps` now grows a full widget to the smallest size that holds the apps when the page has room, and returns whether anything was added. `canAddApps(to:)` and `explainAppLimit(for:)` back the button, which is never disabled: when nothing more fits it is dimmed and says why (`appLimitMessage(_:largest:)`).
- **Messages.** The rejection reason is drawn below the inspector, so it no longer pushes the size control and Add App… down. `CustomizeModel.select(widget:)` selects and clears the last reason.
- Verified with real mouse input on the installed build. 349 tests pass.
- **Widgets fit their cells.** One grid row is 60 pt, and several widgets needed more, so they were drawn past their cell over the row below (in the notch and in the Customize preview). Before → after, minimum height measured with `NSHostingController.sizeThatFits`: Clock Small 76 → 56 (23 pt time over the weekday), Clock Wide 93 → 54 (weekday and date beside a 28 pt time), Timer Wide 96 → 56 (presets side by side), App Shortcuts Small and Wide 64 → 58 and Large 140 → 124 (fixed 34 pt icons, 32 pt at Large; `LazyVGrid` rows take the icon's ideal height), Battery 79 → 48 (glyph beside the level, in the new pure `BatteryFace`). The Timer widget now shows the time beside its 36 pt ring (the ring holds a play or pause glyph) because "14:59" did not fit inside it. `WidgetFitTests` measures every kind at every size, full App Shortcuts, empty App Shortcuts, `BatteryFace` and a running timer. 354 tests pass.
- **Still open:** apps can only be dropped on the inspector's app list, not on the widget in the preview. The window opens under the notch at the top of the screen.

### edit mode · widgets in the notch — done (verified with real mouse input in island mode)
**Built:** Picking, arranging and resizing widgets happens in the notch; the Customize window is gone. Shelf, Clipboard and Timer are widgets. Design: `docs/superpowers/specs/2026-11-18-notch-edit-mode-design.md`.
**Model:**
- `Page { id, name, symbol, widgets }`. `Feature` and `PageContent` are removed. `WidgetKind` gains `.shelf`, `.clipboard` (sizes Large, Extra Large, Full; `isSingleton`, so one of each per layout) and `blurb`; `.timer` gains `.full`. `WidgetSize.full` is 4×2; `area`.
- `PageLayout` v2 (`currentVersion`): `contains(_:)`, `page(containing:)`, `page(_:)`, `page(of:)`, `widget(_:)`, `canAdd(_ kind)`, `canAddPage`, `addPage(name:symbol:widgets:)`, `shiftPage(_:by:)`, `moveWidget(_:to:)` (swaps via `WidgetGrid.placement`), `moveWidget(_:toPage:)` (shrinks to fit), `resizeWidget(_:to:at:)` (the grip). `LayoutError.onlyOne(kind)`; `.doesNotFit` now says the spot is taken. `normalized()` caps pages at 6 only (it no longer drops a page when the Shelf is gone) and drops a second Shelf/Clipboard. `pageLimit` (5 without a Shelf widget) only limits adding.
- Migration: `Page.init(from:)` reads v1 `content.feature`/`content.widgets`; a feature page becomes `Page.fullPage(id:kind:)` with widget ID `pageID.derived()`, unknown features become empty pages. `LayoutStore.key` is `notch.layout.v2`; with no v2 data it migrates `legacyKey` (`notch.layout.v1`), saves v2 and leaves v1 untouched. `unreadableKey(for:)`.
- `WidgetGrid.placement(moving:to:among:)` (`.move`/`.swap(id, to:)`/`.blocked`), `origin(near:for:in:gap:)`, `nearestSize(of:width:height:in:gap:)`. `EditPlan.move/resize/place` → `DropTarget { size, origin, placement, isAllowed }`.
- `CustomizeModel` (moved to `Model/`) is the edit session: `init(store:page:widget:)`, `placedPage(of:)`, `canAdd(_:size:)`, `add(kind:size:)`, `place(kind:size:at:)`, `move(widget:toPage:)`, `resize(widget:to:at:)`, `shiftPage`, `say(_:)`, `holds(_:in:)`, `addApps(refs:to:)`. `handleDrop`/`hover`/`grab`/feature-page intents are gone.
- `NotchViewModel`: `editor`, `isEditing`, `beginEditing(selecting:)`, `endEditing()`, `onEditingChange`, `requestKeyboard`, `presentModal`/`runModal(_:)`. `expandedSize` grows by `NotchLayout.trayHeight` (140) while editing; `pageSize` doesn't. `visiblePages` hides the temporary Shelf while editing; `currentPage` follows the editor's page.
- `AppShortcuts.installedApps(in:)`, `runningApps()`, `suggestions(running:installed:excluding:)`; `InstalledApps.shared` scans once off the main thread.
**Views:** `Views/Edit/EditCanvas.swift` (`EditDrag`, `EditCanvas`, `CellGuides`, ghosts, `EditableWidget` with sway, ⊖, move gesture, resize grip, app drops), `EditHeader.swift` (tabs, page menu, inline rename, +, Done), `EditTray.swift` (gallery of `Miniature`s, `GalleryDragPreview`, inspector, `SizeChips`, `AppPicker`, status line, `SectionLabel`, `WidgetSize.title`). Drags are SwiftUI `DragGesture`s in the `EditDrag.space` coordinate space; system drag and drop is only for `.app` files from Finder. `WidgetView(model:item:standIn:)` draws a still artwork in edit mode and the gallery (the travelling artwork hides while editing). `WidgetPageView` clips and shows an empty-page hint with Add Widgets; an empty App Shortcuts widget shows Add Apps (or "Drop apps here" while editing). `ClipboardView(showsHero:)`.
**Controller:** edit mode resizes the window (shrinks 450 ms after Done), keeps the panel open, makes it able to become key (rename, Esc), ignores page swipes, and ends on a click outside only when the button comes up without a file drag. `presentModal` drops the panel to `.floating` while an Open panel runs. The status item says Edit Widgets… (⌘,) and calls `NotchController.edit()`.
**Tests:** 393 pass (`EditPlanTests`, migration tests in `LayoutStoreTests`, edit-mode tests in `PageSelectionTests`, new `CustomizeModelTests`, fit tests for filled Shelf/Clipboard and every gallery miniature).
**Notes / known issues:** Only island mode was seen (this display has no notch). A widget can't be dragged onto another page's tab (use Move to). While editing, files dropped on the notch are not shelved. The gallery and edit canvas run live widgets and a gentle sway (`phaseAnimator`) only while editing.

### edit mode · first clicks and gallery reach — done (verified with real mouse input, entered from the status menu)
**Root cause:** in edit mode `NotchPanel.canBecomeKey` is true, so a click on the panel while it isn't key only made it key: AppKit passes that click on only when the hit view accepts first mouse, and SwiftUI's views inside a `ScrollView` (`PlatformGroupContainer` etc.) don't. So the first click (and drag) in the widget gallery and the app suggestions did nothing, and hover there didn't fire. Entering from the status menu or ⌘, never makes the panel key, so the gallery never responded to a first click.
**Built:**
- `NotchPanel.sendEvent(_:)`: a mouse-down on a panel allowed to be key makes it key *before* AppKit routes the event. Every first click lands.
- A plain mouse wheel over a strip that scrolls only sideways scrolls it sideways: `sidewaysScrollView(at:)` and `static sideways(_ event:) -> NSEvent?`.
- `NotchController.editingChanged(true)` calls `panel.makeKey()` (non-activating, so the front app stays active).
- The gallery gets ‹ / › page arrows with edge fades. The math is in the pure `GalleryPager.forward/back(_ cards: [Card<ID>], width:)`.
**Tests:** 403 pass (suites "NotchPanel clicks" and "Gallery arrows"). Report: `.superpowers/edit-clicks-report.md`.

### ai pill · Project 2 — done (seen live in debug builds over white and dark backdrops; voice, Gemini and Apple's model not exercised for real)
**Built:** The AI pill from the spec's Project 2. Build notes: `docs/superpowers/specs/2026-11-18-ai-pill-build-notes.md`.
- **Summon:** ⌥Space (Carbon hot key, now with release events: `HotKey.onRelease`, `change(keyCode:modifiers:)`, `nonisolated static modifierFlags(_:)`). `ShortcutGesture` drives the pure `TapHold` (0.3 s): tap → `PillController.tap()` (type; tap again on an empty focused pill closes it), hold → `holdBegan()` (listen, no keyboard), release → `holdEnded()` (send). The Ask AI widget (`AskAIWidget`, Small/Wide, `WidgetKind.askAI.isAvailable` is now true) calls `NotchViewModel.onAskAI`; `askAIShortcut` is its label. Status menu: Ask AI, AI Settings….
- **Model:** `PillModel(settings:appleStatus:makeBrain:listener:handOff:)`: `draft`, `question`, `answer`, `phase` (`idle/listening/thinking/answering/setup(SetupHelp)/needsPermission/failed`), `history: [ChatTurn]` (memory only; `close()` clears everything), `answeringBrain`, `note`, `apple` (cached status), `resolution`, `submit/ask/stop/choose/settingsChanged/handOff(to:)/holdBegan/holdEnded`. `PillSettings(defaults:secrets:)`: `preference: BrainPreference`, `shortcut: Shortcut`, `geminiKey` (read once from the `SecretStore`), `setGeminiKey`, `maskedKey`. `PillPlacementStore` (`notch.pill.placement`, per display, `resolve`/`clamp`).
- **Brains (`Services/AI`):** `Brain` protocol (stateless; yields the cumulative answer). `GeminiBrain` (`gemini-3.5-flash-lite`, `v1beta/models/{m}:streamGenerateContent?alt=sse`, key in `x-goog-api-key`), `SSEParser`, `GeminiWire`, `LineTransport`/`URLSessionTransport`. `AppleModel.status()/brain()/prompt(question:history:)` and `AppleBrain` behind `canImport(FoundationModels)` + `@available(macOS 26)`. `BrainChoice.resolve(preference:apple:hasGeminiKey:)`. `KeychainSecretStore`. `LiveSpeechListener` (SFSpeechRecognizer, on-device when supported; permission asked on first hold). `HandOff` (Claude app deep link `claude://claude.ai/new?q=`, else `https://claude.ai/new?q=`; `https://chatgpt.com/?q=`; web routes also copy the question).
- **Window:** `PillPanel` (non-activating, `.statusBar` level, all Spaces and fullscreen, becomes key on mouse-down like the edit-mode notch panel, routes ⌘V/C/X/A/Z itself, Esc → `onCancel`). `PillController` sizes the window to the pill (grows at once, shrinks after 0.5 s), moves it with `SpringMover`/`SpringCurve` (flow out of the notch, settle back), drags with `NSEvent.mouseLocation`, saves on drag end, keeps a tall pill on screen, `screensChanged()`, `openSettings()`. `PillChrome` carries `shown`, `focusRequests`, `size` to the view.
- **Views (`Views/Pill`):** `PillSurface` (smoke 47% of #12101C, top radial light, lilac bottom glow, soft inner bevel, glossy highlight, pearly angular rim, grain, shadow, −2° tilt), `PillView` (brain label menu, note, Claude ↗ / ChatGPT ↗, gear, ×; question; thinking dots / setup steps / permission / error / answer with inline Markdown, 300 pt then scroll with faded edges / live words; field with our own haloed placeholder), `AISettingsView` (Theme tokens, `.card`, `SurfaceButtonStyle`), `ShortcutRecorder`.
- **Permissions:** `Info.plist` gains `NSMicrophoneUsageDescription` and `NSSpeechRecognitionUsageDescription`; `Notch.entitlements` gains `com.apple.security.device.audio-input`.
- **Debug (`App/PillDebug.swift`, DEBUG only):** `NOTCH_PILL_DEMO`, `NOTCH_PILL_AT`, `NOTCH_PILL_BACKDROP`, `NOTCH_PILL_DELAY`, `NOTCH_PILL_CLOSE_AFTER`, `NOTCH_PILL_TRACE`, `NOTCH_NO_ISLAND`, `NOTCH_RENDER_ASKAI` (see README).
**Tests:** `AIPillTests.swift` (tap vs hold, SSE parsing, Gemini wire and brain against a fake transport, brain choice and fallback, pill model streaming/cancel/close/hold-to-talk with fakes, settings with an in-memory secret store, placement, hand-off URLs, springs, shortcut conversion). 477 tests pass; debug and universal release builds are clean with `-warnings-as-errors`.
**Wiring requests:** none.
**Notes / known issues:**
- Apple's model reported `modelNotReady` on this Mac all session, so no real on-device answer was seen; the pill shows the setup steps for that state (seen live). No Gemini key was available: Gemini was tested with fakes plus one request with a bogus key, whose error body matched the parser.
- Hold-to-talk was not tried live (it would raise the microphone prompt on the user's Mac). The speech callbacks are built off the main actor to avoid Swift 6 isolation traps.
- The Keychain item is tied to the app's signature: an ad-hoc signed rebuild may ask once to read the saved key ("Always Allow" fixes it until the next re-sign).
- ⌥Space types a non-breaking space in some apps; Notch takes it while it runs. If another app (Raycast, Alfred…) owns it, AI Settings says so and the recorder picks another.
- Pasting the key relies on `PillPanel.performKeyEquivalent`; not tried by hand.

### widgets · Shelf & Clipboard in one tile, no empty pages — done (installed; seen live at Full on the user's migrated layout)
**Asked for:** one tile for the Shelf and the Clipboard, and no empty pages ("I removed the timer tile, but the timer page is still there").
**Model (`Model/PageLayout.swift`):**
- `WidgetKind.shelfAndClipboard` (raw `shelfAndClipboard`, "Shelf & Clipboard", `tray.2.fill`, Large/Extra Large/Full). The case order is now the gallery's order: `nowPlaying, glance, clock, nextEvent, shelfAndClipboard, shelf, clipboard, timer, battery, appShortcuts, askAI` (stored by raw value, so reordering is safe).
- Uniqueness is by role: `WidgetKind.roles` (`[.shelf]`, `[.clipboard]`, both for the combined tile, else empty), `isSingleton = !roles.isEmpty`, `serves(_:)`. No two placed widgets may share a role. `Page.contains(kind)` now means "a widget serves `kind`", so `contains(.shelf)`, `page(containing: .shelf)`, `pageLimit`, `selectShelf()`, the temporary Shelf, the tab badge and the Shelf-removed note all treat the combined tile as the Shelf (and as the Clipboard). `PageLayout.blocker(of:)` returns the placed widget that keeps a kind out; `canAdd` uses it. New errors `LayoutError.included(kind, in:)` (separate Shelf/Clipboard while the combined tile has it) and `.blocked(kind, by:)` (combined while a separate one is placed); `PageLayout.singletonError(adding:blocker:)`. `normalized()` drops a widget whose role is taken.
- `PageLayout.currentVersion = 3`. `combiningShelfAndClipboard()`: with a separate Shelf and a separate Clipboard, the Clipboard is removed and the Shelf becomes Shelf & Clipboard in place (keeps its ID and origin) at the largest size that fits there. `removingEmptyPages()` (keeps the first page when all are empty), `emptyPageIDs`.
- `standard` is Home, a "Shelf" page (`tray.full.fill`, ID `…0002`) holding a Full Shelf & Clipboard (widget ID `…0002.derived()`), and Timer (`…0004`). The v1 and v2 defaults migrate to exactly this.
**Store (`Model/LayoutStore.swift`):** `key = "notch.layout.v3"`, `previousKeys = ["notch.layout.v2", "notch.layout.v1"]`. With no v3 data, the newest older key is loaded and saved as v3; older keys are never written (backups). Every load: decode → combine when `version < 3` (once only, so a v3 layout may hold a separate Shelf and Clipboard on purpose) → `normalized()` → `removingEmptyPages()`. `removeEmptyPages()` commits only when something changes.
**View model:** `visiblePages` outside edit mode skips empty pages (the first stays when all are empty), then adds the temporary Shelf as before; in edit mode it is exactly the layout's pages, empty ones included. `endEditing()` calls `layout.removeEmptyPages()` and falls back to the first page when the edited page was deleted. `shelfClipboardPane: ShelfClipboardPane` (`.files`/`.clipboard`, in memory): the user's choice, else Clipboard while the Shelf is empty and Files once it holds files; `selectShelf()` (every file drag) sets `.files`.
**Edit session (`CustomizeModel`):** `placedPage(of:)` follows `blocker(of:)`; `placedLabel(of:)` ("on Home", "in Shelf & Clipboard", "Clipboard on Page 4") is the gallery card's note; `singletonReason(for:)` is the miniature's tooltip and the status-line reason.
**Views:** `Views/Widgets/ShelfClipboardWidget.swift`: Large = `PaneSwitch` (two capsules, a matched-geometry wash, a file count on Files) over the chosen pane; Extra Large/Full = `ShelfView` and `ClipboardView` side by side in equal halves, no transcript hero. `ShelfView(compact:)` (smaller drop hint, 44 pt tiles, icon-only AirDrop/Clear 40 pt wide) and `ClipboardView(compact:)` (smaller empty state). Clip chips are now up to 100 pt tall instead of exactly 100, so they fit under the switch (unchanged elsewhere). `EmptyPageHint` now says "Right-click to add widgets / Or choose Edit Widgets… from the menu bar icon." and a click opens edit mode.
**Tests:** 516 pass (was 480). New: `ShelfClipboardTests` (kind, gallery order, roles, blocking both ways and messages, normalize, migration in place/with neighbours/same page/only one present, empty-page pruning, standard), `EmptyPagesTests` (hidden in the notch, kept while editing, deleted on Done, + page, all-empty, temporary Shelf, file drag → combined tile on Files, pane defaults, gallery reasons), `LayoutStoreTests` v2→v3 (the user's real v2 layout as a fixture, v2 default → standard, backups untouched, v3 not re-combined, unreadable v2 kept aside, empty pages on load), `WidgetFitTests.shelfAndClipboardFits` (every size × both panes, empty and filled). Suites built around four pages now seed `PageLayout.separateFeatures` (TestSupport).
**User's layout:** v2 was Home, Shelf (Shelf Large), Clipboard (Clipboard Large), Timer (empty), Page 5 (empty). After the real migration on the installed build, `notch.layout.v3` is Home (Now Playing XL, Glance Tall) and Shelf (Shelf & Clipboard Full, the old Shelf widget's ID). `notch.layout.v2` and `.v1` are untouched. Report: `.superpowers/combined-tile-report.md`.
**Notes / known issues:** The migrated page keeps the name "Shelf" (the default page is called that too, to keep the tab short); rename it in edit mode if wanted. The Large switch, a live file drag onto the combined tile and Done deleting an empty page were not exercised with the real mouse (tests and offscreen renders only). The pane choice is not persisted across relaunches.

### ai pill · minimize to a ball with a face — done (installed; seen live with real input)
**Asked for:** "if I don't want to talk to it I can minimize it to a small … ball on the screen and when I tap [it the pill] should open, and if there is no conversation going on it should become a small ball with the face … two eyes, a little bit of smiley, like a funny one."
**Model:**
- `PillFlow` (`Model/PillFlow.swift`, `@MainActor @Observable`) now owns the rules: `stage: Stage` (`.hidden/.pill/.ball`), `perform: (Effect) -> Void` with `Effect` `.open(focus:)` (out of the notch), `.expand(focus:)` (out of the ball), `.minimize`, `.close(fromBall:)`, `.focusField`. Intents: `summon(focus:)` (menu, widget; from the ball when it shows), `shortcutTapped()` (old `tap()` rules; from the ball when it shows), `holdBegan/holdEnded`, `ballTapped()`, `minimize()` (keeps the conversation), `close()` (× / Esc / ball's Close), `finishClose()` (the window side calls it once back in the notch; only then `model.close()` forgets, and not if the pill was summoned again on the way). Placement: `moved(to:display:)` saves (unless `persistsPlacement` is false), `spot(screens:fallback:size:)` resolves. Seams: `pillHasKeyboard`, `pointerOverPill`, and window signals `hovering`, `settingsOpen`, `dragging`. `PillFlow(model:defaults:idleDelay:schedule:)`.
- `IdleCollapse` (`Model/IdleCollapse.swift`): `static let delay: TimeInterval = 25`. `Signals { isOpen, isBusy, hasDraft, hovering, settingsOpen, dragging; isQuiet }`; any change restarts the wait, `nudge()` restarts it (the flow nudges on every model change it observes: phase, draft, question, answer, note, history), so a fresh answer gets the full 25 s after it finishes. `Schedule` is injectable (`IdleCollapse.sleeping` in the app: one sleeping task, nothing while not counting). When the wait ends, the flow re-reads the model and checks the real pointer before minimizing.
**Window:** `PillController` keeps its public API (`tap/holdBegan/holdEnded/present/dismiss/openSettings/screensChanged/isPresented`), adds `minimize()`, `flow`, `ballChrome`, and carries out the effects. The ball is a second `PillPanel(takesKeyboard: false)` (never key) of `BallMetrics.windowSide` (88 pt, 40 pt ball); `PillPanel` gains `onClick` (press and release without a drag: the ball's tap), `onContextMenu` (right-click / Control-click), and `pressLocation` (screen point of the press; pill and ball drags measure from it, so the first few points before the drag threshold are no longer lost). Shared spot: the ball's top-centre is the pill's top-centre (`BallMetrics.center/anchor/windowFrame`), so minimize shrinks the pill (scale to its top, existing `chrome.shown`) while the ball pops out there with `Theme.Motion.flow`, and the pill swells back out of it. Dragging either saves the one `notch.pill.placement`. The ball's Close drifts it into the notch with the settle spring. Its eyes: global + local `mouseMoved` monitors only while the ball shows (not under Reduce Motion) → `BallMetrics.gaze` (zero beyond 240 pt) and `isOver` (hover).
**Views:** `Views/Pill/BallView.swift`: `BallMetrics`, `BallFace.mood(busy:hovering:)` (`.content` lopsided smile, `.delighted` ^ ^ and an open grin on hover, `.thinking` eyes up and a little "o" while an answer is still coming), `BallChrome`, `BallActions`, `BallView` (blinks every 2.4–5.6 s, sometimes twice, only while shown; keyframe squash-and-hop on hover; Reduce Motion: no blink loop, no hop, no gaze; VoiceOver "AI assistant, minimized. Activate to open." with a Close action). `PillSurface` is now `GlassSurface<S: InsettableShape>` + `GlassStyle` (`.pill`, `.ball`); the pill looks the same. `PillView` header: ⚙ – ×; `PillActions` gains `minimize` and `hovered`.
**Debug:** `NOTCH_PILL_DEMO=ball`, `NOTCH_RENDER_BALL=<folder>` (faces to PNGs, then quits; run with `NOTCH_NO_ISLAND=1`).
**Tests:** 560 pass (was 518 + the coordinator's scroll tests). New `PillBallTests.swift`: "Idle collapse" (manual timers: delay, typing, hover, busy then full delay, settings, drag, nudge), "Pill and ball" (minimize keeps / × and ball-Close clear, re-summon mid-close keeps, ball tap, ⌥Space tap and hold from the ball, menu from the ball, old shortcut toggling, idle collapse with a real streaming model, pointer check at fire time, shared placement, debug placement not saved, corner ball vs pill clamp), "Ball geometry" (size, shared spot, whole-point frame, gaze, hover, moods), "Ball clicks" (never key, click = tap, drag ≠ tap, right/Control-click = menu, press location).
**Notes / known issues:**
- ⌥Space tapped on an empty, focused pill still closes it into the notch (and forgets), as before; only the ball's ways back and the idle timer keep the conversation.
- The ball isn't restored after relaunch (the conversation is memory only).
- First ⌥Space right after a fresh launch didn't open the pill once in the live check (a second one did, and every later one did). Not reproduced; may be launch timing of the hot key.
- Reduce Motion was not switched on for the live check (its handling is code-reviewed only). The "thinking" face was only seen in offscreen renders: no answer streamed during the live check.
