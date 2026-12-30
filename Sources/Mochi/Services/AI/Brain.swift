import Foundation

/// Which model answers in the pill.
enum BrainKind: String, CaseIterable, Codable, Sendable {
    /// Apple's on-device model (Foundation Models, macOS 26+ with Apple Intelligence).
    case apple
    /// Google's Gemini with the user's own free AI Studio key.
    case gemini
    /// An OpenAI-compatible server the user runs (Ollama, LM Studio, …).
    case local

    /// Short name for the label in the pill.
    var shortName: String {
        switch self {
        case .apple: "Apple"
        case .gemini: "Gemini"
        case .local: "Local"
        }
    }

    /// Longer name for menus and settings.
    var title: String {
        switch self {
        case .apple: "Apple Intelligence"
        case .gemini: "Gemini"
        case .local: "Local LLM"
        }
    }

    var symbol: String {
        switch self {
        case .apple: "apple.intelligence"
        case .gemini: "sparkle"
        case .local: "cpu"
        }
    }
}

/// One finished question and answer, kept in memory as context for follow-ups.
struct ChatTurn: Equatable, Sendable {
    var question: String
    var answer: String
}

/// Whether Apple's on-device model can answer right now.
enum AppleModelStatus: Equatable, Sendable {
    case ready
    /// Apple Intelligence is on but the model is still downloading or preparing.
    case notReady
    /// The Mac supports it, but Apple Intelligence is off.
    case notEnabled
    /// Older macOS or a Mac without Apple Intelligence: the choice is hidden.
    case unsupported

    /// Shown anywhere Apple's model is offered.
    var isOffered: Bool { self != .unsupported }

    /// One plain sentence for settings and the pill.
    var explanation: String {
        switch self {
        case .ready: "Ready. Answers stay on this Mac."
        case .notReady: "Apple Intelligence is still getting ready on this Mac. Try again in a little while."
        case .notEnabled: "Turn on Apple Intelligence in System Settings › Apple Intelligence & Siri."
        case .unsupported: "Apple's model needs macOS 26 and a Mac with Apple Intelligence."
        }
    }
}

/// Something that answers a question, given the earlier turns of this pill
/// session. Brains are stateless: the pill owns the conversation.
protocol Brain: Sendable {
    var kind: BrainKind { get }
    /// Yields the whole answer so far each time it grows, then finishes.
    /// Cancelling the consuming task stops the request.
    func reply(to question: String, history: [ChatTurn]) -> AsyncThrowingStream<String, Error>
}

/// Failures a person can act on, worded for the pill.
enum BrainError: Error, Equatable, LocalizedError {
    /// The key was rejected (wrong, revoked, or missing permission).
    case badKey
    /// Free-tier limit reached for now.
    case rateLimited
    /// The model declined to answer (safety filters).
    case blocked
    /// No connection.
    case offline
    /// Apple's model can't answer right now.
    case appleUnavailable(AppleModelStatus)
    /// Anything else, with the service's own words when it gave some.
    case other(String)

    var errorDescription: String? {
        switch self {
        case .badKey: "Gemini didn't accept the key. Check it in AI Settings."
        case .rateLimited: "Gemini's free limit is used up for now. Try again in a minute."
        case .blocked: "The model didn't answer that one."
        case .offline: "You're offline. Gemini needs the internet."
        case .appleUnavailable(let status): status.explanation
        case .other(let message): message
        }
    }

    /// Wraps any error in the words the pill shows.
    static func describe(_ error: Error) -> String {
        if let brain = error as? BrainError { return brain.errorDescription ?? "Something went wrong." }
        if let url = error as? URLError {
            switch url.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
                return BrainError.offline.errorDescription!
            case .timedOut:
                return "The answer took too long. Try again."
            default:
                break
            }
        }
        let text = (error as NSError).localizedDescription
        return text.isEmpty ? "Something went wrong." : text
    }
}
