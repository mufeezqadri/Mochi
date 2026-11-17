import Foundation
import Testing
@testable import Notch

@Suite("LayoutStore")
@MainActor
final class LayoutStoreTests {
    let scratch = ScratchDefaults()

    isolated deinit { scratch.tearDown() }

    private func makeStore() -> LayoutStore { LayoutStore(defaults: scratch.defaults) }

    private func widget(_ kind: WidgetKind, _ size: WidgetSize, _ column: Int, _ row: Int = 0, id: UUID = UUID()) -> WidgetItem {
        WidgetItem(id: id, kind: kind, size: size, position: GridPosition(column: column, row: row), apps: [])
    }

    private func save(_ layout: PageLayout) throws {
        scratch.defaults.set(try JSONEncoder().encode(layout), forKey: LayoutStore.key)
    }

    @Test func firstLaunchIsStandard() {
        #expect(makeStore().layout == .standard)
    }

    @Test func roundTrips() throws {
        let store = makeStore()
        try store.update { try $0.addPage(name: "Extra", symbol: "star", content: .widgets([])) }
        #expect(store.layout.pages.count == 5)
        #expect(makeStore().layout == store.layout)
    }

    @Test func corruptDataFallsBack() {
        scratch.defaults.set(Data("nope".utf8), forKey: LayoutStore.key)
        #expect(makeStore().layout == .standard)
    }

    @Test func corruptDataIsKeptAside() throws {
        let bad = Data("nope".utf8)
        scratch.defaults.set(bad, forKey: LayoutStore.key)
        let store = makeStore()
        #expect(scratch.defaults.data(forKey: LayoutStore.unreadableKey) == bad)
        // The first edit overwrites the layout but not the copy.
        try store.update { try $0.addPage(name: "X", symbol: "star", content: .widgets([])) }
        #expect(scratch.defaults.data(forKey: LayoutStore.key) != bad)
        #expect(scratch.defaults.data(forKey: LayoutStore.unreadableKey) == bad)
    }

    @Test func readableDataIsNotCopied() throws {
        try save(.standard)
        _ = makeStore()
        #expect(scratch.defaults.data(forKey: LayoutStore.unreadableKey) == nil)
    }

    @Test func shrunkAppShortcutsSurviveReload() throws {
        let store = makeStore()
        var widgetID: WidgetItem.ID?
        let apps = (0..<6).map { AppRef(bundleID: "b\($0)", path: "/p\($0)", name: "n\($0)") }
        try store.update { layout in
            let page = try layout.addPage(name: "Apps", symbol: "star", content: .widgets([]))
            let id = try layout.addWidget(.appShortcuts, size: .large, to: page)
            layout.setApps(apps, for: id)
            try layout.resizeWidget(id, to: .small)
            widgetID = id
        }
        let id = try #require(widgetID)
        let reloaded = makeStore()
        try reloaded.update { try $0.resizeWidget(id, to: .large) }
        let item = reloaded.layout.pages.compactMap { page -> WidgetItem? in
            guard case .widgets(let items) = page.content else { return nil }
            return items.first { $0.id == id }
        }.first
        #expect(item?.apps == apps)
    }

    @Test func repairsOnLoad() throws {
        let home = Page(id: UUID(), name: "Home", symbol: "star", content: .widgets([
            widget(.nowPlaying, .extraLarge, 0), widget(.glance, .tall, 1),
        ]))
        let timerA = Page(id: UUID(), name: "T1", symbol: "timer", content: .feature(.timer))
        let timerB = Page(id: UUID(), name: "T2", symbol: "timer", content: .feature(.timer))
        let saved = PageLayout(pages: [home, timerA, timerB])
        try save(saved)
        let loaded = makeStore().layout
        #expect(loaded == saved.normalized())
        #expect(loaded.pages.count == 2)
    }

    @Test func duplicateIDsRepairedOnLoad() throws {
        let shared = UUID()
        let p1 = Page(id: shared, name: "A", symbol: "star", content: .widgets([widget(.clock, .small, 0, id: shared)]))
        let p2 = Page(id: shared, name: "B", symbol: "star", content: .widgets([widget(.battery, .small, 0, id: shared)]))
        try save(PageLayout(pages: [p1, p2]))
        let loaded = makeStore().layout
        #expect(Set(loaded.pages.map(\.id)).count == 2)
        #expect(loaded.pages[0].id == shared)
    }

    @Test func unknownWidgetKindDropped() throws {
        let json = String(decoding: try JSONEncoder().encode(PageLayout.standard), as: UTF8.self)
            .replacingOccurrences(of: "\"nowPlaying\"", with: "\"weather\"")
        scratch.defaults.set(Data(json.utf8), forKey: LayoutStore.key)
        let layout = makeStore().layout
        guard case .widgets(let items) = layout.pages[0].content else { Issue.record("Home must be widgets"); return }
        #expect(items.map(\.kind) == [.glance])
        #expect(layout.pages.count == 4)
    }

    @Test func failedUpdateChangesNothing() throws {
        let store = makeStore()
        try store.update { try $0.removePage($0.pages[1].id); try $0.removePage($0.pages[1].id); try $0.removePage($0.pages[1].id) }
        let before = scratch.defaults.data(forKey: LayoutStore.key)
        let snapshot = store.layout
        #expect(throws: LayoutError.lastPage) {
            try store.update { try $0.removePage($0.pages[0].id) }
        }
        #expect(store.layout == snapshot)
        #expect(scratch.defaults.data(forKey: LayoutStore.key) == before)
    }

    @Test func failedMidwayUpdateRollsBack() {
        let store = makeStore()
        #expect(throws: LayoutError.lastPage) {
            try store.update {
                try $0.addPage(name: "X", symbol: "star", content: .widgets([]))
                throw LayoutError.lastPage
            }
        }
        #expect(store.layout == .standard)
    }

    @Test func resetRestoresStandard() throws {
        let store = makeStore()
        try store.update { try $0.addPage(name: "X", symbol: "star", content: .widgets([])) }
        store.reset()
        #expect(store.layout == .standard)
        #expect(makeStore().layout == .standard)
    }
}
