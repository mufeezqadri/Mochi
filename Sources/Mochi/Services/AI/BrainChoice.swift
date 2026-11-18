import Foundation

/// What the user picked in the pill's label menu or in AI Settings.
enum BrainPreference: String, CaseIterable, Codable, Sendable {
    /// Apple's model when it's ready, else Gemini when a key is saved.
    case automatic
    case apple
    case gemini

    var title: String {
        switch self {
        case .automatic: "Automatic"
        case .apple: BrainKind.apple.title
        case .gemini: BrainKind.gemini.title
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

    var title: String {
        switch self {
        case .nothingSetUp: "Set up a free AI"
        case .geminiKey: "Add your free Gemini key"
        case .apple(let status, _): status == .notReady ? "Apple's model is getting ready" : "Apple's model is off"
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
        case .apple(let status, let geminiReady):
            status.explanation + (geminiReady ? " Or switch to Gemini from the label above." : " Or use a free Gemini key:")
        }
    }

    /// Short numbered steps, in plain words.
    var steps: [String] {
        switch self {
        case .apple(_, geminiReady: true): []
        default: Self.geminiSteps
        }
    }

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
/// account) and falls back to Gemini when a key is saved. An explicit choice
/// is respected: an explicit Apple that isn't ready says so rather than
/// quietly sending the question to Google.
enum BrainChoice {
    static func resolve(preference: BrainPreference, apple: AppleModelStatus, hasGeminiKey: Bool) -> BrainResolution {
        switch preference {
        case .automatic:
            if apple == .ready { return .use(.apple, note: nil) }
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
                return resolve(preference: .automatic, apple: apple, hasGeminiKey: hasGeminiKey)
            }
            return .setup(.apple(apple, geminiReady: hasGeminiKey))
        case .gemini:
            return hasGeminiKey ? .use(.gemini, note: nil) : .setup(.geminiKey)
        }
    }

    /// The brains the label menu offers.
    static func offered(apple: AppleModelStatus) -> [BrainKind] {
        apple.isOffered ? [.apple, .gemini] : [.gemini]
    }
}
