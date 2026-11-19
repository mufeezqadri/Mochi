import AppKit
import SwiftUI

/// Shows the Welcome Tour in an ordinary titled window. Mochi is an accessory
/// app with no Dock icon, so it is brought forward first or the window would
/// open behind whatever the user was doing. Closing the window, by any route,
/// counts as finishing the tour.
@MainActor
final class OnboardingWindowController: NSObject, NSWindowDelegate {
    private let makeModel: () -> OnboardingModel
    private var window: NSWindow?
    private var model: OnboardingModel?

    init(makeModel: @escaping () -> OnboardingModel) {
        self.makeModel = makeModel
    }

    var isShowing: Bool { window?.isVisible ?? false }

    /// Opens the tour at its first step, or brings it forward if it is open.
    func show() {
        if let window {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            return
        }
        let model = makeModel()
        self.model = model
        let view = OnboardingView(
            model: model,
            onFinish: { [weak self] in self?.window?.close() },
            onClose: { [weak self] in self?.window?.close() }
        )
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 440),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.title = "Welcome to Mochi"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(Theme.base)
        window.contentView = NSHostingView(rootView: view)
        window.delegate = self
        window.center()
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        model?.finish()
        window?.delegate = nil
        window = nil
        model = nil
    }
}
