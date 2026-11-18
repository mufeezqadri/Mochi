import Foundation

/// Persists the user's page layout. Loading repairs anything hand-edited or
/// corrupt, so the app always opens with a valid layout.
///
/// Version 2 (everything is a widget) lives under `key`. On first launch
/// after the update, a version 1 layout under `legacyKey` is migrated (its
/// Shelf, Clipboard and Timer pages become pages holding one Full widget)
/// and written under `key`. The version 1 data is left untouched, so going
/// back to an older build still finds it.
@MainActor
@Observable
final class LayoutStore {
    static let key = "notch.layout.v2"
    static let legacyKey = "notch.layout.v1"
    /// Where saved data that can't be decoded is copied before falling back
    /// to `.standard`, so the next save doesn't destroy the only copy.
    static func unreadableKey(for key: String) -> String { key + ".unreadable" }
    static var unreadableKey: String { unreadableKey(for: key) }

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
        if let loaded = Self.load(Self.key, from: defaults) {
            layout = loaded
        } else if defaults.data(forKey: Self.key) == nil, let migrated = Self.load(Self.legacyKey, from: defaults) {
            layout = migrated
            save()
        } else {
            layout = .standard
        }
    }

    /// The layout saved under `key`, repaired, or nil when there is none or
    /// it can't be decoded (then the data is copied aside first).
    private static func load(_ key: String, from defaults: UserDefaults) -> PageLayout? {
        guard let data = defaults.data(forKey: key) else { return nil }
        guard let decoded = try? JSONDecoder().decode(PageLayout.self, from: data) else {
            defaults.set(data, forKey: unreadableKey(for: key))
            return nil
        }
        return decoded.normalized()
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
