import AppKit
import SwiftUI

/// The accent the user picks for the notch. `automatic` is the daylight
/// drift; the rest are fixed palettes designed in OKLCH to sit on the warm
/// brown-black panel (lightness 0.74 to 0.86, chroma kept under 0.12, so
/// text and fills pass the same contrast gates the daylight accents do).
enum NotchTheme: String, CaseIterable, Sendable {
    case automatic, mochiPink, matcha, ocean, lavender, sunset, mono

    static let defaultsKey = "notch.theme"
    static let followsArtworkKey = "notch.theme.followsArtwork"

    var displayName: String {
        switch self {
        case .automatic: "Automatic"
        case .mochiPink: "Mochi Pink"
        case .matcha: "Matcha"
        case .ocean: "Ocean"
        case .lavender: "Lavender"
        case .sunset: "Sunset"
        case .mono: "Mono"
        }
    }

    /// The fixed palette; nil for `automatic` (it follows the daylight).
    var fixedAccent: Accent? {
        switch self {
        case .automatic: nil
        case .mochiPink: Accent(OKLCH(l: 0.83, c: 0.095, h: 358), OKLCH(l: 0.79, c: 0.090, h: 20), glow: 0.16)
        case .matcha: Accent(OKLCH(l: 0.83, c: 0.095, h: 135), OKLCH(l: 0.78, c: 0.085, h: 165), glow: 0.15)
        case .ocean: Accent(OKLCH(l: 0.80, c: 0.085, h: 235), OKLCH(l: 0.76, c: 0.085, h: 195), glow: 0.15)
        case .lavender: Accent(OKLCH(l: 0.80, c: 0.090, h: 300), OKLCH(l: 0.76, c: 0.095, h: 340), glow: 0.16)
        case .sunset: Accent(OKLCH(l: 0.80, c: 0.115, h: 50), OKLCH(l: 0.74, c: 0.110, h: 350), glow: 0.17)
        case .mono: Accent(OKLCH(l: 0.86, c: 0.012, h: 70), OKLCH(l: 0.78, c: 0.010, h: 60), glow: 0.10)
        }
    }

    /// The accent to draw: artwork wins while music plays and the user
    /// follows it; otherwise the theme (automatic means daylight).
    static func resolve(theme: NotchTheme, followsArtwork: Bool, artwork: Accent?, daylight: Accent) -> Accent {
        if followsArtwork, let artwork { return artwork }
        return theme.fixedAccent ?? daylight
    }

    static func load(from defaults: UserDefaults) -> NotchTheme {
        defaults.string(forKey: defaultsKey).flatMap(NotchTheme.init(rawValue:)) ?? .automatic
    }

    static func loadFollowsArtwork(from defaults: UserDefaults) -> Bool {
        defaults.object(forKey: followsArtworkKey) as? Bool ?? true
    }

    /// A small round colour swatch for menus.
    @MainActor
    static func swatch(for accent: Accent, side: CGFloat = 12) -> NSImage {
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            let path = NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5))
            NSGradient(starting: accent.fromLCH.nsColor, ending: accent.toLCH.nsColor)?.draw(in: path, angle: -45)
            return true
        }
        image.isTemplate = false
        return image
    }
}

/// The status menu's Theme submenu as plain data (testable without AppKit menus).
struct ThemeMenuModel: Equatable {
    struct Row: Equatable {
        var theme: NotchTheme
        var title: String
        var checked: Bool
    }

    var rows: [Row]
    var matchAlbumArtTitle = "Match Album Art"
    var matchAlbumArt: Bool

    init(current: NotchTheme, followsArtwork: Bool) {
        rows = NotchTheme.allCases.map { Row(theme: $0, title: $0.displayName, checked: $0 == current) }
        matchAlbumArt = followsArtwork
    }
}
