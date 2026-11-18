import AppKit

/// The AI pill's window: borderless, transparent, floating on every Space
/// (and over fullscreen apps), and non-activating: it can take the keyboard
/// for typing while the app you were in stays the active app.
final class PillPanel: NSPanel {
    /// Esc (and ⌘.) while the pill has the keyboard.
    var onCancel: (() -> Void)?

    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        // Above ordinary and floating windows, just under the notch island,
        // so the pill swells out from behind the notch.
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Like the notch panel in edit mode: become key before routing a
    /// mouse-down, so the first click in the field or on a control lands.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, !isKeyWindow { makeKey() }
        super.sendEvent(event)
    }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }

    /// The pill may sit over the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}
