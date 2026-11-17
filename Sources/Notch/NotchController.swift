import AppKit
import SwiftUI

/// Owns the panel, keeps it pinned to the notch, and expands it on hover.
@MainActor
final class NotchController {
    private let model = NotchViewModel()
    private var panel: NotchPanel?
    private var monitors: [Any] = []

    /// Extra room around the expanded shape so its shadow isn't clipped.
    private let shadowPadding: CGFloat = 40

    func show() {
        let panel = NotchPanel()
        panel.contentView = NSHostingView(rootView: NotchView(model: model))
        self.panel = panel
        reposition()
        panel.orderFrontRegardless()
        startMonitoringMouse()
    }

    func reposition() {
        guard let panel, let screen = NotchGeometry.preferredScreen() else { return }
        model.notchSize = NotchGeometry(screen: screen).notchSize

        let size = CGSize(
            width: model.expandedSize.width + shadowPadding * 2,
            height: model.expandedSize.height + shadowPadding
        )
        let origin = CGPoint(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height)
        panel.setFrame(CGRect(origin: origin, size: size), display: true)
    }

    private func startMonitoringMouse() {
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.updateHover() }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.updateHover() }
            return event
        }) {
            monitors.append(local)
        }
    }

    /// Hit-tests the mouse against the current shape (in screen coordinates).
    private func updateHover() {
        guard let panel, let screen = panel.screen ?? NotchGeometry.preferredScreen() else { return }
        let size = model.currentSize
        let hitRect = CGRect(
            x: screen.frame.midX - size.width / 2,
            y: screen.frame.maxY - size.height,
            width: size.width,
            height: size.height + 1 // include the top edge pixel
        )
        let inside = hitRect.contains(NSEvent.mouseLocation)
        guard inside != model.isExpanded else { return }

        withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) {
            model.isExpanded = inside
        }
        panel.ignoresMouseEvents = !inside
    }
}
