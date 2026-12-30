import AppKit

/// The pill's keyboard map. Keys reach the pill's window before its text
/// field does (`PillPanel`), so the pill decides first and hands back what
/// it doesn't want.
enum PillKey: Equatable {
    /// ↩: ask.
    case send
    /// ⇧↩ (or ⌥↩): a new line in the field.
    case newline
    /// Esc: clear the field, then close.
    case escape
    /// ↑ in an empty field: the last question, to edit.
    case recall
    /// ⌘C: the answer, when nothing in the field is selected.
    case copy
    /// ⌘K: which brain answers.
    case brainMenu
    /// ⌘1…⌘4: Summarize, Explain, Translate, Fix Grammar on the attached text.
    case action(Int)
    /// ⌘,
    case settings
    /// ⌘M
    case minimize
    /// ⌘W
    case close

    /// The key for a key-down, or nil when it isn't one of the pill's.
    init?(keyCode: UInt16, characters: String?, modifiers: NSEvent.ModifierFlags) {
        let flags = modifiers.intersection([.command, .shift, .option, .control])
        switch keyCode {
        case 36, 76: // Return, keypad Enter
            if flags.isEmpty {
                self = .send
            } else if flags == .shift || flags == .option {
                self = .newline
            } else {
                return nil
            }
        case 53:
            guard flags.isEmpty else { return nil }
            self = .escape
        case 126:
            guard flags.isEmpty else { return nil }
            self = .recall
        default:
            guard flags == .command, let key = characters?.lowercased() else { return nil }
            switch key {
            case "c": self = .copy
            case "k": self = .brainMenu
            case ",": self = .settings
            case "m": self = .minimize
            case "w": self = .close
            case "1", "2", "3", "4": self = .action(Int(key)!)
            default: return nil
            }
        }
    }

    /// Keys an input method may need for its own composition.
    var isPlain: Bool {
        switch self {
        case .send, .newline, .escape, .recall: true
        default: false
        }
    }
}

/// What the window does after the pill has looked at a key.
enum PillKeyOutcome: Equatable {
    /// Not the pill's: the field (or the system) gets the key as usual.
    case pass
    /// Done.
    case handled
    /// The field should break the line at the cursor.
    case insertNewline
    case close
    case minimize
    case openSettings
    case openBrainMenu
}

extension PillModel {
    /// Handles `key`. `fieldHasSelection`: text is selected in the field
    /// (⌘C copies that instead). `composing`: an input method is mid-word.
    func handle(_ key: PillKey, fieldHasSelection: Bool = false, composing: Bool = false) -> PillKeyOutcome {
        if composing, key.isPlain { return .pass }
        switch key {
        case .send:
            submit()
            return .handled
        case .newline:
            return .insertNewline
        case .escape:
            guard !draft.isEmpty else { return .close }
            draft = ""
            return .handled
        case .recall:
            guard draft.isEmpty, phase != .listening, let lastQuestion else { return .pass }
            draft = lastQuestion
            return .handled
        case .copy:
            guard !fieldHasSelection, canCopyAnswer else { return .pass }
            copyAnswer()
            return .handled
        case .action(let number):
            let actions = ClipboardAIAction.menuActions
            guard attachment != nil, phase != .listening, actions.indices.contains(number - 1) else { return .pass }
            run(actions[number - 1])
            return .handled
        case .brainMenu:
            return .openBrainMenu
        case .settings:
            return .openSettings
        case .minimize:
            return .minimize
        case .close:
            return .close
        }
    }

    /// Copy and the hand-offs: once an answer exists (and while it streams).
    var showsActionBar: Bool {
        !answer.isEmpty && (phase == .idle || phase == .answering)
    }
}

/// A row of the brain menu (⌘K, or a click on the chip).
struct BrainMenuItem: Equatable {
    var title: String
    var preference: BrainPreference
    var checked: Bool
}

extension PillModel {
    /// Automatic, then each brain on offer here, the current choice ticked.
    var brainMenu: [BrainMenuItem] {
        let current = settings.preference
        let brains = BrainChoice.offered(apple: apple).map { kind in
            let preference: BrainPreference
            let title: String
            switch kind {
            case .apple:
                preference = .apple
                title = "Apple Intelligence (on this Mac)"
            case .gemini:
                preference = .gemini
                title = "Gemini (sent to Google)"
            case .local:
                preference = .local
                title = "Local LLM (your server)"
            }
            return BrainMenuItem(title: title, preference: preference, checked: current == preference)
        }
        return [BrainMenuItem(title: "Automatic", preference: .automatic, checked: current == .automatic)] + brains
    }
}
