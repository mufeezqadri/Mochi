import AppKit
import SwiftUI
import Testing
@testable import Mochi

/// The pill drawn offscreen (without the live blur, which only the window
/// server can draw), over a white page and a dark wallpaper.
///
/// `MOCHI_PILL_RENDERS=<folder>` also writes each state to a PNG there.
@MainActor
@Suite("Pill renders", .serialized)
struct PillRenderTests {
    let scratch = ScratchDefaults()

    enum Backdrop: String, CaseIterable {
        case white, dark

        @ViewBuilder var view: some View {
            switch self {
            case .white:
                Color.white
            case .dark:
                LinearGradient(colors: [Color(red: 0.23, green: 0.19, blue: 0.44), Color(red: 0.11, green: 0.16, blue: 0.27)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
    }

    private func makeModel(listener: FakeListener? = nil) -> (PillModel, ControlledBrain) {
        let brain = ControlledBrain()
        let settings = PillSettings(defaults: scratch.defaults, secrets: MemorySecretStore("k"))
        let model = PillModel(settings: settings, appleStatus: { .unsupported }, makeBrain: { kind, _ in
            kind == brain.kind ? brain : nil
        }, listener: listener, handOff: { _, _ in true })
        return (model, brain)
    }

    private func makeChrome() -> PillChrome {
        let chrome = PillChrome()
        chrome.shown = true
        chrome.accent = Theme.daylight(.dusk)
        return chrome
    }

    /// Draws the pill (in its window's margins) over `backdrop`.
    private func render(_ model: PillModel, _ chrome: PillChrome, over backdrop: Backdrop,
                        luminance: Double? = nil, name: String? = nil) throws -> NSBitmapImageRep {
        chrome.backdropLuminance = luminance ?? (backdrop == .white ? 1 : 0)
        let root = PillView(model: model, chrome: chrome, actions: PillActions())
            .padding(PillMetrics.margin)
            .background(backdrop.view)
            .environment(\.pillMaterial, .none)
        let host = NSHostingView(rootView: root)
        host.frame = CGRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        // The answer measures itself once laid out: fit the window again,
        // as the pill's window does when the view reports its size.
        for _ in 0..<3 {
            host.layoutSubtreeIfNeeded()
            let size = host.fittingSize
            if size == host.frame.size { break }
            host.frame = CGRect(origin: .zero, size: size)
        }
        host.display()
        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        if let name, let folder = ProcessInfo.processInfo.environment["MOCHI_PILL_RENDERS"] {
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            let url = URL(fileURLWithPath: folder).appendingPathComponent("pill-\(name)-\(backdrop.rawValue).png")
            try #require(rep.representation(using: .png, properties: [:])).write(to: url)
        }
        return rep
    }

    /// The first row (from the top) in column `x` that isn't the backdrop.
    private func topEdge(_ rep: NSBitmapImageRep, x: Int) -> Int? {
        for y in 0..<rep.pixelsHigh {
            guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
            if c.redComponent + c.greenComponent + c.blueComponent < 2.4 { return y }
        }
        return nil
    }

    @Test func thePillIsLevel() throws {
        let (model, _) = makeModel()
        let rep = try render(model, makeChrome(), over: .white)
        let scale = CGFloat(rep.pixelsWide) / (PillMetrics.width + PillMetrics.margin.leading + PillMetrics.margin.trailing)
        let left = Int((PillMetrics.margin.leading + PillMetrics.width * 0.25) * scale)
        let right = Int((PillMetrics.margin.leading + PillMetrics.width * 0.75) * scale)
        let leftTop = try #require(topEdge(rep, x: left))
        let rightTop = try #require(topEdge(rep, x: right))
        // A tilt of even 1° would put the edges ~4pt apart.
        #expect(abs(leftTop - rightTop) <= 1)
        scratch.tearDown()
    }

    @Test func longAnswersUseTheHeightOfTheScreen() {
        #expect(PillMetrics.answerHeight(for: 200, screenHeight: 900) == 200)
        #expect(PillMetrics.answerHeight(for: 1_000, screenHeight: 900) == 680)
        #expect(PillMetrics.answerHeight(for: 1_000, screenHeight: nil) == 680)
        scratch.tearDown()
    }

    @Test func restsAtFiftySixPoints() {
        let (model, _) = makeModel()
        let view = PillView(model: model, chrome: makeChrome(), actions: PillActions()).environment(\.pillMaterial, .none)
        let size = NSHostingView(rootView: view).fittingSize
        #expect(size.width == PillMetrics.width)
        #expect(abs(size.height - PillMetrics.restingHeight) < 0.5)
        scratch.tearDown()
    }

    @Test func restsAtFiftySixPointsWithTheControlsShowing() {
        let (model, _) = makeModel()
        let chrome = makeChrome()
        chrome.hovering = true
        let view = PillView(model: model, chrome: chrome, actions: PillActions()).environment(\.pillMaterial, .none)
        #expect(abs(NSHostingView(rootView: view).fittingSize.height - PillMetrics.restingHeight) < 0.5)
        scratch.tearDown()
    }

    @Test func theRestingGlassIsATrueCapsuleWithNoStrayEdges() throws {
        // Without its shadow, nothing of the glass may show beside the round
        // ends. (A continuous-cornered rectangle at full radius drew a stray
        // line down the edge of its frame there.)
        let still = PillLift(scale: 1, shadowOpacity: 0, shadowRadius: 0, shadowY: 0)
        let side = PillMetrics.restingHeight
        let view = GlassSurface(cornerRadius: side / 2, lift: still)
            .frame(width: 200, height: side)
            .padding(20)
            .background(Color.white)
            .environment(\.pillMaterial, .none)
        let host = NSHostingView(rootView: view)
        host.frame = CGRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        let scale = CGFloat(rep.pixelsWide) / host.bounds.width
        // A third of the way down the round end, right on the frame's edge:
        // a true semicircle is still 1.6pt in from there, so pure backdrop.
        let y = Int((20 + side / 3) * scale)
        for x in [Int(20 * scale) - 1, Int(20 * scale)] {
            let c = try #require(rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
            #expect(c.redComponent > 0.97 && c.greenComponent > 0.97 && c.blueComponent > 0.97, "pixel \(x),\(y)")
        }
        // And the middle of the end is glass.
        let mid = try #require(rep.colorAt(x: Int((20 + 3) * scale), y: Int((20 + side / 2) * scale))?.usingColorSpace(.sRGB))
        #expect(mid.redComponent < 0.6)
    }

    @Test func eachStateRenders() async throws {
        for backdrop in Backdrop.allCases {
            // Resting, then with the pointer on it.
            let (resting, _) = makeModel()
            let chrome = makeChrome()
            _ = try render(resting, chrome, over: backdrop, name: "resting")
            chrome.hovering = true
            _ = try render(resting, chrome, over: backdrop, name: "hover")

            // Listening, loud.
            let listener = FakeListener(access: .granted)
            let (listening, _) = makeModel(listener: listener)
            listening.holdBegan()
            listener.say("what's a good name for a")
            listener.hear(level: 0.8)
            _ = try render(listening, makeChrome(), over: backdrop, name: "listening")

            // Thinking.
            let (thinking, _) = makeModel()
            thinking.ask("what's a good name for a cat?")
            _ = try render(thinking, makeChrome(), over: backdrop, name: "thinking")

            // Answering: part way through the reveal.
            let (answering, brain) = makeModel()
            let start = Date()
            answering.now = { start.addingTimeInterval(-0.3) }
            answering.ask("what's a good name for a cat?")
            #expect(await waitUntil { brain.calls.count == 1 })
            brain.send("Mochi, Biscuit, or Pixel. **Mochi** is the cutest: soft, round, and a little sweet, like the cat.")
            #expect(await waitUntil { answering.phase == .answering })
            _ = try render(answering, makeChrome(), over: backdrop, name: "answering")

            // The answer in full, with its action bar.
            brain.finish()
            #expect(await waitUntil { answering.phase == .idle })
            answering.now = { start.addingTimeInterval(-10) }
            answering.showSample(question: "what's a good name for a cat?",
                                 answer: "Mochi, Biscuit, or Pixel. **Mochi** is the cutest: soft, round, and a little sweet, like the cat.",
                                 brain: .gemini)
            _ = try render(answering, makeChrome(), over: backdrop, name: "answered")

            // Copied text attached, ready for ⌘1–4.
            let (attached, _) = makeModel()
            attached.attach("The quarterly numbers show revenue up 12% on last year, led by the new subscription plans.")
            _ = try render(attached, makeChrome(), over: backdrop, name: "attached")

            // No brain set up: the steps.
            let settings = PillSettings(defaults: scratch.defaults, secrets: MemorySecretStore(nil))
            let setup = PillModel(settings: settings, appleStatus: { .unsupported }, makeBrain: { _, _ in nil })
            setup.ask("what's a good name for a cat?")
            _ = try render(setup, makeChrome(), over: backdrop, name: "setup")

            // A long answer: as tall as it gets, then it scrolls.
            let (long, _) = makeModel()
            long.showSample(question: "tell me something long", answer: (1...7).map { i in
                "\(i). A longer answer keeps coming, so the pill grows to its tallest and then the text scrolls inside it."
            }.joined(separator: "\n\n"), brain: .gemini)
            let tall = try render(long, makeChrome(), over: backdrop, name: "long")
            let scale = CGFloat(tall.pixelsWide) / (PillMetrics.width + PillMetrics.margin.leading + PillMetrics.margin.trailing)
            let limit = PillMetrics.answerHeight(for: 1_000, screenHeight: NSScreen.main?.visibleFrame.height)
            #expect(CGFloat(tall.pixelsHigh) / scale < limit + 260)
        }
        scratch.tearDown()
    }

    @Test func theSystemGlassIsInPlaceAndTakesNoClicks() throws {
        // The live material is a real view under the content (Liquid Glass
        // on macOS 26 and later, a HUD blur before): it must be there, and
        // never take a click meant for the field or a button.
        let view = ZStack {
            GlassSurface(cornerRadius: 28)
            Button("Ask") {}
        }
        .frame(width: 200, height: 56)
        let host = NSHostingView(rootView: view)
        host.frame = CGRect(x: 0, y: 0, width: 200, height: 56)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        host.display()
        let glass = host.subviewsDeep.filter { view in
            if #available(macOS 26, *), view is NSGlassEffectView { return true }
            return view is NSVisualEffectView
        }
        #expect(glass.count == 1)
        for point in [NSPoint(x: 20, y: 28), NSPoint(x: 100, y: 28), NSPoint(x: 180, y: 10)] {
            let hit = host.hitTest(point)
            #expect(!(hit.map { v in glass.contains { $0 === v || v.isDescendant(of: $0) } } ?? false), "hit \(String(describing: hit)) at \(point)")
        }
    }

    @Test func theBallWearsTheSameGlass() throws {
        for backdrop in Backdrop.allCases {
            let (model, _) = makeModel()
            let chrome = BallChrome()
            chrome.shown = true
            chrome.backdropLuminance = backdrop == .white ? 1 : 0
            let view = BallView(model: model, chrome: chrome, actions: BallActions(), fixedMood: .content)
                .frame(width: BallMetrics.windowSide, height: BallMetrics.windowSide)
                .background(backdrop.view)
                .environment(\.pillMaterial, .none)
            let host = NSHostingView(rootView: view)
            host.frame = CGRect(x: 0, y: 0, width: BallMetrics.windowSide, height: BallMetrics.windowSide)
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            // Under the face, the ball is the dark glass, whatever's behind.
            let scale = CGFloat(rep.pixelsWide) / BallMetrics.windowSide
            let below = try #require(rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 2 + Int(15 * scale))?.usingColorSpace(.sRGB))
            #expect(below.brightnessComponent < 0.45)
            if let folder = ProcessInfo.processInfo.environment["MOCHI_PILL_RENDERS"] {
                let url = URL(fileURLWithPath: folder).appendingPathComponent("ball-\(backdrop.rawValue).png")
                try #require(rep.representation(using: .png, properties: [:])).write(to: url)
            }
        }
        scratch.tearDown()
    }
}

extension NSView {
    /// Every view under this one, depth first.
    var subviewsDeep: [NSView] { subviews.flatMap { [$0] + $0.subviewsDeep } }
}
