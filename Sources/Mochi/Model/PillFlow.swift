import CoreGraphics
import Foundation
import Observation

/// Where the AI assistant is and how it moves between its three places:
/// tucked in the notch, open as the pill, or minimized to the ball.
///
/// The rules live here (what the shortcut, the ball, × and the idle timer
/// do); `PillController` carries them out with windows and springs.
/// Minimizing keeps the conversation; closing forgets it once the pill is
/// back in the notch.
@MainActor
@Observable
final class PillFlow {
    enum Stage: Equatable {
        /// In the notch (or drifting back into it).
        case hidden
        /// Open as the pill.
        case pill
        /// Minimized to the little ball, conversation kept.
        case ball
    }

    /// What the window side should do.
    enum Effect: Equatable {
        /// Flow out of the notch.
        case open(focus: Bool)
        /// Swell out of the ball, where the ball is.
        case expand(focus: Bool)
        /// Shrink into the ball where the pill is.
        case minimize
        /// Drift back into the notch; call `finishClose()` on arrival.
        case close(fromBall: Bool)
        /// Put the cursor in the field.
        case focusField
    }

    private(set) var stage: Stage = .hidden
    let model: PillModel

    @ObservationIgnored let idle: IdleCollapse
    @ObservationIgnored var perform: @MainActor (Effect) -> Void = { _ in }
    /// Whether the pill's window has the keyboard (the shortcut toggles it away).
    @ObservationIgnored var pillHasKeyboard: @MainActor () -> Bool = { false }
    /// Checked when the idle wait ends, in case a hover went unreported.
    @ObservationIgnored var pointerOverPill: @MainActor () -> Bool = { false }

    // Window-side signals that keep the pill open.
    @ObservationIgnored var hovering = false { didSet { refresh() } }
    @ObservationIgnored var settingsOpen = false { didSet { refresh() } }
    @ObservationIgnored var dragging = false { didSet { refresh() } }

    /// Debug screenshots move the pill without saving where.
    @ObservationIgnored var persistsPlacement = true
    @ObservationIgnored private let defaults: UserDefaults

    init(model: PillModel, defaults: UserDefaults = .standard, idleDelay: TimeInterval = IdleCollapse.delay,
         schedule: @escaping IdleCollapse.Schedule = IdleCollapse.sleeping) {
        self.model = model
        self.defaults = defaults
        idle = IdleCollapse(delay: idleDelay, schedule: schedule)
        idle.collapse = { [weak self] in self?.idleEnded() }
        observeModel()
    }

    // MARK: Summon

    /// Ask AI (menu, widget) or a tap of the shortcut: open the pill, from
    /// the ball when it's showing.
    func summon(focus: Bool) {
        switch stage {
        case .hidden:
            stage = .pill
            model.open()
            perform(.open(focus: focus))
        case .ball:
            stage = .pill
            model.open()
            perform(.expand(focus: focus))
        case .pill:
            if focus { perform(.focusField) }
        }
        refresh(nudge: true)
    }

    /// The shortcut was tapped. Tapping again while the empty pill has the
    /// keyboard puts it away (back into the notch, as before).
    func shortcutTapped() {
        if stage == .pill, pillHasKeyboard(), model.draft.isEmpty, !model.isBusy, model.phase != .listening {
            close()
        } else {
            summon(focus: true)
        }
    }

    /// "Ask AI about clipboard", or a card's AI menu: open the pill in typing
    /// mode with `text` attached (nil: the clipboard has no text, say so), and
    /// run `action` at once when it's a one-shot one.
    func askAbout(_ text: String?, action: ClipboardAIAction? = nil) {
        summon(focus: true)
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            model.showNoClipboardText()
            return
        }
        model.attach(text)
        if let action, action.isOneShot { model.run(action) }
    }

    /// The shortcut is held: listen, without taking the keyboard.
    func holdBegan() {
        if stage != .pill { summon(focus: false) }
        model.holdBegan()
    }

    func holdEnded() {
        model.holdEnded()
    }

    /// The ball was clicked (not dragged).
    func ballTapped() {
        guard stage == .ball else { return }
        summon(focus: true)
    }

    // MARK: Put away

    /// – on the pill, or the idle timer: shrink into the ball, keep talking later.
    func minimize() {
        guard stage == .pill else { return }
        stage = .ball
        refresh()
        perform(.minimize)
    }

    /// ×, Esc, or Close on the ball: back into the notch, forgetting the conversation.
    func close() {
        guard stage != .hidden else { return }
        let fromBall = stage == .ball
        stage = .hidden
        model.listener?.cancel()
        refresh()
        perform(.close(fromBall: fromBall))
    }

    /// The pill (or ball) is back in the notch: now forget. A pill summoned
    /// again on the way back keeps its conversation.
    func finishClose() {
        guard stage == .hidden else { return }
        model.close()
    }

    // MARK: Where

    /// Saves where the pill or ball was left. They share one spot: the
    /// ball sits at the top-centre of where the pill was, and the pill
    /// opens hanging from the ball.
    func moved(to point: CGPoint, display: String?) {
        guard persistsPlacement else { return }
        PillPlacementStore.save(PillPlacement(display: display, point: point), to: defaults)
    }

    /// The remembered spot for something of `size`, kept on screen.
    func spot(screens: [PillPlacementStore.Screen], fallback: CGPoint, size: CGSize) -> CGPoint {
        PillPlacementStore.resolve(saved: PillPlacementStore.load(from: defaults), screens: screens,
                                   fallback: fallback, size: size)
    }

    // MARK: Idle

    private func idleEnded() {
        guard stage == .pill else { return }
        // Read the model now, in case a change hasn't been observed yet.
        refresh()
        guard idle.signals.isQuiet else { return }
        if pointerOverPill() {
            idle.nudge()
        } else {
            minimize()
        }
    }

    /// Feeds the idle timer what's happening now.
    private func refresh(nudge: Bool = false) {
        idle.signals = IdleCollapse.Signals(
            isOpen: stage == .pill,
            isBusy: model.isBusy || model.phase == .listening,
            hasDraft: !model.draft.isEmpty,
            hovering: hovering,
            settingsOpen: settingsOpen,
            dragging: dragging
        )
        if nudge { idle.nudge() }
    }

    /// Re-runs on every change the pill shows; each one restarts the wait.
    private func observeModel() {
        withObservationTracking {
            _ = model.phase
            _ = model.draft
            _ = model.question
            _ = model.answer
            _ = model.note
            _ = model.history.count
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.refresh(nudge: true)
                self?.observeModel()
            }
        }
    }
}
