import Foundation
import Testing
@testable import Mochi

struct AppShortcutTests {
    @Test func resolvePrefersBundleID() {
        let app = AppRef(bundleID: "x.app", path: "/Old.app", name: "X")
        let url = AppShortcuts.resolve(app, urlForBundleID: { _ in URL(fileURLWithPath: "/Apps/New.app") }, exists: { _ in true })
        #expect(url?.path == "/Apps/New.app")
    }

    @Test func resolveFallsBackToPath() {
        let app = AppRef(bundleID: "x.app", path: "/Old.app", name: "X")
        let url = AppShortcuts.resolve(app, urlForBundleID: { _ in nil }, exists: { $0 == "/Old.app" })
        #expect(url?.path == "/Old.app")
    }

    @Test func resolveMissingIsNil() {
        let app = AppRef(bundleID: "x.app", path: "/Old.app", name: "X")
        #expect(AppShortcuts.resolve(app, urlForBundleID: { _ in nil }, exists: { _ in false }) == nil)
        let noID = AppRef(bundleID: nil, path: "/Old.app", name: "X")
        #expect(AppShortcuts.resolve(noID, urlForBundleID: { _ in URL(fileURLWithPath: "/never") }, exists: { _ in false }) == nil)
    }

    @Test func makeRefReadsBundle() throws {
        let dir = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(dir) }
        let app = dir.appendingPathComponent("Tester.app", isDirectory: true)
        let contents = app.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let plist: [String: Any] = ["CFBundleIdentifier": "test.app", "CFBundleName": "Tester"]
        try (plist as NSDictionary).write(to: contents.appendingPathComponent("Info.plist"))
        let ref = AppShortcuts.makeRef(for: app)
        #expect(ref == AppRef(bundleID: "test.app", path: app.path, name: "Tester"))

        let folder = dir.appendingPathComponent("Plain", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #expect(AppShortcuts.makeRef(for: folder) == nil)
    }
}
