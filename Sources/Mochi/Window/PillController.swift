import AppKit
import SwiftUI

/// Owns the AI pill's windows: brings the pill out of the notch, lets it be
/// dragged anywhere, remembers where it was left, grows it with the answer,
/// shrinks it into the little ball and back, and drifts it back into the
/// notch on close. Also shows AI Settings.
///
/// What happens when (shortcut, ball, ×, idle) is decided by `PillFlow`;
/// this class carries it out. The windows are created on first use and only
/// ever appear when summoned (the shortcut, the Ask AI widget or the status
/// menu); the ball only ever comes from an open pill.
@MainActor
final class PillController {
    let flow: PillFlow
    var model: PillModel { flow.model }
    let chrome = PillChrome()
    let ballChrome = BallChrome()

    /// Applies a new shortcut (re-registers the hot key); returns a problem or nil.
    var applyShortcut: (Shortcut) -> String? = { _ in nil }
    /// Pauses the global shortcut while a new one is being recorded.
    var pauseShortcut: (Bool) -> Void = { _ in }
    /// Shown in AI Settings when the shortcut couldn't be registered.
    var shortcutProblem: String?
    /// Debug screenshots place the pill without saving it.
    var persistsPlacement: Bool {
        get { flow.persistsPlacement }
        set { flow.persistsPlacement = newValue }
    }
    var placementOverride: CGPoint?

    /// The pill is out (not in the notch, not the ball).
    var isPresented: Bool { flow.stage == .pill }

    private var isDismissing = false
    private var ballClosing = false
    private var panel: PillPanel?
    private var ballPanel: PillPanel?
    private var settingsPanel: PillPanel?
    private let mover = SpringMover()
    private let ballMover = SpringMover()
    /// Where the pill's top-centre should be (screen coordinates). The ball
    /// hangs from the same point.
    private var anchor: CGPoint = .zero
    /// The window height in use; grows at once, shrinks after the spring.
    private var windowHeight: CGFloat = 0
    private var pendingShrink: Task<Void, Never>?
    /// Orders out whichever window just turned into the other.
    private var pendingHide: Task<Void, Never>?
    private var dragStart: (mouse: CGPoint, anchor: CGPoint)?
    private var pointerMonitors: [Any] = []
    /// Where the notch's theme is read from (the glow's accent).
    private let defaults: UserDefaults

    init(model: PillModel, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        flow = PillFlow(model: model, defaults: defaults)
        flow.perform = { [weak self] effect in self?.carryOut(effect) }
        flow.pillHasKeyboard = { [weak self] in self?.panel?.isKeyWindow == true }
        flow.pointerOverPill = { [weak self] in self?.pointerOverPill() ?? false }
    }

    // MARK: Summon

    /// The shortcut was tapped (or the widget clicked): type a question.
    /// Tapping again while the empty pill has the keyboard puts it away.
    func tap() { flow.shortcutTapped() }

    /// The shortcut is held: listen, without taking the keyboard.
    func holdBegan() { flow.holdBegan() }

    func holdEnded() { flow.holdEnded() }

    /// Opens the pill (from the ball when it's showing).
    func present(focus: Bool) { flow.summon(focus: focus) }

    /// Opens the pill about copied text (nil: none to ask about), running
    /// `action` at once when given a one-shot one.
    func askAbout(_ text: String?, action: ClipboardAIAction? = nil) { flow.askAbout(text, action: action) }

    /// Drifts back into the notch and forgets the conversation.
    func dismiss() { flow.close() }

    /// Shrinks into the ball, keeping the conversation.
    func minimize() { flow.minimize() }

    private func carryOut(_ effect: PillFlow.Effect) {
        switch effect {
        case .open(let focus): flowOut(focus: focus)
        case .expand(let focus): swellFromBall(focus: focus)
        case .minimize: shrinkIntoBall()
        case .close(let fromBall): if fromBall { ballBackIntoNotch() } else { pillBackIntoNotch() }
        case .focusField: focusField()
        }
    }

    /// Out of the notch to the remembered spot.
    private func flowOut(focus: Bool) {
        pendingShrink?.cancel()
        pendingHide?.cancel()
        let panel = ensurePanel()
        // Summoned again on the way back: turn around from where it is.
        let turning = isDismissing || ballClosing
        isDismissing = false
        if ballClosing { hideBallNow() }
        let start = turning ? anchor : notchPoint()
        let target = targetAnchor()
        anchor = start
        refreshLook()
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

    private func pillBackIntoNotch() {
        guard let panel else {
            flow.finishClose()
            return
        }
        isDismissing = true
        pendingHide?.cancel()
        closeSettings()
        chrome.shown = false
        if ballPanel?.isVisible == true { hideBallNow() }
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
                       self.flow.finishClose()
                   })
    }

    private func focusField() {
        panel?.makeKey()
        chrome.focusRequests += 1
    }

    // MARK: Ball

    /// The pill shrinks up into its top-centre while the ball pops out there.
    private func shrinkIntoBall() {
        pendingHide?.cancel()
        mover.cancel()
        endDrag()
        isDismissing = false
        anchor = displayedAnchor()
        chrome.shown = false
        let ball = ensureBall()
        ballMover.cancel()
        ballClosing = false
        layoutBall()
        if !ball.isVisible {
            ballChrome.shown = false
            ball.orderFrontRegardless()
        }
        Task { @MainActor in
            // A beat after the pill starts shrinking.
            try? await Task.sleep(for: .milliseconds(Theme.Motion.reduceMotion ? 0 : 90))
            guard self.flow.stage == .ball else { return }
            self.ballChrome.shown = true
            self.watchPointer()
        }
        pendingHide = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard let self, !Task.isCancelled, self.flow.stage != .pill else { return }
            self.panel?.orderOut(nil)
        }
    }

    /// The pill swells out of the ball, hanging from where the ball is.
    private func swellFromBall(focus: Bool) {
        pendingHide?.cancel()
        pendingShrink?.cancel()
        ballMover.cancel()
        ballClosing = false
        stopWatchingPointer()
        let panel = ensurePanel()
        refreshLook()
        windowHeight = max(windowHeight, neededHeight)
        layout(clamped: true)
        panel.orderFrontRegardless()
        if focus { focusField() }
        ballChrome.shown = false
        ballChrome.hovering = false
        Task { @MainActor in self.chrome.shown = true }
        pendingHide = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard let self, !Task.isCancelled, self.flow.stage != .ball else { return }
            self.ballPanel?.orderOut(nil)
        }
    }

    /// Close on the ball: it drifts into the notch, shrinking away.
    private func ballBackIntoNotch() {
        pendingHide?.cancel()
        stopWatchingPointer()
        closeSettings()
        panel?.orderOut(nil)
        guard ballPanel != nil else {
            flow.finishClose()
            return
        }
        ballClosing = true
        ballChrome.shown = false
        ballChrome.hovering = false
        let target = CGPoint(x: notchPoint().x, y: notchPoint().y + BallMetrics.diameter / 2)
        ballMover.move(from: anchor, to: target, response: SpringCurve.settle.response, damping: SpringCurve.settle.damping,
                       apply: { [weak self] point in
                           self?.anchor = point
                           self?.layoutBall()
                       },
                       completion: { [weak self] in
                           guard let self, self.ballClosing else { return }
                           self.hideBallNow()
                           self.flow.finishClose()
                       })
    }

    private func hideBallNow() {
        ballMover.cancel()
        ballClosing = false
        stopWatchingPointer()
        ballChrome.shown = false
        ballChrome.hovering = false
        ballPanel?.orderOut(nil)
    }

    private func ensureBall() -> PillPanel {
        if let ballPanel { return ballPanel }
        let ball = PillPanel(takesKeyboard: false)
        ball.acceptsMouseMovedEvents = true
        ball.onClick = { [weak self] in self?.flow.ballTapped() }
        ball.onDrag = { [weak self] ended in self?.dragBall(ended: ended) }
        ball.onContextMenu = { [weak self] event in self?.showBallMenu(event) }
        let actions = BallActions(
            open: { [weak self] in self?.flow.ballTapped() },
            close: { [weak self] in self?.flow.close() }
        )
        let root = BallView(model: model, chrome: ballChrome, actions: actions)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        ball.contentView = NotchHostingView(rootView: root)
        ballPanel = ball
        return ball
    }

    private func layoutBall() {
        guard let ballPanel else { return }
        let frame = BallMetrics.windowFrame(anchor: anchor)
        if ballPanel.frame != frame { ballPanel.setFrame(frame, display: true) }
    }

    private func showBallMenu(_ event: NSEvent) {
        guard flow.stage == .ball, let view = ballPanel?.contentView else { return }
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(ClosureMenuItem("Open") { [weak self] in self?.flow.ballTapped() })
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem("Close") { [weak self] in self?.flow.close() })
        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }

    private func dragBall(ended: Bool) {
        guard flow.stage == .ball else { return }
        ballMover.cancel()
        let mouse = NSEvent.mouseLocation
        if dragStart == nil {
            dragStart = (ballPanel?.pressLocation ?? mouse, anchor)
            flow.dragging = true
        }
        guard let start = dragStart else { return }
        anchor = CGPoint(x: start.anchor.x + mouse.x - start.mouse.x, y: start.anchor.y + mouse.y - start.mouse.y)
        layoutBall()
        updateGaze()
        guard ended else { return }
        endDrag()
        // Settle fully on screen, and remember it there (the pill opens here too).
        let from = anchor
        let settled = ballSpot(anchor)
        if settled != from {
            ballMover.move(from: from, to: settled, response: SpringCurve.flow.response, damping: SpringCurve.flow.damping,
                           apply: { [weak self] point in
                               self?.anchor = point
                               self?.layoutBall()
                           })
        }
        anchor = settled
        guard placementOverride == nil else { return }
        flow.moved(to: settled, display: screen(containing: settled)?.displayUUID)
    }

    /// The ball kept on its screen.
    private func ballSpot(_ point: CGPoint) -> CGPoint {
        guard let screen = screen(containing: point) else { return point }
        let size = CGSize(width: BallMetrics.diameter, height: BallMetrics.diameter + 6)
        return PillPlacementStore.clamp(point, size: size, in: screen.visibleFrame)
    }

    // MARK: Ball's eyes

    /// The eyes follow the pointer while the ball is out (not under Reduce Motion).
    private func watchPointer() {
        stopWatchingPointer()
        guard !Theme.Motion.reduceMotion else { return }
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.updateGaze() }
        }) {
            pointerMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.updateGaze() }
            return event
        }) {
            pointerMonitors.append(local)
        }
        updateGaze()
    }

    private func stopWatchingPointer() {
        pointerMonitors.forEach(NSEvent.removeMonitor)
        pointerMonitors = []
        if ballChrome.gaze != .zero { ballChrome.gaze = .zero }
    }

    private func updateGaze() {
        guard flow.stage == .ball, ballChrome.shown else { return }
        let center = BallMetrics.center(anchor: anchor)
        let mouse = NSEvent.mouseLocation
        let raw = BallMetrics.gaze(from: center, to: mouse)
        // Coarse steps, so small jitters don't redraw the face.
        let gaze = CGVector(dx: (raw.dx * 20).rounded() / 20, dy: (raw.dy * 20).rounded() / 20)
        if gaze != ballChrome.gaze { ballChrome.gaze = gaze }
        let over = dragStart == nil && BallMetrics.isOver(mouse, center: center)
        if over != ballChrome.hovering { ballChrome.hovering = over }
    }

    // MARK: Window

    private func ensurePanel() -> PillPanel {
        if let panel { return panel }
        let panel = PillPanel()
        // ⌘. stops a streaming answer (Esc arrives through `onKey`).
        panel.onCancel = { [weak self] in
            guard let self else { return }
            if self.model.isBusy { self.model.stop() } else { self.flow.close() }
        }
        panel.onKey = { [weak self] event in self?.handleKey(event) ?? false }
        panel.onDrag = { [weak self] ended in self?.drag(ended: ended) }
        let actions = PillActions(
            close: { [weak self] in self?.flow.close() },
            minimize: { [weak self] in self?.flow.minimize() },
            openSettings: { [weak self] in self?.openSettings() },
            hovered: { [weak self] inside in self?.flow.hovering = inside },
            openBrainMenu: { [weak self] in self?.showBrainMenu() }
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

    /// Whether the pointer is on the pill itself (not its shadow margin).
    private func pointerOverPill() -> Bool {
        guard let panel, panel.isVisible else { return false }
        let pill = CGRect(x: panel.frame.minX + PillMetrics.margin.leading,
                          y: panel.frame.maxY - PillMetrics.margin.top - chrome.size.height,
                          width: PillMetrics.width, height: chrome.size.height)
        return pill.insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation)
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

    /// Displays changed: keep the pill (or the ball) on a screen that still exists.
    func screensChanged() {
        switch flow.stage {
        case .pill:
            guard !isDismissing, !mover.isMoving else { return }
            anchor = displayedAnchor()
            layout(clamped: true)
        case .ball:
            guard !ballMover.isMoving, dragStart == nil else { return }
            anchor = ballSpot(anchor)
            layoutBall()
        case .hidden:
            break
        }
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
        return flow.spot(screens: screens, fallback: fallback, size: size)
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
        if dragStart == nil {
            dragStart = (panel?.pressLocation ?? mouse, displayedAnchor())
            flow.dragging = true
            chrome.lifted = true
        }
        guard let start = dragStart else { return }
        anchor = CGPoint(x: start.anchor.x + mouse.x - start.mouse.x, y: start.anchor.y + mouse.y - start.mouse.y)
        layout(clamped: false)
        guard ended else { return }
        endDrag()
        // Settle fully on screen, and remember it there.
        anchor = displayedAnchor()
        layout(clamped: false)
        // Somewhere new: judge the backdrop again (the appearance may have changed too).
        refreshLook()
        guard placementOverride == nil else { return }
        flow.moved(to: anchor, display: screen(containing: anchor)?.displayUUID)
    }

    private func endDrag() {
        dragStart = nil
        if flow.dragging { flow.dragging = false }
        if chrome.lifted { chrome.lifted = false }
    }

    // MARK: Keys

    /// A key press in the pill, before its field: the pill's map first.
    private func handleKey(_ event: NSEvent) -> Bool {
        guard flow.stage == .pill,
              let key = PillKey(keyCode: event.keyCode, characters: event.charactersIgnoringModifiers,
                                modifiers: event.modifierFlags)
        else { return false }
        let editor = panel?.firstResponder as? NSTextView
        let outcome = model.handle(key, fieldHasSelection: (editor?.selectedRange().length ?? 0) > 0,
                                   composing: editor?.hasMarkedText() ?? false)
        switch outcome {
        case .pass:
            return false
        case .handled:
            return true
        case .insertNewline:
            guard let editor else { return false }
            editor.insertNewlineIgnoringFieldEditor(nil)
        case .close:
            flow.close()
        case .minimize:
            flow.minimize()
        case .openSettings:
            openSettings()
        case .openBrainMenu:
            showBrainMenu()
        }
        return true
    }

    /// Which brain answers: hangs from the chip (a click on it, or ⌘K).
    private func showBrainMenu() {
        guard flow.stage == .pill, let view = panel?.contentView else { return }
        model.refreshAppleStatus()
        let menu = NSMenu()
        menu.autoenablesItems = false
        for row in model.brainMenu {
            let item = ClosureMenuItem(row.title) { [weak self] in self?.model.choose(row.preference) }
            item.state = row.checked ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem("AI Settings…") { [weak self] in self?.openSettings() })
        let chip = chrome.brainChipFrame
        let y = view.isFlipped ? chip.maxY + 4 : view.bounds.height - chip.maxY - 4
        menu.popUp(positioning: nil, at: NSPoint(x: chip.minX, y: y), in: view)
    }

    // MARK: Look

    /// The backdrop guess (from the system appearance) and the notch's accent.
    private func refreshLook() {
        let luminance = PillGlass.currentLuminance
        if chrome.backdropLuminance != luminance { chrome.backdropLuminance = luminance }
        if ballChrome.backdropLuminance != luminance { ballChrome.backdropLuminance = luminance }
        let accent = NotchTheme.resolve(theme: NotchTheme.load(from: defaults), followsArtwork: false,
                                        artwork: nil, daylight: Theme.daylight(at: .now))
        if chrome.accent != accent { chrome.accent = accent }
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
        // Under the pill when it's out, under the ball when that's showing,
        // else under the notch.
        let top: CGPoint = switch flow.stage {
        case .pill where !isDismissing:
            CGPoint(x: displayedAnchor().x, y: displayedAnchor().y - chrome.size.height - 6)
        case .ball:
            CGPoint(x: anchor.x, y: anchor.y - BallMetrics.diameter - 10)
        default:
            CGPoint(x: notchPoint().x, y: notchPoint().y - 16)
        }
        var frame = CGRect(x: top.x - size.width / 2, y: top.y - size.height, width: size.width, height: size.height)
        if let visible = screen(containing: top)?.visibleFrame {
            frame.origin.x = min(max(frame.minX, visible.minX), visible.maxX - frame.width)
            frame.origin.y = max(frame.minY, visible.minY)
        }
        panel.setFrame(frame.integral, display: true)
        panel.orderFrontRegardless()
        panel.makeKey()
        settingsPanel = panel
        flow.settingsOpen = true
    }

    func closeSettings() {
        settingsPanel?.orderOut(nil)
        settingsPanel = nil
        if flow.settingsOpen { flow.settingsOpen = false }
    }
}

/// A menu item that runs a closure (the ball's right-click menu).
@MainActor
private final class ClosureMenuItem: NSMenuItem {
    private let run: @MainActor () -> Void

    init(_ title: String, run: @escaping @MainActor () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(runAction), keyEquivalent: "")
        target = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func runAction() {
        run()
    }
}
