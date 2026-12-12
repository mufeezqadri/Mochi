import Foundation

/// A dictation shortcut as Mochi's settings offer it. FreeFlow's own binding
/// stays inside the vendored engine; this is only what the panel shows and
/// picks (a custom key recorded in FreeFlow arrives by name).
enum DictationShortcut: Equatable, Hashable, Identifiable {
    case fn, rightOption, f5, commandFn, custom(String), off

    var id: String {
        switch self {
        case .fn: "fn"
        case .rightOption: "rightOption"
        case .f5: "f5"
        case .commandFn: "commandFn"
        case .custom(let name): "custom:\(name)"
        case .off: "off"
        }
    }

    /// The choices in the settings menu, in order.
    static let choices: [DictationShortcut] = [.fn, .rightOption, .f5, .commandFn, .off]

    var title: String {
        switch self {
        case .fn: "Fn"
        case .rightOption: "Right Option"
        case .f5: "F5"
        case .commandFn: "⌘ Fn"
        case .custom(let name): name
        case .off: "Off"
        }
    }

    var isEnabled: Bool { self != .off }

    /// How it reads in a hint ("Hold Fn", "tap ⌘ Fn").
    var hint: String {
        switch self {
        case .custom(let name): name
        case .off: "nothing"
        case .fn, .rightOption, .f5, .commandFn: title
        }
    }
}

/// Which model cleans the transcript and summarizes text-based app context.
enum DictationCleanupProvider: String, CaseIterable, Hashable {
    case cloud
    case appleIntelligence

    var title: String {
        switch self {
        case .cloud: "Cloud"
        case .appleIntelligence: "Apple Intelligence"
        }
    }
}

/// One recent dictation, for the local history list. Audio stays with the
/// engine; Mochi only shows the text and where it went.
struct DictationHistoryEntry: Identifiable, Equatable {
    let id: UUID
    var date: Date
    var text: String
    var app: String?
    var isEdit: Bool
}

/// The basics of FreeFlow's settings, for the settings panel. The API key
/// itself stays with FreeFlow; Mochi only learns whether one is saved.
struct DictationSettings: Equatable {
    var hasAPIKey = false
    var cleanupProvider: DictationCleanupProvider = .cloud
    var contextCaptureEnabled = false
    /// An OpenAI-compatible base URL; empty is FreeFlow's default (Groq).
    var baseURL = ""
    var transcriptionModel = ""
    /// A language code ("" detects automatically).
    var language = ""
    var hold: DictationShortcut = .fn
    var toggle: DictationShortcut = .commandFn
    /// Names and terms to keep, one per line or separated by commas.
    var vocabulary = ""

    static let defaultBaseURL = "https://api.groq.com/openai/v1"
    static let defaultModel = "whisper-large-v3"

    /// Spoken languages FreeFlow can be told to expect.
    static let languages: [(code: String, name: String)] = [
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

/// What the notch and the FreeFlow widget know about dictation, and what
/// they can ask for.
///
/// Inert on its own: the app's `FreeFlowController` copies the engine's
/// state in with `apply` and fills the `on…` closures; tests drive it
/// directly, so nothing in the tests touches a microphone.
@MainActor
@Observable
final class FreeFlowModel {
    enum Phase: Equatable {
        case idle
        /// The microphone is starting (no audio yet).
        case initializing
        /// Listening.
        case listening
        /// Transcribing, cleaning up and typing what was said.
        case transcribing
        /// Cleanup failed safely; the raw transcript was used.
        case warning
        /// It didn't work; `message` says why, when FreeFlow knows.
        case failed
    }

    private(set) var phase: Phase = .idle
    /// How loud the microphone is while listening (0…1), for the bars.
    private(set) var level: Double = 0
    /// When the first audio arrived, for the elapsed time.
    private(set) var startedAt: ContinuousClock.Instant?
    /// Tap to toggle: dictation goes on until it's stopped from Mochi (a
    /// click on the notch or its Stop). Held shortcuts stop by themselves.
    private(set) var isToggle = false
    /// Edit Mode: the words are an instruction for the selected text.
    private(set) var isCommandMode = false
    /// Why it failed (nil when FreeFlow gave no reason).
    private(set) var message: String?
    /// The setup was completed (a key was saved), so the shortcuts are on.
    private(set) var isSetUp = false
    private(set) var hasAPIKey = false
    /// Accessibility is granted: FreeFlow needs it to type, and for the Fn key.
    private(set) var hasAccessibility = false
    /// The microphone may be used.
    private(set) var hasMicrophone = false
    /// The global shortcuts couldn't start (keyboard access is missing).
    private(set) var shortcutProblem: String?
    private(set) var holdShortcut = "Fn"
    private(set) var toggleShortcut = "⌘ Fn"
    private(set) var settings = DictationSettings()
    /// Recent dictations, newest first, read when Settings opens.
    private(set) var history: [DictationHistoryEntry] = []
    /// Refreshed when settings opens, so the panel can explain Apple status.
    private(set) var appleStatus: AppleModelStatus = .unsupported

    /// The notch shows FreeFlow in its wings: starting, listening or typing.
    var isActive: Bool { phase == .initializing || phase == .listening || phase == .transcribing }
    /// The microphone is open (or opening).
    var isListening: Bool { phase == .initializing || phase == .listening }

    /// A short, actionable reason dictation cannot start yet.
    var readinessProblem: String? {
        if !hasAccessibility { return "Allow Accessibility" }
        if !hasMicrophone { return "Allow microphone" }
        return shortcutProblem
    }

    /// The same reason, short enough for a one-column widget.
    var compactReadinessProblem: String? {
        if !hasAccessibility { return "Permissions" }
        if !hasMicrophone { return "Mic access" }
        if shortcutProblem != nil { return "Shortcuts" }
        return nil
    }

    /// Seconds since the first audio arrived.
    var elapsed: TimeInterval {
        guard let startedAt else { return 0 }
        let parts = (ContinuousClock.now - startedAt).components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }

    /// A click on the closed notch stops a tap-to-toggle dictation. A held
    /// shortcut stops when the key comes up, so a click just opens the notch.
    var clickStopsDictation: Bool { phase == .listening && isToggle }

    /// "Hold Fn to dictate": the hint the widget shows.
    var shortcutHint: String {
        let hold = holdShortcut
        let toggle = toggleShortcut
        return switch (hold, toggle) {
        case ("nothing", "nothing"): "Dictate"
        case ("nothing", _): "Tap \(toggle) to dictate"
        case (_, "nothing"): "Hold \(hold) to dictate"
        default: "Hold \(hold) or tap \(toggle)"
        }
    }

    /// The one shortcut a one-column widget can name without cutting it off.
    var compactShortcutHint: String {
        let hold = holdShortcut
        let toggle = toggleShortcut
        return switch (hold, toggle) {
        case ("nothing", "nothing"): "Tap to start"
        case ("nothing", _): "Tap \(toggle)"
        case (_, _): "Hold \(hold)"
        }
    }

    // What the notch and the widget can ask for (the app fills these in).
    @ObservationIgnored var onToggle: (() -> Void)?
    @ObservationIgnored var onFinish: (() -> Void)?
    @ObservationIgnored var onOpenSettings: (() -> Void)?

    /// Starts dictating, or stops and types while listening.
    func toggle() { onToggle?() }

    /// Stops a tap-to-toggle dictation and types what was said.
    func finish() { onFinish?() }

    func openSettings() { onOpenSettings?() }

    // MARK: What the engine reports

    /// Copies the engine's state in. Only what changed is written, so a
    /// level update doesn't redraw views that show something else.
    func apply(
        phase: Phase, level: Double, startedAt: ContinuousClock.Instant?, isToggle: Bool,
        isCommandMode: Bool, message: String?, isSetUp: Bool, hasAPIKey: Bool,
        hasAccessibility: Bool, hasMicrophone: Bool, shortcutProblem: String?,
        holdShortcut: String, toggleShortcut: String
    ) {
        if self.phase != phase { self.phase = phase }
        if self.startedAt != startedAt { self.startedAt = startedAt }
        if self.isToggle != isToggle { self.isToggle = isToggle }
        if self.isCommandMode != isCommandMode { self.isCommandMode = isCommandMode }
        if self.message != message { self.message = message }
        if self.isSetUp != isSetUp { self.isSetUp = isSetUp }
        if self.hasAPIKey != hasAPIKey { self.hasAPIKey = hasAPIKey }
        if self.hasAccessibility != hasAccessibility { self.hasAccessibility = hasAccessibility }
        if self.hasMicrophone != hasMicrophone { self.hasMicrophone = hasMicrophone }
        if self.shortcutProblem != shortcutProblem { self.shortcutProblem = shortcutProblem }
        if self.holdShortcut != holdShortcut { self.holdShortcut = holdShortcut }
        if self.toggleShortcut != toggleShortcut { self.toggleShortcut = toggleShortcut }
        let clamped = min(max(level, 0), 1)
        // Small wobbles aren't worth a redraw.
        if abs(clamped - self.level) >= 0.02 || (clamped == 0) != (self.level == 0) {
            self.level = clamped
        }
    }

    /// The settings as last read from the engine.
    func apply(settings: DictationSettings) {
        if self.settings != settings { self.settings = settings }
    }

    func apply(appleStatus: AppleModelStatus) {
        if self.appleStatus != appleStatus { self.appleStatus = appleStatus }
    }

    func apply(history: [DictationHistoryEntry]) {
        if self.history != history { self.history = history }
    }

    /// What the widget says after a warning or failure.
    var failureText: String {
        message ?? (phase == .warning ? "Cleanup unavailable — used raw transcript" : "Dictation failed")
    }
}
