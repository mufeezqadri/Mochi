import Foundation
import Testing
@testable import Mochi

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
        try store.update {
            try $0.addPage(name: "Extra", symbol: "star", widgets: [self.widget(.clock, .small, 0)])
        }
        #expect(store.layout.pages.count == 4)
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
        try store.update { try $0.addPage(name: "X", symbol: "star", widgets: []) }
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
            let page = try layout.addPage(name: "Apps", symbol: "star", widgets: [])
            let id = try layout.addWidget(.appShortcuts, size: .large, to: page)
            layout.setApps(apps, for: id)
            try layout.resizeWidget(id, to: .small)
            widgetID = id
        }
        let id = try #require(widgetID)
        let reloaded = makeStore()
        try reloaded.update { try $0.resizeWidget(id, to: .large) }
        let item = reloaded.layout.widget(id)
        #expect(item?.apps == apps)
    }

    @Test func repairsOnLoad() throws {
        let home = Page(id: UUID(), name: "Home", symbol: "star", widgets: [
            widget(.nowPlaying, .extraLarge, 0), widget(.glance, .tall, 1),
        ])
        let clipA = Page.fullPage(id: UUID(), kind: .clipboard)
        let clipB = Page.fullPage(id: UUID(), kind: .clipboard)
        let saved = PageLayout(pages: [home, clipA, clipB])
        try save(saved)
        let loaded = makeStore().layout
        // The second Clipboard is dropped, and then its empty page.
        #expect(loaded == saved.normalized().removingEmptyPages())
        #expect(loaded.pages.map(\.widgets.count) == [1, 1])
    }

    @Test func duplicateIDsRepairedOnLoad() throws {
        let shared = UUID()
        let p1 = Page(id: shared, name: "A", symbol: "star", widgets: [widget(.clock, .small, 0, id: shared)])
        let p2 = Page(id: shared, name: "B", symbol: "star", widgets: [widget(.battery, .small, 0, id: shared)])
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
        #expect(layout.pages[0].widgets.map(\.kind) == [.glance])
        #expect(layout.pages.count == 3)
    }

    @Test func failedUpdateChangesNothing() throws {
        let store = makeStore()
        try store.update { try $0.removePage($0.pages[1].id); try $0.removePage($0.pages[1].id) }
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
                try $0.addPage(name: "X", symbol: "star", widgets: [])
                throw LayoutError.lastPage
            }
        }
        #expect(store.layout == .standard)
    }

    @Test func resetRestoresStandard() throws {
        let store = makeStore()
        try store.update { try $0.addPage(name: "X", symbol: "star", widgets: []) }
        store.reset()
        #expect(store.layout == .standard)
        #expect(makeStore().layout == .standard)
    }

    // MARK: Version 1 → 2

    /// A version 1 layout as the previous build saved it: feature pages
    /// under `content.feature`, widget pages under `content.widgets`.
    private func saveV1(_ json: String) {
        scratch.defaults.set(Data(json.utf8), forKey: LayoutStore.legacyKey)
    }

    private let v1Standard = """
    {"pages":[
      {"content":{"widgets":[
        {"apps":[],"id":"D0C0FFEE-0000-4000-8000-000000000101","kind":"nowPlaying","position":{"column":0,"row":0},"size":"extraLarge"},
        {"apps":[],"id":"D0C0FFEE-0000-4000-8000-000000000102","kind":"glance","position":{"column":3,"row":0},"size":"tall"}]},
       "id":"D0C0FFEE-0000-4000-8000-000000000001","name":"Home","symbol":"sparkles"},
      {"content":{"feature":"shelf"},"id":"D0C0FFEE-0000-4000-8000-000000000002","name":"Shelf","symbol":"tray.full.fill"},
      {"content":{"feature":"clipboard"},"id":"D0C0FFEE-0000-4000-8000-000000000003","name":"Clipboard","symbol":"doc.on.clipboard.fill"},
      {"content":{"feature":"timer"},"id":"D0C0FFEE-0000-4000-8000-000000000004","name":"Timer","symbol":"timer"}
    ],"version":1}
    """

    @Test func migratesTheVersionOneDefaultToTheStandardLayout() {
        saveV1(v1Standard)
        let layout = makeStore().layout
        #expect(layout == .standard)
        #expect(layout.version == PageLayout.currentVersion)
    }

    @Test func migrationKeepsCustomPagesAndApps() throws {
        saveV1("""
        {"pages":[
          {"content":{"feature":"timer"},"id":"11111111-0000-4000-8000-000000000001","name":"Focus","symbol":"bolt.fill"},
          {"content":{"widgets":[{"apps":[{"bundleID":"com.apple.Safari","name":"Safari","path":"/Applications/Safari.app"}],
            "id":"22222222-0000-4000-8000-000000000001","kind":"appShortcuts","position":{"column":1,"row":1},"size":"small"}]},
           "id":"11111111-0000-4000-8000-000000000002","name":"Apps","symbol":"star.fill"},
          {"content":{"feature":"clipboard"},"id":"11111111-0000-4000-8000-000000000003","name":"Clips","symbol":"heart.fill"}
        ],"version":1}
        """)
        let layout = makeStore().layout
        #expect(layout.pages.map(\.name) == ["Focus", "Apps", "Clips"])
        #expect(layout.pages.map(\.symbol) == ["bolt.fill", "star.fill", "heart.fill"])
        let focus = layout.pages[0]
        #expect(focus.widgets.map(\.kind) == [.timer])
        #expect(focus.widgets.map(\.size) == [.full])
        #expect(focus.widgets.first?.id == focus.id.derived())
        let apps = try #require(layout.pages[1].widgets.first)
        #expect(apps.kind == .appShortcuts)
        #expect(apps.position == GridPosition(column: 1, row: 1))
        #expect(apps.apps.map(\.name) == ["Safari"])
        #expect(layout.pages[2].widgets.map(\.kind) == [.clipboard])
        // No Shelf page before, so no Shelf widget now: the temporary Shelf still works.
        #expect(!layout.contains(.shelf))
    }

    @Test func migrationWritesTheCurrentKeyAndLeavesVersionOne() throws {
        saveV1(v1Standard)
        let original = scratch.defaults.data(forKey: LayoutStore.legacyKey)
        _ = makeStore()
        #expect(scratch.defaults.data(forKey: LayoutStore.legacyKey) == original)
        let current = try #require(scratch.defaults.data(forKey: LayoutStore.key))
        let decoded = try JSONDecoder().decode(PageLayout.self, from: current)
        #expect(decoded == .standard)
        #expect(decoded.version == 3)
        #expect(!String(decoding: current, as: UTF8.self).contains("feature"))
    }

    @Test func theCurrentVersionWinsOverOlderOnes() throws {
        saveV1(v1Standard)
        let store = makeStore()
        try store.update { try $0.removePage($0.pages[2].id) }
        // A relaunch reads version 3; version 1 is not migrated again.
        #expect(makeStore().layout.pages.count == 2)
    }

    @Test func migratingTwiceGivesTheSameLayout() throws {
        saveV1(v1Standard)
        let first = makeStore().layout
        scratch.defaults.removeObject(forKey: LayoutStore.key)
        #expect(makeStore().layout == first)
    }

    /// An unknown feature page migrates as an empty page, which the load
    /// then removes like any other empty page.
    @Test func unknownVersionOneFeatureBecomesAnEmptyPage() {
        saveV1("""
        {"pages":[
          {"content":{"feature":"weather"},"id":"11111111-0000-4000-8000-000000000001","name":"Sky","symbol":"cloud"},
          {"content":{"feature":"shelf"},"id":"11111111-0000-4000-8000-000000000002","name":"Shelf","symbol":"tray.full.fill"}
        ]}
        """)
        let layout = makeStore().layout
        #expect(layout.pages.map(\.name) == ["Shelf"])
        #expect(layout.pages[0].widgets.map(\.kind) == [.shelf])
    }

    @Test func unreadableVersionOneIsKeptAside() {
        let bad = Data("nope".utf8)
        scratch.defaults.set(bad, forKey: LayoutStore.legacyKey)
        #expect(makeStore().layout == .standard)
        #expect(scratch.defaults.data(forKey: LayoutStore.unreadableKey(for: LayoutStore.legacyKey)) == bad)
        #expect(scratch.defaults.data(forKey: LayoutStore.legacyKey) == bad)
    }

    @Test func sixVersionOnePagesWithoutAShelfAreAllKept() {
        let pages = (1...6).map { n in
            "{\"content\":{\"feature\":\"timer\"},\"id\":\"11111111-0000-4000-8000-00000000000\(n)\",\"name\":\"P\(n)\",\"symbol\":\"star\"}"
        }
        saveV1("{\"pages\":[\(pages.joined(separator: ","))],\"version\":1}")
        #expect(makeStore().layout.pages.count == 6)
    }

    // MARK: Version 2 → 3

    private static let v2Key = "notch.layout.v2"

    /// The layout this Mac's user had saved under version 2: Home, a Shelf
    /// page holding only a Large Shelf, a Clipboard page holding only a Large
    /// Clipboard, and two empty pages (Timer, whose widget was removed, and
    /// Page 5).
    private let usersV2 = """
    {"pages":[
      {"id":"D0C0FFEE-0000-4000-8000-000000000001","name":"Home","symbol":"sparkles","widgets":[
        {"apps":[],"id":"D0C0FFEE-0000-4000-8000-000000000101","kind":"nowPlaying","position":{"column":0,"row":0},"size":"extraLarge"},
        {"apps":[],"id":"D0C0FFEE-0000-4000-8000-000000000102","kind":"glance","position":{"column":3,"row":0},"size":"tall"}]},
      {"id":"D0C0FFEE-0000-4000-8000-000000000002","name":"Shelf","symbol":"tray.full.fill","widgets":[
        {"apps":[],"id":"D0C0FFEE-0000-4000-8000-000000000058","kind":"shelf","position":{"column":0,"row":0},"size":"large"}]},
      {"id":"D0C0FFEE-0000-4000-8000-000000000003","name":"Clipboard","symbol":"doc.on.clipboard.fill","widgets":[
        {"apps":[],"id":"D0C0FFEE-0000-4000-8000-000000000059","kind":"clipboard","position":{"column":0,"row":0},"size":"large"}]},
      {"id":"D0C0FFEE-0000-4000-8000-000000000004","name":"Timer","symbol":"timer","widgets":[]},
      {"id":"05B44ADC-BE2D-40C4-89C2-9E314C708958","name":"Page 5","symbol":"square.grid.2x2.fill","widgets":[]}
    ],"version":2}
    """

    @Test func migratesTheUsersVersionTwoLayout() throws {
        scratch.defaults.set(Data(usersV2.utf8), forKey: Self.v2Key)
        let layout = makeStore().layout
        #expect(layout.pages.map(\.name) == ["Home", "Shelf"])
        #expect(layout.pages[0].widgets.map(\.kind) == [.nowPlaying, .glance])
        let combined = try #require(layout.pages[1].widgets.first)
        #expect(layout.pages[1].widgets.count == 1)
        #expect(combined.kind == .shelfAndClipboard)
        #expect(combined.size == .full)
        #expect(combined.position == .origin)
        #expect(combined.id == UUID(uuidString: "D0C0FFEE-0000-4000-8000-000000000058"))
        #expect(layout.version == PageLayout.currentVersion)
        #expect(!layout.contains(.timer))
    }

    @Test func migratesTheVersionTwoDefaultToTheStandardLayout() throws {
        var v2 = PageLayout.separateFeatures
        v2.version = 2
        scratch.defaults.set(try JSONEncoder().encode(v2), forKey: Self.v2Key)
        #expect(makeStore().layout == .standard)
    }

    @Test func versionTwoIsKeptAsABackup() throws {
        let original = Data(usersV2.utf8)
        scratch.defaults.set(original, forKey: Self.v2Key)
        _ = makeStore()
        #expect(scratch.defaults.data(forKey: Self.v2Key) == original)
        let saved = try #require(scratch.defaults.data(forKey: LayoutStore.key))
        let decoded = try JSONDecoder().decode(PageLayout.self, from: saved)
        #expect(decoded.version == 3)
        #expect(decoded.pages.map(\.name) == ["Home", "Shelf"])
        #expect(LayoutStore.key == "notch.layout.v3")
    }

    @Test func versionTwoWinsOverVersionOne() {
        saveV1(v1Standard)
        scratch.defaults.set(Data(usersV2.utf8), forKey: Self.v2Key)
        #expect(makeStore().layout.pages.map(\.name) == ["Home", "Shelf"])
    }

    /// Combining runs once: a version 3 layout may hold a separate Shelf and
    /// Clipboard on purpose (the user added them back apart).
    @Test func versionThreeKeepsSeparateShelfAndClipboard() throws {
        try save(PageLayout(pages: [
            Page.fullPage(id: UUID(), kind: .shelf), Page.fullPage(id: UUID(), kind: .clipboard),
        ]))
        let layout = makeStore().layout
        #expect(layout.pages.map { $0.widgets.map(\.kind) } == [[.shelf], [.clipboard]])
    }

    @Test func unreadableVersionTwoIsKeptAside() {
        let bad = Data("nope".utf8)
        scratch.defaults.set(bad, forKey: Self.v2Key)
        #expect(makeStore().layout == .standard)
        #expect(scratch.defaults.data(forKey: LayoutStore.unreadableKey(for: Self.v2Key)) == bad)
        #expect(scratch.defaults.data(forKey: Self.v2Key) == bad)
    }

    // MARK: Empty pages

    @Test func emptyPagesAreRemovedOnLoad() throws {
        try save(PageLayout(pages: [
            Page(name: "Empty", symbol: "star"),
            Page(name: "Clock", symbol: "star", widgets: [widget(.clock, .small, 0)]),
            Page(name: "Also empty", symbol: "star"),
        ]))
        #expect(makeStore().layout.pages.map(\.name) == ["Clock"])
    }

    @Test func anAllEmptyLayoutKeepsItsFirstPage() throws {
        try save(PageLayout(pages: [Page(name: "A", symbol: "star"), Page(name: "B", symbol: "star")]))
        let layout = makeStore().layout
        #expect(layout.pages.map(\.name) == ["A"])
        #expect(layout.pages[0].widgets.isEmpty)
    }

    @Test func removeEmptyPagesSavesOnlyWhenSomethingChanged() throws {
        let store = makeStore()
        var changes = 0
        store.onChange = { changes += 1 }
        store.removeEmptyPages()
        #expect(changes == 0)
        try store.update { try $0.addPage(name: "Empty", symbol: "star") }
        store.removeEmptyPages()
        #expect(changes == 2)
        #expect(store.layout == .standard)
        #expect(makeStore().layout == .standard)
    }
}
