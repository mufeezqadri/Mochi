import AppKit

/// A minimal main menu. The app is an accessory (no menu bar of its own), so
/// this is never shown, but it routes the standard key equivalents (⌘C/⌘V/⌘X/
/// ⌘A/⌘Z, ⌘W, ⌘Q) to the first responder while the notch panel is key (in edit
/// mode, renaming a page).
@MainActor
enum MainMenu {
    static func install() {
        NSApp.mainMenu = make()
    }

    static func make() -> NSMenu {
        let main = NSMenu(title: "Main")

        main.addItem(submenu("Mochi", [
            item("About Mochi", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), ""),
            .separator(),
            item("Quit Mochi", #selector(NSApplication.terminate(_:)), "q"),
        ]))
        main.addItem(submenu("Edit", [
            item("Undo", Selector(("undo:")), "z"),
            item("Redo", Selector(("redo:")), "z", [.command, .shift]),
            .separator(),
            item("Cut", #selector(NSText.cut(_:)), "x"),
            item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Select All", #selector(NSText.selectAll(_:)), "a"),
        ]))
        main.addItem(submenu("Window", [
            item("Close", #selector(NSWindow.performClose(_:)), "w"),
        ]))
        return main
    }

    private static func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let menu = NSMenu(title: title)
        items.forEach(menu.addItem)
        let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        holder.submenu = menu
        return holder
    }

    /// Target nil: the action goes to the first responder chain.
    private static func item(_ title: String, _ action: Selector, _ key: String,
                             _ mask: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = mask
        return item
    }
}
