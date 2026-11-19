import AppKit
import SwiftUI
import Testing
@testable import Mochi

/// Feeds a service a scripted sequence of readings instead of the private APIs.
@MainActor
private final class Script {
    var display: Double?
    var keyboard: Double?
    var events: [(BrightnessService.Kind, Double)] = []
    var time = Date(timeIntervalSinceReferenceDate: 800_000_000)
    lazy var service: BrightnessService = {
        let s = BrightnessService(readDisplay: { [unowned self] in display }, readKeyboard: { [unowned self] in keyboard },
                                  now: { [unowned self] in time })
        s.onChange = { [unowned self] kind, level in events.append((kind, level)) }
        return s
    }()
}

@MainActor
@Suite("BrightnessService")
struct BrightnessServiceTests {
    @Test("The first reading is a baseline, never reported")
    func firstReadSilent() {
        let s = Script()
        s.display = 0.5
        s.keyboard = 0.3
        s.service.poll()
        #expect(s.events.isEmpty)
        #expect(s.service.displayLevel == 0.5)
    }

    @Test("A move past the threshold is reported, jitter is not")
    func thresholds() {
        let s = Script()
        s.display = 0.5
        s.service.poll()
        s.display = 0.503
        s.service.poll()
        #expect(s.events.isEmpty)
        s.display = 0.6
        s.service.poll()
        #expect(s.events.count == 1)
        #expect(s.events[0].0 == .display)
        #expect(s.events[0].1 == 0.6)
    }

    @Test("Auto-brightness fading slowly never pops the peek")
    func slowFadeIsSilent() {
        let s = Script()
        s.display = 0.5
        s.service.poll()
        // Down to 0.3 over 4 seconds, 0.01 per reading: a fade, not a key.
        for step in 1...20 {
            s.time += 0.2
            s.display = 0.5 - Double(step) * 0.01
            s.service.poll()
        }
        #expect(s.events.isEmpty)
        // A key press afterwards still shows, from where the fade left off.
        s.time += 0.2
        s.display = 0.3625
        s.service.poll()
        #expect(s.events.map(\.1) == [0.3625])
    }

    @Test("A key press that fades in over a few readings is followed to the end")
    func followsAKeyPress() {
        let s = Script()
        s.display = 0.5
        s.service.poll()
        for level in [0.53, 0.555, 0.5625] {   // a 1/16 step animating in
            s.time += 0.2
            s.display = level
            s.service.poll()
        }
        #expect(s.events.map(\.1) == [0.53, 0.555, 0.5625])
        // Long after, a small creep is a fade again: silent.
        s.time += 5
        s.display = 0.57
        s.service.poll()
        #expect(s.events.count == 3)
    }

    @Test("The fine ⌥⇧ step (1/64) counts as a key press")
    func fineStep() {
        let s = Script()
        s.keyboard = 0.5
        s.service.poll()
        s.time += 0.2
        s.keyboard = 0.5 + 1.0 / 64
        s.service.poll()
        #expect(s.events.count == 1)
    }

    @Test("Display and keyboard are reported with their own kind")
    func kinds() {
        let s = Script()
        s.display = 0.5
        s.keyboard = 0.2
        s.service.poll()
        s.keyboard = 0.4
        s.service.poll()
        s.display = 0.8
        s.service.poll()
        #expect(s.events.map(\.0) == [.keyboard, .display])
        #expect(s.events.map(\.1) == [0.4, 0.8])
    }

    @Test("Unreadable levels mean unavailable and no callbacks")
    func unavailable() {
        let s = Script()
        #expect(!s.service.isAvailable)
        #expect(!s.service.isDisplayAvailable)
        #expect(!s.service.isKeyboardAvailable)
        s.service.poll()
        s.service.poll()
        #expect(s.events.isEmpty)
        s.keyboard = 0.5
        #expect(s.service.isAvailable)
        #expect(s.service.isKeyboardAvailable)
    }

    @Test("start() polls on a timer and stop() halts it")
    func startStop() async {
        let s = Script()
        s.display = 0.5
        s.service.start()
        #expect(s.service.isPolling)
        s.display = 0.9
        // Waits for the timer rather than a fixed time: a busy Mac can
        // delay a 0.2s timer well past half a second.
        await waitUntil(timeout: 5) { s.events.count == 1 }
        #expect(s.events.count == 1)
        s.service.stop()
        #expect(!s.service.isPolling)
        s.display = 0.1
        try? await Task.sleep(for: .milliseconds(500))
        #expect(s.events.count == 1)
    }

    @Test("Restarting re-baselines, so the first reading is silent again")
    func restart() {
        let s = Script()
        s.display = 0.5
        s.service.start()
        s.service.stop()
        s.display = 0.9
        s.service.start()
        #expect(s.events.isEmpty)
        s.service.stop()
    }

    @Test("Glyphs: dim below a third, bright above, and all exist")
    func symbols() {
        #expect(BrightnessService.displaySymbol(level: 0.1) == "sun.min.fill")
        #expect(BrightnessService.displaySymbol(level: 0.8) == "sun.max.fill")
        #expect(BrightnessService.keyboardSymbol(level: 0.1) == "light.min")
        #expect(BrightnessService.keyboardSymbol(level: 0.8) == "light.max")
        for name in ["sun.min.fill", "sun.max.fill", "light.min", "light.max"] {
            #expect(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil, "\(name) missing")
        }
    }
}

@MainActor
@Suite("Brightness peeks in the model")
struct BrightnessModelTests {
    let scratch = ScratchDefaults()
    let model: NotchViewModel

    init() {
        model = NotchViewModel(defaults: scratch.defaults, pasteboard: makePrivatePasteboard(), calendarAccess: .denied)
        model.notchSize = CGSize(width: 185, height: 32)
    }

    @Test("A brightness change pulses the peek; the same kind ripples in place")
    func pulsesAndRipples() {
        defer { scratch.tearDown() }
        model.brightness.onChange?(.display, 0.4)
        #expect(model.transientActivity == .brightness(level: 0.4))
        model.brightness.onChange?(.display, 0.7)
        #expect(model.transientActivity == .brightness(level: 0.7))
        #expect(model.transientActivity?.kindID == "brightness")
        model.pulse(.charging(50))
        model.brightness.onChange?(.keyboard, 0.2)
        #expect(model.transientActivity == .charging(50))
        #expect(Activity.keyboardBacklight(level: 0).kindID == "keyboard")
    }

    @Test("Keyboard backlight peeks arrive with their own activity")
    func keyboardPeek() {
        defer { scratch.tearDown() }
        model.brightness.onChange?(.keyboard, 0.3)
        #expect(model.transientActivity == .keyboardBacklight(level: 0.3))
    }

    @Test("Priority, duration and width match the volume peek")
    func parity() {
        defer { scratch.tearDown() }
        for a in [Activity.brightness(level: 0.5), .keyboardBacklight(level: 0.5)] {
            #expect(a.priority == Activity.volume(level: 0, muted: false).priority)
            #expect(a.duration == 1.8)
            #expect(model.wingWidth(for: a) == model.wingWidth(for: .volume(level: 0, muted: false)))
        }
        #expect(Activity.brightness(level: 0).isSameKind(as: .brightness(level: 1)))
        #expect(!Activity.brightness(level: 0).isSameKind(as: .keyboardBacklight(level: 0)))
        #expect(!Activity.brightness(level: 0).isSameKind(as: .volume(level: 0, muted: false)))
    }

    @Test("The setting defaults on, persists, and toggling stops the service")
    func setting() {
        defer { scratch.tearDown() }
        #expect(model.brightnessPeeks)
        #expect(!model.brightness.isPolling) // started by `start()`, not by init
        model.brightnessPeeks = true
        #expect(model.brightness.isPolling)
        model.brightnessPeeks = false
        #expect(!model.brightness.isPolling)
        #expect(scratch.defaults.object(forKey: "notch.peek.brightness") as? Bool == false)
        let reloaded = NotchViewModel(defaults: scratch.defaults, pasteboard: makePrivatePasteboard(), calendarAccess: .denied)
        #expect(!reloaded.brightnessPeeks)
        #expect(!reloaded.brightness.isPolling)
        reloaded.brightnessPeeks = true
        #expect(reloaded.brightness.isPolling)
        reloaded.brightnessPeeks = false
    }
}

@MainActor
@Suite struct BrightnessRenderTests {
    @Test func brightnessPeekIsVisibleInTheCollapsedIsland() throws {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        let model = NotchViewModel(defaults: scratch.defaults, pasteboard: makePrivatePasteboard(), calendarAccess: .denied)
        model.notchSize = CGSize(width: 185, height: 32)
        model.pulse(.brightness(level: 0.6))

        let size = model.collapsedSize
        let renderer = ImageRenderer(content: NotchView(model: model).frame(width: size.width, height: size.height))
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        let bitmap = NSBitmapImageRep(cgImage: image)

        var lit = 0
        for x in stride(from: 0, to: bitmap.pixelsWide, by: 2) {
            for y in stride(from: 0, to: bitmap.pixelsHigh, by: 2) {
                if let c = bitmap.colorAt(x: x, y: y), c.alphaComponent > 0.5, c.brightnessComponent > 0.3 { lit += 1 }
            }
        }
        #expect(lit > 20)
    }
}
