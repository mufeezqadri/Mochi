import Foundation
import Testing
@testable import Mochi

/// The answer appears word by word, at a short cadence, and never lags
/// more than a moment behind what the brain has sent. Time is passed in.
@Suite("Answer reveal")
struct PillRevealTests {
    let t0 = Date(timeIntervalSinceReferenceDate: 5_000)

    private func same(_ a: Date, _ b: Date) -> Bool { abs(a.timeIntervalSince(b)) < 1e-9 }

    private func words(_ count: Int) -> String {
        (1...count).map { "w\($0)" }.joined(separator: " ")
    }

    @Test func revealsAWordEvery25Milliseconds() {
        var reveal = StreamReveal()
        reveal.update(to: words(20), at: t0)
        #expect(reveal.visibleWords(at: t0) == 0)
        #expect(reveal.visibleWords(at: t0.addingTimeInterval(0.025)) == 1)
        #expect(reveal.visibleWords(at: t0.addingTimeInterval(0.126)) == 5)
        #expect(reveal.visibleText(at: t0.addingTimeInterval(0.126)) == "w1 w2 w3 w4 w5")
        // 20 words × 25ms.
        #expect(reveal.visibleWords(at: t0.addingTimeInterval(0.49)) < 20)
        #expect(reveal.visibleText(at: t0.addingTimeInterval(0.5)) == words(20))
        #expect(same(reveal.finish, t0.addingTimeInterval(0.5)))
    }

    @Test func aLongAnswerArrivingAtOnceFinishesWithin1point2Seconds() {
        var reveal = StreamReveal()
        reveal.update(to: words(300), at: t0)
        #expect(reveal.finish.timeIntervalSince(t0) <= 1.2 + 1e-9)
        #expect(reveal.visibleText(at: t0.addingTimeInterval(1.2)) == words(300))
        // Still word by word, just faster: half way at about half the time.
        let half = reveal.visibleWords(at: t0.addingTimeInterval(0.6))
        #expect(half > 120 && half < 180)
    }

    @Test func streamedChunksCarryOnFromWhatsShown() {
        var reveal = StreamReveal()
        reveal.update(to: words(10), at: t0)
        let later = t0.addingTimeInterval(0.1)
        #expect(reveal.visibleWords(at: later) == 4)
        // The brain sends the whole answer so far each time.
        reveal.update(to: words(30), at: later)
        #expect(reveal.visibleWords(at: later) == 4)
        // 26 more words at the normal cadence.
        #expect(reveal.visibleWords(at: later.addingTimeInterval(0.25)) == 14)
        #expect(same(reveal.finish, later.addingTimeInterval(26 * 0.025)))
    }

    @Test func aBacklogNeverTakesLongerThanTheCap() {
        var reveal = StreamReveal()
        reveal.update(to: words(10), at: t0)
        let later = t0.addingTimeInterval(0.05)
        reveal.update(to: words(400), at: later)
        #expect(reveal.finish.timeIntervalSince(later) <= 1.2 + 1e-9)
    }

    @Test func keepsTheTextsOwnSpacingAndLineBreaks() {
        var reveal = StreamReveal()
        let text = "One,  two.\n\nThree **four** five"
        reveal.update(to: text, at: t0)
        #expect(reveal.visibleText(at: t0.addingTimeInterval(0.05)) == "One,  two.")
        #expect(reveal.visibleText(at: t0.addingTimeInterval(0.075)) == "One,  two.\n\nThree")
        #expect(reveal.visibleText(at: t0.addingTimeInterval(10)) == text)
    }

    @Test func aDifferentAnswerStartsOver() {
        var reveal = StreamReveal()
        reveal.update(to: words(5), at: t0)
        let later = t0.addingTimeInterval(1)
        #expect(reveal.visibleWords(at: later) == 5)
        reveal.update(to: "Something else entirely", at: later)
        #expect(reveal.visibleWords(at: later) == 0)
        #expect(reveal.visibleText(at: later.addingTimeInterval(0.075)) == "Something else entirely")
        reveal.update(to: "", at: later)
        #expect(reveal.visibleText(at: later.addingTimeInterval(1)) == "")
    }

    @Test func anAnswerAlreadyOnShowIsntReplayed() {
        // A finished answer shown again (the pill reopened from the ball) appears whole.
        let reveal = StreamReveal(showing: words(50))
        #expect(reveal.visibleText(at: .distantPast) == words(50))
        #expect(reveal.isComplete(at: .distantPast))
    }

    @Test func completeOnceEverythingIsShown() {
        var reveal = StreamReveal()
        reveal.update(to: words(4), at: t0)
        #expect(!reveal.isComplete(at: t0.addingTimeInterval(0.05)))
        #expect(reveal.isComplete(at: t0.addingTimeInterval(0.1)))
    }
}

/// The model keeps the reveal, timed by its own clock, as chunks arrive.
@MainActor
@Suite("Answer reveal in the pill")
struct PillModelRevealTests {
    let scratch = ScratchDefaults()

    @Test func chunksRevealFromWhenTheyArrive() async {
        let brain = ControlledBrain()
        let settings = PillSettings(defaults: scratch.defaults, secrets: MemorySecretStore("k"))
        let model = PillModel(settings: settings, appleStatus: { .unsupported }, makeBrain: { _, _ in brain })
        let clock = TestClock()
        model.now = { clock.now }
        model.ask("q")
        #expect(await waitUntil { brain.calls.count == 1 })
        brain.send("one two three four")
        #expect(await waitUntil { model.answer == "one two three four" })
        #expect(model.reveal.visibleText(at: clock.now) == "")
        #expect(model.reveal.visibleText(at: clock.now.addingTimeInterval(0.05)) == "one two")
        clock.advance(0.05)
        brain.send("one two three four five six")
        #expect(await waitUntil { model.answer == "one two three four five six" })
        // Carries on from the two words on show.
        #expect(model.reveal.visibleText(at: clock.now) == "one two")
        #expect(model.reveal.visibleText(at: clock.now.addingTimeInterval(0.1)) == "one two three four five six")
        scratch.tearDown()
    }

    @Test func aNewQuestionClearsTheReveal() async {
        let brain = ControlledBrain()
        let settings = PillSettings(defaults: scratch.defaults, secrets: MemorySecretStore("k"))
        let model = PillModel(settings: settings, appleStatus: { .unsupported }, makeBrain: { _, _ in brain })
        model.ask("q")
        #expect(await waitUntil { brain.calls.count == 1 })
        brain.send("an answer")
        brain.finish()
        #expect(await waitUntil { model.phase == .idle })
        model.ask("another")
        #expect(model.reveal.text.isEmpty)
        model.close()
        #expect(model.reveal == StreamReveal())
        scratch.tearDown()
    }
}
