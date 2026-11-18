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

    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let radius = PillMetrics.cornerRadius(forHeight: height)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let firm = contrast == .increased
        ZStack {
            // Smoky glass.
            shape.fill(firm ? PillMetrics.smoke.opacity(1.6) : PillMetrics.smoke)
            // Light catching the upper-left of the curve.
            shape.fill(
                RadialGradient(
                    colors: [.white.opacity(0.20), .white.opacity(0.03), .clear],
                    center: UnitPoint(x: 0.3, y: 0), startRadius: 0, endRadius: PillMetrics.width * 0.7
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
                lineWidth: 5
            )
            .blur(radius: 3)
            .clipShape(shape)
            // The glossy highlight.
            Capsule()
                .fill(.white.opacity(0.42))
                .frame(width: 74, height: 9)
                .blur(radius: 2)
                .offset(x: -(PillMetrics.width / 2) + 34 + 37, y: -(height / 2) + 12)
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
                lineWidth: 2
            )
            .opacity(firm ? 0.9 : 0.5 + 0.3 * glow)
        }
        .compositingGroup()
        .shadow(color: .black.opacity(0.30), radius: 24, y: 13)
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
