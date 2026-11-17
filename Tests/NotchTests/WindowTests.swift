import AppKit
import Carbon.HIToolbox
import Testing
@testable import Notch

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

    @Test("No notch (or no auxiliary areas): a slim floating pill", arguments: [
        (CGFloat(24), CGFloat(22)), (25, 23), (30, 28), (44, 28),
    ])
    func floatingPill(menuBar: CGFloat, height: CGFloat) {
        let none = NotchGeometry.notchSize(screenWidth: 1920, safeAreaTop: 0, auxiliaryLeft: nil, auxiliaryRight: nil, menuBarHeight: menuBar)
        #expect(none == CGSize(width: 156, height: height))
        // safe area without auxiliary areas also falls back
        let partial = NotchGeometry.notchSize(screenWidth: 1920, safeAreaTop: 32, auxiliaryLeft: nil, auxiliaryRight: nil, menuBarHeight: menuBar)
        #expect(partial.width == 156)
    }

    @Test("Real screens produce consistent geometry")
    @MainActor func realScreens() {
        for screen in NSScreen.screens {
            let g = NotchGeometry(screen: screen)
            #expect(g.isFloatingIsland == !g.hasNotch)
            #expect(g.topInset == (g.hasNotch ? 0 : NotchGeometry.floatingInset))
            #expect(g.notchSize.width > 0 && g.notchSize.height >= 22)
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
