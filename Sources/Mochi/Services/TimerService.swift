import AppKit
import Observation

/// One countdown. Uses end-date math: a running timer stores the instant it ends,
/// so the value is exact no matter how often (or rarely) the UI samples it.
struct NotchTimer: Identifiable, Equatable, Sendable {
    enum State: Equatable, Sendable {
        case running(end: Date)
        case paused(remaining: TimeInterval)
        case finished(at: Date)
    }

    let id: UUID
    let total: TimeInterval
    var state: State

    func remaining(at date: Date) -> TimeInterval {
        switch state {
        case .running(let end): max(0, end.timeIntervalSince(date))
        case .paused(let r): r
        case .finished: 0
        }
    }

    /// 0 at start, 1 when done.
    func progress(at date: Date) -> Double {
        guard total > 0 else { return 1 }
        return min(1, max(0, 1 - remaining(at: date) / total))
    }

    var isRunning: Bool { if case .running = state { true } else { false } }
    var isPaused: Bool { if case .paused = state { true } else { false } }
    var isFinished: Bool { if case .finished = state { true } else { false } }
}

@MainActor
@Observable
final class TimerService {
    static let presets: [TimeInterval] = [60, 300, 600, 1500]
    static let maxDuration: TimeInterval = 99 * 60

    private(set) var timers: [NotchTimer] = []
    /// Duration the custom dial/stepper will start with.
    var customDuration: TimeInterval = 15 * 60

    /// Called once when a timer reaches zero.
    @ObservationIgnored var onFinish: ((NotchTimer) -> Void)?
    /// Called when a timer starts (not when one resumes).
    @ObservationIgnored var onStart: ((NotchTimer) -> Void)?
    @ObservationIgnored var playsSound = true
    @ObservationIgnored private var wakeTask: Task<Void, Never>?
    /// The clock every start/pause/resume/finish reads. Injectable for tests.
    let now: @MainActor () -> Date
    /// How long a finished timer lingers (showing "Done") before it clears.
    @ObservationIgnored var finishedLinger: Duration = .seconds(6)

    init(now: @escaping @MainActor () -> Date = { Date() }) {
        self.now = now
    }

    // MARK: Derived

    /// The timer the wings and primary UI should show: running first, then paused.
    var primary: NotchTimer? {
        timers.first(where: \.isRunning) ?? timers.first(where: \.isPaused)
    }
    var isRunning: Bool { timers.contains(where: \.isRunning) }
    /// True while any timer is running or paused (wings should stay visible).
    var isActive: Bool { primary != nil }

    func remaining(at date: Date) -> TimeInterval { primary?.remaining(at: date) ?? 0 }
    func progress(at date: Date) -> Double { primary?.progress(at: date) ?? 0 }

    // MARK: Control

    @discardableResult
    func start(_ duration: TimeInterval) -> UUID {
        let d = min(max(1, duration), Self.maxDuration)
        let t = NotchTimer(id: UUID(), total: d, state: .running(end: now().addingTimeInterval(d)))
        timers.removeAll(where: \.isFinished)
        timers.append(t)
        schedule()
        onStart?(t)
        return t.id
    }

    func pause(_ id: UUID) {
        guard let i = index(id), case .running(let end) = timers[i].state else { return }
        timers[i].state = .paused(remaining: max(0, end.timeIntervalSince(now())))
        schedule()
    }

    func resume(_ id: UUID) {
        guard let i = index(id), case .paused(let r) = timers[i].state else { return }
        timers[i].state = .running(end: now().addingTimeInterval(r))
        schedule()
    }

    func toggle(_ id: UUID) {
        guard let t = timers.first(where: { $0.id == id }) else { return }
        t.isRunning ? pause(id) : resume(id)
    }

    func cancel(_ id: UUID) {
        timers.removeAll { $0.id == id }
        schedule()
    }

    func cancelAll() {
        timers.removeAll()
        schedule()
    }

    func adjustCustom(by delta: TimeInterval) {
        customDuration = min(max(60, customDuration + delta), Self.maxDuration)
    }

    // MARK: Finish scheduling (one sleeping task aimed at the earliest end date)

    private func index(_ id: UUID) -> Int? { timers.firstIndex { $0.id == id } }

    private func schedule() {
        wakeTask?.cancel()
        let ends = timers.compactMap { t -> Date? in
            if case .running(let e) = t.state { e } else { nil }
        }
        guard let next = ends.min() else { wakeTask = nil; return }
        let wait = max(0, next.timeIntervalSince(now()))
        wakeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            self?.sweep()
        }
    }

    private func sweep() {
        let date = now()
        var done: [NotchTimer] = []
        for i in timers.indices {
            if case .running(let end) = timers[i].state, end <= date.addingTimeInterval(0.05) {
                timers[i].state = .finished(at: date)
                done.append(timers[i])
            }
        }
        schedule()
        for t in done {
            if playsSound { Self.chime() }
            onFinish?(t)
        }
        // Finished timers linger briefly so the UI can show "Done", then clear.
        if !done.isEmpty {
            let ids = done.map(\.id)
            let linger = finishedLinger
            Task { [weak self] in
                try? await Task.sleep(for: linger)
                self?.timers.removeAll { ids.contains($0.id) && $0.isFinished }
            }
        }
    }

    private static func chime() {
        (NSSound(named: "Glass") ?? NSSound(named: "Ping"))?.play()
    }
}
