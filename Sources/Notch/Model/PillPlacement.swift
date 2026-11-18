import CoreGraphics
import Foundation

/// Where the pill was left: its top-centre point in global screen
/// coordinates (AppKit, origin bottom-left) and the display it was on.
struct PillPlacement: Codable, Equatable, Sendable {
    var display: String?
    var x: Double
    var y: Double

    var point: CGPoint { CGPoint(x: x, y: y) }

    init(display: String?, point: CGPoint) {
        self.display = display
        x = point.x
        y = point.y
    }
}

/// Saves and restores the pill's position, per display, kept on screen.
enum PillPlacementStore {
    static let key = "notch.pill.placement"

    /// A screen as far as placement cares.
    struct Screen: Equatable {
        var id: String?
        /// The visible frame (below the menu bar, above the Dock).
        var visible: CGRect
    }

    static func load(from defaults: UserDefaults) -> PillPlacement? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(PillPlacement.self, from: data)
    }

    static func save(_ placement: PillPlacement, to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(placement) else { return }
        defaults.set(data, forKey: key)
    }

    static func clear(in defaults: UserDefaults) {
        defaults.removeObject(forKey: key)
    }

    /// The top-centre point for a pill of `size`: the saved point on its
    /// display (or on whichever screen holds it), moved just enough to keep
    /// the whole pill visible. With nothing usable saved, `fallback`.
    static func resolve(saved: PillPlacement?, screens: [Screen], fallback: CGPoint, size: CGSize) -> CGPoint {
        guard let saved, !screens.isEmpty else { return fallback }
        let screen = screens.first { saved.display != nil && $0.id == saved.display }
            ?? screens.first { $0.visible.contains(saved.point) }
        guard let screen else { return fallback }
        return clamp(saved.point, size: size, in: screen.visible)
    }

    /// Keeps a pill of `size` hanging from `top` fully inside `frame`.
    static func clamp(_ top: CGPoint, size: CGSize, in frame: CGRect) -> CGPoint {
        let halfWidth = min(size.width / 2, frame.width / 2)
        let height = min(size.height, frame.height)
        let x = min(max(top.x, frame.minX + halfWidth), frame.maxX - halfWidth)
        let y = min(max(top.y, frame.minY + height), frame.maxY)
        return CGPoint(x: x, y: y)
    }
}
