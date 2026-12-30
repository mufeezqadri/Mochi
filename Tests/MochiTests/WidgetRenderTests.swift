import AppKit
import SwiftUI
import Testing
@testable import Mochi

/// Draws every widget kind at every size it comes in to PNGs, so a person
/// can look at them: `<kind>-<size>.png` holding content, and
/// `<kind>-<size>-<state>.png` for its other states (empty, no permission,
/// loading…). Runs only when `MOCHI_WIDGET_RENDERS` names a folder; it
/// asks for nothing and touches no network.
@Suite("Widget renders", .enabled(if: WidgetRenders.folder != nil))
@MainActor
final class WidgetRenderTests {
    let scratch = ScratchDefaults()
    let pasteboard = makePrivatePasteboard()
    let model: NotchViewModel
    var files: URL?
    private var pending: [(AnyView, CGSize, String)] = []

    init() {
        model = NotchViewModel(defaults: scratch.defaults, pasteboard: pasteboard, calendarAccess: .granted,
                               weatherFetcher: RenderFetcher(), locationProvider: RenderLocations())
    }

    isolated deinit {
        if let files { removeTemporaryDirectory(files) }
        model.timers.cancelAll()
        pasteboard.releaseGlobally()
        scratch.tearDown()
    }

    private func cell(_ size: WidgetSize) -> CGSize {
        WidgetGrid.frame(for: size, at: .origin, in: model.pageSize, gap: Theme.grid).size
    }

    private func save(_ view: some View, _ size: WidgetSize, _ name: String) throws {
        let cell = cell(size)
        let accent = model.accent
        let content = view
            .frame(width: cell.width, height: cell.height)
            .padding(14)
            .background(LinearGradient(colors: [accent.panelMid, accent.panelBottom], startPoint: .top, endPoint: .bottom))
            .environment(\.colorScheme, .dark)
        pending.append((AnyView(content), CGSize(width: cell.width + 28, height: cell.height + 28), name))
    }

    /// Draws what `save` queued, in offscreen windows (scroll views and
    /// AppKit controls only draw there), once their entrances have played.
    private func flush() async throws {
        let folder = try #require(WidgetRenders.folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let hosts = pending.map { view, size, name -> (NSWindow, NSHostingView<AnyView>, String) in
            let host = NSHostingView(rootView: view)
            host.frame = CGRect(origin: .zero, size: size)
            let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            return (window, host, name)
        }
        pending = []
        try await Task.sleep(for: .milliseconds(900))
        for (window, host, name) in hosts {
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
                Issue.record("\(name) has no bitmap")
                continue
            }
            host.cacheDisplay(in: host.bounds, to: rep)
            let data = try #require(rep.representation(using: .png, properties: [:]), "\(name)")
            try data.write(to: folder.appendingPathComponent("\(name).png"))
            window.close()
        }
    }

    private func widget(_ kind: WidgetKind, _ size: WidgetSize) -> WidgetView {
        WidgetView(model: model, item: Miniature.sample(kind, size), standIn: true)
    }

    private func name(_ kind: WidgetKind, _ size: WidgetSize, _ state: String? = nil) -> String {
        "\(kind.rawValue)-\(size.rawValue)" + (state.map { "-\($0)" } ?? "")
    }

    /// Every kind, every size, content and other states.
    @Test func renderEveryKindAtEverySize() async throws {
        // Empty first.
        for size in WidgetKind.nowPlaying.sizes {
            try save(widget(.nowPlaying, size), size, name(.nowPlaying, size, "empty"))
            try save(NowPlayingEmptyFace(size: size, accent: model.accent, universal: false, automationDenied: true,
                                         apps: MediaSource.launchable)
                        .padding(NowPlayingLayout.insets(for: size)).card(accent: model.accent),
                     size, name(.nowPlaying, size, "denied"))
        }
        for kind in [WidgetKind.shelf, .clipboard, .shelfAndClipboard, .appShortcuts] {
            for size in kind.sizes {
                try save(WidgetView(model: model, item: WidgetItem(kind: kind, size: size, position: .origin), standIn: true),
                         size, name(kind, size, "empty"))
            }
        }
        for size in WidgetKind.askAI.sizes {
            try save(widget(.askAI, size), size, name(.askAI, size, "noclip"))
        }
        for size in WidgetKind.timer.sizes {
            try save(widget(.timer, size), size, name(.timer, size))
        }
        for (access, state) in [(CalendarService.Access.notDetermined, "connect"), (.denied, "denied")] {
            let other = NotchViewModel(defaults: scratch.defaults, pasteboard: pasteboard, calendarAccess: access,
                                       weatherFetcher: RenderFetcher(), locationProvider: RenderLocations())
            for kind in [WidgetKind.glance, .nextEvent] {
                for size in kind.sizes {
                    try save(WidgetView(model: other, item: WidgetItem(kind: kind, size: size, position: .origin), standIn: true),
                             size, name(kind, size, state))
                }
            }
        }
        for kind in [WidgetKind.glance, .nextEvent] {
            for size in kind.sizes {
                try save(widget(kind, size), size, name(kind, size, "clear"))
            }
        }

        // Then content.
        try await flush()
        try fill()
        for kind in WidgetKind.allCases where ![.timer, .battery, .record, .weather].contains(kind) {
            for size in kind.sizes {
                try save(widget(kind, size), size, name(kind, size))
            }
        }
        try await flush()
        model.shelfClipboardPane = .files
        for size in WidgetKind.shelfAndClipboard.sizes {
            try save(widget(.shelfAndClipboard, size), size, name(.shelfAndClipboard, size, "files"))
        }
        _ = model.timers.start(25 * 60)
        for size in WidgetKind.timer.sizes {
            try save(widget(.timer, size), size, name(.timer, size, "running"))
        }
        try await flush()
        model.timers.cancelAll()
        for size in WidgetKind.battery.sizes {
            try save(BatteryFace(level: 76, symbolName: BatteryService.symbol(level: 76, pluggedIn: false),
                                 tint: model.accent.accentText, accent: model.accent, size: size),
                     size, name(.battery, size))
            try save(BatteryFace(level: 64, symbolName: BatteryService.symbol(level: 64, pluggedIn: true),
                                 tint: Theme.charging, isPluggedIn: true, accent: model.accent, size: size),
                     size, name(.battery, size, "charging"))
            let devices = [
                DeviceBattery(name: "AirPods Pro", address: "a", symbolName: "airpods.pro", battery: BluetoothBattery(left: 80, right: 75)),
                DeviceBattery(name: "Keyboard", address: "b", symbolName: "keyboard", battery: BluetoothBattery(single: 41)),
            ]
            try save(BatteryFace(level: 76, symbolName: BatteryService.symbol(level: 76, pluggedIn: false),
                                 tint: model.accent.accentText, accent: model.accent, size: size, devices: devices),
                     size, name(.battery, size, "devices"))
            try save(BatteryFace(level: 12, symbolName: BatteryService.symbol(level: 12, pluggedIn: false),
                                 tint: Theme.low, accent: model.accent, size: size),
                     size, name(.battery, size, "low"))
            try save(BatteryFace(level: 100, symbolName: "", tint: model.accent.accentText, accent: model.accent,
                                 size: size, hasBattery: false, devices: Array(devices.prefix(1))),
                     size, name(.battery, size, "desktop"))
        }
        let states: [(String?, RecordFaceState)] = [
            (nil, .ready(preparing: false)), ("live", .live(elapsed: 754, paused: false)),
            ("paused", .live(elapsed: 3_754, paused: true)), ("saving", .saving),
        ]
        for size in WidgetKind.record.sizes {
            for (state, face) in states {
                try save(RecordWidgetFace(state: face, size: size, accent: model.accent, shortcut: "⌥⇧R",
                                          microphone: true, systemAudio: true, camera: false),
                         size, name(.record, size, state))
            }
        }
        let report = try RenderFetcher.forecast().report(place: "London", fetchedAt: .now)
        let weather: [(String?, WeatherService.State)] = [
            (nil, .ready(report)), ("loading", .loading), ("location", .needsLocation),
            ("failed", .failed("Couldn't load the weather.")),
        ]
        for size in WidgetKind.weather.sizes {
            for (state, value) in weather {
                try save(WeatherFace(state: value, unit: .celsius, size: size, accent: model.accent, twelveHour: true),
                         size, name(.weather, size, state))
            }
        }
        try await flush()
    }

    /// Every dictation face, including states the generic idle render misses.
    @Test func renderFreeFlowStates() async throws {
        let states: [(String, FreeFlowFaceState)] = [
            ("setup", .needsSetup),
            ("ready", .ready(blocked: nil)),
            ("blocked", .ready(blocked: "Allow microphone")),
            ("listening", .listening(elapsed: 754, canStop: true)),
            ("holding", .listening(elapsed: 754, canStop: false)),
            ("transcribing", .typing),
            ("warning", .warning("Cleanup unavailable — used raw transcript")),
            ("failed", .failed("The transcription provider could not be reached")),
        ]
        for size in WidgetKind.freeFlow.sizes {
            for (name, state) in states {
                let compact: String? = switch state {
                case .ready(let blocked): blocked == nil ? "Hold Fn" : "Mic access"
                default: nil
                }
                try save(FreeFlowWidgetFace(
                    state: state, level: 0.72, size: size, accent: model.accent,
                    hint: "Hold Fn or tap ⌘ Fn", compactHint: compact
                ), size, "freeFlow-\(size.rawValue)-\(name)")
            }
        }
        try await flush()
    }

    /// Clip card headers, resting and hovered, with a short and a very long
    /// app name, at the narrowest and widest card widths.
    @Test func renderClipHeaders() async throws {
        let accent = model.accent
        for name in ["Notes", "Extraordinarily Long Application Name Pro Max Ultra"] {
            for width in [ClipCardHeader.narrowestCard, ClipCardHeader.widestCard] {
                for hovered in [false, true] {
                    for pinned in [false, true] {
                        let item = ClipboardStore.Item(id: UUID(), kind: .text, text: "Lunch at 1 with Sam, then the design review.",
                                                       thumbnail: nil, imageData: nil, pinned: pinned, date: .now,
                                                       key: UUID().uuidString, source: SourceApp(bundleID: nil, name: name))
                        let card = VStack(alignment: .leading, spacing: 6) {
                            ClipCardHeader(item: item, store: model.clipboard, accent: accent, copied: false, showsActions: hovered)
                            Text(item.text).font(Theme.body).foregroundStyle(Theme.text).lineLimit(2)
                        }
                        .padding(10)
                        .frame(width: width + 20, alignment: .topLeading)
                        .card(highlighted: hovered, accent: accent)
                        .padding(10)
                        .background(accent.panelBottom)
                        .environment(\.colorScheme, .dark)
                        pending.append((AnyView(card), CGSize(width: width + 40, height: 90),
                                        "clipheader-\(name.count > 10 ? "long" : "short")-\(Int(width))"
                                            + (hovered ? "-hover" : "") + (pinned ? "-pinned" : "")))
                    }
                }
            }
        }
        try await flush()
    }

    /// The edit tray's inspector for each kind: its size chips.
    @Test func renderInspectors() throws {
        let folder = try #require(WidgetRenders.folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let tray = CGSize(width: model.pageSize.width, height: NotchLayout.trayHeight - NotchLayout.trayGap)
        for kind in WidgetKind.allCases {
            let scratch = ScratchDefaults()
            defer { scratch.tearDown() }
            let model = NotchViewModel(defaults: scratch.defaults, pasteboard: pasteboard, calendarAccess: .denied,
                                       weatherFetcher: RenderFetcher(), locationProvider: RenderLocations())
            model.beginEditing()
            let editor = try #require(model.editor)
            if let blocker = editor.store.layout.blocker(of: kind), blocker.kind != kind { editor.remove(widget: blocker.id) }
            editor.addWidgetPage()
            editor.add(kind: kind, size: kind.sizes.first)
            let widget = try #require(editor.store.layout.pages.flatMap(\.widgets).first { $0.kind == kind })
            editor.selectPage(try #require(editor.store.layout.page(of: widget.id)).id)
            editor.select(widget: widget.id)
            let view = EditTray(model: model, editor: editor, drag: EditDrag())
                .frame(width: tray.width, height: tray.height)
                .padding(14)
                .background(model.accent.panelBottom)
                .environment(\.colorScheme, .dark)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            let image = try #require(renderer.cgImage)
            try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
                .write(to: folder.appendingPathComponent("inspector-\(kind.rawValue).png"))
            model.endEditing()
        }
    }

    /// A track with artwork, files on the Shelf, clips, calendar events.
    private func fill() throws {
        model.nowPlaying.backend = .universal
        model.nowPlaying.apply(MediaRemoteUpdate(
            bundleID: .set("com.spotify.client"), parentBundleID: .clear, title: .set("Midnight City"),
            artist: .set("M83"), album: .set("Hurry Up, We're Dreaming"), playing: .set(true), duration: .set(243),
            elapsed: .set(98), timestamp: .set(.now), playbackRate: .set(1), artwork: .set(Self.artwork())
        ))

        let dir = try makeTemporaryDirectory()
        files = dir
        let names = ["Quarterly report.pdf", "Mochi icon.png", "Notes from Tuesday.txt", "Invoice 2041.pdf"]
        let urls = try names.map { name -> URL in
            let url = dir.appendingPathComponent(name)
            try "x".write(to: url, atomically: true, encoding: .utf8)
            return url
        }
        model.shelf.add(urls)

        for text in ["https://example.com/design/notch-widgets", "Lunch at 1 with Sam, then the design review.",
                     "The quick brown fox jumps over the lazy dog, twice before breakfast."] {
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
            model.clipboard.poll()
        }

        let now = Date.now
        let meet = MeetingLink.find(in: ["https://meet.google.com/abc-defg-hij"])
        let events: [CalendarService.UpcomingEvent] = [
            .init(title: "Design review", start: now.addingTimeInterval(25 * 60), end: now.addingTimeInterval(85 * 60),
                  color: .orange, id: "a", meetingLink: meet),
            .init(title: "1:1 with Sam", start: now.addingTimeInterval(2 * 3600), end: now.addingTimeInterval(2.5 * 3600),
                  color: .blue, id: "b"),
            .init(title: "Ship the notch widgets", start: now.addingTimeInterval(4 * 3600),
                  end: now.addingTimeInterval(5 * 3600), color: .green, id: "c"),
            .init(title: "Dinner", start: now.addingTimeInterval(6 * 3600), end: now.addingTimeInterval(7 * 3600),
                  color: .pink, id: "d"),
        ]
        model.calendar.nextEvent = events[0]
        model.calendar.upcomingEvents = events
    }

    /// A soft two-colour square for the artwork.
    private static func artwork() -> Data {
        let image = makeImage(width: 64, height: 64) { x, y in
            (UInt8(200 - x), UInt8(80 + y), UInt8(150 + x / 2), 255)
        }
        return image.tiffRepresentation ?? Data()
    }
}

enum WidgetRenders {
    /// Where the PNGs go; nil skips the suite.
    static var folder: URL? {
        ProcessInfo.processInfo.environment["MOCHI_WIDGET_RENDERS"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }
}

// A trimmed real response for London, like the weather tests'.
private struct RenderFetcher: WeatherFetching {
    static let json = """
    {"utc_offset_seconds": 0, "current": {"time": "2026-11-19T13:30", "temperature_2m": 8.8, "weather_code": 2, "is_day": 1}, "hourly": {"time": ["2026-11-19T13:00", "2026-11-19T14:00", "2026-11-19T15:00", "2026-11-19T16:00", "2026-11-19T17:00", "2026-11-19T18:00", "2026-11-19T19:00"], "temperature_2m": [8.7, 9.7, 9.9, 9.1, 8.3, 7.9, 7.5], "weather_code": [2, 2, 3, 61, 61, 3, 3]}, "daily": {"time": ["2026-11-19", "2026-11-20"], "temperature_2m_max": [10.2, 9.5], "temperature_2m_min": [6.4, 5.5], "weather_code": [63, 51]}}
    """

    static func forecast() throws -> OpenMeteoForecast {
        try JSONDecoder().decode(OpenMeteoForecast.self, from: Data(json.utf8))
    }

    func forecast(at coordinate: WeatherCoordinate) async throws -> OpenMeteoForecast { try Self.forecast() }
    func geocode(_ name: String) async throws -> [WeatherCity] { [] }
}

@MainActor
private final class RenderLocations: LocationProviding {
    var authorization: LocationAuthorization = .denied
    var onAuthorizationChange: (() -> Void)?
    func requestAuthorization() {}
    func currentCoordinate() async throws -> WeatherCoordinate { WeatherCoordinate(latitude: 51.5, longitude: -0.12) }
}
