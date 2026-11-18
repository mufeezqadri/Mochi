import SwiftUI

/// The pill's measurements, shared by the view and the window controller.
enum PillMetrics {
    static let width: CGFloat = 368
    /// Tallest the answer gets before it scrolls.
    static let answerMaxHeight: CGFloat = 300
    static let horizontalPadding: CGFloat = 26
    static let verticalPadding: CGFloat = 16
    /// Capsule while short; a soft slab once the answer makes it tall.
    static let maxCornerRadius: CGFloat = 34
    /// The slight tilt that makes it feel like an object.
    static let tilt = Angle.degrees(-2)
    /// Room around the pill inside its window for the tilt and the shadow.
    static let margin = EdgeInsets(top: 22, leading: 34, bottom: 54, trailing: 34)
    /// The pill when it holds only the text field.
    static let restingHeight: CGFloat = 76

    /// The smoky tint: about 40% of a near-black ink, so white text reads on
    /// white pages while the desktop still shows through. No blur.
    static let smoke = Color(red: 18 / 255, green: 16 / 255, blue: 28 / 255).opacity(0.47)

    static func cornerRadius(forHeight height: CGFloat) -> CGFloat {
        min(height / 2, maxCornerRadius)
    }
}

/// The puffy pill: smoky glass inside, a pearly rim like the app icon, a
/// glossy highlight along the top and a soft lilac glow pooled at the bottom.
/// Everything is plain gradients and strokes (no backdrop blur).
struct PillSurface: View {
    var height: CGFloat
    /// 0…1: how strongly the rim glows (listening, focused).
    var glow: Double = 0

    var body: some View {
        GlassSurface(
            shape: RoundedRectangle(cornerRadius: PillMetrics.cornerRadius(forHeight: height), style: .continuous),
            width: PillMetrics.width, glow: glow, style: .pill
        )
    }
}

/// Line widths and shadow, so the glass reads the same at ball size.
struct GlassStyle {
    var bevel: CGFloat
    var bevelBlur: CGFloat
    var rim: CGFloat
    var shadowRadius: CGFloat
    var shadowY: CGFloat

    static let pill = GlassStyle(bevel: 5, bevelBlur: 3, rim: 2, shadowRadius: 24, shadowY: 13)
    static let ball = GlassStyle(bevel: 3, bevelBlur: 1.6, rim: 1.5, shadowRadius: 9, shadowY: 5)
}

/// The pill's material on any shape: the pill itself, and the minimized ball.
struct GlassSurface<S: InsettableShape>: View {
    var shape: S
    /// The shape's width (sizes the light catching the curve).
    var width: CGFloat
    var glow: Double = 0
    var style: GlassStyle = .pill

    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let firm = contrast == .increased
        ZStack {
            // Smoky glass.
            shape.fill(firm ? PillMetrics.smoke.opacity(1.6) : PillMetrics.smoke)
            // Light catching the upper-left of the curve.
            shape.fill(
                RadialGradient(
                    colors: [.white.opacity(0.20), .white.opacity(0.03), .clear],
                    center: UnitPoint(x: 0.3, y: 0), startRadius: 0, endRadius: width * 0.7
                )
            )
            // The "inflated" lower glow, pearly lilac (inset shadow in the mockup).
            shape.fill(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.55),
                        .init(color: Color(red: 199 / 255, green: 143 / 255, blue: 208 / 255).opacity(0.24), location: 1),
                    ],
                    startPoint: .top, endPoint: .bottom
                )
            )
            // Inner top bevel: a thick, soft band of light just inside the rim.
            shape.strokeBorder(
                LinearGradient(colors: [.white.opacity(0.42), .white.opacity(0)], startPoint: .top, endPoint: .center),
                lineWidth: style.bevel
            )
            .blur(radius: style.bevelBlur)
            .clipShape(shape)
            // (No separate glossy streak: it read as a white smudge over the
            // brain label. The radial light and bevel carry the shine.)
            GrainOverlay(opacity: 0.02).clipShape(shape)
        }
        .overlay {
            // Pearly rim: sea glass → pearl aqua → moonstone → a breath of rose.
            shape.strokeBorder(
                AngularGradient(
                    colors: [
                        Color(red: 200 / 255, green: 235 / 255, blue: 230 / 255),
                        Color(red: 214 / 255, green: 226 / 255, blue: 246 / 255),
                        Color(red: 232 / 255, green: 214 / 255, blue: 236 / 255),
                        Color(red: 246 / 255, green: 222 / 255, blue: 214 / 255),
                        Color(red: 200 / 255, green: 235 / 255, blue: 230 / 255),
                    ],
                    center: .center, angle: .degrees(-40)
                ),
                lineWidth: style.rim
            )
            .opacity(firm ? 0.9 : 0.5 + 0.3 * glow)
        }
        .compositingGroup()
        .shadow(color: .black.opacity(0.30), radius: style.shadowRadius, y: style.shadowY)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// White text with a soft dark halo, so it holds up over any background.
struct PillText: ViewModifier {
    var strength: Double = 1

    func body(content: Content) -> some View {
        // A tight edge for crispness over busy text, then a soft halo.
        content
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.55 * strength), radius: 1, y: 0.5)
            .shadow(color: .black.opacity(0.35 * strength), radius: 6, y: 1)
    }
}

extension View {
    func pillText(_ strength: Double = 1) -> some View { modifier(PillText(strength: strength)) }
}
