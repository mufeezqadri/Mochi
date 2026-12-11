import AppKit
import SwiftUI

/// Owns the panel, keeps it pinned to the notch, and decides when it opens.
///
/// Opening uses hover *intent* (a short dwell) so passing the cursor through
/// the menu bar doesn't flash the panel; closing waits a beat so brushing the
/// edge doesn't snap it shut. Dragging a file toward the notch opens straight
/// to the shelf.
///
/// It also lets the island step aside: over a fullscreen app on its screen the
/// collapsed island fades out (`isSuppressed`), yet a deliberate hover, a file
/// drag or the ⌥⌘N hotkey still brings it back. On displays without a notch it
/// floats a few points below the top edge (`isFloatingIsland`).
@MainActor
final class NotchController {
    let model = NotchViewModel()

    // MARK: Public state for the integrator

    /// True while a fullscreen app covers the island's screen. The collapsed
    /// island is hidden (window alpha 0) in this state; opening still works.
    private(set) var isSuppressed = false
    /// Called whenever `isSuppressed` changes (bind into the model if useful).
    var onSuppressionChange: ((Bool) -> Void)?

    /// True when the island lives on a screen without a hardware notch and
    /// floats `NotchGeometry.floatingInset` points below the top edge.
    private(set) var isFloatingIsland = false
    /// Called after every reposition with the geometry now in use.
    var onGeometryChange: ((NotchGeometry) -> Void)?
    /// The screen the island is currently on.
    private(set) var currentScreen: NSScreen?

    /// Two-finger horizontal swipe inside the open panel. `+1` = next page
    /// (fingers moved left), `-1` = previous. If unset, the model switches directly.
    var onTabSwipe: ((Int) -> Void)?

    // MARK: Private

    private var panel: NotchPanel?

    private let fixedSpace = FixedSpace()
    private var monitors: [Any] = []
    private var pendingOpen: Task<Void, Never>?
    private var pendingClose: Task<Void, Never>?
    private var pendingFade: Task<Void, Never>?
    private var pendingResize: Task<Void, Never>?
    /// Bounded retries while the display set is momentarily unresolvable
    /// (wake / clamshell settling), so the panel doesn't stay stranded.
    private var repositionRetryTask: Task<Void, Never>?
    private var repositionRetries = 0
    private var isPresentingModal = false
    /// The button went down outside the panel in edit mode (see `.leftMouseUp`).
    private var editingClickOutside = false

    /// The open panel in edit mode, with a little slack.
    private var editingRect: CGRect { rect(model.expandedSize).insetBy(dx: -6, dy: -6) }
    private let fullscreen = FullscreenWatcher()

    /// Created once; reading `changeCount` per event allocates nothing.
    private let dragPasteboard = NSPasteboard(name: .drag)
    private var dragBaseline = 0
    private var isDraggingFile = false
    /// Opened from the hotkey: stays open until the cursor visits and leaves,
    /// the user clicks elsewhere, or the hotkey is pressed again.
    private var stickyOpen = false

    /// Cached so the mouse handler never touches `NSScreen.screens`.
    private var screenFrame: CGRect = .zero
    private var topInset: CGFloat = 0

    // Swipe accumulation for the current scroll gesture.
    private var swipeX: CGFloat = 0
    private var swipeY: CGFloat = 0
    private var swipeFired = false
    /// The current swipe began over a sideways strip (the clipboard).
    private var swipeOnStrip = false

    /// Debug: `NOTCH_PIN_OPEN=1` keeps the panel open (for screenshots and design work).
    private let pinnedOpen = ProcessInfo.processInfo.environment["NOTCH_PIN_OPEN"] == "1"

    private let openDelay: Duration = .milliseconds(110)
    /// Longer dwell over fullscreen apps so reaching for their menu bar
    /// doesn't summon the island.
    private let suppressedOpenDelay: Duration = .milliseconds(380)
    private let closeDelay: Duration = .milliseconds(200)
    /// Room around the panel so its shadow fades out inside the window
    /// (derived from the shadow itself; the hit areas use `rect(_:)` and
    /// don't grow with it).
    private let shadowPadding = Theme.PanelShadow.padding
    /// Points of travel before a horizontal scroll counts as a tab swipe.
    private let swipeThreshold: CGFloat = 38

    func show() {
        model.start()
        // Paste from a transcript card: get out of the way so the target
        // app's text field is visible as ⌘V lands.
        model.onRequestCollapse = { [weak self] in
            guard let self, !self.pinnedOpen else { return }
            self.stickyOpen = false
            self.setExpanded(false)
        }
        model.onRequestExpand = { [weak self] in self?.setExpanded(true) }
        model.onEditingChange = { [weak self] editing in self?.editingChanged(editing) }
        model.requestKeyboard = { [weak self] in self?.panel?.makeKey() }
        model.presentModal = { [weak self] body in self?.presentModal(body) }
        dragBaseline = dragPasteboard.changeCount

        let panel = NotchPanel()
        panel.contentView = NotchHostingView(rootView: ScaledNotchView(model: model))
        self.panel = panel
        reposition()
        panel.orderFrontRegardless()
        // Out of the desktop-switch slide: the notch stays put on every desktop.
        fixedSpace.add(panel)
        startMonitoringMouse()

        fullscreen.onChange = { [weak self] value in self?.setSuppressed(value) }
        fullscreen.screen = currentScreen
        fullscreen.start()

        #if DEBUG
        // Debug: `NOTCH_TAB=<page name>|<0-based index>` opens on that page
        // (with NOTCH_PIN_OPEN=1, for screenshots of each page). Set before
        // opening so the header and the page agree from the first frame.
        if let value = ProcessInfo.processInfo.environment["NOTCH_TAB"] {
            let pages = model.visiblePages
            let match = pages.first { $0.name.caseInsensitiveCompare(value) == .orderedSame }
                ?? Int(value).flatMap { pages.indices.contains($0) ? pages[$0] : nil }
            if let match { model.select(match.id) }
        }
        #endif
        if pinnedOpen { setExpanded(true) }
    }

    func reposition() {
        guard let panel else { return }
        guard let screen = NotchGeometry.preferredScreen() else {
            scheduleRepositionRetry()
            return
        }
        repositionRetryTask?.cancel()
        repositionRetryTask = nil
        repositionRetries = 0
        let geometry = NotchGeometry(screen: screen)
        currentScreen = screen
        screenFrame = screen.frame
        topInset = geometry.topInset
        isFloatingIsland = geometry.isFloatingIsland
        model.hasHardwareNotch = geometry.hasHardwareNotch
        model.scale = geometry.scale
        model.notchSize = CGSize(
            width: geometry.notchSize.width / geometry.scale,
            height: geometry.notchSize.height / geometry.scale
        )

        let size = CGSize(
            width: (model.expandedSize.width + shadowPadding * 2) * model.scale,
            height: (model.expandedSize.height + shadowPadding) * model.scale
        )
        let origin = CGPoint(
            x: screen.frame.midX - size.width / 2,
            y: screen.frame.maxY - topInset - size.height
        )
        panel.setFrame(CGRect(origin: origin, size: size), display: true)

        fullscreen.screen = screen
        fullscreen.scheduleCheck()
        onGeometryChange?(geometry)
    }

    /// No screen resolved (displays momentarily gone mid-transition): try
    /// again shortly, a couple of times. The next real screen-change
    /// notification always repositions too, so giving up is safe.
    private func scheduleRepositionRetry() {
        guard repositionRetries < 2 else { return }
        repositionRetries += 1
        repositionRetryTask?.cancel()
        repositionRetryTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.reposition()
        }
    }

    /// Opens or closes the panel (the ⌥⌘N hotkey). Opened this way it stays
    /// open until the cursor passes through it, a click lands elsewhere, or
    /// the hotkey is pressed again.
    func toggle() {
        if model.isExpanded {
            setExpanded(false)
        } else {
            setExpanded(true)
            stickyOpen = true
        }
    }

    /// Opens the panel in edit mode (menu bar item → Edit Widgets…).
    func edit() {
        if !model.isExpanded {
            setExpanded(true)
            stickyOpen = true
        }
        model.beginEditing()
    }

    // MARK: Edit mode

    /// Edit mode grows the panel by the tray and keeps it open until Done,
    /// Esc or a click outside. Closing shrinks the window only after the
    /// silhouette has settled, so the tray isn't cut off mid-spring.
    private func editingChanged(_ editing: Bool) {
        panel?.allowsKey = editing
        pendingResize?.cancel()
        if editing {
            pendingClose?.cancel()
            pendingClose = nil
            reposition()
            // Take the keyboard now (Esc, hover in the gallery) without
            // activating the app; `NotchPanel` also does this on any click.
            panel?.makeKey()
        } else {
            if panel?.isKeyWindow == true { panel?.resignKey() }
            pendingResize = Task {
                try? await Task.sleep(for: .milliseconds(450))
                guard !Task.isCancelled else { return }
                reposition()
            }
        }
    }

    /// Runs a modal panel above the notch: the notch drops below the modal
    /// level meanwhile, and the outside click that dismisses the modal
    /// doesn't end edit mode.
    private func presentModal(_ body: () -> Void) {
        guard let panel else { return body() }
        let level = panel.level
        isPresentingModal = true
        panel.level = .floating
        NSApp.activate()
        body()
        panel.level = level
        isPresentingModal = false
    }

    // MARK: Fullscreen

    private func setSuppressed(_ value: Bool) {
        guard value != isSuppressed else { return }
        isSuppressed = value
        updateVisibility()
        onSuppressionChange?(value)
    }

    /// Fades the whole window: hidden only while suppressed *and* collapsed.
    private func updateVisibility(delay: Duration = .zero) {
        pendingFade?.cancel()
        pendingFade = nil
        let target: CGFloat = (isSuppressed && !model.isExpanded) ? 0 : 1
        guard let panel, panel.alphaValue != target else { return }

        let fade = { [weak panel] in
            NSAnimationContext.runAnimationGroup { context in
                context.duration = target == 0 ? 0.32 : 0.18
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                panel?.animator().alphaValue = target
            }
        }
        if delay == .zero {
            fade()
        } else {
            pendingFade = Task {
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled else { return }
                fade()
            }
        }
    }

    // MARK: Mouse

    private func startMonitoringMouse() {
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .leftMouseDragged, .leftMouseUp]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] event in
            let type = event.type
            MainActor.assumeIsolated { self?.handle(type) }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] event in
            let type = event.type
            MainActor.assumeIsolated { self?.handle(type) }
            return event
        }) {
            monitors.append(local)
        }
        // Esc finishes edit mode (the panel is key while editing).
        if let keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            let escape = event.keyCode == 53
            let consumed = MainActor.assumeIsolated { () -> Bool in
                guard escape, let self, self.model.isEditing, self.panel?.isKeyWindow == true,
                      !(self.panel?.firstResponder is NSText) else { return false }
                self.model.endEditing()
                return true
            }
            return consumed ? nil : event
        }) {
            monitors.append(keys)
        }
        // Scrolls only reach us while the open panel accepts mouse events,
        // so a local monitor is enough (no global scroll traffic).
        if let scroll = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] event in
            let precise = event.hasPreciseScrollingDeltas
            let dx = event.isDirectionInvertedFromDevice ? event.scrollingDeltaX : -event.scrollingDeltaX
            let dy = event.scrollingDeltaY
            let phase = event.phase
            let momentum = event.momentumPhase
            let point = event.locationInWindow
            let window = event.window
            MainActor.assumeIsolated {
                guard let self else { return }
                let overStrip = (window as? NotchPanel).map {
                    $0 === self.panel && $0.sidewaysScrollView(at: point, overflowing: false) != nil
                } ?? false
                self.handleScroll(dx: dx, dy: dy, phase: phase, momentum: momentum, precise: precise,
                                  overStrip: overStrip)
            }
            return event
        }) {
            monitors.append(scroll)
        }
    }

    /// Hot path: runs for every mouse event system-wide. Allocation-free and
    /// returns early unless the cursor is near the island.
    private func handle(_ type: NSEvent.EventType) {
        switch type {
        case .mouseMoved:
            // Collapsed, idle, and nowhere near the top band: nothing to do.
            if !model.isExpanded, pendingOpen == nil, !isDraggingFile {
                let y = NSEvent.mouseLocation.y
                if y < screenFrame.maxY - topInset - model.notchSize.height * model.scale - 12 { return }
            }
        case .leftMouseDown:
            // The collapsed island never takes clicks itself (the panel ignores
            // mouse events until it opens), so a click on it while a clickable
            // peek is up (a meeting, a screenshot) is seen here, by the global monitor.
            if !model.isExpanded, model.transientActivity?.isClickable == true || model.freeFlow.clickStopsDictation,
               rect(model.collapsedSize).insetBy(dx: -4, dy: 0).contains(NSEvent.mouseLocation) {
                pendingOpen?.cancel()
                pendingOpen = nil
                model.handleCollapsedClick()
                return
            }
            dragBaseline = dragPasteboard.changeCount
            isDraggingFile = false
            // A click elsewhere finishes editing, but only once the button
            // comes up without having dragged a file: dragging an app in
            // from Finder starts outside the panel too.
            editingClickOutside = model.isEditing && model.isExpanded && !isPresentingModal
                && NSApp.modalWindow == nil && !editingRect.contains(NSEvent.mouseLocation)
            if stickyOpen, model.isExpanded,
               !rect(model.expandedSize).insetBy(dx: -6, dy: -6).contains(NSEvent.mouseLocation) {
                setExpanded(false)
                return
            }
        case .leftMouseDragged:
            if !isDraggingFile {
                if dragPasteboard.changeCount == dragBaseline { return }
                isDraggingFile = true
            }
        case .leftMouseUp:
            isDraggingFile = false
            if editingClickOutside {
                editingClickOutside = false
                if model.isEditing, dragPasteboard.changeCount == dragBaseline,
                   !editingRect.contains(NSEvent.mouseLocation) {
                    setExpanded(false)
                    return
                }
            }
        default:
            break
        }
        evaluate()
    }

    private func evaluate() {
        guard screenFrame != .zero else { return }
        let mouse = NSEvent.mouseLocation

        if model.isExpanded {
            // Edit mode stays open while the pointer wanders.
            if model.isEditing { return }
            let inside = rect(model.expandedSize).insetBy(dx: -6, dy: -6).contains(mouse)
            if inside {
                stickyOpen = false
                pendingClose?.cancel()
                pendingClose = nil
            } else if pendingClose == nil, !pinnedOpen, !stickyOpen {
                pendingClose = Task {
                    try? await Task.sleep(for: closeDelay)
                    guard !Task.isCancelled else { return }
                    setExpanded(false)
                }
            }
            return
        }

        if isDraggingFile {
            let dropZone = rect(CGSize(width: model.expandedSize.width, height: model.notchSize.height + 48))
            if dropZone.contains(mouse) {
                model.selectShelf()
                setExpanded(true)
                return
            }
        }

        let inside = rect(model.collapsedSize).insetBy(dx: -4, dy: 0).contains(mouse)
        if inside {
            if pendingOpen == nil {
                let delay = isSuppressed ? suppressedOpenDelay : openDelay
                pendingOpen = Task {
                    try? await Task.sleep(for: delay)
                    guard !Task.isCancelled else { return }
                    setExpanded(true)
                }
            }
        } else if pendingOpen != nil {
            pendingOpen?.cancel()
            pendingOpen = nil
        }
    }

    // MARK: Swipe between pages

    private func handleScroll(dx: CGFloat, dy: CGFloat, phase: NSEvent.Phase, momentum: NSEvent.Phase,
                              precise: Bool, overStrip: Bool) {
        // In edit mode sideways scrolls belong to the gallery.
        guard model.isExpanded, !model.isEditing, precise, momentum.isEmpty else { return }
        if phase.contains(.began) || phase.contains(.mayBegin) {
            swipeX = 0
            swipeY = 0
            swipeFired = false
            // A swipe that starts over a sideways strip (the clipboard)
            // scrolls that strip, never the pages.
            swipeOnStrip = overStrip
        }
        if swipeOnStrip { return }
        swipeX += dx
        swipeY += dy
        if !swipeFired, abs(swipeX) > swipeThreshold, abs(swipeX) > abs(swipeY) * 1.6 {
            swipeFired = true
            switchPage(by: swipeX < 0 ? 1 : -1)
        }
        if phase.contains(.ended) || phase.contains(.cancelled) {
            swipeX = 0
            swipeY = 0
            swipeFired = false
        }
    }

    private func switchPage(by delta: Int) {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        if let onTabSwipe {
            onTabSwipe(delta)
        } else {
            model.switchPage(by: delta)
        }
    }

    // MARK: Open / close

    private func setExpanded(_ open: Bool) {
        pendingOpen?.cancel()
        pendingOpen = nil
        pendingClose?.cancel()
        pendingClose = nil
        if !open { stickyOpen = false }
        guard model.isExpanded != open else { return }
        if !open, model.isEditing { model.endEditing() }

        if open {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            model.nowPlaying.refreshAll()
            model.calendar.reload()
        }
        withAnimation(open ? Theme.openSpring : Theme.closeSpring) {
            model.isExpanded = open
        }
        panel?.ignoresMouseEvents = !open
        if !open { model.resetToFirstPage() }
        // Over fullscreen: appear at once when opening; dissolve only after the
        // close spring has settled back into the notch.
        updateVisibility(delay: open ? .zero : .milliseconds(320))
    }

    /// A rect of `size` hanging from the top-center of the island's screen
    /// (below the floating inset, if any). The band above it up to the screen
    /// edge, plus one point, counts as inside so the very top row triggers.
    /// `size` is in design units and is converted to screen points here.
    private func rect(_ size: CGSize) -> CGRect {
        let s = model.scale
        let w = size.width * s, h = size.height * s
        return CGRect(
            x: screenFrame.midX - w / 2,
            y: screenFrame.maxY - topInset - h,
            width: w,
            height: h + topInset + 1
        )
    }
}
