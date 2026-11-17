import Foundation

/// Persists the user's page layout. Loading repairs anything hand-edited or
/// corrupt, so the app always opens with a valid layout.
@MainActor
@Observable
final class LayoutStore {
    static let key = "notch.layout.v1"
    /// Where saved data that can't be decoded is copied before falling back
    /// to `.standard`, so the next save doesn't destroy the only copy.
    static let unreadableKey = "notch.layout.v1.unreadable"

    var layout: PageLayout {
        didSet {
            save()
            onChange?()
        }
    }

    /// Called after every committed change (the view model re-anchors its
    /// page selection when the panel is closed).
    @ObservationIgnored var onChange: (() -> Void)?

    @ObservationIgnored private let defaults: UserDefaults

    /// `defaults` is injectable for tests.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key) {
            if let decoded = try? JSONDecoder().decode(PageLayout.self, from: data) {
                layout = decoded.normalized()
            } else {
                defaults.set(data, forKey: Self.unreadableKey)
                layout = .standard
            }
        } else {
            layout = .standard
        }
    }

    /// Applies `change` to a copy and commits it only if it didn't throw.
    func update(_ change: (inout PageLayout) throws -> Void) throws {
        var copy = layout
        try change(&copy)
        layout = copy
    }

    func reset() {
        layout = .standard
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(layout) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
