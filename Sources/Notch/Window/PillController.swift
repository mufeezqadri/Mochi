import AppKit
import SwiftUI

/// Owns the AI pill's window: brings it out of the notch, lets it be dragged
/// anywhere, remembers where it was left, grows it with the answer, and
/// drifts it back into the notch on close. Also shows AI Settings.
///
/// The window is created on first use and only ever appears when summoned
/// (the shortcut, the Ask AI widget or the status menu).
@MainActor
final class PillController {
    let model: PillModel
    let chrome = PillChrome()

    /// Applies a new shortcut (re-registers the hot key); returns a problem or nil.
    var applyShortcut: (Shortcut) -> String? = { _ in nil }
    /// Pauses the global shortcut while a new one is being recorded.
    var pauseShortcut: (Bool) -> Void = { _ in }
    /// Shown in AI Settings when the shortcut couldn't be registered.
    var shortcutProblem: String?
    /// Debug screenshots place the pill without saving it.
    var persistsPlacement = true
    var placementOverride: CGPoint?

    private(set) var isPresented = false
    private var isDismissing = false
    private var panel: PillPanel?
    private var settingsPanel: PillPanel?
    private let mover = SpringMover()
    private let defaults: UserDefaults
    /// Where the pill's top-centre should be (screen coordinates).
    private var anchor: CGPoint = .zero
    /// The window height in use; grows at once, shrinks after the spring.
    private var windowHeight: CGFloat = 0
    private var pendingShrink: Task<Void, Never>?
    private var dragStart: (mouse: CGPoint, anchor: CGPoint)?

    init(model: PillModel, defaults: UserDefaults = .standard) {
        self.model = model
        self.defaults = defaults
    }

    // MARK: Summon

    /// The shortcut was tapped (or the widget clicked): type a question.
    /// Tapping again while the empty pill has the keyboard puts it away.
    func tap() {
        guard isPresented, !isDismissing else {
            present(focus: true)
            return
        }
        if panel?.isKeyWindow == true, model.draft.isEmpty, !model.isBusy, model.phase != .listening {
            dismiss()
        } else {
            focusField()
        }
    }

    /// The shortcut is held: listen, without taking the keyboard.
    func holdBegan() {
        if !isPresented || isDismissing { present(focus: false) }
        model.holdBegan()
    }

    func holdEnded() {
        model.holdEnded()
    }

    func present(focus: Bool) {
        pendingShrink?.cancel()
        let panel = ensurePanel()
        if isPresented, !isDismissing {
            if focus { focusField() }
            return
        }
        let wasDismissing = isDismissing
        isDismissing = false
        isPresented = true
        model.open()
        let start = wasDismissing ? anchor : notchPoint()
        let target = targetAnchor()
        anchor = start
        windowHeight = max(windowHeight, neededHeight)
        layout(clamped: false)
        panel.orderFrontRegardless()
        if focus { focusField() }
        // Let the hidden state render once, then swell out.
        Task { @MainActor in self.chrome.shown = true }
        mover.move(from: start, to: target, response: SpringCurve.flow.response, damping: SpringCurve.flow.damping,
                   apply: { [weak self] point in
                       self?.anchor = point
                       self?.layout(clamped: false)
                   },
                   completion: { [weak self] in self?.layout(clamped: true) })
    }

    /// Drifts back into the notch and forgets the conversation.
    func dismiss() {
        guard isPresented, !isDismissing, let panel else { return }
        isDismissing = true
        closeSettings()
        chrome.shown = false
        model.listener?.cancel()
        let from = displayedAnchor()
        mover.move(from: from, to: notchPoint(), response: SpringCurve.settle.response, damping: SpringCurve.settle.damping,
                   apply: { [weak self] point in
                       self?.anchor = point
                       self?.layout(clamped: false)
                   },
                   completion: { [weak self, weak panel] in
                       guard let self, self.isDismissing else { return }
                       panel?.orderOut(nil)
                       self.isDismissing = false
                       self.isPresented = false
                       self.model.close()
                   })
    }

    private func focusField() {
        panel?.makeKey()
        chrome.focusRequests += 1
    }

    // MARK: Window

    private func ensurePanel() -> PillPanel {
        if let panel { return panel }
        let panel = PillPanel()
        panel.onCancel = { [weak self] in self?.dismiss() }
        panel.onDrag = { [weak self] ended in self?.drag(ended: ended) }
        let actions = PillActions(
            close: { [weak self] in self?.dismiss() },
            openSettings: { [weak self] in self?.openSettings() }
        )
        let root = PillView(model: model, chrome: chrome, actions: actions)
            .padding(PillMetrics.margin)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        panel.contentView = NotchHostingView(rootView: root)
        self.panel = panel
        observeSize()
        return panel
    }

    private var windowWidth: CGFloat {
        PillMetrics.width + PillMetrics.margin.leading + PillMetrics.margin.trailing
    }

    private var neededHeight: CGFloat {
        chrome.size.height + PillMetrics.margin.top + PillMetrics.margin.bottom
    }

    /// Re-runs whenever the view reports a new pill size.
    private func observeSize() {
        withObservationTracking {
            _ = chrome.size
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.sizeChanged()
                self?.observeSize()
            }
        }
    }

    private func sizeChanged() {
        guard isPresented else { return }
        let needed = neededHeight
        if needed > windowHeight {
            pendingShrink?.cancel()
            windowHeight = needed
            layout(clamped: !mover.isMoving && dragStart == nil)
        } else if needed < windowHeight {
            // Shrink once the pill's own spring has settled.
            pendingShrink?.cancel()
            pendingShrink = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(500))
                guard let self, !Task.isCancelled else { return }
                self.windowHeight = self.neededHeight
                self.layout(clamped: !self.mover.isMoving && self.dragStart == nil)
            }
        } else if !mover.isMoving, dragStart == nil {
            layout(clamped: true)
        }
    }

    /// Places the window so the pill's top-centre sits at the anchor. When
    /// `clamped`, a tall answer near the bottom of the screen nudges the pill
    /// up so it stays visible (the remembered spot doesn't change).
    private func layout(clamped: Bool) {
        guard let panel else { return }
        let top = clamped ? displayedAnchor() : anchor
        let frame = CGRect(
            x: (top.x - windowWidth / 2).rounded(),
            y: (top.y + PillMetrics.margin.top - windowHeight).rounded(),
            width: windowWidth,
            height: windowHeight
        )
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        #if DEBUG
        if Self.traces {
            let line = String(format: "pill frame t=%.3f top=(%.0f, %.0f) size=%.0fx%.0f shown=%@\n",
                              Date().timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 100),
                              top.x, top.y, frame.width, frame.height, chrome.shown ? "yes" : "no")
            FileHandle.standardError.write(Data(line.utf8))
        }
        #endif
    }

    #if DEBUG
    /// `NOTCH_PILL_TRACE=1` logs every window move (checks the springs).
    private static let traces = ProcessInfo.processInfo.environment["NOTCH_PILL_TRACE"] == "1"
    #endif

    private func displayedAnchor() -> CGPoint {
        guard let screen = screen(containing: anchor) else { return anchor }
        let size = CGSize(width: PillMetrics.width, height: chrome.size.height + 8)
        return PillPlacementStore.clamp(anchor, size: size, in: screen.visibleFrame)
    }

    /// Displays changed: keep the pill on a screen that still exists.
    func screensChanged() {
        guard isPresented, !isDismissing, !mover.isMoving else { return }
        anchor = displayedAnchor()
        layout(clamped: true)
    }

    // MARK: Where

    /// Just under the notch (or the floating island) on its screen.
    private func notchPoint() -> CGPoint {
        guard let screen = NotchGeometry.preferredScreen() ?? NSScreen.main else { return .zero }
        let geometry = NotchGeometry(screen: screen)
        let bottom = screen.frame.maxY - geometry.topInset - geometry.notchSize.height
        return CGPoint(x: screen.frame.midX, y: bottom + 6)
    }

    /// The remembered spot, kept on screen; else a little below the notch.
    private func targetAnchor() -> CGPoint {
        if let placementOverride { return placementOverride }
        let notch = notchPoint()
        let fallback = CGPoint(x: notch.x, y: notch.y - 22)
        let screens = NSScreen.screens.map { PillPlacementStore.Screen(id: $0.displayUUID, visible: $0.visibleFrame) }
        let size = CGSize(width: PillMetrics.width, height: PillMetrics.restingHeight)
        return PillPlacementStore.resolve(saved: PillPlacementStore.load(from: defaults), screens: screens,
                                          fallback: fallback, size: size)
    }

    private func screen(containing point: CGPoint) -> NSScreen? {
        NSScreen.screens.first { $0.frame.insetBy(dx: -1, dy: -1).contains(point) }
            ?? NotchGeometry.preferredScreen()
    }

    // MARK: Drag

    private func drag(ended: Bool) {
        guard isPresented, !isDismissing else { return }
        mover.cancel()
        let mouse = NSEvent.mouseLocation
        if dragStart == nil { dragStart = (mouse, displayedAnchor()) }
        guard let start = dragStart else { return }
        anchor = CGPoint(x: start.anchor.x + mouse.x - start.mouse.x, y: start.anchor.y + mouse.y - start.mouse.y)
        layout(clamped: false)
        guard ended else { return }
        dragStart = nil
        // Settle fully on screen, and remember it there.
        anchor = displayedAnchor()
        layout(clamped: false)
        guard persistsPlacement, placementOverride == nil else { return }
        PillPlacementStore.save(PillPlacement(display: screen(containing: anchor)?.displayUUID, point: anchor), to: defaults)
    }

    // MARK: AI Settings

    func openSettings() {
        closeSettings()
        let panel = PillPanel()
        panel.onCancel = { [weak self] in self?.closeSettings() }
        let actions = AISettingsActions(
            keyChanged: { [weak self] in self?.model.settingsChanged() },
            preferenceChanged: { [weak self] choice in self?.model.choose(choice) },
            applyShortcut: { [weak self] in self?.applyShortcut($0) },
            recording: { [weak self] in self?.pauseShortcut($0) },
            done: { [weak self] in self?.closeSettings() }
        )
        model.refreshAppleStatus()
        let view = AISettingsView(settings: model.settings, appleStatus: model.apple,
                                  shortcutProblem: shortcutProblem, actions: actions)
            .padding(EdgeInsets(top: 4, leading: 24, bottom: 34, trailing: 24))
        // Measure with a sizing host (NotchHostingView never reports a size).
        let size = NSHostingView(rootView: view).fittingSize
        panel.contentView = NotchHostingView(rootView: view)
        // Under the pill when it's out, else under the notch.
        let top: CGPoint = isPresented && !isDismissing
            ? CGPoint(x: displayedAnchor().x, y: displayedAnchor().y - chrome.size.height - 6)
            : CGPoint(x: notchPoint().x, y: notchPoint().y - 16)
        var frame = CGRect(x: top.x - size.width / 2, y: top.y - size.height, width: size.width, height: size.height)
        if let visible = screen(containing: top)?.visibleFrame {
            frame.origin.x = min(max(frame.minX, visible.minX), visible.maxX - frame.width)
            frame.origin.y = max(frame.minY, visible.minY)
        }
        panel.setFrame(frame.integral, display: true)
        panel.orderFrontRegardless()
        panel.makeKey()
        settingsPanel = panel
    }

    func closeSettings() {
        settingsPanel?.orderOut(nil)
        settingsPanel = nil
    }
}
