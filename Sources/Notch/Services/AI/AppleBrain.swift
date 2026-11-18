import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Apple's on-device model, where the OS and the Mac support it.
enum AppleModel {
    /// Current status, read fresh each time (it changes while the model
    /// downloads or when Apple Intelligence is turned on).
    static func status() -> AppleModelStatus {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return .ready
            case .unavailable(.modelNotReady):
                return .notReady
            case .unavailable(.appleIntelligenceNotEnabled):
                return .notEnabled
            case .unavailable(.deviceNotEligible):
                return .unsupported
            case .unavailable:
                // A reason added by a later OS: offer it but explain it isn't ready.
                return .notReady
            }
        }
        #endif
        return .unsupported
    }

    /// The brain, or nil where Foundation Models doesn't exist.
    static func brain() -> Brain? {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) { return AppleBrain() }
        #endif
        return nil
    }

    /// The prompt for one question with this session's earlier turns as
    /// context. The on-device context is small, so only the latest few turns
    /// are kept.
    static func prompt(question: String, history: [ChatTurn]) -> String {
        let turns = BrainPrompt.trimmed(history, maxTurns: 4, maxCharacters: 6_000)
        guard !turns.isEmpty else { return question }
        var text = "Earlier in this conversation:\n"
        for turn in turns {
            text += "Q: \(turn.question)\nA: \(turn.answer)\n"
        }
        text += "\nNow answer this follow-up:\n\(question)"
        return text
    }
}

#if canImport(FoundationModels)
/// A fresh session per question; the pill passes the earlier turns in.
@available(macOS 26.0, *)
struct AppleBrain: Brain {
    let kind = BrainKind.apple

    func reply(to question: String, history: [ChatTurn]) -> AsyncThrowingStream<String, Error> {
        let prompt = AppleModel.prompt(question: question, history: history)
        return AsyncThrowingStream { continuation in
            let task = Task {
                let status = AppleModel.status()
                guard status == .ready else {
                    continuation.finish(throwing: BrainError.appleUnavailable(status))
                    return
                }
                do {
                    let session = LanguageModelSession(instructions: BrainPrompt.instructions)
                    for try await snapshot in session.streamResponse(to: prompt) {
                        continuation.yield(snapshot.content)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
#endif
