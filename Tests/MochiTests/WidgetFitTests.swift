import AppKit
import SwiftUI
import Testing
@testable import Mochi

/// Every widget must fit the grid cells its size spans. A widget whose
/// content needs more height than its cells is drawn past them and covers
/// the widget in the next row (one grid cell is 132 x 58 pt).
@Suite("Widgets fit their cells")
@MainActor
final class WidgetFitTests {
    let scratch = ScratchDefaults()
    let pasteboard = makePrivatePasteboard()
    let model: NotchViewModel

    init() {
        model = NotchViewModel(defaults: scratch.defaults, pasteboard: pasteboard, calendarAccess: .denied)
    }

    isolated deinit {
        pasteboard.releaseGlobally()
        scratch.tearDown()
    }

    private func cell(_ size: WidgetSize) -> CGSize {
        WidgetGrid.frame(for: size, at: GridPosition(column: 0, row: 0), in: model.pageSize, gap: Theme.grid).size
    }

    /// The size `view` takes when offered exactly the cells of `size`.
    private func taken(by view: some View, in size: WidgetSize) -> CGSize {
        NSHostingController(rootView: view.environment(\.colorScheme, .dark)).sizeThatFits(in: cell(size))
    }

    private func widget(_ kind: WidgetKind, _ size: WidgetSize, apps: [AppRef] = []) -> WidgetView {
        WidgetView(model: model, item: WidgetItem(id: UUID(), kind: kind, size: size, position: GridPosition(column: 0, row: 0), apps: apps))
    }

    private func expectFits(_ view: some View, in size: WidgetSize, _ what: String) {
        let taken = taken(by: view, in: size)
        let cell = cell(size)
        #expect(taken.height <= cell.height + 0.5, "\(what) needs \(taken.height) pt of height in a \(cell.height) pt cell")
        #expect(taken.width <= cell.width + 0.5, "\(what) needs \(taken.width) pt of width in a \(cell.width) pt cell")
    }

    /// The calendar prompt in the shared button style: one line, inside the
    /// card at every size of every widget that shows it (the one-column
    /// Glance shortens it to "Calendar"; the tooltip keeps the full title).
    @Test(arguments: [WidgetKind.glance, .nextEvent], [CalendarService.Access.notDetermined, .denied])
    func calendarButtonStaysOnOneLine(kind: WidgetKind, access: CalendarService.Access) {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        let model = NotchViewModel(defaults: scratch.defaults, pasteboard: pasteboard, calendarAccess: access)
        let row = EventRow(calendar: model.calendar, accent: model.accent, now: .now)
        let oneLine = NSHostingController(rootView: ConnectCalendarButton(accent: model.accent) {})
            .sizeThatFits(in: CGSize(width: 1000, height: 1000)).height
        for size in kind.sizes {
            let width = cell(size).width - 2 * Theme.cardPadding
            let taken = NSHostingController(rootView: row.environment(\.colorScheme, .dark))
                .sizeThatFits(in: CGSize(width: width, height: 1000))
            #expect(taken.width <= width + 0.5, "\(kind) \(size) \(access): \(taken.width) pt wide in \(width) pt")
            #expect(taken.height <= oneLine + 0.5, "\(kind) \(size) \(access): \(taken.height) pt tall, one line is \(oneLine) pt")
            let widget = WidgetView(model: model, item: WidgetItem(id: UUID(), kind: kind, size: size, position: GridPosition(column: 0, row: 0)))
            expectFits(widget, in: size, "\(kind) \(size) \(access)")
        }
    }

    /// A next event with a call link shows a Join button; an empty granted
    /// calendar shows the add-calendars link. Both fit every size.
    @Test(arguments: [WidgetKind.glance, .nextEvent], [true, false])
    func joinButtonAndEmptyStateFit(kind: WidgetKind, withMeeting: Bool) {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        let model = NotchViewModel(defaults: scratch.defaults, pasteboard: pasteboard, calendarAccess: .granted)
        if withMeeting {
            model.calendar.nextEvent = .init(
                title: "Quarterly planning with the whole extended leadership team", start: .now.addingTimeInterval(300),
                end: .now.addingTimeInterval(2100), color: .blue, id: "e",
                meetingLink: MeetingLink.find(in: ["https://meet.google.com/abc-defg-hij"]))
        }
        for size in kind.sizes {
            let width = cell(size).width - 2 * Theme.cardPadding
            let row = EventRow(calendar: model.calendar, accent: model.accent, now: .now)
            let taken = NSHostingController(rootView: row.environment(\.colorScheme, .dark))
                .sizeThatFits(in: CGSize(width: width, height: 1000))
            #expect(taken.width <= width + 0.5, "\(kind) \(size) meeting \(withMeeting): \(taken.width) pt wide in \(width) pt")
            let widget = WidgetView(model: model, item: WidgetItem(id: UUID(), kind: kind, size: size, position: GridPosition(column: 0, row: 0)))
            expectFits(widget, in: size, "\(kind) \(size) meeting \(withMeeting)")
        }
    }

    /// Long events, each with a call link, one to several, today or
    /// tomorrow: every size of every calendar widget.
    @Test(arguments: [WidgetKind.glance, .nextEvent], [1, 2, 5])
    func agendaFits(kind: WidgetKind, count: Int) {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        let model = NotchViewModel(defaults: scratch.defaults, pasteboard: pasteboard, calendarAccess: .granted)
        for offset: TimeInterval in [300, 26 * 3600] {
            let link = MeetingLink.find(in: ["https://meet.google.com/abc-defg-hij"])
            var events: [CalendarService.UpcomingEvent] = []
            for n in 0..<count {
                let start = Date.now.addingTimeInterval(offset + Double(n) * 1800)
                events.append(.init(title: "Quarterly planning with the whole extended leadership team \(n)",
                                    start: start, end: start.addingTimeInterval(3600), color: .blue, id: "e\(n)",
                                    meetingLink: link))
            }
            model.calendar.nextEvent = events.first
            model.calendar.upcomingEvents = events
            for size in kind.sizes {
                let widget = WidgetView(model: model, item: WidgetItem(kind: kind, size: size, position: .origin))
                expectFits(widget, in: size, "\(kind) \(size) \(count) events from \(offset) s")
            }
        }
    }

    @Test func connectCalendarShortensOnlyWhenItMustFit() {
        let wide = NSHostingController(rootView: Label(ConnectCalendarButton.title, systemImage: ConnectCalendarButton.symbol).buttonText())
            .sizeThatFits(in: CGSize(width: 1000, height: 1000))
        let short = NSHostingController(rootView: Label(ConnectCalendarButton.shortTitle, systemImage: ConnectCalendarButton.symbol).buttonText())
            .sizeThatFits(in: CGSize(width: 1000, height: 1000))
        #expect(short.width < wide.width)
        #expect(short.height == wide.height)
        // Next Event's wide card has room for the whole title.
        #expect(wide.width + 20 <= cell(.wide).width - 2 * Theme.cardPadding)
    }

    @Test func oneCellIs132By58Points() {
        #expect(cell(.small) == CGSize(width: 132, height: 58))
    }

    @Test(arguments: WidgetKind.allCases.filter(\.isAvailable))
    func fitsItsCells(kind: WidgetKind) {
        for size in kind.sizes {
            // App Shortcuts is measured full, its tallest state.
            let apps = (0..<kind.appLimit(for: size)).map { AppRef(bundleID: nil, path: "/nowhere/App\($0).app", name: "Application \($0)") }
            expectFits(widget(kind, size, apps: apps), in: size, "\(kind) \(size)")
        }
    }

    @Test func emptyAppShortcutsFits() {
        for size in WidgetKind.appShortcuts.sizes {
            expectFits(widget(.appShortcuts, size), in: size, "empty appShortcuts \(size)")
        }
    }

    /// The test host has no battery reading, so the face is measured directly
    /// at the widest level, charging and low; with no devices, one, and
    /// three with long names; and on a Mac with no battery.
    @Test(arguments: [(100, true), (100, false), (5, false), (50, false)])
    func batteryFaceFits(level: Int, pluggedIn: Bool) {
        let pods = DeviceBattery(name: "Zee's AirPods Pro with a long name", address: "a", symbolName: "airpods.pro",
                                 battery: BluetoothBattery(left: 100, right: 5, case: 40))
        let headphones = DeviceBattery(name: "Headphones", address: "b", symbolName: "headphones",
                                       battery: BluetoothBattery(single: 100))
        let speaker = DeviceBattery(name: "Speaker", address: "c", symbolName: "hifispeaker.fill",
                                    battery: BluetoothBattery(single: 55))
        for devices in [[], [pods], [pods, headphones, speaker]] {
            for hasBattery in [true, false] {
                for size in WidgetKind.battery.sizes {
                    let face = BatteryFace(
                        level: level,
                        symbolName: BatteryService.symbol(level: level, pluggedIn: pluggedIn),
                        tint: pluggedIn ? Theme.charging : Theme.low,
                        isPluggedIn: pluggedIn,
                        accent: model.accent,
                        size: size, hasBattery: hasBattery, devices: devices
                    )
                    expectFits(face, in: size, "battery \(level)% \(size) devices \(devices.count) battery \(hasBattery)")
                }
            }
        }
    }

    /// A running timer shows its time inside the ring; the longest is 99:00.
    /// Then paused, and with two more running beside it.
    @Test func runningTimerFits() {
        let timer = model.timers.start(TimerService.maxDuration)
        defer { model.timers.cancelAll() }
        for size in WidgetKind.timer.sizes {
            expectFits(widget(.timer, size), in: size, "running timer \(size)")
        }
        model.timers.toggle(timer)
        for size in WidgetKind.timer.sizes {
            expectFits(widget(.timer, size), in: size, "paused timer \(size)")
        }
        _ = model.timers.start(3599)
        _ = model.timers.start(60)
        for size in WidgetKind.timer.sizes {
            expectFits(widget(.timer, size), in: size, "three timers \(size)")
        }
    }

    /// An idle timer shows the custom duration, up to 99 minutes.
    @Test func idleTimerFitsTheLongestCustomDuration() {
        model.timers.customDuration = TimerService.maxDuration
        for size in WidgetKind.timer.sizes {
            expectFits(widget(.timer, size), in: size, "idle timer \(size)")
        }
    }

    /// The Record widget in every state, with the longest time and shortcut.
    @Test(arguments: [
        RecordFaceState.ready(preparing: false), .ready(preparing: true),
        .live(elapsed: 36_000, paused: false), .live(elapsed: 3_599, paused: true), .saving,
    ])
    func recordFacesFit(state: RecordFaceState) {
        for size in WidgetKind.record.sizes {
            let face = RecordWidgetFace(state: state, size: size, accent: model.accent, shortcut: "⌃⌥⇧⌘F12",
                                        microphone: false, systemAudio: true, camera: true)
            expectFits(face, in: size, "record \(state) \(size)")
        }
    }

    @Test func fullSizeIsTheWholePage() {
        #expect(cell(.full) == model.pageSize)
    }

    /// The Shelf and the Clipboard measured holding things, not only empty.
    @Test func filledShelfAndClipboardFit() throws {
        let dir = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(dir) }
        let files = try (0..<4).map { n -> URL in
            let url = dir.appendingPathComponent("A file with a long name \(n).txt")
            try "x".write(to: url, atomically: true, encoding: .utf8)
            return url
        }
        model.shelf.add(files)
        for size in WidgetKind.shelf.sizes {
            expectFits(widget(.shelf, size), in: size, "filled shelf \(size)")
        }
        for text in ["First clip", "https://example.com/a/long/link", "A third clip that runs on for a while"] {
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
            model.clipboard.poll()
        }
        #expect(model.clipboard.items.count == 3)
        for size in WidgetKind.clipboard.sizes {
            expectFits(widget(.clipboard, size), in: size, "filled clipboard \(size)")
        }
    }

    /// The clipboard with a pin (the Pinned chip) and with the search field
    /// open, at every size it can have, and in the half tile Shelf & Clipboard gives it.
    @Test func clipboardFitsWithPinnedChipAndSearchOpen() throws {
        for text in ["First clip", "https://example.com/a/long/link", "A third clip that runs on for a while"] {
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
            model.clipboard.poll()
        }
        model.clipboard.togglePin(try #require(model.clipboard.items.first))
        for size in WidgetKind.clipboard.sizes {
            expectFits(widget(.clipboard, size), in: size, "pinned clipboard \(size)")
            // Wide and Tall are a strip and a list, without the search.
            guard size.area >= 4 else { continue }
            let open = ClipboardView(store: model.clipboard, accent: model.accent, showsHero: size == .full, startsSearching: true)
            expectFits(open, in: size, "clipboard with search \(size)")
            let pinned = ClipboardView(store: model.clipboard, accent: model.accent, showsHero: size == .full,
                                       startsSearching: true, startsFilter: .pinned)
            expectFits(pinned, in: size, "pinned filter with search \(size)")
        }
        // Side by side only from Extra Large up.
        for size in WidgetKind.shelfAndClipboard.sizes where size.columns >= 3 {
            let half = (cell(size).width - Theme.grid) / 2
            let view = ClipboardView(store: model.clipboard, accent: model.accent, showsHero: false, compact: true,
                                     startsSearching: true).frame(width: half)
            expectFits(view, in: size, "half-tile clipboard with search \(size)")
        }
    }

    /// Shelf & Clipboard at every size, with each pane of the switch (Wide,
    /// Tall and Large), empty and then holding files and clips, including an
    /// image and files.
    @Test func shelfAndClipboardFits() throws {
        func check(_ state: String) {
            for pane in ShelfClipboardPane.allCases {
                model.shelfClipboardPane = pane
                for size in WidgetKind.shelfAndClipboard.sizes {
                    expectFits(widget(.shelfAndClipboard, size), in: size, "\(state) shelf & clipboard \(size) \(pane)")
                }
            }
        }
        check("empty")
        let dir = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(dir) }
        let files = try (0..<4).map { n -> URL in
            let url = dir.appendingPathComponent("A file with a long name \(n).txt")
            try "x".write(to: url, atomically: true, encoding: .utf8)
            return url
        }
        model.shelf.add(files)
        for text in ["First clip", "https://example.com/a/long/link", "A third clip that runs on for a while"] {
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
            model.clipboard.poll()
        }
        check("filled")
        pasteboard.clearContents()
        pasteboard.writeObjects(files as [NSURL])
        model.clipboard.poll()
        pasteboard.clearContents()
        pasteboard.writeObjects([makeImage(width: 400, height: 900) { _, _ in (200, 120, 90, 255) }])
        model.clipboard.poll()
        model.clipboard.togglePin(try #require(model.clipboard.items.first))
        check("with files, an image and a pin")
    }

    /// Ask AI with no clip, then with a long copied paragraph, at every size.
    @Test func askAIFitsWithAndWithoutAClip() {
        for size in WidgetKind.askAI.sizes {
            expectFits(widget(.askAI, size), in: size, "ask AI without a clip \(size)")
        }
        pasteboard.clearContents()
        pasteboard.setString(String(repeating: "A rather long copied paragraph that goes on and on. ", count: 12),
                             forType: .string)
        model.clipboard.poll()
        for size in WidgetKind.askAI.sizes {
            expectFits(widget(.askAI, size), in: size, "ask AI with a clip \(size)")
        }
    }

    /// Now Playing with a long title and artist, playing, at every size.
    @Test func nowPlayingFitsWithALongTrack() {
        model.nowPlaying.backend = .universal
        model.nowPlaying.apply(remoteUpdate(title: "Samar Jafri | All Trending Songs | Chalo Na (Extended Mix)",
                                            artist: "Audivo Studio and the Long Named Orchestra", playing: true,
                                            duration: 3 * 3600 + 59))
        for size in WidgetKind.nowPlaying.sizes {
            expectFits(widget(.nowPlaying, size), in: size, "now playing \(size)")
        }
    }

    /// Now Playing live (no duration) and paused, at every size.
    @Test func nowPlayingFitsLiveAndPaused() {
        model.nowPlaying.backend = .universal
        for (duration, playing) in [(0.0, true), (200.0, false)] {
            model.nowPlaying.apply(remoteUpdate(title: "A radio station with a long name", artist: "", playing: playing,
                                                duration: duration))
            for size in WidgetKind.nowPlaying.sizes {
                expectFits(widget(.nowPlaying, size), in: size, "now playing \(size) duration \(duration) playing \(playing)")
            }
        }
    }

    /// Nothing playing: each hint, Automation denied, with and without the
    /// players to open, at every size.
    @Test(arguments: [true, false], [true, false])
    func nowPlayingEmptyFacesFit(universal: Bool, denied: Bool) {
        for apps in [[], MediaSource.launchable] {
            for size in WidgetKind.nowPlaying.sizes {
                let face = NowPlayingEmptyFace(size: size, accent: model.accent, universal: universal,
                                               automationDenied: denied, apps: apps)
                    .padding(NowPlayingLayout.insets(for: size))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                expectFits(face, in: size, "empty now playing \(size) universal \(universal) denied \(denied) apps \(apps.count)")
            }
        }
    }

    /// The big times shrink only as far as they allow: Glance's "12:59" and
    /// its day period in the one-column card (0.8), the small Clock's
    /// "12:59 PM" (0.7). Beyond that they would truncate.
    @Test func bigTimesFitTheirCardsAtTheirMinimumScale() {
        let glanceRoom = cell(.tall).width - 2 * Theme.cardPadding
        let hero = HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text("12:59").font(Theme.hero).tracking(-0.5)
            Text("PM").font(Theme.time(13, weight: .medium))
        }
        let heroWidth = NSHostingView(rootView: hero).fittingSize.width
        #expect(heroWidth * 0.8 <= glanceRoom, "Glance hero needs \(heroWidth) pt in \(glanceRoom)")
        let clockRoom = cell(.small).width - 2 * Theme.cardPadding
        let clockWidth = NSHostingView(rootView: Text("12:59 PM").font(Theme.time(23))).fittingSize.width
        #expect(clockWidth * 0.7 <= clockRoom, "small Clock needs \(clockWidth) pt in \(clockRoom)")
        let line = NSHostingView(rootView: Text("WED 30 SEP · -100°").font(Theme.label).tracking(1.0)).fittingSize.width
        #expect(line * 0.8 <= glanceRoom, "Glance date line needs \(line) pt in \(glanceRoom)")
    }

    /// The edit tray below the page, as wide as the page: the gallery, and
    /// the inspector of every kind (App Shortcuts' app picker included).
    @Test func editTrayFitsThePanel() throws {
        let tray = CGSize(width: model.pageSize.width, height: NotchLayout.trayHeight - NotchLayout.trayGap)
        func expectTrayFits(_ model: NotchViewModel, _ what: String) throws {
            let editor = try #require(model.editor)
            let taken = NSHostingController(rootView: EditTray(model: model, editor: editor, drag: EditDrag())
                .environment(\.colorScheme, .dark)).sizeThatFits(in: tray)
            #expect(taken.width <= tray.width + 0.5 && taken.height <= tray.height + 0.5, "\(what): \(taken) in \(tray)")
        }
        model.beginEditing()
        try expectTrayFits(model, "gallery")
        model.endEditing()
        for kind in WidgetKind.allCases where kind.isAvailable {
            let scratch = ScratchDefaults()
            defer { scratch.tearDown() }
            let model = NotchViewModel(defaults: scratch.defaults, pasteboard: pasteboard, calendarAccess: .denied)
            model.beginEditing()
            let editor = try #require(model.editor)
            // A page of its own, so there is room for it (or the one it is
            // already on: the default layout holds Shelf & Clipboard).
            if let blocker = editor.store.layout.blocker(of: kind), blocker.kind != kind {
                editor.remove(widget: blocker.id)   // Shelf & Clipboard holds the Shelf's role
            }
            editor.addWidgetPage()
            editor.add(kind: kind)
            let widget = try #require(editor.store.layout.pages.flatMap(\.widgets).first { $0.kind == kind },
                                      "\(kind) was not added")
            editor.selectPage(try #require(editor.store.layout.page(of: widget.id)).id)
            editor.select(widget: widget.id)
            #expect(editor.widget?.kind == kind)
            try expectTrayFits(model, "inspector \(kind)")
            model.endEditing()
        }
    }

    /// Dictation's setup, permission, live, warning and failure faces all stay
    /// inside their cells, including long actionable messages.
    @Test func freeFlowEveryStateFits() {
        let states: [FreeFlowFaceState] = [
            .needsSetup,
            .ready(blocked: nil),
            .ready(blocked: "Accessibility and microphone access are required"),
            .listening(elapsed: 3599, canStop: true),
            .listening(elapsed: 3599, canStop: false),
            .typing,
            .warning("Cleanup unavailable — used raw transcript"),
            .failed("The transcription provider could not be reached"),
        ]
        for state in states {
            for size in WidgetKind.freeFlow.sizes {
                let face = FreeFlowWidgetFace(
                    state: state, level: 0.8, size: size, accent: model.accent,
                    hint: "Hold Right Option or tap Command-Fn"
                )
                expectFits(face, in: size, "FreeFlow \(state) \(size)")
            }
        }
    }

    /// The gallery shows each kind at each size, App Shortcuts with sample apps.
    @Test(arguments: WidgetKind.allCases.filter(\.isAvailable))
    func galleryMiniaturesFit(kind: WidgetKind) {
        for size in kind.sizes {
            let view = WidgetView(model: model, item: Miniature.sample(kind, size), standIn: true)
            expectFits(view, in: size, "gallery \(kind) \(size)")
        }
    }
}
