import Foundation
import NaturalLanguage

/// Something to do with copied text, turned into a prompt for whichever
/// brain the pill uses. Pure: the same text gives the same prompt.
enum ClipboardAIAction: Equatable, Sendable {
    case summarize
    case explain
    /// Into `target` (a language name such as "Spanish"), or, when nil,
    /// English, or the Mac's preferred language if the text is already English.
    case translate(to: String? = nil)
    case fixGrammar
    /// A typed question about the text.
    case ask(String)

    /// The most copied text a prompt carries.
    static let characterCap = 8_000

    /// The short name shown as the question in the pill and in menus.
    var title: String {
        switch self {
        case .summarize: "Summarize"
        case .explain: "Explain"
        case .translate: "Translate"
        case .fixGrammar: "Fix Grammar"
        case .ask(let question): question
        }
    }

    /// Whether it runs at once (no typing needed).
    var isOneShot: Bool {
        if case .ask = self { return false }
        return true
    }

    /// The card menu's actions, in order.
    static let menuActions: [ClipboardAIAction] = [.summarize, .explain, .translate(), .fixGrammar]

    /// Only copied text (not links, images or files) offers the actions.
    static func isOffered(for kind: ClipboardStore.Kind) -> Bool { kind == .text }

    /// The full prompt: the instruction, then the copied text between markers.
    func prompt(for text: String, preferredLanguages: [String] = Locale.preferredLanguages) -> String {
        let (body, truncated) = Self.capped(text)
        var lines = [instruction(for: text, preferredLanguages: preferredLanguages)]
        lines.append("")
        lines.append("Copied text:")
        lines.append("<<<COPIED TEXT")
        lines.append(body)
        lines.append("COPIED TEXT>>>")
        if truncated {
            lines.append("")
            lines.append("Note: the copied text was longer than \(Self.characterCap) characters, so only the first \(Self.characterCap) are shown.")
        }
        return lines.joined(separator: "\n")
    }

    private func instruction(for text: String, preferredLanguages: [String]) -> String {
        switch self {
        case .summarize:
            "Summarize the copied text below in a few short sentences, keeping the key points. Reply with the summary only."
        case .explain:
            "Explain the copied text below in plain, simple words, as if to someone new to the topic. Be brief."
        case .translate(let target):
            "Translate the copied text below into \(target ?? Self.translationTarget(for: text, preferredLanguages: preferredLanguages)). Reply with the translation only."
        case .fixGrammar:
            "Fix the spelling and grammar of the copied text below without changing its meaning or tone. Reply with the corrected text only."
        case .ask(let question):
            "Answer this question using the copied text below as context: \(question)"
        }
    }

    /// The text cut to the cap (on a character boundary), and whether it was cut.
    static func capped(_ text: String) -> (text: String, truncated: Bool) {
        guard text.count > characterCap else { return (text, false) }
        return (String(text.prefix(characterCap)), true)
    }

    /// English, unless the text is English already: then the first of the
    /// Mac's preferred languages that isn't English (English if none).
    static func translationTarget(for text: String, preferredLanguages: [String] = Locale.preferredLanguages) -> String {
        guard isEnglish(text) else { return "English" }
        for identifier in preferredLanguages {
            let code = Locale.Language(identifier: identifier).languageCode?.identifier ?? identifier
            if code != "en" {
                return Locale(identifier: "en").localizedString(forLanguageCode: code) ?? "English"
            }
        }
        return "English"
    }

    static func isEnglish(_ text: String) -> Bool {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(String(text.prefix(1_000)))
        return recognizer.dominantLanguage == .english
    }
}

/// Copied text attached to the pill as context.
struct PillAttachment: Equatable, Sendable {
    let text: String

    /// The first non-blank line, for the chip.
    var firstLine: String {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
    }

    var characterCount: Int { text.count }
}
