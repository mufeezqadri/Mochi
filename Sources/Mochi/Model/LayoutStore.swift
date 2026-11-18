import Foundation

/// Persists the user's page layout. Loading repairs anything hand-edited or
/// corrupt and removes empty pages, so the app always opens with a valid
/// layout and never shows a page with nothing on it.
///
/// Each format version lives under its own key, newest first in
/// `previousKeys`. With no data under `key`, the newest older layout is
/// migrated and written under `key`; the older data is left untouched as a
/// backup (going back to an older build still finds it).
/// - Version 1 → 2: Shelf, Clipboard and Timer pages became pages holding
///   one Full widget (`Page.init(from:)`).
/// - Version 2 → 3: a separate Shelf and Clipboard become one Shelf &
///   Clipboard (`PageLayout.combiningShelfAndClipboard()`).
@MainActor
@Observable
final class LayoutStore {
    static let key = "notch.layout.v3"
    /// Older formats' keys, newest first.
    static let previousKeys = ["notch.layout.v2", "notch.layout.v1"]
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
        if defaults.data(forKey: Self.key) != nil {
            layout = Self.load(Self.key, from: defaults) ?? .standard
        } else if let older = Self.previousKeys.first(where: { defaults.data(forKey: $0) != nil }) {
            layout = Self.load(older, from: defaults) ?? .standard
            save()
        } else {
            layout = .standard
        }
    }

    /// The layout saved under `key`, migrated to the current version,
    /// repaired and without empty pages, or nil when it can't be decoded
    /// (then the data is copied aside first).
    private static func load(_ key: String, from defaults: UserDefaults) -> PageLayout? {
        guard let data = defaults.data(forKey: key) else { return nil }
        guard var decoded = try? JSONDecoder().decode(PageLayout.self, from: data) else {
            defaults.set(data, forKey: unreadableKey(for: key))
            return nil
        }
        if decoded.version < 3 { decoded = decoded.combiningShelfAndClipboard() }
        return decoded.normalized().removingEmptyPages()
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

    /// Deletes empty pages (keeping the first when every page is empty).
    /// Called when edit mode ends; a no-op when there are none.
    func removeEmptyPages() {
        let pruned = layout.removingEmptyPages()
        if pruned != layout { layout = pruned }
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(layout) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
