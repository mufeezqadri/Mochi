#if DEBUG
import AppKit
import SwiftUI

/// Debug-only ways to see the AI pill without pressing anything:
///
/// - `NOTCH_PILL_DEMO=1` a finished sample answer · `long` a long one that
///   scrolls · `listen` the listening state · `setup` whatever the pill says
///   for a question with the current setup · `settings` AI Settings ·
///   `ask:<question>` asks the resolved brain for real · `ball` a finished
///   answer, then minimized to the ball.
/// - `NOTCH_PILL_CLOSE_AFTER=<seconds>` then closes it (back into the notch).
/// - `NOTCH_PILL_AT=x,y` puts the pill's top-centre there (not saved).
/// - `NOTCH_PILL_BACKDROP=white|dark` lays a plain window behind it, for
///   readability screenshots.
@MainActor
enum PillDebug {
    private static var backdrop: NSWindow?

    static let question = "what's a good name for a cat?"
    static let answer = "Mochi, Biscuit, or Pixel. **Mochi** is the cutest: soft, round, and a little sweet, like the cat."
    static let longAnswer = (1...7).map { i in
        "\(i). A longer answer keeps streaming in, so the pill grows to its tallest and then the text scrolls inside it, with the edges fading out."
    }.joined(separator: "\n\n")

    static func run(_ pill: PillController) {
        let env = ProcessInfo.processInfo.environment
        if let at = env["NOTCH_PILL_AT"] {
            let parts = at.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            if parts.count == 2 { pill.placementOverride = CGPoint(x: parts[0], y: parts[1]) }
        }
        guard let demo = env["NOTCH_PILL_DEMO"] else { return }
        pill.persistsPlacement = false
        if let style = env["NOTCH_PILL_BACKDROP"] { showBackdrop(style, around: pill.placementOverride) }

        Task { @MainActor in
            // `NOTCH_PILL_DELAY=<seconds>` waits before summoning (default 0.4).
            let delay = env["NOTCH_PILL_DELAY"].flatMap(Double.init) ?? 0.4
            try? await Task.sleep(for: .seconds(delay))
            switch demo {
            case "settings":
                pill.present(focus: false)
                pill.model.showSample(question: question, answer: answer, brain: .apple)
                try? await Task.sleep(for: .milliseconds(700))
                pill.openSettings()
            case "listen":
                pill.present(focus: false)
                pill.model.showListening("what's a good name for a")
            case "setup":
                pill.present(focus: false)
                pill.model.ask(question)
            case "long":
                pill.present(focus: false)
                pill.model.showSample(question: "tell me something long", answer: longAnswer, brain: .gemini)
            case "ball":
                pill.present(focus: false)
                pill.model.showSample(question: question, answer: answer, brain: .apple)
                try? await Task.sleep(for: .milliseconds(900))
                pill.minimize()
            case let ask where ask.hasPrefix("ask:"):
                pill.present(focus: false)
                pill.model.ask(String(ask.dropFirst(4)))
            default:
                pill.present(focus: false)
                pill.model.showSample(question: question, answer: answer, brain: .apple)
            }
            // `NOTCH_PILL_CLOSE_AFTER=<seconds>` drifts it back into the notch.
            if let seconds = env["NOTCH_PILL_CLOSE_AFTER"].flatMap(Double.init) {
                try? await Task.sleep(for: .seconds(seconds))
                pill.dismiss()
                try? await Task.sleep(for: .seconds(1))
                let line = "pill closed: presented=\(pill.isPresented) question=\(pill.model.question.isEmpty ? "cleared" : "kept") history=\(pill.model.history.count)\n"
                FileHandle.standardError.write(Data(line.utf8))
            }
        }
    }

    /// `NOTCH_RENDER_ASKAI=<folder>` draws the Ask AI widget at each size,
    /// as it looks in the notch, to PNGs there (offscreen), then quits.
    static func renderAskAIWidget(model: NotchViewModel) -> Bool {
        guard let folder = ProcessInfo.processInfo.environment["NOTCH_RENDER_ASKAI"] else { return false }
        for size in WidgetKind.askAI.sizes {
            let frame = WidgetGrid.frame(for: size, at: .origin, in: model.pageSize, gap: Theme.grid)
            let view = WidgetView(model: model, item: WidgetItem(kind: .askAI, size: size, position: .origin))
                .frame(width: frame.width, height: frame.height)
                .padding(12)
                .background(Theme.base)
                .environment(\.colorScheme, .dark)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            if let image = renderer.cgImage {
                let rep = NSBitmapImageRep(cgImage: image)
                let url = URL(fileURLWithPath: folder).appendingPathComponent("askai-\(size.rawValue).png")
                try? rep.representation(using: .png, properties: [:])?.write(to: url)
            }
        }
        return true
    }

    /// `NOTCH_RENDER_WELCOME=<folder>` draws every Welcome Tour step to
    /// `welcome-<step>.png` there (offscreen, mixed permission states from a
    /// fake probe, scratch defaults), then quits.
    static func renderWelcome() -> Bool {
        guard let folder = ProcessInfo.processInfo.environment["NOTCH_RENDER_WELCOME"] else { return false }
        // A suite named by a temporary path stays out of ~/Library/Preferences.
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("mochi-welcome-\(UUID().uuidString)").path
        guard let defaults = UserDefaults(suiteName: path) else { return true }
        defer {
            defaults.removePersistentDomain(forName: path)
            try? FileManager.default.removeItem(atPath: path + ".plist")
        }
        let model = OnboardingModel(
            defaults: defaults,
            probe: SampleProbe(),
            pillSettings: PillSettings(defaults: defaults, secrets: EmptySecrets()),
            recorderSettings: RecorderSettings(defaults: defaults)
        )
        for step in OnboardingModel.Step.allCases {
            let view = OnboardingView(model: model, onFinish: {}, onClose: {}, showcase: true)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            if let image = renderer.cgImage {
                let rep = NSBitmapImageRep(cgImage: image)
                let url = URL(fileURLWithPath: folder).appendingPathComponent("welcome-\(step).png")
                try? rep.representation(using: .png, properties: [:])?.write(to: url)
            }
            model.next()
        }
        return true
    }

    private final class EmptySecrets: SecretStore, @unchecked Sendable {
        func read() throws -> String? { nil }
        func write(_ value: String?) -> Bool { true }
    }

    /// Mixed statuses, and nothing ever prompts.
    @MainActor private final class SampleProbe: PermissionProbing {
        func status(of permission: OnboardingPermission) -> OnboardingPermissionStatus {
            switch permission {
            case .screen: .notDetermined
            case .microphone: .granted
            case .camera: .notDetermined
            case .calendar: .denied
            case .speech: .granted
            case .location: .notDetermined
            }
        }
        func request(_ permission: OnboardingPermission) async {}
        func openSettings(for permission: OnboardingPermission) {}
    }

    /// `NOTCH_RENDER_BALL=<folder>` draws the minimized ball's faces
    /// (content, blinking, looking up-left, delighted, thinking) to PNGs
    /// there (offscreen, over a light and a dark backdrop), then quits.
    static func renderBall(model: PillModel) -> Bool {
        guard let folder = ProcessInfo.processInfo.environment["NOTCH_RENDER_BALL"] else { return false }
        let faces: [(String, BallFace.Mood, Bool, CGVector)] = [
            ("content", .content, false, .zero),
            ("blink", .content, true, .zero),
            ("looking", .content, false, CGVector(dx: -0.9, dy: -0.6)),
            ("delighted", .delighted, false, .zero),
            ("thinking", .thinking, false, .zero),
        ]
        for (name, mood, blink, gaze) in faces {
            for light in [true, false] {
                let chrome = BallChrome()
                chrome.shown = true
                chrome.gaze = gaze
                let view = BallView(model: model, chrome: chrome, actions: BallActions(), fixedMood: mood, fixedBlink: blink)
                    .frame(width: BallMetrics.windowSide, height: BallMetrics.windowSide)
                    .background(light ? Color.white : Color(red: 0.16, green: 0.15, blue: 0.27))
                let renderer = ImageRenderer(content: view)
                renderer.scale = 4
                if let image = renderer.cgImage {
                    let rep = NSBitmapImageRep(cgImage: image)
                    let url = URL(fileURLWithPath: folder).appendingPathComponent("ball-\(name)-\(light ? "light" : "dark").png")
                    try? rep.representation(using: .png, properties: [:])?.write(to: url)
                }
            }
        }
        return true
    }

    /// A plain window behind the pill: a white page of text or a dark wallpaper.
    private static func showBackdrop(_ style: String, around point: CGPoint?) {
        guard let screen = NSScreen.main else { return }
        // Tall, so it also covers AI Settings under the pill.
        let size = CGSize(width: 620, height: 1000)
        let top = point ?? CGPoint(x: screen.visibleFrame.midX, y: screen.visibleFrame.maxY - 20)
        let frame = CGRect(x: top.x - size.width / 2, y: top.y + 60 - size.height, width: size.width, height: size.height)
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.level = .floating
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Backdrop(white: style == "white"))
        window.orderFrontRegardless()
        backdrop = window
    }

    private struct Backdrop: View {
        let white: Bool

        var body: some View {
            if white {
                Text(String(repeating: "Lorem ipsum dolor sit amet, consectetur adipiscing elit. Sed do eiusmod tempor incididunt ut labore et dolore magna aliqua. Ut enim ad minim veniam, quis nostrud exercitation ullamco laboris nisi ut aliquip ex ea commodo consequat. ", count: 6))
                    .font(.custom("Georgia", size: 14))
                    .foregroundStyle(Color(white: 0.2))
                    .padding(20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(Color.white)
            } else {
                ZStack {
                    LinearGradient(colors: [Color(red: 0.23, green: 0.19, blue: 0.44), Color(red: 0.11, green: 0.16, blue: 0.27)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    RadialGradient(colors: [Color(red: 0.95, green: 0.63, blue: 0.49), .clear], center: UnitPoint(x: 0.2, y: 0.1),
                                   startRadius: 0, endRadius: 360)
                    RadialGradient(colors: [Color(red: 0.49, green: 0.53, blue: 0.88), .clear], center: UnitPoint(x: 0.85, y: 0.3),
                                   startRadius: 0, endRadius: 320)
                }
            }
        }
    }
}
#endif
