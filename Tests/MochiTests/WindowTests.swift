import AppKit
import Carbon.HIToolbox
import SwiftUI
import Testing
@testable import Mochi

@Suite("NotchGeometry")
struct NotchGeometryTests {
    @Test("Scale follows screen width against a 1920pt reference, clamped", arguments: [
        (1440.0, 0.85), (1512, 0.85), (1680, 0.875), (1920, 1), (2304, 1.15), (3000, 1.15), (0, 1), (-100, 1),
    ] as [(CGFloat, CGFloat)])
    func scale(width: CGFloat, expected: CGFloat) {
        #expect(abs(NotchGeometry.scale(forScreenWidth: width) - expected) < 1e-9)
    }

    @Test("Scale is monotonic and stays in range")
    func scaleMonotonic() {
        var previous: CGFloat = 0
        for width in stride(from: CGFloat(800), through: 4000, by: 40) {
            let s = NotchGeometry.scale(forScreenWidth: width)
            #expect(NotchGeometry.scaleRange.contains(s))
            #expect(s >= previous)
            previous = s
        }
    }

    @Test("Menu bar height from frames, with a 24pt floor")
    func menuBar() {
        let frame = CGRect(x: 0, y: 0, width: 1512, height: 982)
        #expect(NotchGeometry.menuBarHeight(frame: frame, visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 945)) == 37)
        #expect(NotchGeometry.menuBarHeight(frame: frame, visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 982)) == 24)
    }

    @Test("Hardware notch size comes from the auxiliary areas")
    func hardwareNotch() {
        let size = NotchGeometry.notchSize(
            screenWidth: 1512, safeAreaTop: 32,
            auxiliaryLeft: CGRect(x: 0, y: 950, width: 663, height: 32),
            auxiliaryRight: CGRect(x: 849, y: 950, width: 663, height: 32),
            menuBarHeight: 37
        )
        #expect(size == CGSize(width: 186, height: 32))
    }

    @Test("No notch (or no auxiliary areas): a small drawn notch inside the menu bar", arguments: [
        CGFloat(24), 25, 30, 44,
    ])
    func drawnNotch(menuBar: CGFloat) {
        let none = NotchGeometry.notchSize(screenWidth: 1920, safeAreaTop: 0, auxiliaryLeft: nil, auxiliaryRight: nil, menuBarHeight: menuBar)
        #expect(none == CGSize(width: 150, height: 16))
        #expect(none.height <= menuBar)
        // safe area without auxiliary areas also falls back
        let partial = NotchGeometry.notchSize(screenWidth: 1920, safeAreaTop: 32, auxiliaryLeft: nil, auxiliaryRight: nil, menuBarHeight: menuBar)
        #expect(partial.width == 150)
    }

    @Test("Real screens produce consistent geometry")
    @MainActor func realScreens() {
        for screen in NSScreen.screens {
            let g = NotchGeometry(screen: screen)
            // Every screen's island hangs from the top edge, with no gap.
            #expect(!g.isFloatingIsland)
            #expect(g.topInset == 0)
            #expect(g.notchSize.width > 0 && g.notchSize.height >= 16)
            #expect(g.menuBarHeight >= 24)
            #expect(NotchGeometry.scaleRange.contains(g.scale))
        }
    }
}

@Suite("DisplayPreference")
struct DisplayPreferenceTests {
    struct FakeScreen: Equatable {
        var uuid: String?
        var notch: Bool
    }

    let builtIn = FakeScreen(uuid: "BUILT-IN", notch: true)
    let external = FakeScreen(uuid: "EXTERNAL", notch: false)
    let other = FakeScreen(uuid: "OTHER", notch: false)

    func resolve(_ p: DisplayPreference, _ screens: [FakeScreen], main: FakeScreen?) -> FakeScreen? {
        DisplayPreference.resolve(p, screens: screens, main: main, uuid: \.uuid, hasNotch: \.notch)
    }

    @Test("Persistence round trip in a scratch suite")
    func persistence() {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        #expect(DisplayPreference.load(from: scratch.defaults) == .automatic)
        DisplayPreference.display("ABC-123").save(to: scratch.defaults)
        #expect(DisplayPreference.load(from: scratch.defaults) == .display("ABC-123"))
        DisplayPreference.automatic.save(to: scratch.defaults)
        #expect(DisplayPreference.load(from: scratch.defaults) == .automatic)
        #expect(scratch.defaults.object(forKey: "notch.displayPreference") == nil)
        scratch.defaults.set("", forKey: "notch.displayPreference")
        #expect(DisplayPreference.load(from: scratch.defaults) == .automatic)
    }

    @Test("Automatic prefers the notch screen, then main, then the first")
    func automatic() {
        #expect(resolve(.automatic, [external, builtIn], main: external) == builtIn)
        #expect(resolve(.automatic, [external, other], main: other) == other)
        #expect(resolve(.automatic, [external, other], main: nil) == external)
        #expect(resolve(.automatic, [], main: nil) == nil)
    }

    @Test("A chosen display wins while connected")
    func chosen() {
        #expect(resolve(.display("EXTERNAL"), [builtIn, external], main: builtIn) == external)
    }

    @Test("An unplugged choice falls back to Automatic")
    func unplugged() {
        #expect(resolve(.display("GONE"), [external, builtIn], main: external) == builtIn)
        #expect(resolve(.display("GONE"), [FakeScreen(uuid: nil, notch: false)], main: nil) == FakeScreen(uuid: nil, notch: false))
    }

    @Test("Clamshell: a chosen built-in display falling away lands on the external, and resumes on return")
    func clamshell() {
        let chosen = DisplayPreference.display("BUILT-IN")
        // Lid closed, on the external desk display.
        #expect(resolve(chosen, [external], main: external) == external)
        // Lid open again: the choice is still remembered and wins.
        #expect(resolve(chosen, [external, builtIn], main: external) == builtIn)
        // Every display momentarily gone mid-transition resolves to nil, so
        // the caller retries instead of placing on a stale screen.
        #expect(resolve(chosen, [], main: external) == nil)
        #expect(resolve(.automatic, [], main: external) == nil)
    }

    @Test("Duplicate UUIDs (identical docks) resolve to the first match")
    func duplicateUUIDs() {
        let first = FakeScreen(uuid: "DOCK", notch: false)
        let second = FakeScreen(uuid: "DOCK", notch: true)
        #expect(resolve(.display("DOCK"), [first, second], main: second) == first)
    }

    @Test("AppKit frames flip into CoreGraphics coordinates")
    func cgFrame() {
        // Primary 1512x982 at the origin: CG y is measured from its top.
        #expect(NSScreen.cgFrame(of: CGRect(x: 0, y: 0, width: 1512, height: 982), primaryHeight: 982)
                == CGRect(x: 0, y: 0, width: 1512, height: 982))
        // An external display above the primary.
        #expect(NSScreen.cgFrame(of: CGRect(x: -200, y: 982, width: 1920, height: 1080), primaryHeight: 982)
                == CGRect(x: -200, y: -1080, width: 1920, height: 1080))
        // One to the right, bottom-aligned.
        #expect(NSScreen.cgFrame(of: CGRect(x: 1512, y: 0, width: 1920, height: 1080), primaryHeight: 982)
                == CGRect(x: 1512, y: -98, width: 1920, height: 1080))
    }
}

@Suite("FullscreenWatcher decision")
struct FullscreenDecisionTests {
    let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    let me: pid_t = 4242

    func window(_ bounds: CGRect, layer: Int = 0, pid: pid_t = 99, alpha: Double = 1) -> [String: Any] {
        [
            kCGWindowBounds as String: bounds.dictionaryRepresentation,
            kCGWindowLayer as String: NSNumber(value: layer),
            kCGWindowOwnerPID as String: NSNumber(value: pid),
            kCGWindowAlpha as String: NSNumber(value: alpha),
        ]
    }

    func covers(_ windows: [[String: Any]]) -> Bool {
        FullscreenWatcher.covers(screen, windows: windows, ownPID: me)
    }

    @Test("A front window covering the screen is fullscreen")
    func fullscreen() {
        #expect(covers([window(screen)]))
        #expect(covers([window(screen.insetBy(dx: -10, dy: -10))]))
    }

    @Test("A normal window in front decides: not fullscreen")
    func normalWindowInFront() {
        #expect(!covers([window(CGRect(x: 100, y: 100, width: 800, height: 600)), window(screen)]))
        // Maximized but below the menu bar isn't fullscreen.
        #expect(!covers([window(CGRect(x: 0, y: 37, width: 1512, height: 945))]))
    }

    @Test("Ignored: our own windows, other layers, invisible windows, tiny utilities", arguments: [
        "own", "layer", "alpha", "tiny",
    ])
    func ignored(kind: String) {
        let front: [String: Any] = switch kind {
        case "own": window(CGRect(x: 0, y: 0, width: 400, height: 300), pid: me)
        case "layer": window(CGRect(x: 0, y: 0, width: 400, height: 300), layer: 25)
        case "alpha": window(CGRect(x: 0, y: 0, width: 400, height: 300), alpha: 0)
        default: window(CGRect(x: 10, y: 10, width: 40, height: 40))
        }
        // The skipped window doesn't hide the fullscreen one behind it...
        #expect(covers([front, window(screen)]))
        // ...and doesn't count as fullscreen itself.
        #expect(!covers([front]))
    }

    @Test("A fullscreen window on our own pid never counts")
    func ownFullscreen() {
        #expect(!covers([window(screen, pid: me)]))
    }

    @Test("Windows on another screen don't decide")
    func otherScreen() {
        let elsewhere = window(CGRect(x: 1512, y: 0, width: 1920, height: 1080))
        #expect(covers([elsewhere, window(screen)]))
        #expect(!covers([elsewhere]))
    }

    @Test("Malformed entries are skipped")
    func malformed() {
        #expect(!covers([[:], [kCGWindowLayer as String: 0]]))
        #expect(covers([[:], window(screen)]))
    }

    @Test("Empty list: not fullscreen")
    func empty() {
        #expect(!covers([]))
    }
}

@Suite("HotKey")
@MainActor
struct HotKeyTests {
    @Test("⌥⌘N for the menu item")
    func toggleNotch() {
        let key = HotKey.toggleNotch()
        #expect(key.keyCode == UInt32(kVK_ANSI_N))
        #expect(key.keyEquivalent == "n")
        #expect(key.keyEquivalentModifierMask == [.command, .option])
    }

    @Test("Carbon modifiers map to AppKit flags")
    func modifiers() {
        let key = HotKey(keyCode: UInt32(kVK_ANSI_K), modifiers: UInt32(controlKey | shiftKey))
        #expect(key.keyEquivalentModifierMask == [.control, .shift])
        #expect(key.keyEquivalent == "")
        let none = HotKey(keyCode: 0, modifiers: 0)
        #expect(none.keyEquivalentModifierMask == [])
    }
}

/// Edit mode lets the panel take the keyboard, which changes how AppKit
/// treats a click on it while it isn't key: the first click only made it key
/// unless the view under the pointer accepted first mouse. SwiftUI's views
/// inside a `ScrollView` (the widget gallery) don't, so clicking a gallery
/// miniature did nothing.
@Suite("NotchPanel clicks", .serialized)
@MainActor
struct NotchPanelClickTests {
    /// Counts the clicks it gets; refuses first mouse like SwiftUI's scroll content.
    private final class Refuser: NSView {
        var downs = 0, drags = 0
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { false }
        override func mouseDown(with event: NSEvent) { downs += 1 }
        override func mouseDragged(with event: NSEvent) { drags += 1 }
    }

    /// A panel far off screen (nothing flashes on the display).
    private func makePanel(allowsKey: Bool, content: NSView) -> NotchPanel {
        _ = NSApplication.shared
        let panel = NotchPanel()
        panel.ignoresMouseEvents = false
        panel.allowsKey = allowsKey
        panel.contentView = content
        panel.setFrame(CGRect(x: -20_000, y: -20_000, width: 200, height: 100), display: true)
        panel.orderFrontRegardless()
        return panel
    }

    private func send(_ type: NSEvent.EventType, to panel: NSWindow, at point: CGPoint = CGPoint(x: 50, y: 50)) {
        let event = NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1
        )!
        panel.sendEvent(event)
    }

    @Test("Edit mode: the first click and drag land even on a view that refuses first mouse")
    func firstClickInEditMode() {
        let view = Refuser(frame: CGRect(x: 0, y: 0, width: 200, height: 100))
        let panel = makePanel(allowsKey: true, content: view)
        defer { panel.orderOut(nil) }
        #expect(!panel.isKeyWindow)
        send(.leftMouseDown, to: panel)
        send(.leftMouseDragged, to: panel, at: CGPoint(x: 70, y: 50))
        send(.leftMouseUp, to: panel, at: CGPoint(x: 70, y: 50))
        #expect(view.downs == 1)
        #expect(view.drags == 1)
        #expect(panel.isKeyWindow)
    }

    @Test("Outside edit mode the panel never becomes key, and clicks still land")
    func clicksOutsideEditMode() {
        let view = Refuser(frame: CGRect(x: 0, y: 0, width: 200, height: 100))
        let panel = makePanel(allowsKey: false, content: view)
        defer { panel.orderOut(nil) }
        send(.leftMouseDown, to: panel)
        send(.leftMouseUp, to: panel)
        #expect(view.downs == 1)
        #expect(!panel.isKeyWindow)
    }

    @Test("Edit mode: the first click on a SwiftUI tap inside a ScrollView fires it")
    func firstTapInScrollView() async throws {
        final class Box { var taps = 0 }
        let box = Box()
        let root = ScrollView(.horizontal) {
            HStack { ForEach(0..<8, id: \.self) { _ in Color.blue.frame(width: 60, height: 80).onTapGesture { box.taps += 1 } } }
        }
        .frame(width: 200, height: 100)
        let host = NotchHostingView(rootView: root)
        let panel = makePanel(allowsKey: true, content: host)
        defer { panel.orderOut(nil) }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        // Precondition: the view under the pointer is SwiftUI's scroll content,
        // which refuses first mouse (the reason this broke).
        let hit = try #require(host.hitTest(CGPoint(x: 30, y: 50)))
        #expect(!hit.acceptsFirstMouse(for: nil))
        send(.leftMouseDown, to: panel, at: CGPoint(x: 30, y: 50))
        send(.leftMouseUp, to: panel, at: CGPoint(x: 30, y: 50))
        for _ in 0..<20 where box.taps == 0 { try await Task.sleep(for: .milliseconds(25)) }
        #expect(box.taps == 1)
    }

    /// A scroll event: `units` .line is a mouse wheel, .pixel a trackpad.
    private func wheel(_ units: CGScrollEventUnit, down: Int32 = 0, right: Int32 = 0) throws -> NSEvent {
        let cg = try #require(CGEvent(scrollWheelEvent2Source: nil, units: units, wheelCount: 2, wheel1: down, wheel2: right, wheel3: 0))
        // Say outright whether it's continuous (trackpad): left unset, the
        // flag sometimes follows the real input device in use, which made
        // this test fail now and then while the trackpad was being used.
        cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: units == .pixel ? 1 : 0)
        return try #require(NSEvent(cgEvent: cg))
    }

    @Test("A mouse wheel turn becomes a sideways scroll; trackpad and sideways scrolls are left alone")
    func wheelTurnsSideways() throws {
        let turned = try #require(NotchPanel.sideways(try wheel(.line, down: -3)))
        #expect(turned.scrollingDeltaY == 0)
        #expect(turned.scrollingDeltaX < 0)
        #expect(NotchPanel.sideways(try wheel(.line, right: 2)) == nil)
        #expect(NotchPanel.sideways(try wheel(.pixel, down: -12)) == nil)
    }

    @Test("A mouse wheel over the gallery strip is sent to the strip; elsewhere it is not")
    func wheelFindsGalleryStrip() async throws {
        let root = VStack(spacing: 0) {
            Color.red.frame(width: 200, height: 50)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack { ForEach(0..<20, id: \.self) { _ in Color.blue.frame(width: 60, height: 40) } }
            }
            .frame(height: 50)
        }
        .frame(width: 200, height: 100)
        let host = NotchHostingView(rootView: root)
        let panel = makePanel(allowsKey: true, content: host)
        defer { panel.orderOut(nil) }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        // Window coordinates: y up, so the strip is the bottom half.
        #expect(panel.sidewaysScrollView(at: CGPoint(x: 50, y: 75)) == nil)
        let strip = try #require(panel.sidewaysScrollView(at: CGPoint(x: 50, y: 25)))
        #expect(strip.documentView.map { $0.frame.width > strip.contentView.bounds.width } == true)
        // (An NSScrollView won't scroll from synthetic events under the test
        // runner, even sideways ones; the scrolling itself is checked live.)
    }

    @Test("A sideways strip whose items all fit still counts for swipes (the clipboard with a few items)")
    func shortStripCountsForSwipes() async throws {
        let root = VStack(spacing: 0) {
            Color.red.frame(width: 200, height: 50)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack { Color.blue.frame(width: 60, height: 40) }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 50)
        }
        .frame(width: 200, height: 100)
        let host = NotchHostingView(rootView: root)
        let panel = makePanel(allowsKey: true, content: host)
        defer { panel.orderOut(nil) }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        // Nothing to scroll, so the wheel isn't redirected…
        #expect(panel.sidewaysScrollView(at: CGPoint(x: 50, y: 25)) == nil)
        // …but a swipe there is still the strip's, not a page swipe.
        #expect(panel.sidewaysScrollView(at: CGPoint(x: 50, y: 25), overflowing: false) != nil)
        #expect(panel.sidewaysScrollView(at: CGPoint(x: 50, y: 75), overflowing: false) == nil)
    }
}
