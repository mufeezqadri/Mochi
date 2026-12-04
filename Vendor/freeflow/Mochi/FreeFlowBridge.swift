import ApplicationServices
import AVFoundation
import Combine
import Foundation

// Mochi-owned. The only public surface of the vendored FreeFlow engine.
//
// FreeFlow's own types are internal to this module (and written for Swift 5),
// so Mochi never touches `AppState` directly. Everything here is `@MainActor`
// and sends only `Sendable` values across, which is what Mochi's Swift 6 code
// needs. `onChange` is called after anything Mochi shows might have changed,
// with the new `snapshot`; Mochi copies it into its own model.

/// What FreeFlow is doing.
public enum FreeFlowPhase: String, Sendable, Equatable {
    case idle
    /// The microphone is starting (no audio yet).
    case initializing
    /// Listening: words are being recorded.
    case listening
    /// The recording is being transcribed, cleaned up and typed.
    case transcribing
    /// It didn't work; `message` says why, when FreeFlow knows.
    case failed
}

/// A dictation shortcut as Mochi offers it. FreeFlow also allows arbitrary
/// custom key combinations; those arrive as `.custom` and keep their binding.
public enum FreeFlowShortcut: Sendable, Equatable, Identifiable {
    case fn
    case rightOption
    case f5
    case commandFn
    case custom(String)
    case off

    public var id: String {
        switch self {
        case .fn: "fn"
        case .rightOption: "rightOption"
        case .f5: "f5"
        case .commandFn: "commandFn"
        case .custom(let name): "custom:\(name)"
        case .off: "off"
        }
    }

    /// The choices Mochi's settings list, in order.
    public static let choices: [FreeFlowShortcut] = [.fn, .rightOption, .f5, .commandFn, .off]

    public var title: String {
        switch self {
        case .fn: "Fn"
        case .rightOption: "Right Option"
        case .f5: "F5"
        case .commandFn: "⌘ Fn"
        case .custom(let name): name
        case .off: "Off"
        }
    }

    /// How FreeFlow names it in a sentence ("Hold Fn to dictate").
    public var display: String {
        switch self {
        case .commandFn: "Command-Fn"
        case .custom(let name): name
        case .off: "nothing"
        case .fn, .rightOption, .f5: title
        }
    }

    var isEnabled: Bool { self != .off }
}

/// Everything Mochi shows about FreeFlow, read after each change.
public struct FreeFlowSnapshot: Sendable, Equatable {
    public var phase: FreeFlowPhase = .idle
    /// How loud the microphone is while listening (0…1).
    public var level: Float = 0
    /// When the first audio arrived, for the elapsed time.
    public var startedAt: ContinuousClock.Instant?
    /// Tap to toggle: dictation goes on until it's stopped (a click on the notch).
    public var isToggle = false
    /// Edit Mode: the words are an instruction for the selected text.
    public var isCommandMode = false
    /// Why it failed, when FreeFlow knows.
    public var message: String?
    /// The setup was completed (an API key was saved), so the shortcuts are on.
    public var isSetUp = false
    /// A key is saved.
    public var hasAPIKey = false
    /// Accessibility is granted: FreeFlow needs it to type and for the Fn key.
    public var hasAccessibility = false
    /// The microphone may be used.
    public var hasMicrophone = false
    /// The global shortcuts couldn't start (keyboard access is missing).
    public var shortcutProblem: String?
    /// "Hold Fn to dictate", for hints.
    public var shortcutStatus = ""
    public var holdShortcut = "Fn"
    public var toggleShortcut = "⌘ Fn"
}

/// The basics of FreeFlow's settings, as Mochi edits them. Its other options
/// (models for cleanup and context, prompts, Edit Mode, voice macros) keep
/// FreeFlow's defaults.
public struct FreeFlowSettings: Sendable, Equatable {
    /// False until a key is saved. The key itself never leaves FreeFlow.
    public var hasAPIKey = false
    /// An OpenAI-compatible base URL; empty is FreeFlow's default (Groq).
    public var baseURL = ""
    public var transcriptionModel = ""
    /// A language code from `FreeFlowSettings.languages`, or "" to detect.
    public var language = ""
    public var hold: FreeFlowShortcut = .fn
    public var toggle: FreeFlowShortcut = .commandFn
    /// Names and terms to keep, one per line or separated by commas.
    public var vocabulary = ""

    /// FreeFlow's default provider URL.
    public static let defaultBaseURL = "https://api.groq.com/openai/v1"
    /// FreeFlow's default transcription model.
    public static let defaultModel = "whisper-large-v3"

    /// Spoken languages FreeFlow can be told to expect.
    public static let languages: [(code: String, name: String)] = [
        ("", "Detect automatically"),
        ("en", "English"), ("es", "Spanish"), ("fr", "French"), ("de", "German"),
        ("it", "Italian"), ("pt", "Portuguese"), ("nl", "Dutch"), ("ru", "Russian"),
        ("ja", "Japanese"), ("ko", "Korean"), ("zh", "Chinese"), ("ar", "Arabic"),
        ("hi", "Hindi"), ("tr", "Turkish"), ("pl", "Polish"), ("uk", "Ukrainian"),
        ("sv", "Swedish"), ("no", "Norwegian"), ("da", "Danish"), ("fi", "Finnish"),
        ("cs", "Czech"), ("el", "Greek"), ("he", "Hebrew"), ("vi", "Vietnamese"),
        ("th", "Thai"), ("id", "Indonesian"), ("ro", "Romanian"), ("hu", "Hungarian"),
        ("ca", "Catalan"),
    ]
}

/// Owns FreeFlow's engine inside Mochi: starts and stops its global
/// shortcuts, starts and stops dictation, and reports what it's doing.
@MainActor
public final class FreeFlowBridge {
    let state: AppState
    private var isMonitoring = false
    private var cancellables: Set<AnyCancellable> = []
    public private(set) var snapshot = FreeFlowSnapshot()

    /// Called on the main actor after anything in `snapshot` changed.
    public var onChange: (@MainActor (FreeFlowSnapshot) -> Void)?

    /// Creates the engine. Reads FreeFlow's saved settings; asks for nothing
    /// and starts nothing until `start()`.
    public init() {
        state = AppState()
        observe(state.objectWillChange)
        observe(state.overlayManager.mochiState.objectWillChange)
        refresh()
    }

    private func observe(_ publisher: ObservableObjectPublisher) {
        publisher
            .sink { [weak self] _ in
                // Read after the change has landed.
                DispatchQueue.main.async { self?.refresh() }
            }
            .store(in: &cancellables)
    }

    // MARK: Lifecycle

    /// Starts the shortcuts if FreeFlow was set up, and watches for access
    /// being granted. Safe to call again (after the display or permissions
    /// changed).
    public func start() {
        NetworkMonitor.shared.start()
        state.refreshLaunchAtLoginStatus()
        guard state.hasCompletedSetup else { return }
        state.startHotkeyMonitoring()
        state.startAccessibilityPolling()
        isMonitoring = true
        refresh()
    }

    /// Forgets the shortcuts (they come back with `start()`).
    public func stop() {
        state.stopHotkeyMonitoring()
        state.stopAccessibilityPolling()
        isMonitoring = false
    }

    /// Tries the shortcuts again: after Accessibility or keyboard access was
    /// granted, or a shortcut was changed while they were off.
    public func retryShortcuts() {
        guard isMonitoring || state.hasCompletedSetup else { return }
        state.startHotkeyMonitoring()
        state.startAccessibilityPolling()
        isMonitoring = true
        refresh()
    }

    // MARK: Dictation

    /// Starts dictating (tap to toggle), or stops and types when listening.
    public func toggle() {
        guard state.hasCompletedSetup else { return }
        retryShortcuts()
        state.toggleRecording()
    }

    /// Stops a tap-to-toggle dictation and types what was said. Does nothing
    /// while the hold shortcut is down (it stops when the key comes up).
    public func finish() {
        state.overlayManager.onStopButtonPressed?()
    }

    /// Cancels the dictation without typing anything (what Esc does in FreeFlow).
    public func cancel() {
        state.hotkeyManager.onEscapeKeyPressed?()
    }

    /// Copies the last transcript and types it again.
    public func typeLastAgain() {
        state.copyLastTranscriptToPasteboard()
    }

    // MARK: Access

    /// Asks for Accessibility (opens System Settings if it was refused before).
    public func requestAccessibility() {
        state.openAccessibilitySettings()
    }

    /// Asks for the microphone the first time; opens System Settings if it
    /// was refused. `completion` says whether it can be used.
    public func requestMicrophone(_ completion: @escaping @MainActor (Bool) -> Void) {
        state.requestMicrophoneAccess { granted in
            MainActor.assumeIsolated {
                self.retryShortcuts()
                completion(granted)
            }
        }
    }

    // MARK: Settings

    public var settings: FreeFlowSettings {
        FreeFlowSettings(
            hasAPIKey: !state.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            baseURL: state.apiBaseURL,
            transcriptionModel: state.transcriptionModel,
            language: state.transcriptionLanguage,
            hold: Self.shortcut(matching: state.holdShortcut),
            toggle: Self.shortcut(matching: state.toggleShortcut),
            vocabulary: state.customVocabulary
        )
    }

    /// Saves the base URL and the model, and the API key: a key replaces the
    /// saved one, nil keeps it, "" removes it. Saving a key completes the
    /// setup, which turns the shortcuts on. Returns a problem to show, or nil.
    public func saveProvider(apiKey: String?, baseURL: String, model: String) -> String? {
        let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        if let key {
            state.updateAPIConfiguration(
                apiKey: key,
                baseURL: url,
                transcriptionAPIURL: state.transcriptionAPIURL,
                transcriptionAPIKey: state.transcriptionAPIKey
            )
        } else if url != state.apiBaseURL {
            state.updateAPIConfiguration(
                apiKey: state.apiKey,
                baseURL: url,
                transcriptionAPIURL: state.transcriptionAPIURL,
                transcriptionAPIKey: state.transcriptionAPIKey
            )
        }
        state.transcriptionModel = model.isEmpty ? FreeFlowSettings.defaultModel : model
        if key?.isEmpty == false { completeSetup() }
        refresh()
        return nil
    }

    public func setLanguage(_ code: String) {
        state.transcriptionLanguage = code
        refresh()
    }

    /// Sets the hold (or tap) shortcut. Returns a problem to show, or nil.
    public func setShortcut(_ shortcut: FreeFlowShortcut, hold: Bool) -> String? {
        let problem = state.setShortcut(Self.binding(for: shortcut), for: hold ? .hold : .toggle)
        retryShortcuts()
        refresh()
        return problem
    }

    public func setVocabulary(_ words: String) {
        state.customVocabulary = words
        refresh()
    }

    private func completeSetup() {
        let wasSetUp = state.hasCompletedSetup
        state.hasCompletedSetup = true
        if !wasSetUp {
            state.startHotkeyMonitoring()
            state.startAccessibilityPolling()
            isMonitoring = true
        }
    }

    // MARK: Snapshot

    private func refresh() {
        var next = snapshot
        let overlay = state.overlayManager.mochiState
        let level = overlay.audioLevel

        if state.isRecording {
            next.phase = overlay.phase == .recording ? .listening : .initializing
        } else if state.isTranscribing {
            next.phase = .transcribing
        } else if overlay.phase == .feedback {
            next.phase = .failed
        } else {
            next.phase = .idle
        }
        next.message = next.phase == .failed ? overlay.errorMessage : nil
        next.level = next.phase == .listening ? level : 0
        next.startedAt = overlay.recordingStartedAt
        next.isToggle = overlay.recordingTriggerMode == .toggle
        next.isCommandMode = overlay.isCommandMode
        next.isSetUp = state.hasCompletedSetup
        next.hasAPIKey = !state.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        next.hasAccessibility = AXIsProcessTrusted()
        next.hasMicrophone = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        next.shortcutProblem = state.hotkeyMonitoringErrorMessage
        next.shortcutStatus = state.shortcutStatusText
        next.holdShortcut = state.holdShortcut.isDisabled ? "nothing" : state.holdShortcut.displayName
        next.toggleShortcut = state.toggleShortcut.isDisabled ? "nothing" : state.toggleShortcut.displayName

        guard next != snapshot else { return }
        snapshot = next
        onChange?(next)
    }

    // MARK: Shortcuts

    private static func binding(for shortcut: FreeFlowShortcut) -> ShortcutBinding {
        switch shortcut {
        case .fn: .defaultHold
        case .rightOption: ShortcutPreset.rightOption.binding
        case .f5: ShortcutPreset.f5.binding
        case .commandFn: .defaultToggle
        case .off: .disabled
        case .custom: .defaultHold
        }
    }

    private static func shortcut(matching binding: ShortcutBinding) -> FreeFlowShortcut {
        if binding.isDisabled { return .off }
        if binding == .defaultToggle { return .commandFn }
        if binding == .defaultHold { return .fn }
        if binding == ShortcutPreset.rightOption.binding { return .rightOption }
        if binding == ShortcutPreset.f5.binding { return .f5 }
        return .custom(binding.displayName)
    }
}
