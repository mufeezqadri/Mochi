import AppKit
import Testing
@testable import Mochi

@Suite("Main menu")
@MainActor
struct MainMenuTests {
    private func item(_ menu: NSMenu, _ key: String, _ mask: NSEvent.ModifierFlags = .command) -> NSMenuItem? {
        menu.items.flatMap { $0.submenu?.items ?? [] }
            .first { $0.keyEquivalent == key && $0.keyEquivalentModifierMask == mask }
    }

    @Test func routesStandardKeyEquivalents() throws {
        let menu = MainMenu.make()
        #expect(menu.items.compactMap(\.submenu).map(\.title) == ["Mochi", "Edit", "Window"])
        let expected: [(String, NSEvent.ModifierFlags, Selector)] = [
            ("q", .command, #selector(NSApplication.terminate(_:))),
            ("z", .command, Selector(("undo:"))),
            ("z", [.command, .shift], Selector(("redo:"))),
            ("x", .command, #selector(NSText.cut(_:))),
            ("c", .command, #selector(NSText.copy(_:))),
            ("v", .command, #selector(NSText.paste(_:))),
            ("a", .command, #selector(NSText.selectAll(_:))),
            ("w", .command, #selector(NSWindow.performClose(_:))),
        ]
        for (key, mask, action) in expected {
            let found = try #require(item(menu, key, mask), "missing \(key)")
            #expect(found.action == action)
            #expect(found.target == nil)   // first responder
        }
    }

    @Test func appMenuNamesMochi() throws {
        let app = try #require(MainMenu.make().items.first?.submenu)
        let titles = app.items.filter { !$0.isSeparatorItem }.map(\.title)
        #expect(titles == ["About Mochi", "Quit Mochi"])
        #expect(app.items.first?.action == #selector(NSApplication.orderFrontStandardAboutPanel(_:)))
    }
}
