import AppKit
import SwiftUI

/// Borderless, transparent panel that floats above the menu bar on every Space.
final class NotchPanel: NSPanel {
    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isMovable = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        acceptsMouseMovedEvents = true
    }

    /// True in edit mode, so a page can be renamed and Esc finishes.
    var allowsKey = false

    override var canBecomeKey: Bool { allowsKey }
    override var canBecomeMain: Bool { false }

    /// A click on a panel that isn't key normally only makes it key: AppKit
    /// hands the click on only if the view under the pointer accepts first
    /// mouse, and the views SwiftUI puts inside a `ScrollView` (the widget
    /// gallery, app suggestions) don't. So while the panel may take the
    /// keyboard, become key first: then every first click and drag lands.
    /// A mouse wheel over a sideways strip scrolls it sideways.
    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            if allowsKey, !isKeyWindow { makeKey() }
        case .scrollWheel:
            if let strip = sidewaysScrollView(at: event.locationInWindow),
               let turned = Self.sideways(event) {
                strip.scrollWheel(with: turned)
                return
            }
        default:
            break
        }
        super.sendEvent(event)
    }

    /// The strip under `point` (window coordinates) that scrolls only
    /// sideways, like the widget gallery, or nil. With `overflowing: false`
    /// a sideways strip counts even while everything in it fits (the
    /// clipboard with a few items), so a swipe there still isn't a page swipe.
    func sidewaysScrollView(at point: CGPoint, overflowing: Bool = true) -> NSScrollView? {
        guard let content = contentView else { return nil }
        let local = content.superview?.convert(point, from: nil) ?? point
        var view = content.hitTest(local)
        while let scroll = view?.enclosingScrollView {
            if let document = scroll.documentView {
                let visible = scroll.contentView.bounds.size
                let wide = !overflowing || document.frame.width > visible.width + 1
                if wide, document.frame.height <= visible.height + 1 {
                    return scroll
                }
            }
            view = scroll
        }
        return nil
    }

    /// A mouse wheel only turns up and down, so over a strip that scrolls
    /// sideways its turns become sideways scrolls (down moves on to the
    /// right). Trackpads and sideways wheels already scroll sideways: nil.
    static func sideways(_ event: NSEvent) -> NSEvent? {
        guard event.type == .scrollWheel, !event.hasPreciseScrollingDeltas,
              event.scrollingDeltaX == 0, event.scrollingDeltaY != 0,
              let cg = event.cgEvent?.copy() else { return nil }
        let integers: [(CGEventField, CGEventField)] = [
            (.scrollWheelEventDeltaAxis1, .scrollWheelEventDeltaAxis2),
            (.scrollWheelEventPointDeltaAxis1, .scrollWheelEventPointDeltaAxis2),
        ]
        for (vertical, horizontal) in integers {
            cg.setIntegerValueField(horizontal, value: cg.getIntegerValueField(vertical))
            cg.setIntegerValueField(vertical, value: 0)
        }
        let fixed = cg.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
        cg.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: fixed)
        cg.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: 0)
        return NSEvent(cgEvent: cg)
    }

    // Allow the panel to sit over the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

/// Hosting view that reacts to the first click even though the panel never
/// becomes key, and never resizes the window to fit its content.
final class NotchHostingView<Content: View>: NSHostingView<Content> {
    required init(rootView: Content) {
        super.init(rootView: rootView)
        sizingOptions = []
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
