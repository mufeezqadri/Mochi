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
    /// Cleanup failed safely and the raw transcript was used instead.
    case warning
    /// It didn't work; `message` says why, when FreeFlow knows.
    case failed
}

/// One recent dictation, for Mochi's local history view. The text stays on
/// this Mac; the engine keeps the audio.
public struct FreeFlowHistoryEntry: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let date: Date
    public let text: String
    public let app: String?
    public let isEdit: Bool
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

/// One completed first-party dictation and the app it was dictated into.
public struct FreeFlowTranscript: Sendable, Equatable {
    public var text: String
    public var destinationName: String?
    public var destinationBundleID: String?

    public init(text: String, destinationName: String?, destinationBundleID: String?) {
        self.text = text
        self.destinationName = destinationName
        self.destinationBundleID = destinationBundleID
    }
}

/// The basics of FreeFlow's settings, as Mochi edits them. Its other options
/// (models for cleanup and context, prompts, Edit Mode, voice macros) keep
/// FreeFlow's defaults.
public struct FreeFlowSettings: Sendable, Equatable {
    /// False until a key is saved. The key itself never leaves FreeFlow.
    public var hasAPIKey = false
    /// The model used for transcript cleanup and text-based app context.
    public var cleanupProvider: FreeFlowCleanupProvider = .cloud
    /// Whether app/window/selected-text context may be collected. Screenshots
    /// are only ever used by the cloud context provider, never by Apple.
    public var contextCaptureEnabled = false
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

    private var effectiveTranscriptionKey: String {
        let dedicated = state.transcriptionAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        return dedicated.isEmpty ? state.apiKey.trimmingCharacters(in: .whitespacesAndNewlines) : dedicated
    }

    private var effectiveTranscriptionBaseURL: String {
        let dedicated = state.transcriptionAPIURL.trimmingCharacters(in: .whitespacesAndNewlines)
        return dedicated.isEmpty ? state.apiBaseURL : dedicated
    }

    private var hasTranscriptionKey: Bool { !effectiveTranscriptionKey.isEmpty }

    private var lastPublishedTranscript: String?

    /// Called on the main actor after anything in `snapshot` changed.
    public var onChange: (@MainActor (FreeFlowSnapshot) -> Void)?
    /// Settings have their own callback: language, vocabulary and provider
    /// edits need not change the recording snapshot.
    public var onSettingsChange: (@MainActor (FreeFlowSettings) -> Void)?
    /// Called once for each completed transcript, never for an in-progress raw
    /// bootstrap transcript or a cancelled/failed request.
    public var onTranscript: (@MainActor (FreeFlowTranscript) -> Void)?

    /// Creates the engine. Reads FreeFlow's saved settings; asks for nothing
    /// and starts nothing until `start()`.
    public init() {
        state = AppState()
        let contextChoiceKey = "mochi.contextCaptureConfigured"
        if UserDefaults.standard.object(forKey: contextChoiceKey) == nil {
            // Mochi starts privacy-first, unlike upstream FreeFlow. A user's
            // explicit choice is respected on every later launch.
            state.contextCaptureEnabled = false
            UserDefaults.standard.set(true, forKey: contextChoiceKey)
        }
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
        guard state.hasCompletedSetup, hasTranscriptionKey else { return }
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
        guard isMonitoring || (state.hasCompletedSetup && hasTranscriptionKey) else { return }
        state.startHotkeyMonitoring()
        state.startAccessibilityPolling()
        isMonitoring = true
        refresh()
    }

    /// Re-reads permission state while settings is visible. Accessibility
    /// changes also retry shortcut installation and restart state polling.
    public func refreshAccess() {
        let hadAccessibility = snapshot.hasAccessibility
        refresh()
        if !hadAccessibility, snapshot.hasAccessibility {
            state.startAccessibilityPolling()
            retryShortcuts()
        }
    }

    // MARK: Dictation

    /// Starts dictating (tap to toggle), or stops and types when listening.
    public func toggle() {
        guard state.hasCompletedSetup, hasTranscriptionKey else { return }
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
        _ = state.hotkeyManager.onEscapeKeyPressed?()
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
            hasAPIKey: hasTranscriptionKey,
            cleanupProvider: state.cleanupProvider,
            contextCaptureEnabled: state.contextCaptureEnabled,
            baseURL: effectiveTranscriptionBaseURL,
            transcriptionModel: state.transcriptionModel,
            language: state.transcriptionLanguage,
            hold: Self.shortcut(matching: state.holdShortcut),
            toggle: Self.shortcut(matching: state.toggleShortcut),
            vocabulary: state.customVocabulary
        )
    }

    /// Installs Mochi's on-device text model. The engine stores only this
    /// type-erased closure; Foundation Models stays in Mochi's Swift 6 module.
    public func setLocalTextProcessor(_ processor: @escaping FreeFlowTextProcessor) {
        state.localTextProcessor = processor
    }

    /// Selects cloud or Apple Intelligence for both cleanup and context. An
    /// Apple selection never falls back to a cloud model on failure.
    public func setCleanupProvider(_ provider: FreeFlowCleanupProvider) {
        // Keep the configured cloud and fallback model IDs untouched so
        // switching back restores exactly the user's previous provider setup.
        state.cleanupProvider = provider
        refresh()
    }

    public func setContextCaptureEnabled(_ enabled: Bool) {
        state.contextCaptureEnabled = enabled
        refresh()
    }

    /// Saves the base URL and the model, and the API key: a key replaces the
    /// saved one, nil keeps it, "" removes it. Saving a key completes the
    /// setup, which turns the shortcuts on. Returns a problem to show, or nil.
    public func saveProvider(apiKey: String?, baseURL: String, model: String) -> String? {
        let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = trimmedURL.isEmpty ? FreeFlowSettings.defaultBaseURL : trimmedURL
        let model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            _ = try FreeFlowProviderURL.chatCompletions(from: url)
        } catch {
            return "Enter a valid HTTP or HTTPS API URL."
        }
        let hadDedicatedOverride = !state.transcriptionAPIURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !state.transcriptionAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if key != nil || url != effectiveTranscriptionBaseURL || hadDedicatedOverride {
            // Mochi exposes one effective provider. Fold any hidden FreeFlow
            // transcription override into it, then clear the override so the
            // values in this panel are always the values dictation uses.
            state.updateAPIConfiguration(
                apiKey: key ?? effectiveTranscriptionKey,
                baseURL: url,
                transcriptionAPIURL: "",
                transcriptionAPIKey: ""
            )
        }
        state.transcriptionModel = model.isEmpty ? FreeFlowSettings.defaultModel : model
        if key?.isEmpty == false {
            completeSetup()
        } else if key?.isEmpty == true, !hasTranscriptionKey {
            // Removing the last transcription key must also disable the global
            // shortcuts; otherwise the widget looks ready and every run fails.
            state.hasCompletedSetup = false
            stop()
        }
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

    /// Deletes FreeFlow's saved transcripts and their local audio recordings.
    public func clearHistory() -> String? {
        state.errorMessage = nil
        state.clearPipelineHistory()
        refresh()
        return state.errorMessage
    }

    /// The latest dictations, newest first (the engine keeps 20).
    public var history: [FreeFlowHistoryEntry] {
        state.pipelineHistory.map { item in
            FreeFlowHistoryEntry(
                id: item.id,
                date: item.timestamp,
                text: item.postProcessedTranscript.isEmpty ? item.rawTranscript : item.postProcessedTranscript,
                app: item.contextAppName,
                isEdit: item.intent != .dictation
            )
        }
    }

    /// Deletes one history entry and its local audio recording.
    public func deleteHistoryEntry(id: UUID) {
        state.deleteHistoryEntry(id: id)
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
        } else if overlay.phase == .warning {
            next.phase = .warning
        } else {
            next.phase = .idle
        }
        next.message = next.phase == .failed || next.phase == .warning ? overlay.errorMessage : nil
        next.level = next.phase == .listening ? level : 0
        next.startedAt = overlay.recordingStartedAt
        next.isToggle = overlay.recordingTriggerMode == .toggle
        next.isCommandMode = overlay.isCommandMode
        next.isSetUp = state.hasCompletedSetup && hasTranscriptionKey
        next.hasAPIKey = hasTranscriptionKey
        next.hasAccessibility = AXIsProcessTrusted()
        next.hasMicrophone = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        next.shortcutProblem = state.hotkeyMonitoringErrorMessage
        next.shortcutStatus = state.shortcutStatusText
        next.holdShortcut = state.holdShortcut.isDisabled ? "nothing" : state.holdShortcut.displayName
        next.toggleShortcut = state.toggleShortcut.isDisabled ? "nothing" : state.toggleShortcut.displayName

        if next != snapshot {
            snapshot = next
            onChange?(next)
        }
        onSettingsChange?(settings)
        publishCompletedTranscript()
    }

    private func publishCompletedTranscript() {
        let text = state.lastPostProcessedTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            // A new recording clears the previous publication, so repeating
            // the same sentence is still a new completed dictation.
            lastPublishedTranscript = nil
            return
        }
        guard text != lastPublishedTranscript else { return }
        lastPublishedTranscript = text
        onTranscript?(FreeFlowTranscript(
            text: text,
            destinationName: state.lastContextAppName.isEmpty ? nil : state.lastContextAppName,
            destinationBundleID: state.lastContextBundleIdentifier.isEmpty ? nil : state.lastContextBundleIdentifier
        ))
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
