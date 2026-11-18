import AppKit

/// A damped spring from 0 to 1, with SwiftUI's `response` / `dampingFraction`
/// meaning, so a window can move with the same feel as `Theme.Motion` springs.
enum SpringCurve {
    /// Progress at `t` seconds (overshoots past 1 when underdamped).
    static func progress(at t: Double, response: Double, damping: Double) -> Double {
        guard t > 0 else { return 0 }
        let omega = 2 * Double.pi / max(response, 0.01)
        if damping >= 1 {
            return 1 - exp(-omega * t) * (1 + omega * t)
        }
        let decay = damping * omega
        let wd = omega * (1 - damping * damping).squareRoot()
        return 1 - exp(-decay * t) * (cos(wd * t) + decay / wd * sin(wd * t))
    }

    /// When the spring has settled to within `tolerance` and stays there.
    static func settleTime(response: Double, damping: Double, tolerance: Double = 0.002) -> Double {
        let omega = 2 * Double.pi / max(response, 0.01)
        let decay = min(damping, 1) * omega
        // The envelope e^(-ζωt)·(1 + ζω/ωd) bounds the error; solve for it.
        let gain = damping >= 1 ? 1 + 6.0 : 1 + damping / max((1 - damping * damping).squareRoot(), 0.05)
        return log(gain / tolerance) / decay
    }

    /// `Theme.Motion.flow` (open) and `settle` (close), as numbers.
    static let flow = (response: 0.5, damping: 0.76)
    static let settle = (response: 0.36, damping: 1.0)
}

/// Moves a point along a spring at display rate, only while moving. The
/// pill's window follows it out of the notch and back.
@MainActor
final class SpringMover {
    private var task: Task<Void, Never>?
    private(set) var isMoving = false

    /// Calls `apply` with points from `from` to `to`, then `completion`.
    func move(from: CGPoint, to: CGPoint, response: Double, damping: Double,
              apply: @escaping @MainActor (CGPoint) -> Void, completion: (@MainActor () -> Void)? = nil) {
        cancel()
        if Theme.Motion.reduceMotion {
            apply(to)
            completion?()
            return
        }
        let start = Date()
        let duration = SpringCurve.settleTime(response: response, damping: damping)
        isMoving = true
        apply(from)
        task = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(8))
                guard !Task.isCancelled else { return }
                let t = Date().timeIntervalSince(start)
                if t >= duration { break }
                let p = SpringCurve.progress(at: t, response: response, damping: damping)
                apply(CGPoint(x: from.x + (to.x - from.x) * p, y: from.y + (to.y - from.y) * p))
            }
            guard !Task.isCancelled else { return }
            self?.isMoving = false
            self?.task = nil
            apply(to)
            completion?()
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        isMoving = false
    }
}
