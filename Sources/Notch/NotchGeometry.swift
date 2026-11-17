import AppKit

/// Measures the physical notch on a screen, falling back to a menu-bar-sized
/// pill on displays without one.
struct NotchGeometry {
    let screen: NSScreen

    /// Prefer the built-in display with a notch; otherwise the main screen.
    @MainActor
    static func preferredScreen() -> NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main
    }

    var hasNotch: Bool { screen.safeAreaInsets.top > 0 }

    var notchSize: CGSize {
        if hasNotch,
           let left = screen.auxiliaryTopLeftArea,
           let right = screen.auxiliaryTopRightArea {
            return CGSize(
                width: screen.frame.width - left.width - right.width,
                height: screen.safeAreaInsets.top
            )
        }
        let menuBarHeight = max(screen.frame.maxY - screen.visibleFrame.maxY, 24)
        return CGSize(width: 180, height: menuBarHeight)
    }
}
