import AppKit
import Testing
@testable import Mochi

@MainActor
struct FixedSpaceTests {
    /// The private space calls still exist on this macOS. If this fails after
    /// a macOS update, the notch slides with desktop switches again (and
    /// nothing else breaks): look for the calls' new names.
    @Test func spaceCallsAreAvailable() {
        #expect(FixedSpace().isAvailable)
    }

    @Test func addingAWindowTwiceIsHarmless() {
        let space = FixedSpace()
        let window = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 10, height: 10),
                             styleMask: [.borderless], backing: .buffered, defer: false)
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        space.add(window)
        space.add(window)
        space.remove(window)
        space.remove(window)
    }
}
