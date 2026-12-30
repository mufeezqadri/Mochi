import Foundation
import Testing
@testable import Mochi

@Suite("Settings export and import")
struct SettingsTransferTests {
    private func tempFile() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("mochi-settings-\(UUID().uuidString).plist")
    }

    @Test("A settings export round-trips without secrets or per-Mac data")
    func roundTrip() throws {
        let source = ScratchDefaults()
        let target = ScratchDefaults()
        let file = tempFile()
        defer {
            source.tearDown()
            target.tearDown()
            try? FileManager.default.removeItem(at: file)
        }

        source.defaults.set(3, forKey: "notch.layout.v3")
        source.defaults.set("dark", forKey: "notch.theme")
        source.defaults.set("https://api.example.com", forKey: "dictation.baseURL")
        source.defaults.set("super-secret", forKey: "some.apiKey")
        source.defaults.set("token-value", forKey: "sync.token")
        source.defaults.set(["private"], forKey: "clipboard.history.v1")
        source.defaults.set(true, forKey: NotchMigration.settingsDoneKey)

        let count = try SettingsTransfer.export(from: source.defaults, to: file)
        #expect(count == 3)

        let read = try #require(SettingsTransfer.read(file))
        #expect(read["notch.layout.v3"] as? Int == 3)
        #expect(read["notch.theme"] as? String == "dark")
        #expect(read["dictation.baseURL"] as? String == "https://api.example.com")
        #expect(read["some.apiKey"] == nil)
        #expect(read["sync.token"] == nil)
        #expect(read["clipboard.history.v1"] == nil)
        #expect(read[NotchMigration.settingsDoneKey] == nil)

        let applied = try SettingsTransfer.importSettings(from: file, into: target.defaults)
        #expect(applied == 3)
        #expect(target.defaults.integer(forKey: "notch.layout.v3") == 3)
        #expect(target.defaults.string(forKey: "notch.theme") == "dark")
        #expect(target.defaults.string(forKey: "dictation.baseURL") == "https://api.example.com")
    }

    @Test("Importing a layout replaces the older layout keys")
    func importReplacesLayout() throws {
        let target = ScratchDefaults()
        let file = tempFile()
        defer {
            target.tearDown()
            try? FileManager.default.removeItem(at: file)
        }

        target.defaults.set(1, forKey: "notch.layout.v1")
        target.defaults.set(2, forKey: "notch.layout.v2")
        target.defaults.set("kept", forKey: "notch.theme")

        let incoming: [String: Any] = ["notch.layout.v3": 3]
        let data = try PropertyListSerialization.data(fromPropertyList: incoming, format: .binary, options: 0)
        try data.write(to: file)

        let count = try SettingsTransfer.importSettings(from: file, into: target.defaults)
        #expect(count == 1)
        #expect(target.defaults.integer(forKey: "notch.layout.v3") == 3)
        #expect(target.defaults.object(forKey: "notch.layout.v1") == nil)
        #expect(target.defaults.object(forKey: "notch.layout.v2") == nil)
        // Settings the file doesn't mention are left alone.
        #expect(target.defaults.string(forKey: "notch.theme") == "kept")
    }

    @Test("A file that isn't a property list is refused")
    func unreadable() throws {
        let target = ScratchDefaults()
        let file = tempFile()
        defer {
            target.tearDown()
            try? FileManager.default.removeItem(at: file)
        }
        try Data("not a plist".utf8).write(to: file)

        #expect(throws: SettingsTransfer.Failure.self) {
            try SettingsTransfer.importSettings(from: file, into: target.defaults)
        }
    }
}
