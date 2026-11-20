import SwiftUI

// `CardBackground` / `.card(...)` live in Surfaces.swift.

/// Sinks slightly on press and springs back like a ripple.
struct PressableStyle: ButtonStyle {
    var scale: CGFloat = 0.93

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.78 : 1)
            .animation(Theme.Motion.press, value: configuration.isPressed)
    }
}

/// A button's `Label`: a `Theme.buttonIconSize` glyph, a 4 pt gap, the title.
struct ButtonLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon
                .font(.system(size: Theme.buttonIconSize, weight: .semibold))
            configuration.title
        }
    }
}

extension View {
    /// The shared look of every text button's label: `Theme.button`, the
    /// button glyph size, and one line that never wraps (where it can't fit,
    /// the copy is shortened instead, e.g. with `ViewThatFits`).
    func buttonText() -> some View {
        labelStyle(ButtonLabelStyle())
            .font(Theme.button)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
    }
}

/// An SF Symbol button with a soft hover circle behind it.
struct GlyphButton: View {
    let systemName: String
    var size: CGFloat = 15
    var tint: Color = Theme.text
    var label: String? = nil
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(tint)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size + 16, height: size + 12)
                .background {
                    Circle()
                        .fill(Theme.hover)
                        .overlay(Circle().strokeBorder(Theme.hairline.opacity(0.6), lineWidth: 1))
                        .frame(width: size + 18, height: size + 18)
                        .scaleEffect(hovering ? 1 : 0.6)
                        .opacity(hovering ? 1 : 0)
                }
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering = $0 }
        .liquidAnimation(Theme.Motion.hover, value: hovering)
        .accessibilityLabel(label ?? systemName)
    }
}

/// The one button surface: a tinted-neutral shape (capsule by default) that
/// lifts a step on hover and sinks on press. `prominent` fills it with the
/// accent for the single primary action of a page.
struct SurfaceButtonStyle: ButtonStyle {
    var accent: Accent? = nil
    /// nil draws a capsule.
    var radius: CGFloat? = nil
    var prominent = false
    /// Inset around the label; pass `.init()` when the label sizes itself.
    var padding = EdgeInsets(top: 5, leading: 10, bottom: 5, trailing: 10)

    func makeBody(configuration: Configuration) -> some View {
        SurfaceButtonBody(configuration: configuration, style: self)
    }
}

private struct SurfaceButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let style: SurfaceButtonStyle
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        let shape = SurfaceShape(radius: style.radius)
        let accent = style.accent
        configuration.label
            .padding(style.padding)
            .background {
                if style.prominent, let accent {
                    shape.fill(accent.accent).brightness(hovering ? 0.05 : 0)
                } else {
                    // Quiet tier: a lift of cream, no stroke (borders on small chips are noise).
                    shape.fill(Theme.cream.opacity(hovering ? 0.13 : 0.08))
                }
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(style.prominent ? 0.28 : 0), .clear],
                        startPoint: .top, endPoint: .center
                    ),
                    lineWidth: 1
                )
                .allowsHitTesting(false)
            }
            .contentShape(shape)
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .opacity(enabled ? (configuration.isPressed ? 0.82 : 1) : 0.4)
            .onHover { hovering = $0 }
            .liquidAnimation(Theme.Motion.hover, value: hovering)
            .animation(Theme.Motion.press, value: configuration.isPressed)
    }
}

/// Capsule when `radius` is nil, otherwise a continuous rounded rectangle.
struct SurfaceShape: InsettableShape {
    var radius: CGFloat?
    var inset: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: inset, dy: inset)
        let corner = radius.map { max(0, $0 - inset) } ?? min(r.width, r.height) / 2
        return Path(roundedRect: r, cornerRadius: min(corner, min(r.width, r.height) / 2), style: .continuous)
    }

    func inset(by amount: CGFloat) -> SurfaceShape {
        SurfaceShape(radius: radius, inset: inset + amount)
    }
}

/// The emblem for empty states: a glyph resting on two soft accent pools
/// that breathe slowly out of phase. Still under Reduce Motion. It only
/// exists inside the open panel, so nothing runs while collapsed.
struct DriftingOrb: View {
    let systemName: String
    var accent: Accent
    var size: CGFloat = 56
    /// A nudge from outside (e.g. a drop hovering) makes the glyph bounce.
    var excited = false
    /// A soft radial accent halo behind the orb, breathing slowly.
    var halo = false

    @State private var drift = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if halo {
                RadialGradient(
                    colors: [accent.from.opacity(0.35), accent.to.opacity(0.10), .clear],
                    center: .center, startRadius: 0, endRadius: size * 0.9
                )
                .frame(width: size * 1.8, height: size * 1.8)
                .scaleEffect(drift ? 1.04 : 0.98)
            }
            Circle().fill(accent.wash(halo ? 0.06 : 0.12))
                .scaleEffect(drift ? 1.1 : 0.94)
            Circle().fill(accent.wash(halo ? 0.12 : 0.18))
                .padding(size * 0.17)
                .scaleEffect(drift ? 0.95 : 1.08)
            Image(systemName: systemName)
                .font(.system(size: size * 0.32, weight: .medium))
                .foregroundStyle(accent.accentText)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: excited)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: halo ? 6 : 3.6).repeatForever(autoreverses: true)) { drift = true }
        }
        .onDisappear { drift = false }
    }
}

/// Lightweight animated equalizer, synthesized from layered sines. It stops
/// redrawing when playback stops. Keep `fps` at 12 in the collapsed wings
/// (idle cost); 24 is fine inside the expanded panel.
struct SpectrumView: View {
    var isPlaying: Bool
    var accent: Accent
    var bars = 4
    var fps: Double = 12

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / max(fps, 1), paused: !isPlaying)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            GeometryReader { geo in
                HStack(alignment: .center, spacing: geo.size.width * 0.12) {
                    ForEach(0..<bars, id: \.self) { i in
                        Capsule()
                            .fill(accent.verticalGradient)
                            .frame(height: max(3, geo.size.height * level(i, t)))
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
        .animation(Theme.Motion.gentle, value: isPlaying)
        .accessibilityHidden(true)
    }

    private func level(_ i: Int, _ t: Double) -> Double {
        guard isPlaying else { return 0.22 }
        let d = Double(i)
        let v = sin(t * (5.1 + d * 1.7) + d * 1.3) * 0.5
            + sin(t * (8.3 - d * 0.9) + d * 2.1) * 0.3
            + sin(t * 2.2 + d) * 0.2
        return 0.3 + 0.7 * abs(v)
    }
}

/// Progress bar that thickens on hover, swells while dragged, and reports
/// the drop position.
struct ScrubBar: View {
    var progress: Double
    var accent: Accent
    var onSeek: (Double) -> Void

    @State private var dragProgress: Double?
    @State private var hovering = false

    var body: some View {
        GeometryReader { geo in
            let value = min(max(dragProgress ?? progress, 0), 1)
            let height: CGFloat = dragProgress != nil ? 8 : (hovering ? 6 : 4)
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.hairline)
                Capsule()
                    .fill(accent.gradient)
                    .frame(width: max(height, geo.size.width * value))
                    .shadow(color: accent.from.opacity(hovering || dragProgress != nil ? 0.30 : 0.16), radius: 5)
            }
            .frame(height: height)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in dragProgress = min(max(g.location.x / max(geo.size.width, 1), 0), 1) }
                    .onEnded { _ in
                        if let p = dragProgress { onSeek(p) }
                        dragProgress = nil
                    }
            )
            .animation(Theme.Motion.ripple, value: height)
        }
        .frame(height: 14)
        .accessibilityElement()
        .accessibilityLabel("Playback position")
        .accessibilityValue("\(Int((progress * 100).rounded())) percent")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onSeek(min(progress + 0.05, 1))
            case .decrement: onSeek(max(progress - 0.05, 0))
            @unknown default: break
            }
        }
    }
}

/// Single-line text that, when it doesn't fit, glides sideways in a loop
/// while hovered (or while `isActive` is true). Truncates normally at rest.
/// Its TimelineView exists only while scrolling, so it's free when idle.
struct MarqueeText: View {
    let text: String
    var font: Font = Theme.title
    var color: Color = Theme.text
    /// Points per second.
    var speed: Double = 30
    var gap: CGFloat = 36
    /// nil: scroll on own hover. Otherwise the caller drives it (e.g. card hover).
    var isActive: Bool? = nil
    /// Where it cuts at rest: `.middle` keeps a file's extension in view.
    var truncation: Text.TruncationMode = .tail

    @State private var hovering = false
    @State private var textWidth: CGFloat = 0
    @State private var boxWidth: CGFloat = 0
    @State private var start = Date()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var running: Bool {
        textWidth > boxWidth + 0.5 && boxWidth > 0 && (isActive ?? hovering) && !reduceMotion
    }

    var body: some View {
        let running = running
        label
            .lineLimit(1)
            .truncationMode(truncation)
            .opacity(running ? 0 : 1)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { boxWidth = $0 }
            .background(alignment: .leading) {
                label.fixedSize().hidden()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { textWidth = $0 }
            }
            .overlay(alignment: .leading) {
                if running {
                    TimelineView(.animation) { context in
                        let x = Self.offset(elapsed: context.date.timeIntervalSince(start),
                                            textWidth: textWidth, gap: gap, speed: speed)
                        HStack(spacing: gap) {
                            label.fixedSize()
                            label.fixedSize()
                        }
                        .offset(x: -x)
                        // The leading edge fades only once text has slid under
                        // it: at rest the first letters are always readable.
                        .mask(alignment: .leading) {
                            // Leading-aligned: the strip is far wider than the
                            // box, and a centred mask would hide all of it.
                            Self.edgeMask(leadingFade: min(x, Self.fadeWidth), width: boxWidth)
                        }
                    }
                    .transition(.opacity)
                }
            }
            .clipped()
            .onHover { hovering = $0 }
            .onChange(of: running) { _, now in if now { start = .now } }
            .onChange(of: text) { start = .now }
            .accessibilityElement()
            .accessibilityLabel(text)
    }

    /// Width of the soft edges while scrolling.
    static let fadeWidth: CGFloat = 12
    /// Rest at the start of every loop so the beginning can be read.
    nonisolated static let hold: Double = 1.6

    /// How far the text has slid: still for `hold`, then one full cycle
    /// (text plus gap) at `speed`, then still again at the start.
    nonisolated static func offset(elapsed: Double, textWidth: CGFloat, gap: CGFloat, speed: Double) -> CGFloat {
        let cycle = Double(textWidth + gap)
        guard cycle > 0, speed > 0 else { return 0 }
        let travel = cycle / speed
        let t = max(0, elapsed).truncatingRemainder(dividingBy: hold + travel)
        return t <= hold ? 0 : CGFloat((t - hold) * speed)
    }

    private static func edgeMask(leadingFade: CGFloat, width: CGFloat) -> some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                .frame(width: max(leadingFade, 0.01))
                .opacity(leadingFade > 0.5 ? 1 : 0)
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: fadeWidth)
        }
        .frame(width: width, alignment: .leading)
    }

    private var label: some View {
        Text(text).font(font).foregroundStyle(color)
    }
}

/// A horizontal scroller whose cut-off edges dissolve instead of ending in a
/// hard line: the trailing edge fades while more lies beyond it, the leading
/// edge once it has scrolled. A strip that fits shows no fade at all. Same
/// gradient-mask style as `MarqueeText`.
struct EdgeFadeScroll<Content: View>: View {
    /// How far into the viewport each fade reaches.
    var fade: CGFloat = 18
    @ViewBuilder var content: Content

    @State private var contentFrame = CGRect.zero
    @State private var viewport: CGFloat = 0

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            content
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("edgeFadeScroll")) } action: { contentFrame = $0 }
        }
        .coordinateSpace(name: "edgeFadeScroll")
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { viewport = $0 }
        .mask {
            LinearGradient(stops: Self.stops(offset: contentFrame.minX, contentEnd: contentFrame.maxX,
                                             viewport: viewport, fade: fade),
                           startPoint: .leading, endPoint: .trailing)
        }
    }

    /// Mask stops for a viewport `viewport` wide showing content that spans
    /// `offset`...`contentEnd` in it (offset is negative once scrolled).
    nonisolated static func stops(offset: CGFloat, contentEnd: CGFloat, viewport: CGFloat, fade: CGFloat) -> [Gradient.Stop] {
        guard viewport > 0 else { return [.init(color: .black, location: 0), .init(color: .black, location: 1)] }
        let edge = min(max(fade / viewport, 0), 0.5)
        let fadesLeading = offset < -1
        let fadesTrailing = contentEnd > viewport + 1
        return [
            .init(color: fadesLeading ? .clear : .black, location: 0),
            .init(color: .black, location: fadesLeading ? edge : 0),
            .init(color: .black, location: fadesTrailing ? 1 - edge : 1),
            .init(color: fadesTrailing ? .clear : .black, location: 1),
        ]
    }
}

enum TimeFormat {
    static func clock(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let s = Int(seconds.rounded(.down))
        return s >= 3600
            ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
            : String(format: "%d:%02d", s / 60, s % 60)
    }
}
