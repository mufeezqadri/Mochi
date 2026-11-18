import SwiftUI

// MARK: - Grain

/// A tiny tile of luminance noise, generated once and tiled. A 2–3% layer of
/// it stops gradients and glows from banding. Don't put it over the pure
/// black top edge where the panel meets the hardware notch.
enum Grain {
    @MainActor static let image: Image? = {
        let side = 96
        var bytes = [UInt8](repeating: 0, count: side * side)
        var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
        for i in bytes.indices {
            // xorshift64*: fast, deterministic, good enough for grain.
            seed ^= seed >> 12; seed ^= seed << 25; seed ^= seed >> 27
            bytes[i] = UInt8(truncatingIfNeeded: (seed &* 0x2545_F491_4F6C_DD1D) >> 56)
        }
        let cg: CGImage? = bytes.withUnsafeMutableBytes { buffer in
            guard let ctx = CGContext(
                data: buffer.baseAddress, width: side, height: side,
                bitsPerComponent: 8, bytesPerRow: side,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return nil }
            return ctx.makeImage()
        }
        return cg.map { Image(decorative: $0, scale: 2) }
    }()
}

struct GrainOverlay: View {
    var opacity: Double = 0.025
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        // Texture is decoration; Increase Contrast wants clean surfaces.
        if contrast != .increased, let image = Grain.image {
            image
                .resizable(resizingMode: .tile)
                .opacity(opacity)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

extension View {
    /// Overlays the shared grain tile, clipped to `shape`.
    func grain<S: Shape>(_ opacity: Double = 0.025, in shape: S) -> some View {
        overlay(GrainOverlay(opacity: opacity).clipShape(shape))
    }

    /// Overlays the shared grain tile over the view's bounds.
    func grain(_ opacity: Double = 0.025) -> some View {
        overlay(GrainOverlay(opacity: opacity).clipped())
    }
}

// MARK: - Edge highlight

/// A hairline of light along a surface's top edge that fades out by the
/// middle, like light catching the meniscus. Use as an overlay.
struct EdgeHighlight: View {
    var cornerRadius: CGFloat = Theme.cardRadius
    var intensity: Double = 0.10

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .strokeBorder(
                LinearGradient(
                    stops: [
                        .init(color: .white.opacity(intensity), location: 0),
                        .init(color: .white.opacity(intensity * 0.25), location: 0.22),
                        .init(color: .clear, location: 0.5),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 1
            )
            .allowsHitTesting(false)
    }
}

extension View {
    func edgeHighlight(cornerRadius: CGFloat = Theme.cardRadius, intensity: Double = 0.10) -> some View {
        overlay(EdgeHighlight(cornerRadius: cornerRadius, intensity: intensity))
    }
}

// MARK: - Accent glow

/// A soft radial pool of accent light. Strength follows `accent.glow` (night
/// is dimmer). No blur filter — just a gradient — so it's free to animate.
struct AccentGlow: View {
    var accent: Accent
    var intensity: Double = 1
    var center: UnitPoint = .center
    var radius: CGFloat = 120

    var body: some View {
        RadialGradient(
            stops: [
                .init(color: accent.from.opacity(min(accent.glow * 2.4 * intensity, 1)), location: 0),
                .init(color: accent.to.opacity(min(accent.glow * 0.9 * intensity, 1)), location: 0.45),
                .init(color: .clear, location: 1),
            ],
            center: center,
            startRadius: 0,
            endRadius: radius
        )
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension View {
    /// Pools accent light underneath the view (e.g. artwork), spilling
    /// `spread` points past its edges.
    func accentGlow(_ accent: Accent, intensity: Double = 1, spread: CGFloat = 28, offsetY: CGFloat = 6) -> some View {
        background {
            GeometryReader { geo in
                AccentGlow(
                    accent: accent,
                    intensity: intensity,
                    radius: max(geo.size.width, geo.size.height) / 2 + spread
                )
                .frame(width: geo.size.width + spread * 2, height: geo.size.height + spread * 2)
                .offset(x: -spread, y: -spread + offsetY)
            }
        }
    }
}

// MARK: - Underwater glow

/// Accent light as seen under water: three soft pools that wander slowly on
/// unrelated periods, so the wash never repeats and never sits still. Plain
/// radial gradients (no blur filter) redrawn at 15fps; the timeline is paused
/// whenever `active` is false or Reduce Motion is on, leaving a still wash.
/// Strength follows `accent.glow`, so it stays a wash and never a neon sign.
struct UnderwaterGlow: View {
    var accent: Accent
    /// Drift only while this is true (pass `isExpanded`).
    var active: Bool = true
    var intensity: Double = 1

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 15, paused: !active || reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let strength = accent.glow * intensity * (contrast == .increased ? 0.5 : 1)
            let breath = 1 + 0.06 * sin(t / 5.3)
            GeometryReader { geo in
                let w = max(geo.size.width, 1)
                ZStack {
                    // The deep pool, rising from below the bottom edge.
                    pool(
                        accent.from, strength * 2.1,
                        x: 0.34 + 0.15 * sin(t / 11.0), y: 1.04 + 0.08 * cos(t / 13.0),
                        radius: w * 0.55 * breath
                    )
                    // Its companion in the second hue, on the other side.
                    pool(
                        accent.to, strength * 1.5,
                        x: 0.70 + 0.14 * sin(t / 17.0 + 2.1), y: 0.98 + 0.10 * sin(t / 9.0 + 1.0),
                        radius: w * 0.42 / breath
                    )
                    // A small caustic that crosses between them.
                    pool(
                        accent.from, strength * 0.7,
                        x: 0.5 + 0.30 * sin(t / 23.0 + 4.0), y: 0.78 + 0.10 * cos(t / 7.0),
                        radius: w * 0.20 * breath
                    )
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func pool(_ color: Color, _ opacity: Double, x: Double, y: Double, radius: CGFloat) -> some View {
        RadialGradient(
            stops: [
                .init(color: color.opacity(min(opacity, 0.5)), location: 0),
                .init(color: color.opacity(min(opacity, 0.5) * 0.38), location: 0.5),
                .init(color: color.opacity(0), location: 1),
            ],
            center: UnitPoint(x: x, y: y),
            startRadius: 0,
            endRadius: radius
        )
    }
}

// MARK: - Card

/// The standard section surface: translucent frosted cream over the panel
/// (so the glow and the time of day show through), a top-lit gradient border,
/// a soft contact shadow, and an accent wash + rim when highlighted.
struct CardBackground: ViewModifier {
    var highlighted = false
    var accent: Accent?
    var radius: CGFloat = Theme.cardRadius
    var grain = false
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let firm = contrast == .increased
        content
            .background {
                ZStack {
                    if firm {
                        shape.fill(accent?.card ?? Theme.card)
                    } else {
                        // Translucent: a lift of cream, brighter at the top.
                        shape.fill(LinearGradient(
                            colors: [Theme.cream.opacity(highlighted ? 0.095 : 0.065), Theme.cream.opacity(highlighted ? 0.06 : 0.04)],
                            startPoint: .top, endPoint: .bottom
                        ))
                    }
                    if highlighted, let accent {
                        shape.fill(accent.wash(0.10))
                    }
                    if grain { GrainOverlay(opacity: 0.02).clipShape(shape) }
                }
                .shadow(color: .black.opacity(firm ? 0 : 0.35), radius: 8, y: 3)
            }
            .overlay {
                ZStack {
                    if firm {
                        shape.strokeBorder(Theme.hairline, lineWidth: 1)
                    } else {
                        shape.strokeBorder(
                            LinearGradient(
                                stops: [
                                    .init(color: Theme.cream.opacity(0.18), location: 0),
                                    .init(color: Theme.cream.opacity(0.05), location: 0.5),
                                    .init(color: Theme.cream.opacity(0.07), location: 1),
                                ],
                                startPoint: .top, endPoint: .bottom
                            ),
                            lineWidth: 1
                        )
                    }
                    if highlighted, let accent {
                        shape.strokeBorder(accent.gradient, lineWidth: firm ? 1.5 : 1).opacity(firm ? 1 : 0.75)
                    }
                }
                .allowsHitTesting(false)
            }
            .animation(Theme.Motion.hover, value: highlighted)
    }
}

extension View {
    func card(highlighted: Bool = false, accent: Accent? = nil, radius: CGFloat = Theme.cardRadius, grain: Bool = false) -> some View {
        modifier(CardBackground(highlighted: highlighted, accent: accent, radius: radius, grain: grain))
    }
}
