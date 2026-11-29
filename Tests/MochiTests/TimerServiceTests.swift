import Foundation
import Testing
@testable import Mochi

@Suite("NotchTimer value maths")
struct NotchTimerTests {
    let start = Date(timeIntervalSinceReferenceDate: 1_000)

    @Test("Running: remaining counts down, progress rises, both clamp")
    func running() {
        let t = NotchTimer(id: UUID(), total: 300, state: .running(end: start.addingTimeInterval(300)))
        #expect(t.remaining(at: start) == 300)
        #expect(t.progress(at: start) == 0)
        #expect(t.remaining(at: start.addingTimeInterval(100)) == 200)
        #expect(abs(t.progress(at: start.addingTimeInterval(100)) - 1.0 / 3.0) < 1e-12)
        #expect(t.remaining(at: start.addingTimeInterval(1_000)) == 0)
        #expect(t.progress(at: start.addingTimeInterval(1_000)) == 1)
        // Before the start (clock skew) progress never goes negative.
        #expect(t.progress(at: start.addingTimeInterval(-50)) == 0)
        #expect(t.isRunning && !t.isPaused && !t.isFinished)
    }

    @Test("Paused: remaining is frozen")
    func paused() {
        let t = NotchTimer(id: UUID(), total: 100, state: .paused(remaining: 40))
        #expect(t.remaining(at: start) == 40)
        #expect(t.remaining(at: start.addingTimeInterval(10_000)) == 40)
        #expect(abs(t.progress(at: start) - 0.6) < 1e-12)
        #expect(t.isPaused)
    }

    @Test("Finished: zero remaining, full progress")
    func finished() {
        let t = NotchTimer(id: UUID(), total: 100, state: .finished(at: start))
        #expect(t.remaining(at: start) == 0)
        #expect(t.progress(at: start) == 1)
        #expect(t.isFinished)
    }

    @Test("A zero-length timer reads as done")
    func zeroTotal() {
        let t = NotchTimer(id: UUID(), total: 0, state: .paused(remaining: 0))
        #expect(t.progress(at: start) == 1)
    }
}

@Suite("TimerService")
@MainActor
struct TimerServiceTests {
    let clock = TestClock()
    let service: TimerService

    init() {
        let clock = self.clock
        service = TimerService(now: { clock.now })
        service.playsSound = false
    }

    @Test("start sets a running timer ending total seconds from now")
    func start() throws {
        let id = service.start(300)
        let t = try #require(service.timers.first)
        #expect(t.id == id)
        #expect(t.total == 300)
        #expect(t.state == .running(end: clock.now.addingTimeInterval(300)))
        #expect(service.isRunning && service.isActive)
        #expect(service.remaining(at: clock.now) == 300)
        clock.advance(75)
        #expect(service.remaining(at: clock.now) == 225)
        #expect(service.progress(at: clock.now) == 0.25)
        service.cancelAll()
    }

    @Test("Durations clamp to 1s...99min", arguments: [
        (0.0, 1.0), (-30, 1), (0.5, 1), (45, 45), (99 * 60, 99 * 60), (10_000, 99 * 60),
    ] as [(Double, Double)])
    func clamp(requested: Double, expected: Double) {
        service.start(requested)
        #expect(service.timers.last?.total == expected)
        service.cancelAll()
    }

    @Test("pause freezes, resume continues from the frozen remainder")
    func pauseResume() {
        let id = service.start(300)
        clock.advance(50)
        service.pause(id)
        #expect(service.timers[0].state == .paused(remaining: 250))
        #expect(!service.isRunning && service.isActive)
        clock.advance(1_000)
        #expect(service.remaining(at: clock.now) == 250)
        service.resume(id)
        #expect(service.timers[0].state == .running(end: clock.now.addingTimeInterval(250)))
        clock.advance(50)
        #expect(service.remaining(at: clock.now) == 200)
        service.cancelAll()
    }

    @Test("pause/resume are no-ops in the wrong state; toggle flips")
    func toggle() {
        let id = service.start(60)
        service.resume(id) // already running
        #expect(service.timers[0].isRunning)
        service.toggle(id)
        #expect(service.timers[0].isPaused)
        service.pause(id) // already paused
        #expect(service.timers[0].isPaused)
        service.toggle(id)
        #expect(service.timers[0].isRunning)
        service.toggle(UUID()) // unknown id
        #expect(service.timers.count == 1)
        service.cancelAll()
    }

    @Test("cancel removes one timer; cancelAll removes all")
    func cancel() {
        let a = service.start(60)
        let b = service.start(120)
        service.cancel(a)
        #expect(service.timers.map(\.id) == [b])
        service.start(30)
        service.cancelAll()
        #expect(service.timers.isEmpty)
        #expect(!service.isActive)
        #expect(service.primary == nil)
        #expect(service.remaining(at: clock.now) == 0)
        #expect(service.progress(at: clock.now) == 0)
    }

    @Test("primary prefers a running timer over a paused one")
    func primary() {
        let paused = service.start(600)
        service.pause(paused)
        #expect(service.primary?.id == paused)
        let running = service.start(60)
        #expect(service.primary?.id == running)
        service.pause(running)
        #expect(service.primary?.id == paused) // first paused in order
        service.cancelAll()
    }

    @Test("Finishing fires onFinish exactly once, then the timer clears")
    func finish() async {
        service.finishedLinger = .milliseconds(250)
        var finished: [NotchTimer] = []
        service.onFinish = { finished.append($0) }

        let id = service.start(60)
        clock.advance(61)
        // Any reschedule (here a second, long timer) aims at the earliest end,
        // which is already in the past on the injected clock.
        let other = service.start(600)

        #expect(await waitUntil { finished.count == 1 })
        #expect(finished.first?.id == id)
        #expect(finished.first?.isFinished == true)
        #expect(service.timers.first { $0.id == id }?.isFinished == true)
        #expect(service.primary?.id == other)

        #expect(await waitUntil { !service.timers.contains { $0.id == id } })
        #expect(finished.count == 1)
        #expect(service.timers.map(\.id) == [other])
        service.cancelAll()
    }

    @Test("A paused timer never finishes")
    func pausedDoesNotFinish() async {
        var fired = 0
        service.onFinish = { _ in fired += 1 }
        let id = service.start(10)
        service.pause(id)
        clock.advance(1_000)
        service.start(600) // reschedule
        try? await Task.sleep(for: .milliseconds(100))
        #expect(fired == 0)
        #expect(service.timers.first { $0.id == id }?.isPaused == true)
        service.cancelAll()
    }

    @Test("A cancelled timer never finishes")
    func cancelledDoesNotFinish() async {
        var fired = 0
        service.onFinish = { _ in fired += 1 }
        let id = service.start(10)
        clock.advance(20)
        service.cancel(id) // reschedules with nothing running
        try? await Task.sleep(for: .milliseconds(100))
        #expect(fired == 0)
    }

    @Test("Starting a new timer clears finished ones")
    func startClearsFinished() async {
        service.finishedLinger = .seconds(30)
        let id = service.start(5)
        clock.advance(10)
        service.start(600)
        #expect(await waitUntil { service.timers.first { $0.id == id }?.isFinished == true })
        service.start(60)
        #expect(!service.timers.contains { $0.id == id })
        service.cancelAll()
    }

    @Test("Presets are sorted, positive and within the max")
    func presets() {
        #expect(TimerService.presets == TimerService.presets.sorted())
        #expect(TimerService.presets.allSatisfy { $0 > 0 && $0 <= TimerService.maxDuration })
        #expect(TimerService.presets.contains(60))
        #expect(TimerService.maxDuration == 99 * 60)
    }

    @Test("Custom duration adjusts in steps and clamps to 1...99 min")
    func custom() {
        #expect(service.customDuration == 15 * 60)
        service.adjustCustom(by: 60)
        #expect(service.customDuration == 16 * 60)
        service.adjustCustom(by: -10_000)
        #expect(service.customDuration == 60)
        service.adjustCustom(by: 1_000_000)
        #expect(service.customDuration == TimerService.maxDuration)
        let id = service.start(service.customDuration)
        #expect(service.timers.first { $0.id == id }?.total == TimerService.maxDuration)
        service.cancelAll()
    }
}
