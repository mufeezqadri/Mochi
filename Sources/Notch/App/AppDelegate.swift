import AppKit
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let controller = NotchController()
    private let hotKey = HotKey.toggleNotch()
    private var statusItem: NSStatusItem?
    private let loginItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
    private let displayMenu = NSMenu(title: "Display")
    private let peeksMenu = NSMenu(title: "Peeks")
    private var customizeWindow: CustomizeWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Bind controller state into the model before the first reposition.
        let model = controller.model
        controller.onTabSwipe = { [weak model] in model?.switchPage(by: $0) }
        controller.onGeometryChange = { [weak model] geometry in
            guard let model, model.isFloatingIsland != geometry.isFloatingIsland else { return }
            Theme.Motion.animate(Theme.Motion.settle) { model.isFloatingIsland = geometry.isFloatingIsland }
        }
        controller.onSuppressionChange = { [weak model] in model?.isSuppressed = $0 }
        controller.show()
        MainMenu.install()
        setUpStatusItem()

        hotKey.onPress = { [weak self] in self?.controller.toggle() }
        hotKey.register()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    @objc private func screensChanged() {
        controller.reposition()
    }

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "capsule.fill", accessibilityDescription: "Notch")

        let menu = NSMenu()
        menu.delegate = self

        let toggleItem = NSMenuItem(title: "Open Notch", action: #selector(togglePanel), keyEquivalent: hotKey.keyEquivalent)
        toggleItem.keyEquivalentModifierMask = hotKey.keyEquivalentModifierMask
        toggleItem.target = self
        menu.addItem(toggleItem)

        let customizeItem = NSMenuItem(title: "Customize Notch…", action: #selector(showCustomize), keyEquivalent: ",")
        customizeItem.keyEquivalentModifierMask = .command
        customizeItem.target = self
        menu.addItem(customizeItem)
        menu.addItem(.separator())

        let displayItem = NSMenuItem(title: "Display", action: nil, keyEquivalent: "")
        displayMenu.delegate = self
        displayItem.submenu = displayMenu
        menu.addItem(displayItem)

        let peeksItem = NSMenuItem(title: "Peeks", action: nil, keyEquivalent: "")
        peeksMenu.delegate = self
        peeksItem.submenu = peeksMenu
        menu.addItem(peeksItem)

        loginItem.target = self
        menu.addItem(loginItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Notch", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        item.menu = menu
        statusItem = item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === displayMenu {
            rebuildDisplayMenu()
        } else if menu === peeksMenu {
            rebuildPeeksMenu()
        } else {
            loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        }
    }

    // MARK: Display picker

    private func rebuildDisplayMenu() {
        displayMenu.removeAllItems()
        let current = DisplayPreference.current
        let screens = NSScreen.screens
        let chosenIsConnected: Bool = {
            guard case .display(let id) = current else { return false }
            return screens.contains { $0.displayUUID == id }
        }()

        let automatic = NSMenuItem(title: "Automatic", action: #selector(chooseDisplay(_:)), keyEquivalent: "")
        automatic.target = self
        automatic.representedObject = nil
        automatic.state = (current == .automatic || !chosenIsConnected) ? .on : .off
        automatic.toolTip = "Prefer the built-in display with a notch"
        displayMenu.addItem(automatic)
        displayMenu.addItem(.separator())

        for screen in screens {
            guard let id = screen.displayUUID else { continue }
            var title = screen.localizedName
            if screen.safeAreaInsets.top > 0 { title += " (Notch)" }
            let item = NSMenuItem(title: title, action: #selector(chooseDisplay(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = id
            item.state = current == .display(id) ? .on : .off
            displayMenu.addItem(item)
        }
    }

    @objc private func chooseDisplay(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String {
            DisplayPreference.current = .display(id)
        } else {
            DisplayPreference.current = .automatic
        }
        controller.reposition()
    }

    // MARK: Peeks

    private enum Peek: Int {
        case volume, bluetooth, downloads
    }

    private func rebuildPeeksMenu() {
        peeksMenu.removeAllItems()
        let model = controller.model
        let rows: [(Peek, String, Bool, String)] = [
            (.volume, "Volume", model.volumePeeks, "A brief level bar when the volume changes"),
            (.bluetooth, "Headphones Connected", model.bluetoothPeeks, "Asks for Bluetooth access the first time"),
            (.downloads, "Download Finished", model.downloadPeeks, "Asks for access to Downloads the first time"),
        ]
        for (peek, title, on, tip) in rows {
            let item = NSMenuItem(title: title, action: #selector(togglePeek(_:)), keyEquivalent: "")
            item.target = self
            item.tag = peek.rawValue
            item.state = on ? .on : .off
            item.toolTip = tip
            peeksMenu.addItem(item)
        }
    }

    @objc private func togglePeek(_ sender: NSMenuItem) {
        let model = controller.model
        switch Peek(rawValue: sender.tag) {
        case .volume: model.volumePeeks.toggle()
        case .bluetooth: model.bluetoothPeeks.toggle()
        case .downloads: model.downloadPeeks.toggle()
        case nil: break
        }
    }

    @objc private func showCustomize() {
        let window = customizeWindow ?? CustomizeWindowController(model: controller.model)
        customizeWindow = window
        window.show()
    }

    @objc private func togglePanel() {
        controller.toggle()
    }

    @objc private func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't change Launch at Login"
            alert.informativeText = error.localizedDescription
            NSApp.activate()
            alert.runModal()
        }
    }
}
