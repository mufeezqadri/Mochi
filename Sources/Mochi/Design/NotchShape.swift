import SwiftUI

/// Notch silhouette: concave "ears" at the top corners so the panel looks
/// grown out of the menu bar, and soft rounded corners at the bottom.
///
/// With `island: true` (screens without a hardware notch) it becomes a free
/// floating droplet instead: no ears, every corner rounded by `bottomRadius`
/// with continuous curvature, so a short collapsed island reads as a capsule.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat
    var island: Bool = false
    /// 0 collapsed, 1 open. Animated by the same spring as the size, so the
    /// silhouette knows how far through the swell it is (and overshoots with it).
    var phase: CGFloat = 0
    /// How far (pt) the bottom edge bows mid-swell, like the skin of a drop:
    /// the centre leads, the corners catch up, and it lies flat at rest. A
    /// spring overshoot past 1 turns into a tiny reverse wobble. 0 disables.
    var surge: CGFloat = 0

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat> {
        get { AnimatablePair(AnimatablePair(topRadius, bottomRadius), phase) }
        set {
            topRadius = newValue.first.first
            bottomRadius = newValue.first.second
            phase = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        if island {
            let r = min(bottomRadius, rect.height / 2, rect.width / 2)
            return Path(roundedRect: rect, cornerRadius: r, style: .continuous)
        }
        let t = topRadius
        // Surface tension: positive while swelling/ebbing, slightly negative
        // on overshoot. Everything stays inside `rect`.
        let wave = surge * sin(.pi * min(max(phase, -0.25), 1.25))
        let limit = max(0, (rect.height - t) * 0.3)
        let down = min(max(wave, 0), limit)       // corners lag behind the centre
        let up = min(max(-wave, 0), limit)        // centre recoils on overshoot
        let edgeY = rect.maxY - down
        let centerY = rect.maxY - up
        // The drop is rounder while it moves.
        let b = max(0, min(bottomRadius + down * 1.2, (rect.height - down - t) / 1.2, (rect.width - 2 * t) / 2))
        // Cubic control factor approximating continuous (squircle-ish) curvature.
        let k: CGFloat = 0.62
        var p = Path()

        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        // Left ear (concave)
        p.addCurve(
            to: CGPoint(x: rect.minX + t, y: rect.minY + t),
            control1: CGPoint(x: rect.minX + t * k, y: rect.minY),
            control2: CGPoint(x: rect.minX + t, y: rect.minY + t * (1 - k))
        )
        p.addLine(to: CGPoint(x: rect.minX + t, y: edgeY - b))
        // Bottom-left
        p.addCurve(
            to: CGPoint(x: rect.minX + t + b, y: edgeY),
            control1: CGPoint(x: rect.minX + t, y: edgeY - b * (1 - k)),
            control2: CGPoint(x: rect.minX + t + b * (1 - k), y: edgeY)
        )
        // Bottom edge: flat at rest; mid-swell it eases down to the centre and
        // back, tangent-continuous with both corners.
        let x0 = rect.minX + t + b, x1 = rect.maxX - t - b
        if abs(edgeY - centerY) > 0.01, x1 - x0 > 1 {
            let mid = (x0 + x1) / 2, reach = (x1 - x0) / 4
            p.addCurve(
                to: CGPoint(x: mid, y: centerY),
                control1: CGPoint(x: x0 + reach, y: edgeY),
                control2: CGPoint(x: mid - reach, y: centerY)
            )
            p.addCurve(
                to: CGPoint(x: x1, y: edgeY),
                control1: CGPoint(x: mid + reach, y: centerY),
                control2: CGPoint(x: x1 - reach, y: edgeY)
            )
        } else {
            p.addLine(to: CGPoint(x: x1, y: edgeY))
        }
        // Bottom-right
        p.addCurve(
            to: CGPoint(x: rect.maxX - t, y: edgeY - b),
            control1: CGPoint(x: rect.maxX - t - b * (1 - k), y: edgeY),
            control2: CGPoint(x: rect.maxX - t, y: edgeY - b * (1 - k))
        )
        p.addLine(to: CGPoint(x: rect.maxX - t, y: rect.minY + t))
        // Right ear (concave)
        p.addCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control1: CGPoint(x: rect.maxX - t, y: rect.minY + t * (1 - k)),
            control2: CGPoint(x: rect.maxX - t * k, y: rect.minY)
        )
        p.closeSubpath()
        return p
    }
}
