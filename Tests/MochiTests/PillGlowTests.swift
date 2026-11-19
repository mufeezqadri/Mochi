import Foundation
import Testing
@testable import Mochi

/// The rim glow says what the pill is doing: breathing with your voice,
/// a highlight going round while it thinks, steady while it answers.
@MainActor
@Suite("Pill glow")
struct PillGlowTests {
    let scratch = ScratchDefaults()

    private func make(listener: FakeListener) -> (PillModel, ControlledBrain) {
        let brain = ControlledBrain()
        let settings = PillSettings(defaults: scratch.defaults, secrets: MemorySecretStore("k"))
        let model = PillModel(settings: settings, appleStatus: { .unsupported }, makeBrain: { kind, _ in
            kind == brain.kind ? brain : nil
        }, listener: listener, handOff: { _, _ in true })
        return (model, brain)
    }

    @Test func followsListeningThinkingAnsweringAndRest() async {
        let listener = FakeListener(access: .granted)
        let (model, brain) = make(listener: listener)
        #expect(model.glow == .none)

        model.holdBegan()
        #expect(model.glow == .listening(level: 0))
        listener.hear(level: 0.6)
        #expect(model.glow == .listening(level: 0.6))
        listener.say("cat names")
        listener.hear(level: 0.2)
        #expect(model.glow == .listening(level: 0.2))

        model.holdEnded()
        #expect(await waitUntil { model.glow == .thinking })
        #expect(await waitUntil { brain.calls.count == 1 })
        brain.send("Mochi")
        #expect(await waitUntil { model.glow == .answering })
        brain.finish()
        #expect(await waitUntil { model.glow == .none })
        scratch.tearDown()
    }

    @Test func theLevelOnlyCountsWhileListening() async {
        let listener = FakeListener(access: .granted)
        let (model, _) = make(listener: listener)
        model.holdBegan()
        listener.hear(level: 0.9)
        model.close()
        #expect(model.glow == .none)
        #expect(model.micLevel == 0)
        // A late level reading after closing changes nothing.
        listener.hear(level: 0.7)
        #expect(model.micLevel == 0)
        scratch.tearDown()
    }

    @Test func levelsAreKeptInRange() {
        let listener = FakeListener(access: .granted)
        let (model, _) = make(listener: listener)
        model.holdBegan()
        listener.hear(level: 3)
        #expect(model.glow == .listening(level: 1))
        listener.hear(level: -1)
        #expect(model.glow == .listening(level: 0))
        scratch.tearDown()
    }

    @Test func eachStateHasItsLook() {
        let quiet = PillGlow.listening(level: 0).look(reduceMotion: false)
        let loud = PillGlow.listening(level: 1).look(reduceMotion: false)
        #expect(loud.opacity > quiet.opacity)
        #expect(loud.radius > quiet.radius)
        #expect(!quiet.travels && !quiet.shimmers)

        let thinking = PillGlow.thinking.look(reduceMotion: false)
        #expect(thinking.travels)
        #expect(thinking.shimmers)

        let answering = PillGlow.answering.look(reduceMotion: false)
        #expect(!answering.travels && !answering.shimmers)
        #expect(answering.opacity > 0)

        #expect(PillGlow.none.look(reduceMotion: false).opacity == 0)
        #expect(!PillGlow.none.look(reduceMotion: false).animates)
    }

    @Test func reduceMotionHoldsEveryStateStill() {
        let quiet = PillGlow.listening(level: 0.1).look(reduceMotion: true)
        let loud = PillGlow.listening(level: 0.9).look(reduceMotion: true)
        #expect(quiet == loud)
        #expect(quiet.opacity > 0)
        let thinking = PillGlow.thinking.look(reduceMotion: true)
        #expect(!thinking.travels && !thinking.shimmers)
        #expect(thinking.opacity > 0)
        for glow in [PillGlow.none, .listening(level: 0.5), .thinking, .answering] {
            #expect(!glow.look(reduceMotion: true).animates)
        }
    }

    @Test func onlyThinkingNeedsFrames() {
        // Listening follows the level with springs; only the travelling
        // highlight needs a running timeline. An idle pill draws nothing.
        #expect(PillGlow.thinking.look(reduceMotion: false).animates)
        #expect(!PillGlow.listening(level: 0.5).look(reduceMotion: false).animates)
        #expect(!PillGlow.answering.look(reduceMotion: false).animates)
    }
}

@Suite("Microphone level")
struct MicLevelTests {
    @Test func silenceIsZeroAndALoudVoiceIsFull() {
        #expect(MicLevel.level(rms: 0) == 0)
        #expect(MicLevel.level(rms: 0.0001) == 0)
        #expect(MicLevel.level(rms: 0.32) == 1)
        #expect(MicLevel.level(rms: 1) == 1)
    }

    @Test func aNormalVoiceSitsInTheMiddle() {
        let speaking = MicLevel.level(rms: 0.03)
        #expect(speaking > 0.3 && speaking < 0.7)
    }

    @Test func louderIsNeverLower() {
        var previous = 0.0
        for step in 0...200 {
            let level = MicLevel.level(rms: Float(step) / 200)
            #expect(level >= previous)
            previous = level
        }
    }

    @Test func rmsOfASquareWaveIsItsAmplitude() {
        let samples: [Float] = (0..<512).map { $0 % 2 == 0 ? 0.25 : -0.25 }
        let rms = samples.withUnsafeBufferPointer { MicLevel.rms($0) }
        #expect(abs(rms - 0.25) < 0.0001)
        #expect([Float]().withUnsafeBufferPointer { MicLevel.rms($0) } == 0)
    }
}
