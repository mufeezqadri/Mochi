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

    /// Called while the pill is dragged (`true` on release). Nil: not draggable.
    var onDrag: ((_ ended: Bool) -> Void)?

    private var downPoint: NSPoint?
    private var downInText = false
    private var dragging = false

    /// Like the notch panel in edit mode: become key before routing a
    /// mouse-down, so the first click in the field or on a control lands.
    ///
    /// Dragging is handled here, not with a SwiftUI gesture: the window
    /// follows the pointer, so the pointer never moves *within* the view and
    /// SwiftUI stops reporting the drag after the first step. A press that
    /// moves more than a few points anywhere except in the text field moves
    /// the pill; the controls under it then see the release off-window, so a
    /// drag that starts on a chip doesn't also press it.
    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            if !isKeyWindow { makeKey() }
            downPoint = event.locationInWindow
            dragging = false
            downInText = Self.isText(contentView?.hitTest(event.locationInWindow))
        case .leftMouseDragged:
            if let onDrag, let down = downPoint, !downInText {
                if !dragging, hypot(event.locationInWindow.x - down.x, event.locationInWindow.y - down.y) > 3 {
                    dragging = true
                }
                if dragging {
                    onDrag(false)
                    return
                }
            }
        case .leftMouseUp:
            downPoint = nil
            if dragging {
                dragging = false
                onDrag?(true)
                if let away = NSEvent.mouseEvent(
                    with: .leftMouseUp, location: NSPoint(x: -10_000, y: -10_000),
                    modifierFlags: event.modifierFlags, timestamp: event.timestamp,
                    windowNumber: windowNumber, context: nil, eventNumber: event.eventNumber,
                    clickCount: event.clickCount, pressure: 0
                ) {
                    super.sendEvent(away)
                }
                return
            }
        default:
            break
        }
        super.sendEvent(event)
    }

    /// Whether the hit view is (inside) an editable text view.
    private static func isText(_ view: NSView?) -> Bool {
        var view = view
        while let current = view {
            if current is NSText || current is NSTextField { return true }
            view = current.superview
        }
        return false
    }

    /// Notch never becomes the active app, so route the standard editing
    /// keys (paste a key into AI Settings, copy from the field) directly.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == .command || flags == [.command, .shift],
           let key = event.charactersIgnoringModifiers?.lowercased() {
            let action: Selector? = switch (key, flags.contains(.shift)) {
            case ("v", false): #selector(NSText.paste(_:))
            case ("c", false): #selector(NSText.copy(_:))
            case ("x", false): #selector(NSText.cut(_:))
            case ("a", false): #selector(NSText.selectAll(_:))
            case ("z", false): Selector(("undo:"))
            case ("z", true): Selector(("redo:"))
            default: nil
            }
            if let action, NSApp.sendAction(action, to: nil, from: self) { return true }
        }
        return super.performKeyEquivalent(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }

    /// The pill may sit over the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}
