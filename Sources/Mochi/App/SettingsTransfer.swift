import Foundation

/// Exports and imports Mochi's settings as a property list.
///
/// `UserDefaults` is the source of truth, so a backup is just its dictionary.
/// Secrets (API keys) are never in the defaults — they live in the Keychain —
/// but any key that looks like a secret is filtered out too, so an old or
/// unusual build cannot leak one through an export file.
enum SettingsTransfer {
    /// Keys that are data rather than settings, or whose values should not
    /// travel between Macs.
    static let privateKeys: Set<String> = [
        "clipboard.history.v1",
        "notch.weather.cache",
        "speech.handy.lastID",
        "speech.superwhisper.lastDate",
    ]

    /// Fragments that mark a value as a secret.
    static let secretFragments = [
        "apikey", "api_key", "secret", "token", "password", "credential",
    ]

    /// Writes `defaults` to `url` as a binary property list and returns how
    /// many settings were written.
    @discardableResult
    static func export(from defaults: UserDefaults, to url: URL) throws -> Int {
        let values = exportableValues(from: defaults)
        let data = try PropertyListSerialization.data(
            fromPropertyList: values, format: .binary, options: 0
        )
        try data.write(to: url, options: .atomic)
        return values.count
    }

    /// Applies the settings in `url` to `defaults` and returns how many were
    /// applied. A layout in the file wins over the one already there, so an
    /// older format is not shadowed by a newer key.
    @discardableResult
    static func importSettings(from url: URL, into defaults: UserDefaults) throws -> Int {
        guard let values = read(url) else { throw Failure.unreadable }
        if NotchMigration.layoutKeys.contains(where: { values[$0] != nil }) {
            for key in NotchMigration.layoutKeys { defaults.removeObject(forKey: key) }
        }
        var count = 0
        for (key, value) in values where !isPrivate(key) {
            defaults.set(value, forKey: key)
            count += 1
        }
        return count
    }

    static func read(_ url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil)
        else { return nil }
        return plist as? [String: Any]
    }

    /// Only the values worth backing up: what the app changed, minus secrets
    /// and data that the app regenerates or that belongs to this Mac alone.
    static func exportableValues(from defaults: UserDefaults) -> [String: Any] {
        var values = defaults.dictionaryRepresentation()
        let inherited: [[String: Any]] = [
            inheritedFromMacOS(),
            defaults.volatileDomain(forName: UserDefaults.argumentDomain),
            defaults.volatileDomain(forName: UserDefaults.registrationDomain),
        ]
        for (key, value) in values {
            let fromElsewhere = inherited.contains { domain in
                guard let other = domain[key] else { return false }
                return (other as AnyObject).isEqual(value)
            }
            if fromElsewhere || isPrivate(key) { values[key] = nil }
        }
        return values
    }

    /// What an empty settings store sees: only what macOS supplies.
    private static func inheritedFromMacOS() -> [String: Any] {
        let name = FileManager.default.temporaryDirectory
            .appendingPathComponent("mochi-settings-empty-\(UUID().uuidString)").path
        guard let empty = UserDefaults(suiteName: name) else { return [:] }
        return empty.dictionaryRepresentation()
    }

    static func isPrivate(_ key: String) -> Bool {
        if privateKeys.contains(key) || NotchMigration.flagKeys.contains(key) {
            return true
        }
        let lowered = key.lowercased()
        return secretFragments.contains { lowered.contains($0) }
    }

    enum Failure: LocalizedError {
        case unreadable

        var errorDescription: String? {
            switch self {
            case .unreadable: "The file isn't a Mochi settings file."
            }
        }
    }
}
