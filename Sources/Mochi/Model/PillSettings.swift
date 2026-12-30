import Carbon.HIToolbox
import Foundation
import Observation

/// A global keyboard shortcut: a virtual key code and Carbon modifiers.
struct Shortcut: Codable, Equatable, Sendable {
    var keyCode: UInt32
    var modifiers: UInt32
    /// The key's printed name ("Space", "K"), captured when recorded.
    var keyName: String

    /// ⌥Space.
    static let askAI = Shortcut(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey), keyName: "Space")

    /// ⌥⇧Space.
    static let askAboutClipboard = Shortcut(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey | shiftKey), keyName: "Space")

    /// "⌃⌥⇧⌘" order, as macOS menus write it.
    var display: String {
        var text = ""
        if modifiers & UInt32(controlKey) != 0 { text += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { text += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { text += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { text += "⌘" }
        return text + keyName
    }

    /// A global shortcut needs ⌘, ⌥ or ⌃, so it can't swallow ordinary typing.
    var isUsable: Bool {
        modifiers & UInt32(cmdKey | optionKey | controlKey) != 0
    }

    /// Readable names for keys whose character is invisible or ambiguous.
    static func name(forKeyCode code: Int, characters: String?) -> String {
        if let function = functionKeys[code] { return function }
        switch code {
        case kVK_Space: return "Space"
        case kVK_Return: return "Return"
        case kVK_Tab: return "Tab"
        case kVK_Delete: return "Delete"
        case kVK_Escape: return "Esc"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        default:
            let text = (characters ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            return text.isEmpty ? "Key \(code)" : text
        }
    }

    private static let functionKeys: [Int: String] = [
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17",
        kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
    ]
}

/// The pill's settings. The brain choice and the shortcut live in
/// `UserDefaults`; the Gemini key only ever goes to the `SecretStore`
/// (the Keychain in the app) and is cached in memory once read.
@MainActor
@Observable
final class PillSettings {
    enum Keys {
        static let preference = "notch.ai.brain"
        static let shortcut = "notch.ai.shortcut"
        static let clipboardShortcut = "notch.ai.clipboardShortcut"
        static let localBaseURL = "notch.ai.localBaseURL"
        static let localModel = "notch.ai.localModel"
    }

    var preference: BrainPreference {
        didSet { defaults.set(preference.rawValue, forKey: Keys.preference) }
    }

    var shortcut: Shortcut {
        didSet {
            if let data = try? JSONEncoder().encode(shortcut) { defaults.set(data, forKey: Keys.shortcut) }
        }
    }

    /// "Ask AI about clipboard". Never the same keys as `shortcut`: change it
    /// with `setClipboardShortcut`, which refuses a clash.
    private(set) var clipboardShortcut: Shortcut {
        didSet {
            if let data = try? JSONEncoder().encode(clipboardShortcut) { defaults.set(data, forKey: Keys.clipboardShortcut) }
        }
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let secrets: SecretStore
    @ObservationIgnored private let localSecrets: SecretStore
    /// nil until the store is first read; then the key, or "" for none.
    private var cachedKey: String?
    private var cachedLocalKey: String?

    /// The local server's address (Ollama by default).
    var localBaseURL: String {
        didSet { defaults.set(localBaseURL, forKey: Keys.localBaseURL) }
    }

    /// The model the local server should run; empty until the user sets one.
    var localModel: String {
        didSet { defaults.set(localModel, forKey: Keys.localModel) }
    }

    init(defaults: UserDefaults = .standard, secrets: SecretStore = KeychainSecretStore(),
         localSecrets: SecretStore = KeychainSecretStore(account: "local-api-key")) {
        self.defaults = defaults
        self.secrets = secrets
        self.localSecrets = localSecrets
        preference = defaults.string(forKey: Keys.preference).flatMap(BrainPreference.init(rawValue:)) ?? .automatic
        shortcut = defaults.data(forKey: Keys.shortcut)
            .flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .askAI
        clipboardShortcut = defaults.data(forKey: Keys.clipboardShortcut)
            .flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .askAboutClipboard
        localBaseURL = defaults.string(forKey: Keys.localBaseURL) ?? LocalBrain.defaultBaseURL
        localModel = defaults.string(forKey: Keys.localModel) ?? ""
    }

    /// Sets the clipboard shortcut. Refused (false, nothing changed) when it
    /// has the Ask AI shortcut's keys.
    @discardableResult
    func setClipboardShortcut(_ new: Shortcut) -> Bool {
        guard new.isUsable, !new.sameKeys(as: shortcut) else { return false }
        clipboardShortcut = new
        return true
    }

    /// The Gemini key, read from the store on first use. A read that failed
    /// (Keychain prompt cancelled or denied) isn't remembered, so the next
    /// use asks again instead of showing "Set up" until relaunch.
    var geminiKey: String? {
        if cachedKey == nil {
            do { cachedKey = try secrets.read() ?? "" } catch { /* ask again next time */ }
        }
        return cachedKey?.isEmpty == false ? cachedKey : nil
    }

    var hasGeminiKey: Bool { geminiKey != nil }

    /// Reads the key from the store again on next use (after the key was
    /// copied over from the app's old name).
    func forgetCachedKey() {
        cachedKey = nil
    }

    /// Saves (or, when blank, removes) the key. Returns false if the store refused.
    @discardableResult
    func setGeminiKey(_ key: String?) -> Bool {
        let trimmed = key?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard secrets.write(trimmed.isEmpty ? nil : trimmed) else { return false }
        cachedKey = trimmed
        return true
    }

    /// The key with only its last four characters visible, for settings.
    var maskedKey: String? {
        guard let key = geminiKey else { return nil }
        return "••••" + key.suffix(4)
    }

    // MARK: Local server key (optional)

    /// The local server's key, read from its own Keychain item on first use.
    /// Most local servers need none.
    var localKey: String? {
        if cachedLocalKey == nil {
            do { cachedLocalKey = try localSecrets.read() ?? "" } catch { /* ask again next time */ }
        }
        return cachedLocalKey?.isEmpty == false ? cachedLocalKey : nil
    }

    var hasLocalKey: Bool { localKey != nil }

    /// Whether a local model is configured (an address has a default, so the
    /// model name is what makes the local brain usable).
    var hasLocalModel: Bool {
        !localModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @discardableResult
    func setLocalKey(_ key: String?) -> Bool {
        let trimmed = key?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard localSecrets.write(trimmed.isEmpty ? nil : trimmed) else { return false }
        cachedLocalKey = trimmed
        return true
    }

    /// The local key with only its last four characters visible, for settings.
    var maskedLocalKey: String? {
        guard let key = localKey else { return nil }
        return "••••" + key.suffix(4)
    }
}
