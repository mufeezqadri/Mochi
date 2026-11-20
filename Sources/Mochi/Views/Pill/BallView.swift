import SwiftUI

/// The minimized pill's measurements and the pure maths behind its look.
enum BallMetrics {
    static let diameter: CGFloat = 40
    static var size: CGSize { CGSize(width: diameter, height: diameter) }
    /// Room around the ball in its window for the shadow and the bounce.
    static let margin: CGFloat = 24
    static var windowSide: CGFloat { diameter + 2 * margin }
    /// The eyes notice the pointer within this distance of the ball's centre.
    static let noticeRadius: CGFloat = 240
    /// How far the pointer must be for the eyes to look all the way over.
    static let fullGaze: CGFloat = 60

    /// The ball hangs from the shared spot like the pill: its top-centre is
    /// the pill's top-centre, so the pill swells straight out of it.
    static func center(anchor: CGPoint) -> CGPoint {
        CGPoint(x: anchor.x, y: anchor.y - diameter / 2)
    }

    static func anchor(center: CGPoint) -> CGPoint {
        CGPoint(x: center.x, y: center.y + diameter / 2)
    }

    /// The ball's window (screen coordinates, on whole points) for the shared spot.
    static func windowFrame(anchor: CGPoint) -> CGRect {
        let c = center(anchor: anchor)
        return CGRect(x: (c.x - windowSide / 2).rounded(), y: (c.y - windowSide / 2).rounded(),
                      width: windowSide, height: windowSide)
    }

    /// Where the eyes look, from −1…1 on each axis in view coordinates
    /// (y down), for a pointer at `pointer` (screen coordinates, y up).
    /// Zero when the pointer is far away.
    static func gaze(from center: CGPoint, to pointer: CGPoint) -> CGVector {
        let dx = pointer.x - center.x
        let dy = pointer.y - center.y
        let distance = (dx * dx + dy * dy).squareRoot()
        guard distance > 0.5, distance <= noticeRadius else { return .zero }
        let reach = min(1, distance / fullGaze)
        return CGVector(dx: dx / distance * reach, dy: -dy / distance * reach)
    }

    /// Whether `point` is on the ball (a point of slack).
    static func isOver(_ point: CGPoint, center: CGPoint) -> Bool {
        let dx = point.x - center.x
        let dy = point.y - center.y
        return (dx * dx + dy * dy).squareRoot() <= diameter / 2 + 2
    }
}

/// The ball's expression.
enum BallFace {
    enum Mood: Equatable {
        /// Resting: a small lopsided smile.
        case content
        /// The pointer is on it: happy squinting eyes, a wide grin.
        case delighted
        /// An answer is still coming: eyes up, a little "o".
        case thinking
        /// Drowsy: half-closed eyes, a small flat smile (Mochi's good morning).
        case sleepy
        // Mochi's personalities in the notch (see `MochiMood`).
        /// Wide round eyes, the head tilted.
        case curious
        /// Raised brows, a small "o".
        case worried
        /// Flat-lidded eyes, a flat mouth, a headband in the accent colour.
        case focused
        /// Eyes closed in happy arcs, a closed smile (it bobs in the peek).
        case groovy
        /// Chin up, sparkles in the eyes, a pleased smirk.
        case proud
        /// Looking down and away, cheeks aglow.
        case shy
    }

    static func mood(busy: Bool, hovering: Bool) -> Mood {
        if busy { return .thinking }
        return hovering ? .delighted : .content
    }
}

/// Window-side state the ball reacts to (set by `PillController`).
@MainActor
@Observable
final class BallChrome {
    /// False while it's tucked away (or turning back into the pill).
    var shown = false
    /// Where the eyes look (see `BallMetrics.gaze`).
    var gaze = CGVector.zero
    var hovering = false
    /// How bright the backdrop probably is (0…1), for the glass's dim.
    var backdropLuminance = PillGlass.estimatedLuminance(dark: true)
}

/// What the ball asks of its window (for VoiceOver; the mouse goes
/// through `PillPanel`).
struct BallActions {
    var open: () -> Void = {}
    var close: () -> Void = {}
}

/// The minimized pill: a little ball of the same smoky glass with a face.
/// It blinks now and then, watches the pointer when it's near, and gives a
/// happy hop when the pointer lands on it. Reduce Motion keeps it still.
struct BallView: View {
    let model: PillModel
    let chrome: BallChrome
    let actions: BallActions
    /// Debug renders: a fixed face (and a closed-eye frame).
    var fixedMood: BallFace.Mood?
    var fixedBlink = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var blinking = false
    @State private var hops = 0

    var body: some View {
        let mood = fixedMood ?? BallFace.mood(busy: model.isBusy || model.phase == .listening, hovering: chrome.hovering)
        let gaze = reduceMotion ? .zero : chrome.gaze
        ZStack {
            GlassSurface(cornerRadius: BallMetrics.diameter / 2, dim: PillGlass.dim(forLuminance: chrome.backdropLuminance), style: .ball)
            Face(mood: mood, gaze: gaze, blinking: (blinking || fixedBlink) && mood != .delighted)
                .animation(Theme.Motion.adaptive(Theme.Motion.ripple), value: mood)
                .animation(Theme.Motion.adaptive(Theme.Motion.hover), value: gaze)
        }
        .frame(width: BallMetrics.diameter, height: BallMetrics.diameter)
        .keyframeAnimator(initialValue: Squash(), trigger: hops) { content, squash in
            content
                .scaleEffect(x: squash.x, y: squash.y, anchor: .bottom)
                .offset(y: squash.lift)
        } keyframes: { _ in
            KeyframeTrack(\.x) {
                CubicKeyframe(1.12, duration: 0.09)
                CubicKeyframe(0.93, duration: 0.14)
                SpringKeyframe(1, duration: 0.4, spring: .bouncy)
            }
            KeyframeTrack(\.y) {
                CubicKeyframe(0.86, duration: 0.09)
                CubicKeyframe(1.08, duration: 0.14)
                SpringKeyframe(1, duration: 0.4, spring: .bouncy)
            }
            KeyframeTrack(\.lift) {
                CubicKeyframe(0, duration: 0.09)
                CubicKeyframe(-5, duration: 0.14)
                SpringKeyframe(0, duration: 0.4, spring: .bouncy)
            }
        }
        // Pop out of the pill; tuck away into it (or into the notch).
        .scaleEffect(chrome.shown ? 1 : (reduceMotion ? 0.9 : 0.35))
        .blur(radius: chrome.shown || reduceMotion ? 0 : 4)
        .opacity(chrome.shown ? 1 : 0)
        .animation(Theme.Motion.adaptive(chrome.shown ? Theme.Motion.flow : Theme.Motion.settle), value: chrome.shown)
        .onChange(of: chrome.hovering) { _, hovering in
            if hovering, !reduceMotion, chrome.shown { hops += 1 }
        }
        .task(id: chrome.shown && !reduceMotion) { await blinkNowAndThen() }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("AI assistant, minimized. Activate to open.")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { actions.open() }
        .accessibilityAction(named: "Close") { actions.close() }
    }

    /// Blinks every few seconds (sometimes twice), only while shown.
    private func blinkNowAndThen() async {
        guard chrome.shown, !reduceMotion else { return }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(Double.random(in: 2.4...5.6)))
            guard !Task.isCancelled else { return }
            let times = Int.random(in: 0..<5) == 0 ? 2 : 1
            for _ in 0..<times {
                withAnimation(.easeIn(duration: 0.06)) { blinking = true }
                try? await Task.sleep(for: .milliseconds(110))
                withAnimation(.easeOut(duration: 0.1)) { blinking = false }
                try? await Task.sleep(for: .milliseconds(140))
            }
        }
    }

    private struct Squash {
        var x: CGFloat = 1
        var y: CGFloat = 1
        var lift: CGFloat = 0
    }
}

/// Two eyes, a lopsided little smile and a blush of the rim's rose.
struct Face: View {
    var mood: BallFace.Mood
    var gaze: CGVector
    var blinking: Bool
    /// The focused face's headband.
    var accent: Color = Face.rose

    private static let ink = Color(red: 0.97, green: 0.97, blue: 1)
    static let rose = Color(red: 246 / 255, green: 170 / 255, blue: 190 / 255)

    var body: some View {
        // The whole face turns a little toward the pointer; the eyes a bit more.
        let look = mood == .thinking ? CGVector(dx: 0.6, dy: -0.8) : mood == .shy ? CGVector(dx: -0.8, dy: 0.9) : gaze
        let face = CGSize(width: look.dx * 2.2, height: look.dy * 1.8)
        let eyes = CGSize(width: face.width + look.dx * 1.3, height: face.height + look.dy * 1.2)
        ZStack {
            // Cheeks.
            HStack(spacing: mood == .shy ? 13 : 17) {
                Circle().fill(Self.rose.opacity(cheek))
                Circle().fill(Self.rose.opacity(cheek))
            }
            .frame(width: 27, height: mood == .shy ? 6.5 : 5)
            .blur(radius: 1.2)
            // A shy face glows where it is, however far it looks away.
            .offset(x: mood == .shy ? 0 : face.width, y: 4.5 + face.height)

            HStack(spacing: 8) {
                eye(left: true)
                eye(left: false)
            }
            .offset(x: eyes.width, y: -3.5 + eyes.height)

            mouth
                .offset(x: 1.2 + face.width, y: 6.5 + face.height)

            if mood == .worried {
                HStack(spacing: 6) {
                    Brow().stroke(Self.ink, style: StrokeStyle(lineWidth: 1.7, lineCap: .round))
                        .frame(width: 5.5, height: 2.6)
                    Brow().stroke(Self.ink, style: StrokeStyle(lineWidth: 1.7, lineCap: .round))
                        .frame(width: 5.5, height: 2.6)
                        .scaleEffect(x: -1)
                }
                .offset(y: -9.6)
            }
            if mood == .focused {
                Rectangle()
                    .fill(accent)
                    .frame(width: 40, height: 2.6)
                    .offset(y: -9.4)
            }
        }
        .modifier(Pose(mood: mood))
        .shadow(color: .black.opacity(0.35), radius: 1, y: 0.5)
    }

    private var cheek: Double {
        switch mood {
        case .delighted: 0.5
        case .shy: 0.85
        default: 0.32
        }
    }

    @ViewBuilder private func eye(left: Bool) -> some View {
        switch mood {
        case .delighted:
            // Happy squint: ^ ^
            HappyEye()
                .stroke(Self.ink, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                .frame(width: 6, height: 3.5)
                .frame(width: 6, height: 8)
        case .groovy:
            // Closed, happy and lost in the music.
            HappyEye()
                .stroke(Self.ink, style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
                .frame(width: 6, height: 3)
                .frame(width: 6, height: 8)
        case .curious:
            // Wide and round.
            Circle()
                .fill(Self.ink)
                .frame(width: 6.6, height: 6.6)
                .overlay(alignment: .topTrailing) {
                    Circle().fill(.black.opacity(0.3)).frame(width: 2, height: 2).offset(x: -1, y: 1.2)
                }
                .frame(width: 6.6, height: 8)
        case .focused:
            // Flat upper lids, set a little inward.
            UnevenRoundedRectangle(bottomLeadingRadius: 2.6, bottomTrailingRadius: 2.6)
                .fill(Self.ink)
                .frame(width: 5.4, height: 4.4)
                .rotationEffect(.degrees(left ? 9 : -9))
                .frame(width: 5.4, height: 8)
                .offset(y: 1)
        case .proud:
            Capsule()
                .fill(Self.ink)
                .frame(width: 5.2, height: 7.8)
                .overlay {
                    Sparkle().fill(.black.opacity(0.5)).frame(width: 3.6, height: 3.6).offset(x: 0.4, y: -1.2)
                }
        case .worried:
            Capsule()
                .fill(Self.ink)
                .frame(width: 4.2, height: 6.4)
                .frame(width: 4.6, height: 7.4)
        case .shy:
            Capsule()
                .fill(Self.ink)
                .frame(width: 4, height: 5.6)
                .frame(width: 4.6, height: 7.4)
        case .sleepy:
            // Half-closed lids: a short, flat eye.
            Capsule()
                .fill(Self.ink)
                .frame(width: 4.6, height: 7.4)
                .scaleEffect(x: 1, y: blinking ? 0.12 : 0.32)
        case .content, .thinking:
            Capsule()
                .fill(Self.ink)
                .frame(width: 4.6, height: 7.4)
                // The left eye is a touch bigger: a little goofy.
                .scaleEffect(left && mood == .content ? 1.08 : 1)
                .scaleEffect(x: 1, y: blinking ? 0.12 : 1)
                .overlay(alignment: .topTrailing) {
                    Circle().fill(.black.opacity(0.28)).frame(width: 1.6, height: 1.6).offset(x: -0.6, y: 1.6)
                        .opacity(blinking ? 0 : 1)
                }
        }
    }

    @ViewBuilder private var mouth: some View {
        switch mood {
        case .content:
            Smile(depth: 3)
                .stroke(Self.ink, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                .frame(width: 8.5, height: 4)
                .rotationEffect(.degrees(-7))
        case .delighted:
            Smile(depth: 5, open: true)
                .fill(Self.ink)
                .frame(width: 11, height: 5.5)
        case .thinking:
            Circle()
                .stroke(Self.ink, lineWidth: 1.4)
                .frame(width: 3.6, height: 3.6)
        case .worried:
            Ellipse()
                .stroke(Self.ink, lineWidth: 1.5)
                .frame(width: 3.6, height: 4.2)
                .offset(x: -1.2)
        case .curious:
            Smile(depth: 1.6)
                .stroke(Self.ink, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                .frame(width: 5, height: 2.5)
                .offset(x: -1.2)
        case .focused:
            Capsule()
                .fill(Self.ink)
                .frame(width: 6.5, height: 1.6)
                .offset(x: -1.2)
        case .groovy:
            Smile(depth: 3.4)
                .stroke(Self.ink, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                .frame(width: 9, height: 4)
                .offset(x: -1.2)
        case .proud:
            Smile(depth: 2.4)
                .stroke(Self.ink, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                .frame(width: 9, height: 3.5)
                .rotationEffect(.degrees(-12))
                .offset(x: -0.6)
        case .shy:
            Smile(depth: 1)
                .stroke(Self.ink, style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                .frame(width: 4, height: 2)
                .offset(x: -1.2)
        case .sleepy:
            Smile(depth: 1.2)
                .stroke(Self.ink, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                .frame(width: 6, height: 3)
        }
    }
}

/// A smile from the left to the right corner, dipping by `depth`.
private struct Smile: Shape {
    var depth: CGFloat
    var open = false

    var animatableData: CGFloat {
        get { depth }
        set { depth = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY),
                          control: CGPoint(x: rect.midX, y: rect.minY + depth * 2))
        if open { path.closeSubpath() }
        return path
    }
}

/// The curious head tilt and the proud chin. The other faces are left
/// exactly as they were drawn.
private struct Pose: ViewModifier {
    var mood: BallFace.Mood

    func body(content: Content) -> some View {
        switch mood {
        case .curious: content.rotationEffect(.degrees(8))
        case .proud: content.offset(y: -1)
        default: content
        }
    }
}

/// A worried brow: low at the outer end, raised toward the middle.
private struct Brow: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.midX, y: rect.minY))
        return path
    }
}

/// A four-pointed glint.
private struct Sparkle: Shape {
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let w = rect.width / 2, h = rect.height / 2, pinch: CGFloat = 0.22
        var path = Path()
        path.move(to: CGPoint(x: c.x, y: c.y - h))
        path.addQuadCurve(to: CGPoint(x: c.x + w, y: c.y), control: CGPoint(x: c.x + w * pinch, y: c.y - h * pinch))
        path.addQuadCurve(to: CGPoint(x: c.x, y: c.y + h), control: CGPoint(x: c.x + w * pinch, y: c.y + h * pinch))
        path.addQuadCurve(to: CGPoint(x: c.x - w, y: c.y), control: CGPoint(x: c.x - w * pinch, y: c.y + h * pinch))
        path.addQuadCurve(to: CGPoint(x: c.x, y: c.y - h), control: CGPoint(x: c.x - w * pinch, y: c.y - h * pinch))
        path.closeSubpath()
        return path
    }
}

/// An upturned arc: a closed, happy eye.
private struct HappyEye: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY), control: CGPoint(x: rect.midX, y: rect.minY - rect.height))
        return path
    }
}
