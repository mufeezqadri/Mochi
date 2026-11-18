import Foundation
import os

/// Keeps a copy of Mochi's settings (pages, widgets, shortcuts, recorder and
/// pill choices) in `~/Library/Application Support/Mochi/settings.plist`.
///
/// `UserDefaults` is the source of truth. The copy only matters when macOS's
/// preferences service stops saving (it can, for example after the
/// preferences file picks up a quarantine flag): the values then live only
/// in memory and are gone at the next launch. At launch, `restore()` puts
/// back every value the defaults lost; on a healthy Mac it finds nothing to do.
@MainActor
final class SettingsBackup {
    static let log = Logger(subsystem: "io.github.mufeezqadri.mochi", category: "settings")

    let defaults: UserDefaults
    let file: URL
    private let delay: Duration
    private var observer: NSObjectProtocol?
    private var pending: Task<Void, Never>?

    init(defaults: UserDefaults, file: URL, delay: Duration = .seconds(1)) {
        self.defaults = defaults
        self.file = file
        self.delay = delay
    }

    static func live() -> SettingsBackup {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return SettingsBackup(defaults: .standard, file: support.appendingPathComponent("Mochi/settings.plist"))
    }

    // MARK: Restore

    /// Puts back every saved value the defaults no longer have. Values the
    /// defaults do have are left alone. Returns the restored keys.
    @discardableResult
    func restore() -> [String] {
        guard let saved = Self.read(file) else { return [] }
        var restored: [String] = []
        for (key, value) in saved where defaults.object(forKey: key) == nil {
            defaults.set(value, forKey: key)
            restored.append(key)
        }
        return restored.sorted()
    }

    // MARK: Save

    /// Mochi's own values: everything the defaults hold except what every
    /// app inherits from macOS (language, appearance, launch arguments) or
    /// comes from registered fallbacks, unless the app changed it.
    func snapshot() -> [String: Any] {
        var values = defaults.dictionaryRepresentation()
        let inherited = [
            Self.inheritedFromMacOS(),
            defaults.volatileDomain(forName: UserDefaults.argumentDomain),
            defaults.volatileDomain(forName: UserDefaults.registrationDomain),
        ]
        for (key, value) in values {
            let fromElsewhere = inherited.contains { domain in
                guard let other = domain[key] else { return false }
                return (other as AnyObject).isEqual(value)
            }
            if fromElsewhere { values[key] = nil }
        }
        return values
    }

    /// Writes the snapshot (atomically, so a crash never leaves half a file).
    func save() throws {
        let data = try PropertyListSerialization.data(fromPropertyList: snapshot(), format: .binary, options: 0)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
    }

    /// Saves a moment after each change (changes come in bursts).
    func start() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: defaults, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleSave() }
        }
    }

    /// Saves now (at quit).
    func flush() {
        pending?.cancel()
        pending = nil
        do { try save() } catch { Self.log.error("Settings backup failed: \(error.localizedDescription, privacy: .public)") }
    }

    private func scheduleSave() {
        pending?.cancel()
        pending = Task { [weak self, delay] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }

    /// What an empty settings store sees: only what macOS supplies. Read
    /// from a never-written suite in the temporary folder (no file is made).
    static func inheritedFromMacOS() -> [String: Any] {
        let name = FileManager.default.temporaryDirectory
            .appendingPathComponent("mochi-empty-\(UUID().uuidString)").path
        guard let empty = UserDefaults(suiteName: name) else { return [:] }
        return empty.dictionaryRepresentation()
    }

    static func read(_ url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
    }
}
