import Foundation
import Testing
@testable import Mochi

/// A Keychain stand-in whose read always fails (a denied or cancelled prompt).
private final class DeniedSecretStore: SecretStore, @unchecked Sendable {
    struct Denied: Error {}
    private(set) var writes = 0
    func read() throws -> String? { throw Denied() }
    func write(_ value: String?) -> Bool { writes += 1; return true }
}

/// Settings and the Gemini key coming over from the app's old name (Notch).
/// Every test uses a scratch defaults suite for Mochi's domain, closures or
/// temporary files for the old one and in-memory secrets, so neither real
/// domain nor the Keychain is touched.
@Suite("Migration from Notch")
@MainActor
struct NotchMigrationTests {
    /// A scratch Mochi domain, a temporary folder, and a migration over them.
    private final class Fixture {
        let scratch = ScratchDefaults()
        let folder: URL
        var oldDomain: [String: Any]?
        var defaults: UserDefaults { scratch.defaults }
        var oldFile: URL { folder.appendingPathComponent("io.github.mufeezqadri.notch.plist") }
        var importFile: URL { folder.appendingPathComponent("Mochi/import-settings.plist") }

        init(oldDomain: [String: Any]? = nil) throws {
            folder = try makeTemporaryDirectory()
            self.oldDomain = oldDomain
        }

        var migration: NotchMigration {
            NotchMigration(defaults: defaults, readOldDomain: { [oldDomain] in oldDomain },
                           oldFile: oldFile, importFile: importFile)
        }

        func write(_ values: [String: Any], to url: URL) throws {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
            try data.write(to: url)
        }

        func tearDown() {
            scratch.tearDown()
            removeTemporaryDirectory(folder)
        }
    }

    /// What the user's Notch domain held (shapes match the real backup).
    private static let oldValues: [String: Any] = [
        "notch.layout.v3": Data(#"{"pages":[],"version":3}"#.utf8),
        "notch.layout.v2": Data(#"{"pages":[],"version":2}"#.utf8),
        "shelf.bookmarks": [Data([1, 2, 3])],
        "clipboard.history.v1": Data("[]".utf8),
        "notch.pill.placement": Data(#"{"x":1189.6,"y":40}"#.utf8),
        "notch.ai.brain": "automatic",
        "notch.recorder.microphone": false,
        "notch.recorder.askedScreen": true,
        "speech.handy.lastID": 58,
    ]

    private func expectCopied(_ defaults: UserDefaults) {
        #expect(defaults.data(forKey: "notch.layout.v3") == Self.oldValues["notch.layout.v3"] as? Data)
        #expect(defaults.data(forKey: "notch.layout.v2") == Self.oldValues["notch.layout.v2"] as? Data)
        #expect(defaults.array(forKey: "shelf.bookmarks") as? [Data] == [Data([1, 2, 3])])
        #expect(defaults.data(forKey: "clipboard.history.v1") == Data("[]".utf8))
        #expect(defaults.data(forKey: "notch.pill.placement") == Self.oldValues["notch.pill.placement"] as? Data)
        #expect(defaults.string(forKey: "notch.ai.brain") == "automatic")
        #expect(defaults.object(forKey: "notch.recorder.microphone") as? Bool == false)
        #expect(defaults.bool(forKey: "notch.recorder.askedScreen"))
        #expect(defaults.integer(forKey: "speech.handy.lastID") == 58)
    }

    // MARK: Settings from the old domain

    @Test("Every key of the old domain is copied, names unchanged, and the flag is set")
    func copiesOldDomain() throws {
        let fixture = try Fixture(oldDomain: Self.oldValues)
        defer { fixture.tearDown() }
        let outcome = fixture.migration.copyOldDomainOnce()
        #expect(outcome == .copied(.oldDomain, keys: Self.oldValues.count))
        expectCopied(fixture.defaults)
        #expect(fixture.defaults.bool(forKey: NotchMigration.settingsDoneKey))
    }

    @Test("It runs once: a second launch copies nothing, even if the old domain changed")
    func runsOnce() throws {
        let fixture = try Fixture(oldDomain: Self.oldValues)
        defer { fixture.tearDown() }
        fixture.migration.copyOldDomainOnce()
        fixture.defaults.set("apple", forKey: "notch.ai.brain")
        fixture.oldDomain = ["notch.ai.brain": "gemini"]
        #expect(fixture.migration.copyOldDomainOnce() == .alreadyDone)
        #expect(fixture.defaults.string(forKey: "notch.ai.brain") == "apple")
    }

    @Test("A Mochi that already has a layout keeps it; nothing is copied", arguments: NotchMigration.layoutKeys)
    func keepsExistingLayout(key: String) throws {
        let fixture = try Fixture(oldDomain: Self.oldValues)
        defer { fixture.tearDown() }
        fixture.defaults.set(Data("mine".utf8), forKey: key)
        #expect(fixture.migration.copyOldDomainOnce() == .alreadyHadLayout)
        #expect(fixture.defaults.data(forKey: key) == Data("mine".utf8))
        #expect(fixture.defaults.object(forKey: "shelf.bookmarks") == nil)
        #expect(fixture.defaults.bool(forKey: NotchMigration.settingsDoneKey))
    }

    @Test("The layout keys are the layout store's")
    func layoutKeysMatchStore() {
        #expect(NotchMigration.layoutKeys == [LayoutStore.key] + LayoutStore.previousKeys)
    }

    @Test("Other Mochi values without a layout are overwritten by the old ones")
    func oldValuesWinWithoutLayout() throws {
        let fixture = try Fixture(oldDomain: Self.oldValues)
        defer { fixture.tearDown() }
        fixture.defaults.set("gemini", forKey: "notch.ai.brain")
        fixture.migration.copyOldDomainOnce()
        #expect(fixture.defaults.string(forKey: "notch.ai.brain") == "automatic")
    }

    @Test("The migration's own flags are never copied from a source")
    func flagsNotCopied() throws {
        var values = Self.oldValues
        values[NotchMigration.keyDoneKey] = true
        let fixture = try Fixture(oldDomain: values)
        defer { fixture.tearDown() }
        #expect(fixture.migration.copyOldDomainOnce() == .copied(.oldDomain, keys: Self.oldValues.count))
        #expect(fixture.defaults.object(forKey: NotchMigration.keyDoneKey) == nil)
    }

    @Test("When cfprefsd refuses the old domain, the old file is read directly")
    func fallsBackToOldFile() throws {
        let fixture = try Fixture(oldDomain: nil)
        defer { fixture.tearDown() }
        try fixture.write(Self.oldValues, to: fixture.oldFile)
        #expect(fixture.migration.copyOldDomainOnce() == .copied(.oldFile, keys: Self.oldValues.count))
        expectCopied(fixture.defaults)
        #expect(FileManager.default.fileExists(atPath: fixture.oldFile.path))   // left alone
    }

    @Test("An old domain that reads as empty also falls back to the file")
    func emptyDomainFallsBack() throws {
        let fixture = try Fixture(oldDomain: [:])
        defer { fixture.tearDown() }
        try fixture.write(Self.oldValues, to: fixture.oldFile)
        #expect(fixture.migration.copyOldDomainOnce() == .copied(.oldFile, keys: Self.oldValues.count))
    }

    @Test("Old settings that exist but can't be read are tried again next launch")
    func unreadableRetries() throws {
        let fixture = try Fixture(oldDomain: nil)
        defer { fixture.tearDown() }
        try Data("not a plist".utf8).write(to: fixture.oldFile)
        #expect(fixture.migration.copyOldDomainOnce() == .unreadable)
        #expect(!fixture.defaults.bool(forKey: NotchMigration.settingsDoneKey))
        try fixture.write(Self.oldValues, to: fixture.oldFile)
        #expect(fixture.migration.copyOldDomainOnce() == .copied(.oldFile, keys: Self.oldValues.count))
    }

    @Test("A new user with no old settings is done at once")
    func nothingToMigrate() throws {
        let fixture = try Fixture(oldDomain: nil)
        defer { fixture.tearDown() }
        #expect(fixture.migration.copyOldDomainOnce() == .nothingToMigrate)
        #expect(fixture.defaults.bool(forKey: NotchMigration.settingsDoneKey))
        #expect(fixture.defaults.object(forKey: "notch.layout.v3") == nil)
    }

    @Test("The copied layout loads in the layout store")
    func layoutLoadsAfterCopy() throws {
        let layout = PageLayout.standard
        let data = try JSONEncoder().encode(layout)
        let fixture = try Fixture(oldDomain: ["notch.layout.v3": data])
        defer { fixture.tearDown() }
        fixture.migration.copyOldDomainOnce()
        #expect(LayoutStore(defaults: fixture.defaults).layout == layout.normalized().removingEmptyPages())
    }

    // MARK: Import file

    @Test("An import file is copied over, its layout wins, and it is renamed .imported")
    func importsFile() throws {
        let fixture = try Fixture()
        defer { fixture.tearDown() }
        fixture.defaults.set(Data("mine".utf8), forKey: "notch.layout.v3")
        fixture.defaults.set(true, forKey: NotchMigration.settingsDoneKey)
        var values = Self.oldValues
        values["notch.layout.v3"] = nil   // only an older layout format in the file
        try fixture.write(values, to: fixture.importFile)

        #expect(fixture.migration.importFileIfPresent() == .imported(keys: values.count))
        #expect(fixture.defaults.object(forKey: "notch.layout.v3") == nil)   // so v2 loads
        #expect(fixture.defaults.data(forKey: "notch.layout.v2") == Self.oldValues["notch.layout.v2"] as? Data)
        #expect(fixture.defaults.string(forKey: "notch.ai.brain") == "automatic")
        #expect(!FileManager.default.fileExists(atPath: fixture.importFile.path))
        #expect(FileManager.default.fileExists(atPath: fixture.migration.importedFile.path))
        #expect(fixture.migration.importedFile.lastPathComponent == "import-settings.plist.imported")
        // Once renamed, the next launch has nothing to import.
        #expect(fixture.migration.importFileIfPresent() == .none)
    }

    @Test("An import file without a layout leaves Mochi's layout alone")
    func importWithoutLayout() throws {
        let fixture = try Fixture()
        defer { fixture.tearDown() }
        fixture.defaults.set(Data("mine".utf8), forKey: "notch.layout.v3")
        try fixture.write(["notch.ai.brain": "gemini"], to: fixture.importFile)
        #expect(fixture.migration.importFileIfPresent() == .imported(keys: 1))
        #expect(fixture.defaults.data(forKey: "notch.layout.v3") == Data("mine".utf8))
        #expect(fixture.defaults.string(forKey: "notch.ai.brain") == "gemini")
    }

    @Test("A second import replaces an earlier .imported file")
    func importTwice() throws {
        let fixture = try Fixture()
        defer { fixture.tearDown() }
        try fixture.write(["speech.handy.lastID": 1], to: fixture.importFile)
        fixture.migration.importFileIfPresent()
        try fixture.write(["speech.handy.lastID": 2], to: fixture.importFile)
        #expect(fixture.migration.importFileIfPresent() == .imported(keys: 1))
        #expect(fixture.defaults.integer(forKey: "speech.handy.lastID") == 2)
        #expect(NotchMigration.readPlist(fixture.migration.importedFile)?["speech.handy.lastID"] as? Int == 2)
    }

    @Test("An unreadable import file is left where it is and changes nothing")
    func unreadableImport() throws {
        let fixture = try Fixture()
        defer { fixture.tearDown() }
        try FileManager.default.createDirectory(at: fixture.importFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("nope".utf8).write(to: fixture.importFile)
        #expect(fixture.migration.importFileIfPresent() == .unreadable)
        #expect(FileManager.default.fileExists(atPath: fixture.importFile.path))
        #expect(!fixture.defaults.bool(forKey: NotchMigration.settingsDoneKey))
    }

    @Test("A launch imports the file first, so the old domain isn't copied over it")
    func importThenOldDomain() throws {
        let fixture = try Fixture(oldDomain: ["notch.ai.brain": "apple"])
        defer { fixture.tearDown() }
        try fixture.write(Self.oldValues, to: fixture.importFile)
        let outcome = fixture.migration.migrateSettings()
        #expect(outcome.import == .imported(keys: Self.oldValues.count))
        #expect(outcome.settings == .alreadyDone)
        expectCopied(fixture.defaults)
    }

    @Test("The live migration reads the real old domain and picks up the import file in Application Support/Mochi")
    func liveLocations() {
        let live = NotchMigration.live()
        #expect(live.oldFile?.path.hasSuffix("Library/Preferences/io.github.mufeezqadri.notch.plist") == true)
        #expect(live.importFile.path.hasSuffix("Library/Application Support/Mochi/import-settings.plist"))
        #expect(NotchMigration.oldKeyService == "io.github.mufeezqadri.notch.ai")
    }

    // MARK: Gemini key

    @Test("The key is copied from the old service once")
    func copiesKey() throws {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        let old = MemorySecretStore("AIza-old-key")
        let new = MemorySecretStore()
        #expect(NotchMigration.migrateKey(defaults: scratch.defaults, from: old, to: new) == .copied)
        #expect(new.stored == "AIza-old-key")
        #expect(old.stored == "AIza-old-key")   // the old item is left alone
        #expect(scratch.defaults.bool(forKey: NotchMigration.keyDoneKey))
        let reads = old.reads
        #expect(NotchMigration.migrateKey(defaults: scratch.defaults, from: old, to: new) == .alreadyDone)
        #expect(old.reads == reads)   // no second Keychain prompt
    }

    @Test("A key Mochi already has is kept, and the old item isn't read")
    func keepsExistingKey() {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        let old = MemorySecretStore("old")
        let new = MemorySecretStore("new")
        #expect(NotchMigration.migrateKey(defaults: scratch.defaults, from: old, to: new) == .alreadyPresent)
        #expect(new.stored == "new")
        #expect(old.reads == 0)
    }

    @Test("A denied read leaves things as they are and isn't asked again")
    func deniedRead() {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        let old = DeniedSecretStore()
        let new = MemorySecretStore()
        #expect(NotchMigration.migrateKey(defaults: scratch.defaults, from: old, to: new) == .unreadable)
        #expect(new.stored == nil)
        #expect(scratch.defaults.bool(forKey: NotchMigration.keyDoneKey))
        #expect(NotchMigration.migrateKey(defaults: scratch.defaults, from: old, to: new) == .alreadyDone)
    }

    @Test("No old key, or a refused write, still finishes the step")
    func noKeyOrWriteFailure() {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        #expect(NotchMigration.migrateKey(defaults: scratch.defaults, from: MemorySecretStore(), to: MemorySecretStore()) == .noOldKey)

        let other = ScratchDefaults()
        defer { other.tearDown() }
        let refusing = MemorySecretStore()
        refusing.accepts = false
        #expect(NotchMigration.migrateKey(defaults: other.defaults, from: MemorySecretStore("k"), to: refusing) == .writeFailed)
        #expect(other.defaults.bool(forKey: NotchMigration.keyDoneKey))
    }

    @Test("A copied key shows up in the pill's settings after the cache is dropped")
    func pillSeesCopiedKey() {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        let new = MemorySecretStore()
        let settings = PillSettings(defaults: scratch.defaults, secrets: new)
        #expect(settings.geminiKey == nil)   // read (and cached) before the copy lands
        NotchMigration.migrateKey(defaults: scratch.defaults, from: MemorySecretStore("AIza-old-key"), to: new)
        settings.forgetCachedKey()
        #expect(settings.geminiKey == "AIza-old-key")
    }

    @Test("Mochi's Keychain item uses its own service, not Notch's")
    func keychainNames() {
        let store = KeychainSecretStore()
        #expect(store.account == NotchMigration.keyAccount)
        #expect(store.service.hasSuffix(".ai"))
        #expect(store.service != NotchMigration.oldKeyService)
    }
}
