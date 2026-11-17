import SwiftUI

@MainActor
@Observable
final class NotchViewModel {
    var isExpanded = false
    var notchSize = CGSize(width: 180, height: 32)
    let expandedSize = CGSize(width: 520, height: 170)

    /// Corner radii for the shape; top radius is the outward flare into the menu bar.
    var topRadius: CGFloat { isExpanded ? 14 : 6 }
    var bottomRadius: CGFloat { isExpanded ? 28 : 10 }

    /// Frame of the visible shape, including the flare on each side.
    var currentSize: CGSize {
        if isExpanded { return expandedSize }
        return CGSize(width: notchSize.width + topRadius * 2, height: notchSize.height)
    }
}
