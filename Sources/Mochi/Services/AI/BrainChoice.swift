import Foundation

/// What the user picked in the pill's label menu or in AI Settings.
enum BrainPreference: String, CaseIterable, Codable, Sendable {
    /// Apple's model when it's ready, else Gemini when a key is saved.
    case automatic
    case apple
    case gemini
    /// The user's own OpenAI-compatible server (Ollama, LM Studio, …).
    case local

    var title: String {
        switch self {
        case .automatic: "Automatic"
        case .apple: BrainKind.apple.title
        case .gemini: BrainKind.gemini.title
        case .local: BrainKind.local.title
        }
    }
}

/// How to get a brain working, shown in the pill instead of an error.
enum SetupHelp: Equatable, Sendable {
    /// Nothing is set up: the full steps (Apple if offered, then Gemini).
    case nothingSetUp(apple: AppleModelStatus)
    /// Gemini was picked but there is no key yet.
    case geminiKey
    /// Apple's model was picked but can't answer yet.
    case apple(AppleModelStatus, geminiReady: Bool)
    /// The local server was picked but no model is configured yet.
    case localModel

    var title: String {
        switch self {
        case .nothingSetUp: "Set up a free AI"
        case .geminiKey: "Add your free Gemini key"
        case .apple(let status, _): status == .notReady ? "Apple's model is getting ready" : "Apple's model is off"
        case .localModel: "Point Mochi at your local model"
        }
    }

    /// A sentence before the steps, when there's something to say first.
    var lead: String? {
        switch self {
        case .nothingSetUp(.notEnabled):
            "Turn on Apple Intelligence in System Settings, or use a free Gemini key:"
        case .nothingSetUp(.notReady):
            "Apple Intelligence is still getting ready on this Mac. Meanwhile, use a free Gemini key:"
        case .nothingSetUp:
            nil
        case .geminiKey:
            nil
        case .localModel:
            "Run a model on this Mac (Ollama or LM Studio), then tell Mochi where it is:"
        case .apple(let status, let geminiReady):
            status.explanation + (geminiReady ? " Or switch to Gemini from the label above." : " Or use a free Gemini key:")
        }
    }

    /// Short numbered steps, in plain words.
    var steps: [String] {
        switch self {
        case .apple(_, geminiReady: true): []
        case .localModel: Self.localSteps
        default: Self.geminiSteps
        }
    }

    static let localSteps = [
        "Start Ollama (ollama.com) or LM Studio and pull a model.",
        "Open AI Settings here and enter the server address and model name.",
    ]

    static let geminiSteps = [
        "Open Google AI Studio (aistudio.google.com/apikey) and sign in. It's free.",
        "Click Create API key and copy it.",
        "Open AI Settings here and paste the key.",
    ]
}

/// The brain to use for the next question, or the help to show instead.
enum BrainResolution: Equatable, Sendable {
    /// Answer with `kind`. `note` explains a fallback (shown beside the label).
    case use(BrainKind, note: String?)
    case setup(SetupHelp)

    var kind: BrainKind? {
        if case .use(let kind, _) = self { return kind }
        return nil
    }
}

/// Pure brain selection. Automatic prefers Apple's model (on-device, no
/// account), then a configured local server (also on this Mac), then Gemini
/// when a key is saved. An explicit choice is respected: an explicit Apple
/// that isn't ready says so rather than quietly sending the question away.
enum BrainChoice {
    static func resolve(preference: BrainPreference, apple: AppleModelStatus, hasGeminiKey: Bool, hasLocalModel: Bool = false) -> BrainResolution {
        switch preference {
        case .automatic:
            if apple == .ready { return .use(.apple, note: nil) }
            if hasLocalModel { return .use(.local, note: nil) }
            if hasGeminiKey {
                let note: String? = apple == .notReady ? "Apple's model is still getting ready" : nil
                return .use(.gemini, note: note)
            }
            return .setup(.nothingSetUp(apple: apple))
        case .apple:
            if apple == .ready { return .use(.apple, note: nil) }
            if apple == .unsupported {
                // The choice isn't offered here (e.g. a preference synced from
                // another Mac): behave like Automatic.
                return resolve(preference: .automatic, apple: apple, hasGeminiKey: hasGeminiKey, hasLocalModel: hasLocalModel)
            }
            return .setup(.apple(apple, geminiReady: hasGeminiKey))
        case .gemini:
            return hasGeminiKey ? .use(.gemini, note: nil) : .setup(.geminiKey)
        case .local:
            return hasLocalModel ? .use(.local, note: nil) : .setup(.localModel)
        }
    }

    /// The brains the label menu offers.
    static func offered(apple: AppleModelStatus) -> [BrainKind] {
        apple.isOffered ? [.apple, .gemini, .local] : [.gemini, .local]
    }
}
