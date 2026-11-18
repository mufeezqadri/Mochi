import Foundation

/// Tells a tap of the shortcut from a hold, from press and release times.
/// Pure: `ShortcutGesture` drives it with a timer, tests with fixed dates.
struct TapHold {
    enum Output: Equatable {
        /// Pressed and released quickly: type a question.
        case tap
        /// Still down after `threshold`: start listening.
        case holdBegan
        /// Released after a hold: send what was heard.
        case holdEnded
    }

    /// How long a press must last to count as a hold.
    static let threshold: TimeInterval = 0.3

    private(set) var pressedAt: Date?
    private(set) var isHolding = false

    /// A key-down. Returns false for a repeat while the key is already down
    /// (some keyboards and Carbon resend presses), which changes nothing.
    mutating func press(at now: Date) -> Bool {
        guard pressedAt == nil else { return false }
        pressedAt = now
        isHolding = false
        return true
    }

    /// The hold timer fired (or any later check): becomes a hold once the
    /// key has been down for `threshold`.
    mutating func check(at now: Date) -> Output? {
        guard let pressedAt, !isHolding, now.timeIntervalSince(pressedAt) >= Self.threshold - 0.001 else { return nil }
        isHolding = true
        return .holdBegan
    }

    /// A key-up. A release without a press (e.g. the shortcut was registered
    /// while held) is ignored.
    mutating func release(at now: Date) -> Output? {
        guard pressedAt != nil else { return nil }
        defer {
            pressedAt = nil
            isHolding = false
        }
        return isHolding ? .holdEnded : .tap
    }
}

/// Runs `TapHold` against the clock for the global shortcut.
@MainActor
final class ShortcutGesture {
    var onTap: (() -> Void)?
    var onHoldBegan: (() -> Void)?
    var onHoldEnded: (() -> Void)?

    private var state = TapHold()
    private var timer: Task<Void, Never>?

    func pressed() {
        guard state.press(at: .now) else { return }
        timer?.cancel()
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(TapHold.threshold))
            guard !Task.isCancelled, let self else { return }
            emit(state.check(at: .now))
        }
    }

    func released() {
        timer?.cancel()
        timer = nil
        // A release that beats the timer but comes late still counts as a hold.
        emit(state.check(at: .now))
        emit(state.release(at: .now))
    }

    private func emit(_ output: TapHold.Output?) {
        switch output {
        case .tap: onTap?()
        case .holdBegan: onHoldBegan?()
        case .holdEnded: onHoldEnded?()
        case nil: break
        }
    }
}
