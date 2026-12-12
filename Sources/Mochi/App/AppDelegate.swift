import AppKit
import CoreGraphics
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let controller = NotchController()
    private let notchSettings = NotchSettings()
    private lazy var hotKey = HotKey(
        keyCode: notchSettings.shortcut.keyCode,
        modifiers: notchSettings.shortcut.modifiers,
        keyName: notchSettings.shortcut.keyName
    )
    private var notchShortcutPanel: PillPanel?
    private var wakeSettleTask: Task<Void, Never>?
    private var statusItem: NSStatusItem?
    private let openItem = NSMenuItem(title: "Open Mochi", action: #selector(togglePanel), keyEquivalent: "")
    private let loginItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
    private let displayMenu = NSMenu(title: "Display")
    private let peeksMenu = NSMenu(title: "Peeks")
    private let featuresMenu = NSMenu(title: "Features")
    private let calendarsMenu = NSMenu(title: "Calendars")
    private let batteryMenu = NSMenu(title: "Battery in Header")
    private let weatherMenu = NSMenu(title: "Weather")
    private let themeMenu = NSMenu(title: "Theme")
    private let clipboardHistoryMenu = NSMenu(title: "Clipboard History")
    private let diagnosticsMenu = NSMenu(title: "Diagnostics")

    // The AI pill.
    private let pillSettings = PillSettings()
    private lazy var pill = PillController(model: PillModel(settings: pillSettings, listener: LiveSpeechListener()))
    private lazy var askHotKey = HotKey(keyCode: pillSettings.shortcut.keyCode, modifiers: pillSettings.shortcut.modifiers)
    private lazy var clipboardHotKey = HotKey(keyCode: pillSettings.clipboardShortcut.keyCode, modifiers: pillSettings.clipboardShortcut.modifiers)
    private let askGesture = ShortcutGesture()
    private let askItem = NSMenuItem(title: "Ask AI", action: #selector(askAI), keyEquivalent: "")

    // Screen recording.
    private lazy var recorder = RecorderController(notch: controller)
    private let recordItem = NSMenuItem(title: "Record Screen…", action: #selector(recordScreen), keyEquivalent: "")

    // FreeFlow dictation.
    private lazy var freeFlow = FreeFlowController(model: controller.model.freeFlow, notch: controller)
    private let dictateItem = NSMenuItem(title: "Dictate…", action: #selector(dictate), keyEquivalent: "")
    private let freeFlowSettingsItem = NSMenuItem(title: "FreeFlow Settings…", action: #selector(openFreeFlowSettings), keyEquivalent: "")

    // Updates.
    private let updater = Updater()

    // The Welcome Tour.
    private lazy var onboarding = OnboardingWindowController { [unowned self] in
        OnboardingModel(
            defaults: .standard,
            probe: LivePermissionProbe(),
            pillSettings: pillSettings,
            recorderSettings: recorder.recorder.settings
        )
    }

    func applicationWillTerminate(_ notification: Notification) {
        // The last changes, in case macOS's preferences service didn't keep them.
        settingsBackup.flush()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Bind controller state into the model before the first reposition.
        let model = controller.model
        controller.onTabSwipe = { [weak model] in model?.switchPage(by: $0) }
        controller.onGeometryChange = { [weak model] geometry in
            guard let model, model.isFloatingIsland != geometry.isFloatingIsland else { return }
            Theme.Motion.animate(Theme.Motion.settle) { model.isFloatingIsland = geometry.isFloatingIsland }
        }
        controller.onSuppressionChange = { [weak model] in model?.isSuppressed = $0 }
        MainMenu.install()
        #if DEBUG
        // Debug: `NOTCH_NO_ISLAND=1` runs only the AI pill (no island, status
        // item or hot keys), so it can't get in the way of another Mochi.
        let pillOnly = ProcessInfo.processInfo.environment["NOTCH_NO_ISLAND"] == "1"
        #else
        let pillOnly = false
        #endif
        setUpAskAI(registerShortcut: !pillOnly)
        migrateGeminiKey()
        if !pillOnly {
            controller.show()
            setUpRecorder()
            freeFlow.install()
            setUpStatusItem()
            hotKey.onPress = { [weak self] in self?.controller.toggle() }
            hotKey.register()
            updater.start()
            // After the notch is up, so the tour never opens over a blank screen.
            if OnboardingModel.shouldShowAtLaunch(defaults: .standard) { onboarding.show() }
        }
        #if DEBUG
        if PillDebug.renderWelcome() { NSApp.terminate(nil) }
        if PillDebug.renderAskAIWidget(model: model) { NSApp.terminate(nil) }
        if PillDebug.renderBall(model: pill.model) { NSApp.terminate(nil) }
        _ = RecorderDebug.render(model: model)
        PillDebug.run(pill)
        #endif

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        // Waking (especially from clamshell) can settle the display set in
        // stages, or not fire a screen-parameters change at all.
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(woke),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )
    }

    @objc private func screensChanged() {
        controller.reposition()
        pill.screensChanged()
        recorder.screensChanged()
        freeFlow.screensChanged()
    }

    @objc private func woke() {
        screensChanged()
        // One settle re-run: the display set right after wake can still be
        // the pre-sleep one, with the real change a beat behind it.
        wakeSettleTask?.cancel()
        wakeSettleTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            self?.screensChanged()
        }
    }

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "capsule.fill", accessibilityDescription: "Mochi")

        let menu = NSMenu()
        menu.delegate = self

        let toggleItem = openItem
        toggleItem.keyEquivalent = hotKey.keyEquivalent
        toggleItem.keyEquivalentModifierMask = hotKey.keyEquivalentModifierMask
        toggleItem.target = self
        menu.addItem(toggleItem)

        let customizeItem = NSMenuItem(title: "Edit Widgets…", action: #selector(editWidgets), keyEquivalent: ",")
        customizeItem.keyEquivalentModifierMask = .command
        customizeItem.target = self
        menu.addItem(customizeItem)
        let shortcutItem = NSMenuItem(title: "Notch Shortcut…", action: #selector(changeNotchShortcut), keyEquivalent: "")
        shortcutItem.target = self
        menu.addItem(shortcutItem)
        let privacyItem = NSMenuItem(title: "Clipboard Privacy…", action: #selector(editClipboardPrivacy), keyEquivalent: "")
        privacyItem.target = self
        menu.addItem(privacyItem)
        let tourItem = NSMenuItem(title: "Welcome Tour…", action: #selector(showWelcomeTour), keyEquivalent: "")
        tourItem.target = self
        menu.addItem(tourItem)
        let exportItem = NSMenuItem(title: "Export Settings…", action: #selector(exportSettings), keyEquivalent: "")
        exportItem.target = self
        menu.addItem(exportItem)
        let importItem = NSMenuItem(title: "Import Settings…", action: #selector(importSettings), keyEquivalent: "")
        importItem.target = self
        menu.addItem(importItem)
        menu.addItem(.separator())

        recordItem.target = self
        updateRecordItem()
        menu.addItem(recordItem)

        askItem.target = self
        updateAskItem()
        menu.addItem(askItem)
        let aiSettingsItem = NSMenuItem(title: "AI Settings…", action: #selector(openAISettings), keyEquivalent: "")
        aiSettingsItem.target = self
        menu.addItem(aiSettingsItem)
        menu.addItem(.separator())

        dictateItem.target = self
        updateDictateItem()
        menu.addItem(dictateItem)
        freeFlowSettingsItem.target = self
        menu.addItem(freeFlowSettingsItem)
        menu.addItem(.separator())

        let displayItem = NSMenuItem(title: "Display", action: nil, keyEquivalent: "")
        displayMenu.delegate = self
        displayItem.submenu = displayMenu
        menu.addItem(displayItem)

        let peeksItem = NSMenuItem(title: "Peeks", action: nil, keyEquivalent: "")
        peeksMenu.delegate = self
        peeksItem.submenu = peeksMenu
        menu.addItem(peeksItem)

        let featuresItem = NSMenuItem(title: "Features", action: nil, keyEquivalent: "")
        featuresMenu.delegate = self
        featuresItem.submenu = featuresMenu
        menu.addItem(featuresItem)

        let calendarsItem = NSMenuItem(title: "Calendars", action: nil, keyEquivalent: "")
        calendarsMenu.delegate = self
        calendarsItem.submenu = calendarsMenu
        menu.addItem(calendarsItem)

        let batteryItem = NSMenuItem(title: "Battery in Header", action: nil, keyEquivalent: "")
        batteryMenu.delegate = self
        batteryItem.submenu = batteryMenu
        menu.addItem(batteryItem)

        let themeItem = NSMenuItem(title: "Theme", action: nil, keyEquivalent: "")
        themeMenu.delegate = self
        themeItem.submenu = themeMenu
        menu.addItem(themeItem)

        let weatherItem = NSMenuItem(title: "Weather", action: nil, keyEquivalent: "")
        weatherMenu.delegate = self
        weatherItem.submenu = weatherMenu
        menu.addItem(weatherItem)

        let diagnosticsItem = NSMenuItem(title: "Diagnostics", action: nil, keyEquivalent: "")
        diagnosticsMenu.delegate = self
        diagnosticsItem.submenu = diagnosticsMenu
        menu.addItem(diagnosticsItem)

        let historyItem = NSMenuItem(title: "Clipboard History", action: nil, keyEquivalent: "")
        clipboardHistoryMenu.delegate = self
        historyItem.submenu = clipboardHistoryMenu
        menu.addItem(historyItem)

        loginItem.target = self
        menu.addItem(loginItem)
        menu.addItem(.separator())
        if updater.isAvailable {
            let updateItem = NSMenuItem(title: "Check for Updates…", action: #selector(Updater.checkForUpdates(_:)), keyEquivalent: "")
            updateItem.target = updater
            menu.addItem(updateItem)
        }
        let aboutItem = NSMenuItem(title: "About Mochi", action: #selector(showAbout), keyEquivalent: "")
        aboutItem.target = self
        menu.addItem(aboutItem)
        menu.addItem(NSMenuItem(title: "Quit Mochi", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        item.menu = menu
        statusItem = item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === displayMenu {
            rebuildDisplayMenu()
        } else if menu === peeksMenu {
            rebuildPeeksMenu()
        } else if menu === featuresMenu {
            rebuildFeaturesMenu()
        } else if menu === calendarsMenu {
            rebuildCalendarsMenu()
        } else if menu === batteryMenu {
            rebuildBatteryMenu()
        } else if menu === weatherMenu {
            rebuildWeatherMenu()
        } else if menu === themeMenu {
            rebuildThemeMenu()
        } else if menu === diagnosticsMenu {
            rebuildDiagnosticsMenu()
        } else if menu === clipboardHistoryMenu {
            rebuildClipboardHistoryMenu()
        } else {
            loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
            updateRecordItem()
            updateDictateItem()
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
        case volume, bluetooth, downloads, brightness, meetings, screenshots, screenshotsToShelf, songName, mochi
    }

    private func rebuildPeeksMenu() {
        peeksMenu.removeAllItems()
        let model = controller.model
        let rows: [(Peek, String, Bool, String)] = [
            (.songName, "Song Name in Notch", model.showsSongName, "The playing song's name beside the bars, not just the artwork"),
            (.mochi, "Mochi's Reactions", model.mochiReactions, "Mochi's face on a finished timer, a full charge and your first wake of the day"),
            (.volume, "Volume", model.volumePeeks, "A brief level bar when the volume changes"),
            (.brightness, "Brightness", model.brightnessPeeks, "A brief level bar when screen or keyboard brightness changes"),
            (.meetings, "Meetings", model.meetingPeeks, "A Join button a few minutes before calls"),
            (.bluetooth, "Headphones Connected", model.bluetoothPeeks, "Asks for Bluetooth access the first time"),
            (.downloads, "Download Finished", model.downloadPeeks, "Asks for access to Downloads the first time"),
        ]
        let rows2: [(Peek, String, Bool, String)] = [
            (.screenshots, "Screenshots", model.screenshotPeeks, "A thumbnail when you take a screenshot"),
            (.screenshotsToShelf, "Add Screenshots to Shelf", model.screenshotsToShelf, "Keeps new screenshots on the Shelf (the files stay where they are)"),
        ]
        for (peek, title, on, tip) in rows + rows2 {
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
        case .brightness: model.brightnessPeeks.toggle()
        case .bluetooth: model.bluetoothPeeks.toggle()
        case .downloads: model.downloadPeeks.toggle()
        case .meetings: model.meetingPeeks.toggle()
        case .screenshots: model.screenshotPeeks.toggle()
        case .screenshotsToShelf: model.screenshotsToShelf.toggle()
        case .songName: model.showsSongName.toggle()
        case .mochi: model.mochiReactions.toggle()
        case nil: break
        }
    }

    // MARK: Features (opt-in)

    private enum Feature: Int {
        case lyrics, characterClones
    }

    private func rebuildFeaturesMenu() {
        featuresMenu.removeAllItems()
        let model = controller.model
        let rows: [(Feature, String, Bool, String)] = [
            (.lyrics, "Synced Lyrics", model.lyricsEnabled, "Show synced lyrics in Now Playing (Large/Extra Large/Full) using LRCLIB."),
            (.characterClones, "Character Shadow Clones", model.characterClonesEnabled, "Show animated shadow clones for active background agents/tasks."),
        ]
        for (feature, title, on, tip) in rows {
            let item = NSMenuItem(title: title, action: #selector(toggleFeature(_:)), keyEquivalent: "")
            item.target = self
            item.tag = feature.rawValue
            item.state = on ? .on : .off
            item.toolTip = tip
            featuresMenu.addItem(item)
        }
        featuresMenu.addItem(.separator())
        let hookStatus = NSMenuItem(title: claudeHooksStatus(), action: nil, keyEquivalent: "")
        hookStatus.isEnabled = false
        featuresMenu.addItem(hookStatus)
        let hooks = NSMenuItem(title: "Install Claude Hooks…", action: #selector(installClaudeHooks), keyEquivalent: "")
        hooks.target = self
        hooks.toolTip = "Adds opt-in SubagentStart/SubagentStop hooks to ~/.claude/settings.json (a backup is kept)."
        featuresMenu.addItem(hooks)
    }

    private func claudeHooksStatus() -> String {
        let settings = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
        guard let data = try? Data(contentsOf: settings),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let hooks = object["hooks"] as? [String: Any] else {
            return "  Claude Code hooks: not installed"
        }
        let installed = hooks.values.compactMap { $0 as? [[String: Any]] }
            .flatMap { $0 }
            .compactMap { $0["hooks"] as? [[String: Any]] }
            .flatMap { $0 }
            .contains { ($0["command"] as? String)?.contains("mochi-hook") == true }
        return "  Claude Code hooks: \(installed ? "installed" : "not installed")"
    }

    @objc private func installClaudeHooks() {
        runFeatureScript(named: "install-claude-hooks.sh", title: "Claude Code hooks")
    }

    /// Runs a bundled opt-in installer without blocking the menu. The scripts
    /// touch only files in the user's own home; failures leave settings alone.
    private func runFeatureScript(named name: String, title: String) {
        guard let script = bundledScript(named: name) else {
            showFeatureAlert(title: title, message: "Couldn't find \(name) in this build.")
            return
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: script)
        var environment = ProcessInfo.processInfo.environment
        let bundle = Bundle.main.bundleURL.path
        if (bundle as NSString).lastPathComponent == "Mochi.app" { environment["MOCHI_APP"] = bundle }
        process.environment = environment
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try process.run()
                let data = output.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                let text = String(decoding: data, as: UTF8.self)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let ok = process.terminationStatus == 0
                DispatchQueue.main.async {
                    self.showFeatureAlert(
                        title: ok ? "\(title) complete" : "\(title) failed",
                        message: text.isEmpty ? (ok ? "Done." : "The installer returned an error.") : text
                    )
                }
            } catch {
                DispatchQueue.main.async {
                    self.showFeatureAlert(title: "\(title) failed", message: error.localizedDescription)
                }
            }
        }
    }

    private func bundledScript(named name: String) -> String? {
        let files = FileManager.default
        if let resource = Bundle.main.resourceURL?.appendingPathComponent(name).path,
           files.isExecutableFile(atPath: resource) { return resource }
        let local = files.currentDirectoryPath + "/scripts/" + name
        return files.isExecutableFile(atPath: local) ? local : nil
    }

    private func showFeatureAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.runModal()
    }

    @objc private func toggleFeature(_ sender: NSMenuItem) {
        let model = controller.model
        switch Feature(rawValue: sender.tag) {
        case .lyrics: model.lyricsEnabled.toggle()
        case .characterClones: model.characterClonesEnabled.toggle()
        case nil: break
        }
    }

    // MARK: Calendars

    private func rebuildCalendarsMenu() {
        calendarsMenu.removeAllItems()
        let calendar = controller.model.calendar
        if calendar.access == .granted {
            let sections = CalendarMenu.sections(calendars: calendar.calendars(), excluded: calendar.excludedCalendars)
            for section in sections {
                let header = NSMenuItem(title: section.title, action: nil, keyEquivalent: "")
                header.isEnabled = false
                calendarsMenu.addItem(header)
                for row in section.rows {
                    let item = NSMenuItem(title: row.title, action: #selector(toggleCalendar(_:)), keyEquivalent: "")
                    item.target = self
                    item.representedObject = row.id
                    item.state = row.included ? .on : .off
                    item.indentationLevel = 1
                    calendarsMenu.addItem(item)
                }
            }
            if !sections.isEmpty { calendarsMenu.addItem(.separator()) }
        } else {
            let allow = NSMenuItem(title: "Allow Calendar Access…", action: #selector(allowCalendarAccess), keyEquivalent: "")
            allow.target = self
            calendarsMenu.addItem(allow)
            calendarsMenu.addItem(.separator())
        }
        let add = NSMenuItem(title: "Add Google, Outlook or other calendars…", action: #selector(addCalendars), keyEquivalent: "")
        add.target = self
        add.toolTip = "Accounts added in System Settings → Internet Accounts show up here"
        calendarsMenu.addItem(add)
    }

    @objc private func toggleCalendar(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        controller.model.calendar.setIncluded(id, sender.state != .on)
    }

    @objc private func allowCalendarAccess() {
        let calendar = controller.model.calendar
        if calendar.access == .denied {
            CalendarService.openPrivacySettings()
        } else {
            calendar.requestAccess()
        }
    }

    @objc private func addCalendars() {
        CalendarService.openInternetAccounts()
    }

    // MARK: Weather

    private func rebuildWeatherMenu() {
        weatherMenu.removeAllItems()
        let weather = controller.model.weather
        let location = NSMenuItem(title: "Use My Location", action: #selector(useMyLocation), keyEquivalent: "")
        location.target = self
        location.state = weather.city == nil ? .on : .off
        weatherMenu.addItem(location)
        let city = NSMenuItem(title: weather.city.map { "Set City… (\($0.name))" } ?? "Set City…",
                              action: #selector(setWeatherCity), keyEquivalent: "")
        city.target = self
        city.state = weather.city == nil ? .off : .on
        weatherMenu.addItem(city)
        weatherMenu.addItem(.separator())
        let units = NSMenuItem(title: "Units", action: nil, keyEquivalent: "")
        let unitsMenu = NSMenu(title: "Units")
        for setting in WeatherService.UnitSetting.allCases {
            let item = NSMenuItem(title: setting.title, action: #selector(chooseWeatherUnit(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = setting.rawValue
            item.state = setting == weather.unitSetting ? .on : .off
            unitsMenu.addItem(item)
        }
        units.submenu = unitsMenu
        weatherMenu.addItem(units)
    }

    @objc private func useMyLocation() { controller.model.weather.useMyLocation() }

    @objc private func setWeatherCity() {
        NSApp.activate(ignoringOtherApps: true)
        WeatherCityPrompt.present(weather: controller.model.weather)
    }

    @objc private func chooseWeatherUnit(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let setting = WeatherService.UnitSetting(rawValue: raw) else { return }
        controller.model.weather.setUnitSetting(setting)
    }

    // MARK: Theme

    private func rebuildThemeMenu() {
        themeMenu.removeAllItems()
        let model = controller.model
        let menuModel = ThemeMenuModel(current: model.theme, followsArtwork: model.themeFollowsArtwork)
        let daylight = Theme.daylight(at: .now)
        for row in menuModel.rows {
            let item = NSMenuItem(title: row.title, action: #selector(chooseTheme(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = row.theme.rawValue
            item.state = row.checked ? .on : .off
            item.image = NotchTheme.swatch(for: row.theme.fixedAccent ?? daylight)
            themeMenu.addItem(item)
        }
        themeMenu.addItem(.separator())
        let match = NSMenuItem(title: menuModel.matchAlbumArtTitle, action: #selector(toggleMatchAlbumArt), keyEquivalent: "")
        match.target = self
        match.state = menuModel.matchAlbumArt ? .on : .off
        match.toolTip = "While music plays, the album art's colours replace the theme"
        themeMenu.addItem(match)
    }

    @objc private func chooseTheme(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let theme = NotchTheme(rawValue: raw) else { return }
        Theme.Motion.animate(Theme.Motion.drift) { controller.model.theme = theme }
    }

    @objc private func toggleMatchAlbumArt() {
        Theme.Motion.animate(Theme.Motion.drift) { controller.model.themeFollowsArtwork.toggle() }
    }

    // MARK: Clipboard history limit

    private func rebuildClipboardHistoryMenu() {
        clipboardHistoryMenu.removeAllItems()
        let cap = controller.model.clipboard.historyCap
        for choice in ClipboardStore.historyCapChoices {
            let item = NSMenuItem(title: "\(choice) items", action: #selector(chooseClipboardHistoryCap(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = choice
            item.state = choice == cap ? .on : .off
            clipboardHistoryMenu.addItem(item)
        }
    }

    @objc private func chooseClipboardHistoryCap(_ sender: NSMenuItem) {
        guard let count = sender.representedObject as? Int else { return }
        controller.model.clipboard.setHistoryCap(count)
    }

    // MARK: Diagnostics

    private func rebuildDiagnosticsMenu() {
        diagnosticsMenu.removeAllItems()
        let nowPlaying = controller.model.nowPlaying
        let backend = NSMenuItem(
            title: nowPlaying.isUniversal ? "Now Playing: MediaRemote adapter" : "Now Playing: AppleScript fallback",
            action: nil, keyEquivalent: ""
        )
        backend.isEnabled = false
        diagnosticsMenu.addItem(backend)

        let detail = NSMenuItem(title: nowPlaying.backendDiagnostic, action: nil, keyEquivalent: "")
        detail.isEnabled = false
        detail.toolTip = "Reports and troubleshooting use this line."
        diagnosticsMenu.addItem(detail)
    }

    // MARK: Header battery

    private func rebuildBatteryMenu() {
        batteryMenu.removeAllItems()
        let current = controller.model.headerBattery
        for mode in HeaderBatteryMode.allCases {
            let item = NSMenuItem(title: mode.title, action: #selector(chooseHeaderBattery(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = mode == current ? .on : .off
            batteryMenu.addItem(item)
        }
    }

    @objc private func chooseHeaderBattery(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let mode = HeaderBatteryMode(rawValue: raw) else { return }
        controller.model.headerBattery = mode
    }

    // MARK: AI pill

    /// The pill's shortcut (tap to type, hold to talk), the Ask AI widget and
    /// the settings' shortcut recorder.
    private func setUpAskAI(registerShortcut: Bool) {
        let model = controller.model
        model.askAIShortcut = pillSettings.shortcut.display
        model.onAskAI = { [weak self] in
            self?.controller.model.onRequestCollapse?()
            self?.pill.present(focus: true)
        }
        askGesture.onTap = { [weak self] in self?.pill.tap() }
        askGesture.onHoldBegan = { [weak self] in self?.pill.holdBegan() }
        askGesture.onHoldEnded = { [weak self] in self?.pill.holdEnded() }
        askHotKey.onPress = { [weak self] in self?.askGesture.pressed() }
        askHotKey.onRelease = { [weak self] in self?.askGesture.released() }
        if registerShortcut, !askHotKey.register() {
            pill.shortcutProblem = "\(pillSettings.shortcut.display) is already used by another app. Pick another shortcut."
        }
        setUpClipboardAI(registerShortcut: registerShortcut)
        pill.applyShortcut = { [weak self] new in
            guard let self else { return nil }
            if new.sameKeys(as: pillSettings.clipboardShortcut) {
                return "\(new.display) asks AI about the clipboard. Pick another."
            }
            if new.sameKeys(as: recorder.recorder.settings.shortcut) {
                return "\(new.display) starts a screen recording. Pick another."
            }
            guard askHotKey.change(keyCode: new.keyCode, modifiers: new.modifiers) else {
                return "\(new.display) is taken by macOS or another app. Try another."
            }
            pillSettings.shortcut = new
            controller.model.askAIShortcut = new.display
            pill.shortcutProblem = nil
            updateAskItem()
            return nil
        }
        pill.pauseShortcut = { [weak self] paused in
            guard let self else { return }
            if paused { askHotKey.unregister() } else { askHotKey.register() }
        }
    }

    /// "Ask AI about clipboard": its shortcut, and the clipboard cards' AI menu.
    private func setUpClipboardAI(registerShortcut: Bool) {
        let store = controller.model.clipboard
        pill.model.copyText = { [weak store] text in store?.copyText(text) }
        store.onAskAI = { [weak self] text, action in
            self?.controller.model.onRequestCollapse?()
            self?.pill.askAbout(text, action: action)
        }
        clipboardHotKey.onPress = { [weak self] in
            self?.pill.askAbout(self?.controller.model.clipboard.currentText)
        }
        if registerShortcut, !clipboardHotKey.register() {
            NotchMigration.log.notice("Ask AI about clipboard: shortcut unavailable")
        }
    }

    /// Copies the Gemini key from the app's old name (Notch) once. Reading the
    /// old item may show a Keychain prompt, so it runs off the main thread.
    private func migrateGeminiKey() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: NotchMigration.keyDoneKey) else { return }
        let old = KeychainSecretStore(service: NotchMigration.oldKeyService, account: NotchMigration.keyAccount)
        let new = KeychainSecretStore()
        Task.detached(priority: .utility) {
            let outcome = NotchMigration.migrateKey(defaults: defaults, from: old, to: new)
            NotchMigration.log.notice("Gemini key migration: \(String(describing: outcome), privacy: .public)")
            guard outcome == .copied else { return }
            await MainActor.run { [weak self] in self?.pillSettings.forgetCachedKey() }
        }
    }

    /// Shows the shortcut beside Ask AI in the status menu.
    private func updateAskItem() {
        let shortcut = pillSettings.shortcut
        let name = shortcut.keyName
        askItem.keyEquivalent = name == "Space" ? " " : (name.count == 1 ? name.lowercased() : "")
        askItem.keyEquivalentModifierMask = HotKey.modifierFlags(shortcut.modifiers)
    }

    // MARK: Screen recording

    private func setUpRecorder() {
        recorder.pillShortcut = { [weak self] in self?.pillSettings.shortcut ?? .askAI }
        recorder.onShortcutChange = { [weak self] in self?.updateRecordItem() }
        recorder.summarize = { [weak self] text in self?.pill.askAbout(text, action: .summarize) }
        recorder.install()
    }

    /// "Record Screen…", or "Stop Recording" while one runs, with the shortcut.
    private func updateRecordItem() {
        let model = recorder.recorder
        recordItem.title = model.phase.isCapturing ? "Stop Recording" : "Record Screen…"
        let shortcut = model.settings.shortcut
        let name = shortcut.keyName
        recordItem.keyEquivalent = name == "Space" ? " " : (name.count == 1 ? name.lowercased() : "")
        recordItem.keyEquivalentModifierMask = HotKey.modifierFlags(shortcut.modifiers)
    }

    @objc private func recordScreen() {
        recorder.menuChosen()
    }

    // MARK: FreeFlow

    /// "Dictate…", "Stop Dictating" or "Cancel Dictating", as dictation stands.
    private func updateDictateItem() {
        dictateItem.title = freeFlow.menuItemTitle
    }

    @objc private func dictate() {
        controller.model.onRequestCollapse?()
        freeFlow.menuChosen()
    }

    @objc private func openFreeFlowSettings() {
        freeFlow.openSettings()
    }

    @objc private func askAI() {
        pill.present(focus: true)
    }

    @objc private func openAISettings() {
        pill.openSettings()
    }

    /// Opens the notch in edit mode.
    @objc private func editWidgets() {
        controller.edit()
    }

    @objc private func showWelcomeTour() {
        onboarding.show()
    }

    // MARK: Clipboard privacy

    @objc private func editClipboardPrivacy() {
        let store = controller.model.clipboard
        let current = store.excludedBundleIDs.isEmpty ? "None yet." : store.excludedBundleIDs.joined(separator: ", ")
        let alert = NSAlert()
        alert.messageText = "Clipboard Privacy"
        alert.informativeText = """
        Mochi already skips concealed and transient copies and 1Password. Add other apps by bundle identifier, separated by commas; their copies are never recorded.

        Ignored now: \(current)
        """
        let field = NSTextField(string: store.excludedBundleIDs.joined(separator: ", "))
        field.placeholderString = "com.example.passwordmanager"
        field.frame = NSRect(x: 0, y: 0, width: 340, height: 24)
        field.setAccessibilityLabel("Ignored bundle identifiers")
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            let ids = field.stringValue
                .split(whereSeparator: { $0 == "," || $0 == "\n" })
                .map(String.init)
            store.setExcludedBundleIDs(ids)
        }
    }

    // MARK: Settings transfer

    @objc private func exportSettings() {
        let panel = NSSavePanel()
        panel.title = "Export Mochi Settings"
        panel.prompt = "Export"
        panel.nameFieldStringValue = "Mochi Settings.plist"
        panel.allowedContentTypes = [.propertyList]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let count = try SettingsTransfer.export(from: .standard, to: url)
            showFeatureAlert(
                title: "Settings exported",
                message: "\(count) settings were written to \(url.lastPathComponent). API keys stay in the Keychain and are not included."
            )
        } catch {
            showFeatureAlert(title: "Couldn't export settings", message: error.localizedDescription)
        }
    }

    @objc private func importSettings() {
        let panel = NSOpenPanel()
        panel.title = "Import Mochi Settings"
        panel.prompt = "Import"
        panel.allowedContentTypes = [.propertyList]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let count = try SettingsTransfer.importSettings(from: url, into: .standard)
            settingsBackup.flush()
            let alert = NSAlert()
            alert.messageText = "Settings imported"
            alert.informativeText = "\(count) settings were applied. Quit and reopen Mochi to use them. API keys stay in the Keychain, so enter them again if this Mac doesn't have them yet."
            alert.addButton(withTitle: "Quit Mochi")
            alert.addButton(withTitle: "Later")
            if alert.runModal() == .alertFirstButtonReturn {
                NSApp.terminate(nil)
            }
        } catch {
            showFeatureAlert(title: "Couldn't import settings", message: error.localizedDescription)
        }
    }

    /// The standard About box (name, version and icon from Info.plist). The app
    /// is an accessory, so it is brought forward first.
    @objc private func showAbout() {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    @objc private func togglePanel() {
        controller.toggle()
    }

    // MARK: Notch shortcut

    @objc private func changeNotchShortcut() {
        if let panel = notchShortcutPanel {
            panel.makeKey()
            return
        }
        let panel = PillPanel()
        panel.onCancel = { [weak self] in self?.closeNotchShortcutPanel() }
        let view = NotchShortcutView(
            shortcut: notchSettings.shortcut,
            accent: controller.model.accent,
            apply: { [weak self] candidate in
                self?.applyNotchShortcut(candidate) ?? "Mochi isn't available."
            },
            onRecording: { [weak self] recording in
                guard let self else { return }
                if recording { self.hotKey.unregister() } else { self.hotKey.register() }
            },
            done: { [weak self] in self?.closeNotchShortcutPanel() }
        )
        let size = NSHostingView(rootView: view).fittingSize
        panel.contentView = NotchHostingView(rootView: view)
        if let screen = controller.currentScreen {
            let geometry = NotchGeometry(screen: screen)
            let top = screen.frame.maxY - geometry.topInset - geometry.notchSize.height - 10
            let frame = CGRect(x: screen.frame.midX - size.width / 2, y: top - size.height,
                               width: size.width, height: size.height)
            panel.setFrame(frame.integral, display: true)
        }
        panel.orderFrontRegardless()
        panel.makeKey()
        notchShortcutPanel = panel
    }

    private func closeNotchShortcutPanel() {
        notchShortcutPanel?.orderOut(nil)
        notchShortcutPanel = nil
    }

    private func applyNotchShortcut(_ candidate: Shortcut) -> String? {
        let others = [pillSettings.shortcut, pillSettings.clipboardShortcut]
        if let problem = notchSettings.problem(for: candidate, otherShortcuts: others) {
            return problem
        }
        guard hotKey.change(keyCode: candidate.keyCode, modifiers: candidate.modifiers,
                            keyName: candidate.keyName) else {
            return "That shortcut is already taken by another app."
        }
        notchSettings.shortcut = candidate
        updateOpenItem()
        return nil
    }

    private func updateOpenItem() {
        openItem.keyEquivalent = notchSettings.shortcut.keyName.lowercased()
        openItem.keyEquivalentModifierMask = HotKey.modifierFlags(notchSettings.shortcut.modifiers)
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
