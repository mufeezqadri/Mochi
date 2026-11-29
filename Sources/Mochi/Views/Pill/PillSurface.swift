import AppKit
import SwiftUI

/// The pill's measurements, shared by the view and the window controller.
enum PillMetrics {
    static let width: CGFloat = 440
    /// The pill when it holds only the input row: the face, the field and the brain chip.
    static let restingHeight: CGFloat = 56
    static let fieldFontSize: CGFloat = 17
    static let answerFontSize: CGFloat = 15
    static let questionFontSize: CGFloat = 13
    /// Glyphs in the window controls and the action bar…
    static let glyphSize: CGFloat = 12
    /// …in hit areas this big.
    static let hitArea: CGFloat = 26
    /// Mochi's face at the start of the input row.
    static let faceSide: CGFloat = 26
    static let rowSpacing: CGFloat = 10
    /// The old fixed cap, kept for layouts measured without a screen.
    static let answerMaxHeight: CGFloat = 300
    /// On a real Mac the pill can grow until the answer would leave the screen.
    static func answerHeight(for height: CGFloat, screenHeight: CGFloat?) -> CGFloat {
        let ceiling = max(answerMaxHeight, (screenHeight ?? 900) - 220)
        return min(height, ceiling)
    }
    static let leadingPadding: CGFloat = 15
    static let trailingPadding: CGFloat = 15
    /// Centres the input row in the resting capsule.
    static let verticalPadding: CGFloat = (restingHeight - hitArea) / 2
    /// Everything under the input row lines up with the field's text.
    static let textInset: CGFloat = faceSide + rowSpacing
    /// A capsule at rest; the same round top once an answer makes it taller.
    static let maxCornerRadius: CGFloat = restingHeight / 2
    /// Room around the pill inside its window for the shadow (deepest while
    /// dragged) and the state glow. The pill is level, so the sides only
    /// need the shadow's reach.
    static let margin = EdgeInsets(top: 32, leading: 40, bottom: 68, trailing: 40)

    static func cornerRadius(forHeight height: CGFloat) -> CGFloat {
        min(height / 2, maxCornerRadius)
    }

    /// The glass's outline. Circular corners: at full radius that's a true
    /// capsule (a continuous-cornered one squares off its ends, and its
    /// stroke drew a stray line down the edge of the frame).
    static func shape(cornerRadius: CGFloat) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .circular)
    }
}

/// The glass's layers and ink. Over the system material (which blurs what's
/// behind) lie a warm tint and an adaptive dim, then cream text.
///
/// Legibility doesn't depend on the material: the tint and the lightest dim
/// alone keep primary text at 4.5:1 over a pure white backdrop, so a wrong
/// guess about the backdrop (a white page in Dark Mode) still reads.
enum PillGlass {
    /// The notch panel's brown-black.
    static let tint: UInt32 = Theme.Neutral.raised.hex
    static let tintOpacity = 0.55
    /// Increase Contrast firms the tint up.
    static let firmTintOpacity = 0.75
    /// The adaptive dim beneath the content.
    static let dimInk: UInt32 = Theme.Neutral.base.hex
    /// Light over dark backdrops, firm over light ones.
    static let dimRange: ClosedRange<Double> = 0.18...0.38
    /// Cream text (`Theme.text`).
    static let ink: UInt32 = 0xF6EDE0
    /// The answer and the field.
    static let primaryOpacity = 1.0
    /// The question echo, the placeholder, notes.
    static let secondaryOpacity = 0.8
    /// Key hints beside labels that already say what they do.
    static let hintOpacity = 0.62

    static var tintColor: Color { Color(hex: tint) }
    static var dimColor: Color { Color(hex: dimInk) }
    static var inkColor: Color { Color(hex: ink) }

    /// How much to dim for a backdrop of relative luminance `luminance`
    /// (0 black … 1 white): eases from the light end to the firm end.
    static func dim(forLuminance luminance: Double) -> Double {
        let t = min(max(luminance, 0), 1)
        let eased = t * t * (3 - 2 * t)
        return dimRange.lowerBound + (dimRange.upperBound - dimRange.lowerBound) * eased
    }

    /// What's probably behind the pill, judged from the system appearance.
    /// Reading the real pixels needs Screen Recording (and shows the capture
    /// indicator), so the pill never does: apps' windows mostly follow
    /// Light or Dark Mode, and the tint keeps text legible when they don't.
    static func estimatedLuminance(dark: Bool) -> Double {
        dark ? 0.15 : 0.85
    }

    /// The estimate for the current system appearance.
    @MainActor static var currentLuminance: Double {
        let match = NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
        return estimatedLuminance(dark: match == .darkAqua)
    }
}

/// The pill picked up: a touch bigger with a deeper shadow, settling back on release.
struct PillLift: Equatable {
    var scale: CGFloat
    var shadowOpacity: Double
    var shadowRadius: CGFloat
    var shadowY: CGFloat

    static func look(lifted: Bool, reduceMotion: Bool) -> PillLift {
        let shadow = lifted
            ? PillLift(scale: 1.02, shadowOpacity: 0.42, shadowRadius: 24, shadowY: 16)
            : PillLift(scale: 1, shadowOpacity: 0.30, shadowRadius: 18, shadowY: 10)
        return reduceMotion ? PillLift(scale: 1, shadowOpacity: shadow.shadowOpacity,
                                       shadowRadius: shadow.shadowRadius, shadowY: shadow.shadowY) : shadow
    }
}

/// Which backdrop material sits under the tint.
enum PillMaterial {
    /// The system's: Liquid Glass on macOS 26 and later, else a HUD blur.
    case system
    /// None (offscreen renders, which can't draw a live blur).
    case none
}

extension EnvironmentValues {
    @Entry var pillMaterial: PillMaterial = .system
}

/// Line widths and shadow, so the glass reads the same at ball size.
struct GlassStyle {
    var rim: CGFloat
    var shadowScale: CGFloat

    static let pill = GlassStyle(rim: 1, shadowScale: 1)
    static let ball = GlassStyle(rim: 0.75, shadowScale: 0.45)
}

/// The pill's material on any rounded shape: the pill itself and the
/// minimized ball. A system blur, the warm tint, the adaptive dim, a thin rim
/// of light, and a shadow cast only outside the shape (glass doesn't darken
/// itself).
struct GlassSurface: View {
    var cornerRadius: CGFloat
    var dim: Double = PillGlass.dimRange.lowerBound
    var lift: PillLift = .look(lifted: false, reduceMotion: false)
    var style: GlassStyle = .pill

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.pillMaterial) private var material

    var body: some View {
        let shape = PillMetrics.shape(cornerRadius: cornerRadius)
        let firm = contrast == .increased
        ZStack {
            OutsideShadow(cornerRadius: cornerRadius, lift: lift, scale: style.shadowScale)
            if reduceTransparency {
                shape.fill(PillGlass.tintColor)
            } else {
                if material == .system { SystemGlass(cornerRadius: cornerRadius) }
                shape.fill(PillGlass.tintColor.opacity(firm ? PillGlass.firmTintOpacity : PillGlass.tintOpacity))
                shape.fill(PillGlass.dimColor.opacity(dim))
            }
            // A breath of light across the top of the curve.
            shape.fill(
                LinearGradient(colors: [.white.opacity(0.07), .white.opacity(0)], startPoint: .top, endPoint: .center)
            )
            // Rim light: brighter at the top, almost gone at the bottom.
            shape.strokeBorder(
                LinearGradient(colors: [.white.opacity(firm ? 0.5 : 0.3), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom),
                lineWidth: style.rim
            )
            // A hairline that separates the glass from white pages.
            shape.stroke(.black.opacity(firm ? 0.45 : 0.22), lineWidth: 0.5)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The shadow under the glass, with the glass's own area cut out of it.
private struct OutsideShadow: View {
    var cornerRadius: CGFloat
    var lift: PillLift
    var scale: CGFloat

    var body: some View {
        PillMetrics.shape(cornerRadius: cornerRadius)
            .fill(Theme.shadowInk)
            .shadow(color: Theme.shadowInk.opacity(lift.shadowOpacity), radius: lift.shadowRadius * scale, y: lift.shadowY * scale)
            .mask { OutsideOf(cornerRadius: cornerRadius).fill(style: FillStyle(eoFill: true)) }
    }
}

/// Everything around a rounded rectangle (out to `reach`), but not inside
/// it: a mask for light that should only fall outside the glass. (A
/// destination-out cut-out isn't reliably confined to its group, and could
/// punch through whatever is behind.)
struct OutsideOf: Shape {
    var cornerRadius: CGFloat
    var reach: CGFloat = 120

    func path(in rect: CGRect) -> Path {
        var path = Path(rect.insetBy(dx: -reach, dy: -reach))
        path.addPath(PillMetrics.shape(cornerRadius: cornerRadius).path(in: rect))
        return path
    }
}

/// The system material behind the tint: Liquid Glass on macOS 26 and later,
/// a behind-window HUD blur before that. Always dark, always active (the
/// pill floats over other apps, so it's never in a key window of ours).
private struct SystemGlass: NSViewRepresentable {
    var cornerRadius: CGFloat

    func makeNSView(context: Context) -> NSView {
        if #available(macOS 26, *) {
            let glass = NSGlassEffectView()
            glass.style = .regular
            glass.appearance = NSAppearance(named: .darkAqua)
            glass.cornerRadius = cornerRadius
            return glass
        }
        let blur = NSVisualEffectView()
        blur.material = .hudWindow
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.appearance = NSAppearance(named: .darkAqua)
        blur.maskImage = Self.mask(cornerRadius: cornerRadius)
        return blur
    }

    func updateNSView(_ view: NSView, context: Context) {
        if #available(macOS 26, *), let glass = view as? NSGlassEffectView {
            if glass.cornerRadius != cornerRadius { glass.cornerRadius = cornerRadius }
        } else if let blur = view as? NSVisualEffectView, blur.maskImage?.capInsets.top != Self.cap(cornerRadius) {
            blur.maskImage = Self.mask(cornerRadius: cornerRadius)
        }
    }

    /// The corners fit inside a radius of each edge.
    private static func cap(_ radius: CGFloat) -> CGFloat { radius.rounded(.up) + 1 }

    /// A stretchable rounded-rectangle mask with the same corners as the tint.
    private static func mask(cornerRadius: CGFloat) -> NSImage {
        let cap = cap(cornerRadius)
        let side = cap * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            let path = PillMetrics.shape(cornerRadius: cornerRadius).path(in: rect).cgPath
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.addPath(path)
            context.setFillColor(NSColor.black.cgColor)
            context.fillPath()
            return true
        }
        image.capInsets = NSEdgeInsets(top: cap, left: cap, bottom: cap, right: cap)
        image.resizingMode = .stretch
        return image
    }
}

/// Cream text with one faint edge shadow (the glass does the rest).
struct PillText: ViewModifier {
    var opacity: Double = PillGlass.primaryOpacity

    func body(content: Content) -> some View {
        content
            .foregroundStyle(PillGlass.inkColor.opacity(opacity))
            .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
    }
}

extension View {
    func pillText(_ opacity: Double = PillGlass.primaryOpacity) -> some View { modifier(PillText(opacity: opacity)) }
}
