import Foundation
import Observation

/// The notch's own settings. Today that is the global toggle shortcut;
/// `UserDefaults` keeps it between launches.
@MainActor
@Observable
final class NotchSettings {
    static let shortcutKey = "notch.toggle.shortcut"

    var shortcut: Shortcut {
        didSet {
            if let data = try? JSONEncoder().encode(shortcut) {
                defaults.set(data, forKey: Self.shortcutKey)
            }
        }
    }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        shortcut = defaults.data(forKey: Self.shortcutKey)
            .flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .toggleNotch
    }

    /// A problem with using `candidate` for the notch, or nil.
    func problem(for candidate: Shortcut, otherShortcuts: [Shortcut]) -> String? {
        guard candidate.isUsable else {
            return "Use ⌘, ⌥ or ⌃ with a key, so ordinary typing isn't caught."
        }
        if let clash = otherShortcuts.first(where: { $0.sameKeys(as: candidate) }) {
            return "\(clash.display) is already used by another Mochi shortcut."
        }
        return nil
    }
}
