import Foundation
import os

/// Brings a user's settings and Gemini key over from the app's old name.
///
/// The app was called Notch, with the bundle id `io.github.mufeezqadri.notch`,
/// so its preferences live in that domain and the Gemini key under the
/// Keychain service `io.github.mufeezqadri.notch.ai`. Mochi has a new bundle id,
/// so on its first launch it would otherwise start from scratch.
///
/// - **Settings** (once): when Mochi has no page layout yet, every key of the
///   old domain is copied into Mochi's own defaults, unchanged (the stored
///   key names such as `notch.layout.v3` are internal and stay). The old
///   domain is read through `cfprefsd`; when that comes back empty (macOS can
///   refuse a domain whose file it has quarantined) the old file is read
///   directly instead.
/// - **Import file** (any launch): a property list the user puts at
///   `~/Library/Application Support/Mochi/import-settings.plist` is copied in
///   the same way, overwriting what is there, and renamed to
///   `import-settings.plist.imported`. It is the way to restore a backup
///   when the old domain can't be read.
/// - **Gemini key** (once): copied from the old Keychain service to Mochi's.
///   macOS may ask once whether Mochi may read the old item; if it is
///   refused or fails, nothing is copied and the user enters the key again.
///
/// Every step is idempotent and guarded by a flag in Mochi's defaults.
struct NotchMigration {
    static let oldDomain = "io.github.mufeezqadri.notch"
    static let oldKeyService = oldDomain + ".ai"
    static let keyAccount = "gemini-api-key"
    /// Set once the settings step is finished (copied, or nothing to copy).
    static let settingsDoneKey = "mochi.migration.settings"
    /// Set once the Gemini key step has run, whatever its outcome.
    static let keyDoneKey = "mochi.migration.geminiKey"
    static let importFileName = "import-settings.plist"
    static let importedSuffix = ".imported"
    /// The keys whose presence means Mochi already has a layout of its own
    /// (`LayoutStore.key` and `LayoutStore.previousKeys`).
    static let layoutKeys = ["notch.layout.v3", "notch.layout.v2", "notch.layout.v1"]
    /// The migration's own flags, never copied from a source.
    static let flagKeys: Set<String> = [settingsDoneKey, keyDoneKey]

    enum Source: Equatable, Sendable {
        case oldDomain, oldFile, importFile
    }

    enum SettingsOutcome: Equatable, Sendable {
        case alreadyDone
        /// Mochi already had a layout, so nothing was copied.
        case alreadyHadLayout
        case copied(Source, keys: Int)
        /// No old settings exist (a new user): done.
        case nothingToMigrate
        /// The old settings exist but couldn't be read; tried again next launch.
        case unreadable
    }

    enum ImportOutcome: Equatable, Sendable {
        case none
        case imported(keys: Int)
        /// The file is there but isn't a readable property list; left in place.
        case unreadable
    }

    enum KeyOutcome: Equatable, Sendable {
        case alreadyDone
        case alreadyPresent
        case copied
        case noOldKey
        /// The old item couldn't be read (prompt denied or cancelled).
        case unreadable
        case writeFailed
    }

    /// Mochi's own defaults.
    let defaults: UserDefaults
    /// The old domain's persistent values (nil or empty when unreadable).
    let readOldDomain: () -> [String: Any]?
    /// The old domain's file, read directly when `readOldDomain` fails.
    let oldFile: URL?
    /// Where a user-supplied backup is picked up.
    let importFile: URL
    let fileManager: FileManager

    init(defaults: UserDefaults,
         readOldDomain: @escaping () -> [String: Any]?,
         oldFile: URL?,
         importFile: URL,
         fileManager: FileManager = .default) {
        self.defaults = defaults
        self.readOldDomain = readOldDomain
        self.oldFile = oldFile
        self.importFile = importFile
        self.fileManager = fileManager
    }

    /// The app's real locations.
    static func live() -> NotchMigration {
        let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library")
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? library.appendingPathComponent("Application Support")
        return NotchMigration(
            defaults: .standard,
            readOldDomain: { UserDefaults.standard.persistentDomain(forName: oldDomain) },
            oldFile: library.appendingPathComponent("Preferences/\(oldDomain).plist"),
            importFile: support.appendingPathComponent("Mochi/\(importFileName)")
        )
    }

    var importedFile: URL {
        importFile.deletingLastPathComponent()
            .appendingPathComponent(importFile.lastPathComponent + Self.importedSuffix)
    }

    // MARK: Settings

    /// Runs the import file, then the one-time copy from the old domain.
    /// Must run before anything reads the defaults (the stores load at init).
    @discardableResult
    func migrateSettings() -> (import: ImportOutcome, settings: SettingsOutcome) {
        let imported = importFileIfPresent()
        return (imported, copyOldDomainOnce())
    }

    @discardableResult
    func importFileIfPresent() -> ImportOutcome {
        guard fileManager.fileExists(atPath: importFile.path) else { return .none }
        guard let values = Self.readPlist(importFile) else { return .unreadable }
        // A layout in the file wins over the one Mochi has: drop Mochi's,
        // so an older format in the file isn't shadowed by a newer key.
        if Self.layoutKeys.contains(where: { values[$0] != nil }) {
            for key in Self.layoutKeys { defaults.removeObject(forKey: key) }
        }
        let count = copy(values)
        defaults.set(true, forKey: Self.settingsDoneKey)
        try? fileManager.removeItem(at: importedFile)
        try? fileManager.moveItem(at: importFile, to: importedFile)
        return .imported(keys: count)
    }

    @discardableResult
    func copyOldDomainOnce() -> SettingsOutcome {
        if defaults.bool(forKey: Self.settingsDoneKey) { return .alreadyDone }
        if Self.layoutKeys.contains(where: { defaults.object(forKey: $0) != nil }) {
            defaults.set(true, forKey: Self.settingsDoneKey)
            return .alreadyHadLayout
        }
        let outcome: SettingsOutcome
        if let values = readOldDomain(), !values.isEmpty {
            outcome = .copied(.oldDomain, keys: copy(values))
        } else if let oldFile, let values = Self.readPlist(oldFile), !values.isEmpty {
            outcome = .copied(.oldFile, keys: copy(values))
        } else if let oldFile, fileManager.fileExists(atPath: oldFile.path) {
            return .unreadable
        } else {
            outcome = .nothingToMigrate
        }
        defaults.set(true, forKey: Self.settingsDoneKey)
        return outcome
    }

    /// Copies every value except the migration's own flags; returns how many.
    private func copy(_ values: [String: Any]) -> Int {
        var count = 0
        for (key, value) in values where !Self.flagKeys.contains(key) {
            defaults.set(value, forKey: key)
            count += 1
        }
        return count
    }

    static func readPlist(_ url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil)
        else { return nil }
        return plist as? [String: Any]
    }

    // MARK: Gemini key

    /// Copies the Gemini key from the old Keychain service once. May show a
    /// Keychain prompt, so the app runs it off the main thread.
    @discardableResult
    static func migrateKey(defaults: UserDefaults, from old: SecretStore, to new: SecretStore) -> KeyOutcome {
        if defaults.bool(forKey: keyDoneKey) { return .alreadyDone }
        defer { defaults.set(true, forKey: keyDoneKey) }
        if (try? new.read()) != nil { return .alreadyPresent }
        let key: String?
        do { key = try old.read() } catch { return .unreadable }
        guard let key else { return .noOldKey }
        return new.write(key) ? .copied : .writeFailed
    }

    static let log = Logger(subsystem: "io.github.mufeezqadri.mochi", category: "migration")
}
