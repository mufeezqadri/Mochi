# AI pill: build notes

Date: 2026-11-18 · Branch `ai-pill` · Requirements: "Project 2: The AI pill" in
`2026-11-18-widgets-and-ai-pill-design.md`. This note records how it is built
and the calls left to the builder.

## Shape of the code

| Layer | Files | What |
|---|---|---|
| Services/AI | `Brain.swift` | `BrainKind`, `ChatTurn`, `BrainStatus`, the `Brain` protocol (stateless: history in, cumulative answer text out as an `AsyncThrowingStream<String, Error>`), `BrainError`. |
| | `BrainChoice.swift` | Pure selection: preference (`automatic` / `apple` / `gemini`) + Apple status + "has a Gemini key" → `use(kind, note)` or `setup(help)`. |
| | `GeminiBrain.swift` | REST `streamGenerateContent?alt=sse`, `SSEParser`, `GeminiStream` (chunk → text / error / block), `LineTransport` protocol (URLSession in the app, a fake in tests). |
| | `AppleBrain.swift` | FoundationModels behind `#if canImport(FoundationModels)` and `@available(macOS 26, *)`; maps `availability` to `BrainStatus`. |
| | `SecretStore.swift` | `SecretStore` protocol, `KeychainSecretStore` (generic password, this app's service), `MemorySecretStore` for tests. |
| | `SpeechListener.swift` | `SpeechListener` protocol and the live on-device `SFSpeechRecognizer` + `AVAudioEngine` listener; permission asked on first hold. |
| | `HandOff.swift` | Open in Claude / ChatGPT URL building and routing. |
| Model | `PillModel.swift` | The pill's state: draft, question, answer, phase, in-memory history; submit / stream / cancel / close (close clears context). |
| | `PillSettings.swift` | Brain preference and shortcut in `UserDefaults`; the Gemini key goes through `SecretStore` only. |
| | `TapHold.swift` | Pure tap-vs-hold state machine for the shortcut. |
| | `PillPlacement.swift` | Remembered position (per display, clamped to the visible frame), pure and testable. |
| Window | `PillController.swift`, `PillPanel.swift`, `AISettingsPanel.swift` | Panels, emerge/return spring, drag, sizing, focus. `HotKey` gains release events and a configurable key. |
| Views/Pill | `PillView.swift`, `PillSurface.swift`, `AISettingsView.swift`, `ShortcutRecorder.swift` | The look and the settings. |
| Views/Widgets | `AskAIWidget.swift` | The Ask AI widget (Small, Wide). |

## Calls made here

- **Gemini model:** `gemini-3.5-flash-lite`. Google's model page (Nov 2026)
  lists it as Stable, free on the Standard tier, and recommends it (with Gemini
  4 Hydrogen) for new projects; it is the fast, cheap Flash-Lite line, which
  suits short questions. 2.5 Flash is deprecated (routes to 3.5 Flash-Lite on
  1 Dec 2026). The model ID is one constant (`GeminiBrain.model`).
- **Gemini API:** `POST v1beta/models/{model}:streamGenerateContent?alt=sse`
  with the key in the `x-goog-api-key` header (never in the URL, so it can't
  end up in logs). Google now recommends the newer Interactions API for new
  projects but states `generateContent` "remains fully supported"; its
  stateless multi-turn format is documented exactly, while the Interactions
  API's stateless history format is not, and we can't test against the live
  service without a key. Each SSE `data:` line is one `GenerateContentResponse`;
  text is `candidates[0].content.parts[].text` (parts with `thought: true` are
  skipped); `promptFeedback.blockReason` and `finishReason` SAFETY become a
  plain message; HTTP errors read `error.message` / `error.status`.
- **Apple's model:** a fresh `LanguageModelSession` per question with short
  instructions; earlier turns of this pill session are included in the prompt
  (trimmed to fit the small on-device context). Streaming snapshots are
  cumulative strings already. `modelNotReady` reads "Apple Intelligence is
  still getting ready on this Mac"; `appleIntelligenceNotEnabled` points to
  System Settings; `deviceNotEligible` (or macOS < 26) hides the choice.
- **Brain choice:** default `automatic`: Apple when ready, else Gemini when a
  key is saved, else the setup steps. Picking a brain explicitly in the pill's
  label menu or in settings is respected: an explicit Apple that isn't ready
  says so (and offers Gemini if a key exists) instead of silently sending the
  question to Google.
- **Tap vs hold:** a press longer than 0.3 s is a hold. Carbon's hot key API
  reports both press and release with no extra permission. Repeated presses
  while held are ignored. Tap opens the pill with the cursor in the field
  (tap again while it's empty and focused closes it); hold listens and
  release sends.
- **Focus:** the pill is a non-activating panel, so Notch never becomes the
  active app and the frontmost app keeps its menu bar. It takes key status
  only when you tap the shortcut (to type) or click into it. Hold-to-talk
  shows it without taking the keyboard. Nothing summons it except the
  shortcut, the Ask AI widget and the status menu.
- **Window:** the panel is sized to the pill plus a margin for the shadow and
  tilt, anchored at its top edge, so it grows downward as the answer streams
  in (up to 340 pt of answer, then the answer scrolls). The window frame
  moves with a small spring stepper (`Theme.Motion.flow` values for out,
  `settle` for back), while the content swells or condenses with the
  matching SwiftUI springs. Dragging anywhere on the pill (outside the field
  and buttons) moves it; the position is saved per display when the drag ends.
- **Settings:** a small dark panel built from `Theme` tokens and `.card`, opened
  from the gear in the pill or "AI Settings…" in the status menu. It holds the
  brain choice, Apple's status, the Gemini key field (with the "questions go to
  Google" note and a link to get a free key) and the shortcut recorder.
- **Open in Claude / ChatGPT:** Claude: `claude://claude.ai/new?q=` when the
  Claude app is installed (documented by Anthropic, prefills without
  sending), otherwise `https://claude.ai/new?q=`. ChatGPT:
  `https://chatgpt.com/?q=`. Both web routes also put the question on the
  clipboard, since URL prefill on the web isn't documented by either company;
  the pill says "Also copied".
- **Privacy:** the conversation lives in memory only and is cleared when the
  pill closes. The key is read from the Keychain only when needed, never
  logged or put in a URL, and kept in memory for the session.

## Debug flags (DEBUG builds only)

- `NOTCH_PILL_DEMO=1` summons the pill with a sample question and answer
  (no brain is called). `NOTCH_PILL_DEMO=setup` shows the setup steps,
  `NOTCH_PILL_DEMO=ask:<question>` asks the resolved brain for real.
- `NOTCH_PILL_AT=x,y` places the pill's top-centre at a screen point
  (not saved). `NOTCH_PILL_BACKDROP=white|dark` puts a plain window behind it
  for readability screenshots.
- `NOTCH_NO_ISLAND=1` runs without the notch island, status item and hot keys,
  so a debug pill never interferes with another running Notch.

## Tests

Hermetic Swift Testing, no network, no Keychain: tap vs hold timing, SSE
parsing (split lines, missing blank lines, thoughts, blocks, errors),
`GeminiBrain` against a fake transport (request shape, history, key header,
HTTP errors), brain selection and fallback, `PillModel` streaming,
cancellation and context reset on close, placement persistence and clamping,
settings persistence (key only in the secret store), hand-off URLs, the
spring stepper and the Ask AI widget fitting its cells.
