import AppKit
import SwiftUI

extension Theme {
    /// Liquid motion vocabulary. Things open like water swelling (soft,
    /// slightly underdamped) and close like water settling (critically
    /// damped, no bounce). Colors drift; they never switch.
    enum Motion {
        /// Opening / expanding. Soft swell with a whisper of overshoot.
        static let flow = Animation.spring(response: 0.5, dampingFraction: 0.76)
        /// Closing / collapsing. Critically damped, never bounces.
        static let settle = Animation.spring(response: 0.36, dampingFraction: 1.0)
        /// Small, quick reactions: toggles, chips, hover states, peeks.
        static let ripple = Animation.spring(response: 0.28, dampingFraction: 0.72)
        /// Slow, calm moves: content swaps, track changes, layout drift.
        static let gentle = Animation.spring(response: 0.62, dampingFraction: 0.9)
        /// Press-down feedback (fast in, fluid out).
        static let press = Animation.spring(response: 0.22, dampingFraction: 0.68)
        /// Hover fades/circles.
        static let hover = Animation.spring(response: 0.3, dampingFraction: 0.86)
        /// Color and glow drift (accent changes, daylight).
        static let drift = Animation.easeInOut(duration: 1.4)
        /// Leaving. Content gets out of the way quickly; only arrivals linger.
        static let exit = Animation.easeOut(duration: 0.14)
        /// What every spring collapses to under Reduce Motion.
        static let reduced = Animation.easeInOut(duration: 0.2)

        /// Delay between staggered siblings (cards, rows).
        static let staggerStep: Double = 0.035

        /// `base` delayed for the `index`th sibling in a staggered entrance.
        static func stagger(_ index: Int, _ base: Animation = flow, step: Double = staggerStep) -> Animation {
            base.delay(Double(max(index, 0)) * step)
        }

        /// System-wide Reduce Motion, for code outside a View (use the
        /// `accessibilityReduceMotion` environment value inside views).
        @MainActor static var reduceMotion: Bool {
            NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        }

        /// `animation`, or a gentle fade when Reduce Motion is on.
        @MainActor static func adaptive(_ animation: Animation) -> Animation {
            reduceMotion ? reduced : animation
        }

        /// `withAnimation` that honors Reduce Motion.
        @MainActor @discardableResult
        static func animate<Result>(_ animation: Animation = flow, _ body: () throws -> Result) rethrows -> Result {
            try withAnimation(adaptive(animation), body)
        }
    }
}

extension View {
    /// `.animation(_:value:)` that swaps springs for a short fade under
    /// Reduce Motion.
    func liquidAnimation<V: Equatable>(_ animation: Animation = Theme.Motion.flow, value: V) -> some View {
        modifier(AdaptiveAnimation(animation: animation, value: value))
    }
}

private struct AdaptiveAnimation<V: Equatable>: ViewModifier {
    let animation: Animation
    let value: V
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? Theme.Motion.reduced : animation, value: value)
    }
}

// MARK: - Liquid transitions

/// Blur + scale + opacity, interpolated by `progress` (0 hidden, 1 shown).
struct LiquidEffect: ViewModifier {
    var progress: Double
    var blur: CGFloat = 8
    var scale: CGFloat = 0.92
    var anchor: UnitPoint = .top
    var offsetY: CGFloat = 0
    var offsetX: CGFloat = 0

    func body(content: Content) -> some View {
        let hidden = 1 - min(max(progress, 0), 1)
        content
            .blur(radius: hidden * blur)
            .scaleEffect(scale + (1 - scale) * (1 - hidden), anchor: anchor)
            .offset(x: hidden * offsetX, y: hidden * offsetY)
            .opacity(1 - hidden)
    }
}

extension AnyTransition {
    /// Content condensing out of the surface: blur, scale and fade together.
    static var liquid: AnyTransition { liquid() }

    static func liquid(blur: CGFloat = 8, scale: CGFloat = 0.92, anchor: UnitPoint = .top, offsetY: CGFloat = -4) -> AnyTransition {
        .modifier(
            active: LiquidEffect(progress: 0, blur: blur, scale: scale, anchor: anchor, offsetY: offsetY),
            identity: LiquidEffect(progress: 1, blur: blur, scale: scale, anchor: anchor, offsetY: offsetY)
        )
    }

    /// `.liquid` normally, plain opacity under Reduce Motion.
    static func liquid(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .liquid
    }

    /// Leaving quickly: a short dissolve with a breath of blur, on its own
    /// fast curve regardless of the surrounding spring.
    static func liquidExit(reduceMotion: Bool = false) -> AnyTransition {
        let base: AnyTransition = reduceMotion
            ? .opacity
            : .modifier(
                active: LiquidEffect(progress: 0, blur: 4, scale: 0.985, anchor: .top),
                identity: LiquidEffect(progress: 1, blur: 4, scale: 0.985, anchor: .top)
            )
        return base.animation(Theme.Motion.exit)
    }

    /// Arrives however its content chooses to (see `flowIn`), leaves quickly.
    static func liquidPresence(reduceMotion: Bool = false) -> AnyTransition {
        .asymmetric(insertion: reduceMotion ? .opacity : .identity, removal: .liquidExit(reduceMotion: reduceMotion))
    }

    /// A page carried sideways by the current: the new page drifts in from
    /// the side it lives on (`direction` +1 = from the right) while the old
    /// one is carried off the other way, both dissolving through blur.
    static func liquidPage(direction: CGFloat, distance: CGFloat = 28, reduceMotion: Bool = false) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        func effect(_ progress: Double, _ x: CGFloat) -> LiquidEffect {
            LiquidEffect(progress: progress, blur: 6, scale: 0.985, anchor: .center, offsetX: x)
        }
        return .asymmetric(
            insertion: .modifier(active: effect(0, direction * distance), identity: effect(1, direction * distance)),
            removal: .modifier(active: effect(0, -direction * distance), identity: effect(1, -direction * distance))
        )
    }
}

// MARK: - Staggered entrance

extension View {
    /// Flows the view in on appear (blur + scale + rise), delayed by
    /// `index × Theme.Motion.staggerStep`. Replays each time it appears.
    /// Under Reduce Motion it only fades.
    func flowIn(index: Int = 0, step: Double = Theme.Motion.staggerStep, delay: Double = 0) -> some View {
        modifier(FlowIn(index: index, step: step, delay: delay))
    }
}

private struct FlowIn: ViewModifier {
    let index: Int
    let step: Double
    let delay: Double
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        Group {
            if reduceMotion {
                content.opacity(shown ? 1 : 0)
            } else {
                content.modifier(LiquidEffect(progress: shown ? 1 : 0, blur: 6, scale: 0.97, anchor: .top, offsetY: 6))
            }
        }
        .onAppear {
            let animation = reduceMotion ? Theme.Motion.reduced : Theme.Motion.flow
            withAnimation(animation.delay(delay + Double(index) * step)) { shown = true }
        }
        .onDisappear { shown = false }
    }
}
