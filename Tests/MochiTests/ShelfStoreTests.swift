import Foundation
import Testing
@testable import Mochi

@Suite("ShelfStore")
@MainActor
final class ShelfStoreTests {
    let scratch = ScratchDefaults()
    let dir: URL
    let a: URL, b: URL

    init() throws {
        dir = try makeTemporaryDirectory()
        a = dir.appendingPathComponent("a.txt")
        b = dir.appendingPathComponent("b folder", isDirectory: true)
        try "A".write(to: a, atomically: true, encoding: .utf8)
        try FileManager.default.createDirectory(at: b, withIntermediateDirectories: true)
    }

    isolated deinit {
        removeTemporaryDirectory(dir)
        scratch.tearDown()
    }

    private func makeStore() -> ShelfStore {
        ShelfStore(defaults: scratch.defaults, makesThumbnails: false)
    }

    private func paths(_ store: ShelfStore) -> [String] {
        store.items.map { realPath($0.url) }
    }

    @Test("Adds file URLs in order, with names")
    func add() {
        let store = makeStore()
        store.add([a, b])
        #expect(store.items.map(\.url) == [a, b])
        #expect(store.items.map(\.name) == ["a.txt", "b folder"])
        #expect(store.items[0].id == a)
    }

    @Test("Dedupes repeats, also within one drop")
    func dedupe() {
        let store = makeStore()
        store.add([a, a])
        store.add([a, b])
        #expect(store.items.map(\.url) == [a, b])
    }

    @Test("Ignores non-file URLs")
    func nonFile() {
        let store = makeStore()
        store.add([URL(string: "https://example.com/file.zip")!, a])
        #expect(store.items.map(\.url) == [a])
    }

    @Test("Remove and clear")
    func removeAndClear() {
        let store = makeStore()
        store.add([a, b])
        store.remove(store.items[0])
        #expect(store.items.map(\.url) == [b])
        store.clear()
        #expect(store.items.isEmpty)
        #expect(store.thumbnails.isEmpty)
        // Persisted as empty too.
        #expect(makeStore().items.isEmpty)
    }

    @Test("Bookmarks round trip through defaults")
    func persistence() {
        let store = makeStore()
        store.add([a, b])
        let reloaded = makeStore()
        #expect(paths(reloaded) == [realPath(a), realPath(b)])
    }

    @Test("Bookmarks follow a renamed file")
    func followsRename() throws {
        let store = makeStore()
        store.add([a])
        let moved = dir.appendingPathComponent("renamed.txt")
        try FileManager.default.moveItem(at: a, to: moved)
        let reloaded = makeStore()
        #expect(paths(reloaded) == [realPath(moved)])
    }

    @Test("Missing files are dropped on load")
    func missingDropped() throws {
        let store = makeStore()
        store.add([a, b])
        try FileManager.default.removeItem(at: a)
        let reloaded = makeStore()
        #expect(paths(reloaded) == [realPath(b)])
    }

    @Test("Garbage in defaults is skipped")
    func garbage() {
        scratch.defaults.set([Data("nope".utf8)], forKey: "shelf.bookmarks")
        #expect(makeStore().items.isEmpty)
        scratch.defaults.set("not an array", forKey: "shelf.bookmarks")
        #expect(makeStore().items.isEmpty)
    }

    @Test("image(for:) falls back to the workspace icon")
    func iconFallback() {
        let store = makeStore()
        store.add([a])
        #expect(store.image(for: store.items[0]).size.width > 0)
    }
}
