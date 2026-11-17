import AppKit
import SwiftUI

/// The Customize Notch window. One instance is kept and reused. Its content
/// is mounted only while the window is open, so the preview's live widgets
/// never tick behind a closed window.
@MainActor
final class CustomizeWindowController: NSWindowController, NSWindowDelegate {
    static let size = NSSize(width: 860, height: 520)

    private let model: NotchViewModel

    init(model: NotchViewModel) {
        self.model = model
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.size),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: true
        )
        window.title = "Customize Notch"
        window.appearance = NSAppearance(named: .darkAqua)
        window.isReleasedWhenClosed = false
        // With several desktops, reopening from the menu bar must bring the
        // window to the desktop the user is on, not leave it on the one it
        // was first shown on.
        window.collectionBehavior.insert(.moveToActiveSpace)
        super.init(window: window)
        window.delegate = self
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The app is `LSUIElement` (no Dock icon), so it must activate itself
    /// for the window to take focus.
    func show() {
        guard let window else { return }
        if window.contentViewController == nil {
            let editor = CustomizeModel(store: model.layout)
            window.contentViewController = NSHostingController(rootView: CustomizeView(model: editor, notch: model))
            window.setContentSize(Self.size)
        }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        window?.contentViewController = nil
    }
}
