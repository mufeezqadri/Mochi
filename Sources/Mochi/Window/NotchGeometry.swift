import AppKit

/// Measures where the island lives on a screen.
///
/// On a display with a hardware notch the island *is* the notch: it hangs from
/// the very top edge and matches the cutout. On a display without one we don't
/// fake a notch; the island floats as a small pill a few points below the top
/// edge (`isFloatingIsland`), like a drop of water resting under the menu bar.
struct NotchGeometry {
    let screen: NSScreen

    /// Gap between the screen's top edge and a floating island.
    static let floatingInset: CGFloat = 3

    /// The screen the user picked in the Display menu, or (Automatic) the
    /// built-in display with a notch, falling back to the main screen.
    @MainActor
    static func preferredScreen() -> NSScreen? {
        DisplayPreference.resolvedScreen()
    }

    var hasNotch: Bool { screen.safeAreaInsets.top > 0 }

    /// How large the island draws on this screen. The UI is designed at a
    /// 1920pt-wide reference; smaller screens (a 13" MacBook at 1440pt) get a
    /// smaller panel, large external displays a slightly bigger one.
    var scale: CGFloat { Self.scale(forScreenWidth: screen.frame.width) }

    static let referenceWidth: CGFloat = 1920
    static let scaleRange: ClosedRange<CGFloat> = 0.85...1.15

    static func scale(forScreenWidth width: CGFloat) -> CGFloat {
        guard width > 0 else { return 1 }
        return min(max(width / referenceWidth, scaleRange.lowerBound), scaleRange.upperBound)
    }

    /// Whether the island floats below the top edge. It doesn't any more:
    /// on a Mac without a notch Mochi draws a small notch hanging from the
    /// top edge, with no gap (the owner's choice), shaped like a real one.
    var isFloatingIsland: Bool { false }

    /// Distance from the screen's top edge to the top of the island.
    var topInset: CGFloat { isFloatingIsland ? Self.floatingInset : 0 }

    var menuBarHeight: CGFloat {
        Self.menuBarHeight(frame: screen.frame, visibleFrame: screen.visibleFrame)
    }

    /// The screen has a camera housing (so nothing can be drawn in the middle).
    var hasHardwareNotch: Bool {
        screen.safeAreaInsets.top > 0 && screen.auxiliaryTopLeftArea != nil && screen.auxiliaryTopRightArea != nil
    }

    /// Size of the resting island: the hardware notch, or a slim floating pill.
    var notchSize: CGSize {
        Self.notchSize(
            screenWidth: screen.frame.width,
            safeAreaTop: screen.safeAreaInsets.top,
            auxiliaryLeft: screen.auxiliaryTopLeftArea,
            auxiliaryRight: screen.auxiliaryTopRightArea,
            menuBarHeight: menuBarHeight
        )
    }

    // MARK: Pure measurements (testable without an NSScreen)

    static func menuBarHeight(frame: CGRect, visibleFrame: CGRect) -> CGFloat {
        max(frame.maxY - visibleFrame.maxY, 24)
    }

    static func notchSize(
        screenWidth: CGFloat, safeAreaTop: CGFloat,
        auxiliaryLeft: CGRect?, auxiliaryRight: CGRect?, menuBarHeight: CGFloat
    ) -> CGSize {
        if safeAreaTop > 0, let left = auxiliaryLeft, let right = auxiliaryRight {
            return CGSize(width: screenWidth - left.width - right.width, height: safeAreaTop)
        }
        // No hardware notch: a small drawn notch, well inside the menu bar.
        return CGSize(width: 150, height: min(16, menuBarHeight))
    }
}
