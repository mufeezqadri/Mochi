import AppKit
import SwiftUI

/// Puts the recorder on screen: the setup panel under the notch, the 3-2-1
/// countdown over what will be recorded, the area picker, the camera bubble,
/// and the finished peek. Also owns the recording shortcut.
///
/// Every Mochi window except the camera bubble is left out of recordings
/// (see `ScreenCaptureEngine`), so none of these panels show up in a movie.
@MainActor
final class RecorderController {
    let recorder: RecorderModel
    private let notch: NotchController
    private let bubble = CameraBubble()
    private let hotKey: HotKey

    private var setupPanel: PillPanel?
    private var countdownPanel: PillPanel?
    private var resultPanel: PillPanel?
    private var areaPanel: PillPanel?
    private var areaContinuation: CheckedContinuation<CaptureArea?, Never>?
    private var resultDismiss: Task<Void, Never>?
    private var resultHovered = false
    private let trimWindow = TrimWindowController()
    /// Trim, Export GIF and Transcript for the finished recording.
    private(set) lazy var tools = RecordingToolsModel(runners: .live { [weak self] url in
        await self?.trimWindow.choose(from: url)
    })
    /// Opens the AI pill with a transcript attached and summarizes it.
    var summarize: (String) -> Void = { _ in }

    /// The AI pill's shortcut, so the two never clash.
    var pillShortcut: () -> Shortcut = { .askAI }
    /// The shortcut changed (the status menu shows it).
    var onShortcutChange: (() -> Void)?
    /// Set when the shortcut couldn't be registered at launch.
    private(set) var shortcutProblem: String?

    /// How long the finished peek stays when the pointer isn't on it.
    static let resultLinger: Duration = .seconds(10)

    init(notch: NotchController) {
        self.notch = notch
        recorder = notch.model.recorder
        let shortcut = recorder.settings.shortcut
        hotKey = HotKey(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers)
    }

    func install() {
        let recorder = recorder
        recorder.onChange = { [weak self] in self?.sync() }
        recorder.defaultDisplay = { Self.screenUnderPointer()?.displayID ?? CGMainDisplayID() }
        recorder.chooseArea = { [weak self] id in await self?.pickArea(on: id) }
        recorder.keptWindows = { [weak self] in
            guard let self else { return [] }
            placeBubble()
            return bubble.windowID.map { [$0] } ?? []
        }
        recorder.onFinished = { [weak model = notch.model] result in
            model?.shelf.add([result.url])
        }
        hotKey.onPress = { [weak recorder] in recorder?.shortcutPressed() }
        if !hotKey.register() {
            shortcutProblem = "\(recorder.settings.shortcut.display) is already used by another app. Pick another shortcut."
        }
    }

    // MARK: Entry points

    /// Status menu: Record Screen… or Stop Recording.
    func menuChosen() {
        if recorder.phase.isCapturing {
            Task { await recorder.stop() }
        } else {
            recorder.openSetup()
        }
    }

    /// Displays came or went: a recording of a display that is gone stops
    /// and keeps what it has.
    func screensChanged() {
        guard recorder.phase.isCapturing, let id = recorder.request?.target.displayID else { return }
        if !NSScreen.screens.contains(where: { $0.displayID == id }) {
            recorder.interrupted(.sourceLost)
        }
    }

    func applyShortcut(_ new: Shortcut) -> String? {
        if new.sameKeys(as: pillShortcut()) { return "\(new.display) opens the AI pill. Pick another." }
        if new.sameKeys(as: .toggleNotch) { return "\(new.display) opens the notch. Pick another." }
        guard hotKey.change(keyCode: new.keyCode, modifiers: new.modifiers) else {
            return "\(new.display) is taken by macOS or another app. Try another."
        }
        recorder.settings.shortcut = new
        shortcutProblem = nil
        onShortcutChange?()
        return nil
    }

    // MARK: Sync

    /// Shows and hides everything to match the recorder. Idempotent.
    private func sync() {
        let phase = recorder.phase
        if phase == .setup && !recorder.isChoosingArea { showSetup() } else { close(&setupPanel) }
        if case .countdown = phase {
            showCountdown()
            // Bring the face into what will be recorded before it starts.
            if recorder.showsCamera { placeBubble() }
        } else { close(&countdownPanel) }
        switch phase {
        case .done, .failed: showResult()
        default:
            close(&resultPanel)
            resultDismiss?.cancel()
            tools.reset()
        }
        if recorder.showsCamera {
            bubble.show(deviceID: recorder.settings.cameraID, on: targetScreen())
        } else if bubble.isVisible {
            bubble.hide()
        }
    }

    private func close(_ panel: inout PillPanel?) {
        panel?.orderOut(nil)
        panel = nil
    }

    private var actions: RecorderPanelActions {
        RecorderPanelActions(
            openSettings: { LiveRecorderPermissions.openSettings(for: $0) },
            relaunch: { LiveRecorderPermissions.relaunch() },
            applyShortcut: { [weak self] in self?.applyShortcut($0) },
            shortcutRecording: { [weak self] paused in
                guard let self else { return }
                if paused { hotKey.unregister() } else { hotKey.register() }
            },
            revealInFinder: { NSWorkspace.shared.activateFileViewerSelecting([$0]) },
            copyFile: { url in
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.writeObjects([url as NSURL])
            },
            summarize: { [weak self] text in self?.summarize(text) }
        )
    }

    // MARK: Setup

    private func showSetup() {
        guard setupPanel == nil else { return }
        let panel = PillPanel()
        panel.onCancel = { [weak self] in self?.recorder.cancel() }
        var actions = actions
        actions.resized = { [weak self, weak panel] size in
            guard let self, let panel else { return }
            place(panel, size: size, under: true)
        }
        let view = RecorderSetupView(recorder: recorder, accent: notch.model.accent, actions: actions)
        present(panel, view: view, under: true)
        panel.makeKey()
        setupPanel = panel
    }

    // MARK: Countdown

    private func showCountdown() {
        guard countdownPanel == nil else { return }
        let panel = PillPanel()
        panel.onCancel = { [weak self] in self?.recorder.cancel() }
        let view = RecorderCountdownView(recorder: recorder)
        let size = NSHostingView(rootView: view).fittingSize
        panel.contentView = NotchHostingView(rootView: view)
        let center = countdownCenter()
        panel.setFrame(CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2,
                              width: size.width, height: size.height).integral, display: true)
        panel.orderFrontRegardless()
        panel.makeKey()
        countdownPanel = panel
    }

    /// The middle of what is about to be recorded.
    private func countdownCenter() -> CGPoint {
        if case .area(let area) = recorder.target,
           let screen = Self.screen(for: area.displayID) {
            return CGPoint(x: screen.frame.minX + area.rect.midX, y: screen.frame.maxY - area.rect.midY)
        }
        if case .window = recorder.settings.mode, let id = recorder.window?.displayID, let screen = Self.screen(for: id) {
            return CGPoint(x: screen.frame.midX, y: screen.frame.midY)
        }
        let screen = targetScreen() ?? NSScreen.main
        return CGPoint(x: screen?.frame.midX ?? 0, y: screen?.frame.midY ?? 0)
    }

    // MARK: Finished

    private func showResult() {
        guard resultPanel == nil else { return }
        let panel = PillPanel()
        panel.onCancel = { [weak self] in self?.recorder.dismissResult() }
        var actions = actions
        actions.resized = { [weak self, weak panel] size in
            guard let self, let panel else { return }
            place(panel, size: size, under: true)
        }
        let view = RecorderResultView(recorder: recorder, accent: notch.model.accent, actions: actions, tools: tools) { [weak self] inside in
            self?.resultHovered = inside
            self?.scheduleResultDismiss(after: inside ? nil : .seconds(4))
        }
        present(panel, view: view, under: true)
        resultPanel = panel
        resultHovered = false
        scheduleResultDismiss(after: Self.resultLinger)
    }

    /// Closes the peek after `delay` unless the pointer is on it; nil waits.
    private func scheduleResultDismiss(after delay: Duration?) {
        resultDismiss?.cancel()
        guard let delay else { return }
        resultDismiss = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self, !resultHovered, !tools.isEngaged else { return }
            // A failure waits to be read and closed.
            if case .done = recorder.phase { recorder.dismissResult() }
        }
    }

    // MARK: Area

    private func pickArea(on displayID: CGDirectDisplayID?) async -> CaptureArea? {
        finishArea(nil)
        guard let screen = displayID.flatMap(Self.screen(for:)) ?? Self.screenUnderPointer() ?? NSScreen.main,
              let id = screen.displayID else { return nil }
        return await withCheckedContinuation { continuation in
            areaContinuation = continuation
            let panel = PillPanel()
            panel.level = .screenSaver
            panel.onCancel = { [weak self] in self?.finishArea(nil) }
            let view = AreaPickerView { [weak self] rect in
                self?.finishArea(rect.map { CaptureArea(displayID: id, rect: $0) })
            }
            panel.contentView = NotchHostingView(rootView: view)
            panel.setFrame(screen.frame, display: true)
            panel.orderFrontRegardless()
            panel.makeKey()
            areaPanel = panel
        }
    }

    private func finishArea(_ area: CaptureArea?) {
        close(&areaPanel)
        areaContinuation?.resume(returning: area)
        areaContinuation = nil
    }

    // MARK: Placement

    private func present(_ panel: PillPanel, view: some View, under: Bool) {
        let size = NSHostingView(rootView: view).fittingSize
        panel.contentView = NotchHostingView(rootView: view)
        place(panel, size: size, under: under)
        panel.orderFrontRegardless()
    }

    /// Hangs `panel` just under the notch, its top edge fixed as it resizes.
    private func place(_ panel: PillPanel, size: CGSize, under: Bool) {
        guard size.width > 0, size.height > 0,
              let screen = notch.currentScreen ?? NSScreen.main else { return }
        let geometry = NotchGeometry(screen: screen)
        let top = screen.frame.maxY - geometry.topInset - geometry.notchSize.height - 10
        var frame = CGRect(x: screen.frame.midX - size.width / 2, y: top - size.height,
                           width: size.width, height: size.height)
        frame.origin.y = max(frame.minY, screen.visibleFrame.minY)
        panel.setFrame(frame.integral, display: true)
    }

    /// The screen being (or about to be) recorded.
    /// Moves the camera bubble inside the target (window, area or display).
    private func placeBubble() {
        guard let rect = targetRect() else { return }
        bubble.keep(inside: rect)
    }

    /// What will be recorded, in AppKit screen coordinates.
    private func targetRect() -> CGRect? {
        guard let target = recorder.target, let primary = NSScreen.screens.first else { return nil }
        // Window-server rects are top-left based; AppKit's are bottom-left.
        func appKit(_ r: CGRect) -> CGRect {
            CGRect(x: r.minX, y: primary.frame.maxY - r.maxY, width: r.width, height: r.height)
        }
        switch target {
        case .window(let id):
            return WindowCrop.frame(of: id).map(appKit)
        case .area(let area):
            guard let screen = Self.screen(for: area.displayID) else { return nil }
            return CGRect(x: screen.frame.minX + area.rect.minX, y: screen.frame.maxY - area.rect.maxY,
                          width: area.rect.width, height: area.rect.height)
        case .display(let id):
            return Self.screen(for: id)?.visibleFrame
        }
    }

    private func targetScreen() -> NSScreen? {
        if let id = recorder.target?.displayID, recorder.phase != .setup, let screen = Self.screen(for: id) {
            return screen
        }
        if let id = recorder.displayID, let screen = Self.screen(for: id) { return screen }
        return Self.screenUnderPointer()
    }

    static func screen(for id: CGDirectDisplayID) -> NSScreen? {
        NSScreen.screens.first { $0.displayID == id }
    }

    static func screenUnderPointer() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
    }
}
