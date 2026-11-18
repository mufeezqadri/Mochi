import Foundation

/// When the open pill has been left alone for a while, it tucks itself into
/// the ball. "Alone" means nothing is streaming or listening, the field is
/// empty, the pointer isn't on it, AI Settings is closed and it isn't being
/// dragged. Every change to that, and anything that happens on the pill,
/// starts the wait again from the top, so a fresh answer always gets the
/// whole delay to be read.
@MainActor
final class IdleCollapse {
    /// How long a quiet pill waits before turning into the ball.
    static let delay: TimeInterval = 25

    /// Runs `action` after a delay; returns a way to cancel it.
    typealias Schedule = @MainActor (TimeInterval, @escaping @MainActor () -> Void) -> @MainActor () -> Void

    /// What keeps the pill open.
    struct Signals: Equatable {
        /// The pill is out (not hidden in the notch, not the ball).
        var isOpen = false
        /// Thinking, answering or listening.
        var isBusy = false
        /// Something is typed in the field.
        var hasDraft = false
        /// The pointer is over the pill.
        var hovering = false
        var settingsOpen = false
        var dragging = false

        var isQuiet: Bool { isOpen && !isBusy && !hasDraft && !hovering && !settingsOpen && !dragging }
    }

    let delay: TimeInterval
    var collapse: @MainActor () -> Void
    var signals = Signals() {
        didSet { if signals != oldValue { restart() } }
    }

    private let schedule: Schedule
    private var cancel: (@MainActor () -> Void)?

    init(delay: TimeInterval = IdleCollapse.delay, schedule: @escaping Schedule = IdleCollapse.sleeping,
         collapse: @escaping @MainActor () -> Void = {}) {
        self.delay = delay
        self.schedule = schedule
        self.collapse = collapse
    }

    /// Whether the wait is running.
    var isCounting: Bool { cancel != nil }

    /// Something happened on the pill: wait the whole delay again.
    func nudge() {
        restart()
    }

    private func restart() {
        cancel?()
        cancel = nil
        guard signals.isQuiet else { return }
        cancel = schedule(delay) { [weak self] in
            guard let self else { return }
            self.cancel = nil
            if self.signals.isQuiet { self.collapse() }
        }
    }

    /// The app's timer: one sleeping task, nothing while nothing waits.
    static func sleeping(_ seconds: TimeInterval, _ action: @escaping @MainActor () -> Void) -> @MainActor () -> Void {
        let task = Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            action()
        }
        return { task.cancel() }
    }
}
