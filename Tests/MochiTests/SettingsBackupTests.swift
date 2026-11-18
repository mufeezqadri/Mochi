import Foundation
import Testing
@testable import Mochi

@MainActor
struct SettingsBackupTests {
    private func backup(_ scratch: ScratchDefaults, folder: URL) -> SettingsBackup {
        SettingsBackup(defaults: scratch.defaults, file: folder.appendingPathComponent("Mochi/settings.plist"), delay: .milliseconds(10))
    }

    @Test func savesAndRestoresWhatTheDefaultsLost() throws {
        let folder = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(folder) }
        let first = ScratchDefaults()
        defer { first.tearDown() }
        first.defaults.set(Data([1, 2, 3]), forKey: LayoutStore.key)
        first.defaults.set(true, forKey: "recorder.cameraOn")
        try backup(first, folder: folder).save()

        // Next launch: the preferences service kept nothing.
        let second = ScratchDefaults()
        defer { second.tearDown() }
        let restored = backup(second, folder: folder).restore()
        #expect(restored.contains(LayoutStore.key))
        #expect(restored.contains("recorder.cameraOn"))
        #expect(second.defaults.data(forKey: LayoutStore.key) == Data([1, 2, 3]))
        #expect(second.defaults.bool(forKey: "recorder.cameraOn"))
    }

    @Test func leavesValuesTheDefaultsStillHave() throws {
        let folder = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(folder) }
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        scratch.defaults.set("old", forKey: "mochi.test.value")
        let store = backup(scratch, folder: folder)
        try store.save()
        scratch.defaults.set("new", forKey: "mochi.test.value")
        #expect(store.restore().isEmpty)
        #expect(scratch.defaults.string(forKey: "mochi.test.value") == "new")
    }

    @Test func noFileRestoresNothing() throws {
        let folder = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(folder) }
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        #expect(backup(scratch, folder: folder).restore().isEmpty)
    }

    @Test func leavesOutMacOSAndRegisteredValues() throws {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        scratch.defaults.register(defaults: ["mochi.test.registered": 5])
        scratch.defaults.set(7, forKey: "mochi.test.changed")
        let snapshot = SettingsBackup(defaults: scratch.defaults, file: URL(fileURLWithPath: "/dev/null")).snapshot()
        #expect(snapshot["mochi.test.changed"] as? Int == 7)
        #expect(snapshot["mochi.test.registered"] == nil)
        // The global domain (language, appearance) isn't Mochi's to keep.
        #expect(snapshot["AppleLanguages"] == nil)
    }

    @Test func savesShortlyAfterAChange() async throws {
        let folder = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(folder) }
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        let store = backup(scratch, folder: folder)
        store.start()
        scratch.defaults.set("hello", forKey: "mochi.test.later")
        let saved = await waitUntil { SettingsBackup.read(store.file)?["mochi.test.later"] as? String == "hello" }
        #expect(saved)
    }
}
