import AppKit
import Foundation
import Testing
@testable import Mochi

/// The pill is keyboard-first: every shortcut's effect, at the model level.
@MainActor
@Suite("Pill keyboard")
struct PillKeyboardTests {
    let scratch = ScratchDefaults()

    private func make() -> (PillModel, ControlledBrain, Copied) {
        let brain = ControlledBrain()
        let settings = PillSettings(defaults: scratch.defaults, secrets: MemorySecretStore("k"))
        let model = PillModel(settings: settings, appleStatus: { .unsupported }, makeBrain: { kind, _ in
            kind == brain.kind ? brain : nil
        }, handOff: { _, _ in true })
        let copied = Copied()
        model.copyText = { copied.texts.append($0) }
        return (model, brain, copied)
    }

    @MainActor final class Copied {
        var texts: [String] = []
    }

    /// Asks `question` and lets the answer arrive in full.
    private func converse(_ model: PillModel, _ brain: ControlledBrain, _ question: String, answer: String) async {
        model.draft = question
        #expect(model.handle(.send) == .handled)
        #expect(await waitUntil { brain.calls.count >= 1 })
        brain.send(answer)
        brain.finish()
        #expect(await waitUntil { model.phase == .idle && model.answer == answer })
    }

    @Test func returnSends() async {
        let (model, brain, _) = make()
        model.draft = "Cat names?"
        #expect(model.handle(.send) == .handled)
        #expect(model.question == "Cat names?")
        #expect(model.phase == .thinking)
        #expect(model.draft.isEmpty)
        #expect(await waitUntil { brain.calls.map(\.question) == ["Cat names?"] })
        scratch.tearDown()
    }

    @Test func returnOnAnEmptyFieldDoesNothing() {
        let (model, brain, _) = make()
        #expect(model.handle(.send) == .handled)
        #expect(model.phase == .idle)
        #expect(model.question.isEmpty)
        #expect(brain.calls.isEmpty)
        scratch.tearDown()
    }

    @Test func shiftReturnStartsANewLineWithoutSending() {
        let (model, brain, _) = make()
        model.draft = "first line"
        #expect(model.handle(.newline) == .insertNewline)
        #expect(model.phase == .idle)
        #expect(model.question.isEmpty)
        #expect(brain.calls.isEmpty)
        scratch.tearDown()
    }

    @Test func commandCCopiesTheAnswerWhenNothingIsSelected() async {
        let (model, brain, copied) = make()
        await converse(model, brain, "q", answer: "The answer.")
        #expect(model.handle(.copy, fieldHasSelection: false) == .handled)
        #expect(copied.texts == ["The answer."])
        scratch.tearDown()
    }

    @Test func commandCCopiesTheSelectionWhenThereIsOne() async {
        let (model, brain, copied) = make()
        await converse(model, brain, "q", answer: "The answer.")
        model.draft = "some typed words"
        #expect(model.handle(.copy, fieldHasSelection: true) == .pass)
        #expect(copied.texts.isEmpty)
        scratch.tearDown()
    }

    @Test func commandCWithoutAnAnswerIsLeftToTheField() async {
        let (model, brain, copied) = make()
        #expect(model.handle(.copy) == .pass)
        model.draft = "q"
        _ = model.handle(.send)
        #expect(await waitUntil { brain.calls.count == 1 })
        brain.send("Half")
        #expect(await waitUntil { model.phase == .answering })
        // Not while it's still coming.
        #expect(model.handle(.copy) == .pass)
        #expect(copied.texts.isEmpty)
        scratch.tearDown()
    }

    @Test func upArrowInAnEmptyFieldRecallsTheLastQuestion() async {
        let (model, brain, _) = make()
        #expect(model.handle(.recall) == .pass)
        await converse(model, brain, "Cat names?", answer: "Mochi")
        #expect(model.draft.isEmpty)
        #expect(model.handle(.recall) == .handled)
        #expect(model.draft == "Cat names?")
        scratch.tearDown()
    }

    @Test func upArrowInATypedFieldMovesTheCursorInstead() async {
        let (model, brain, _) = make()
        await converse(model, brain, "Cat names?", answer: "Mochi")
        model.draft = "line one\nline two"
        #expect(model.handle(.recall) == .pass)
        #expect(model.draft == "line one\nline two")
        scratch.tearDown()
    }

    @Test func recallSkipsOneShotActions() async {
        let (model, brain, _) = make()
        await converse(model, brain, "Typed question", answer: "A")
        model.attach("Some copied text")
        #expect(model.handle(.action(1)) == .handled)
        #expect(model.question == "Summarize")
        #expect(model.handle(.recall) == .handled)
        #expect(model.draft == "Typed question")
        scratch.tearDown()
    }

    @Test func escapeClearsTheFieldThenCloses() {
        let (model, _, _) = make()
        model.draft = "half typed"
        #expect(model.handle(.escape) == .handled)
        #expect(model.draft.isEmpty)
        #expect(model.handle(.escape) == .close)
        scratch.tearDown()
    }

    @Test func commandNumbersRunTheActionsOnAttachedText() async {
        let titles = ["Summarize", "Explain", "Translate", "Fix Grammar"]
        for (index, title) in titles.enumerated() {
            let (model, brain, _) = make()
            model.attach("Some copied text")
            #expect(model.handle(.action(index + 1)) == .handled)
            #expect(model.question == title)
            #expect(await waitUntil { brain.calls.count == 1 })
            #expect(brain.calls[0].question.contains("Some copied text"))
        }
        scratch.tearDown()
    }

    @Test func commandNumbersDoNothingWithoutAttachedText() {
        let (model, brain, _) = make()
        for index in 1...4 {
            #expect(model.handle(.action(index)) == .pass)
        }
        #expect(model.question.isEmpty)
        #expect(model.phase == .idle)
        #expect(brain.calls.isEmpty)
        scratch.tearDown()
    }

    @Test func commandKOpensTheBrainMenu() {
        let (model, _, _) = make()
        #expect(model.handle(.brainMenu) == .openBrainMenu)
        scratch.tearDown()
    }

    @Test func windowControlsHaveShortcuts() {
        let (model, _, _) = make()
        #expect(model.handle(.settings) == .openSettings)
        #expect(model.handle(.minimize) == .minimize)
        #expect(model.handle(.close) == .close)
        scratch.tearDown()
    }

    @Test func typingWithAnInputMethodKeepsItsKeys() {
        // Return confirms a Japanese or Chinese composition; it mustn't send.
        let (model, brain, _) = make()
        model.draft = "にほ"
        for key in [PillKey.send, .newline, .escape, .recall] {
            #expect(model.handle(key, composing: true) == .pass)
        }
        #expect(model.draft == "にほ")
        #expect(brain.calls.isEmpty)
        scratch.tearDown()
    }

    @Test func theActionBarAppearsOnlyOnceThereIsAnAnswer() async {
        let (model, brain, _) = make()
        #expect(!model.showsActionBar)
        model.draft = "q"
        _ = model.handle(.send)
        #expect(!model.showsActionBar)
        #expect(await waitUntil { brain.calls.count == 1 })
        brain.send("Some")
        #expect(await waitUntil { model.showsActionBar })
        brain.finish()
        #expect(await waitUntil { model.phase == .idle })
        #expect(model.showsActionBar)
        model.close()
        #expect(!model.showsActionBar)
        scratch.tearDown()
    }
}

@Suite("Pill key events")
struct PillKeyEventTests {
    private func key(_ code: Int, _ characters: String, _ flags: NSEvent.ModifierFlags = []) -> PillKey? {
        PillKey(keyCode: UInt16(code), characters: characters, modifiers: flags)
    }

    @Test func returnSendsAndShiftOrOptionReturnBreaksTheLine() {
        #expect(key(36, "\r") == .send)
        #expect(key(76, "\u{3}") == .send)
        #expect(key(36, "\r", .shift) == .newline)
        #expect(key(36, "\r", .option) == .newline)
    }

    @Test func plainKeys() {
        #expect(key(53, "\u{1b}") == .escape)
        #expect(key(126, "\u{F700}", [.numericPad, .function]) == .recall)
        // Option-up and friends belong to the field.
        #expect(key(126, "\u{F700}", [.numericPad, .function, .option]) == nil)
        // Ordinary typing is never a shortcut.
        #expect(key(8, "c") == nil)
        #expect(key(18, "1") == nil)
    }

    @Test func commandShortcuts() {
        #expect(key(8, "c", .command) == .copy)
        #expect(key(40, "k", .command) == .brainMenu)
        #expect(key(43, ",", .command) == .settings)
        #expect(key(46, "m", .command) == .minimize)
        #expect(key(13, "w", .command) == .close)
        #expect(key(18, "1", .command) == .action(1))
        #expect(key(21, "4", .command) == .action(4))
        #expect(key(23, "5", .command) == nil)
        // Other modifiers on top: not ours.
        #expect(key(8, "c", [.command, .shift]) == nil)
        #expect(key(8, "c", [.command, .option]) == nil)
    }

    @Test func capsLockDoesntGetInTheWay() {
        #expect(key(8, "c", [.command, .capsLock]) == .copy)
        #expect(key(36, "\r", .capsLock) == .send)
    }
}

@MainActor
@Suite("Pill brain menu")
struct PillBrainMenuTests {
    let scratch = ScratchDefaults()

    @Test func listsTheBrainsOnOfferWithTheChoiceTicked() {
        let settings = PillSettings(defaults: scratch.defaults, secrets: MemorySecretStore("k"))
        let model = PillModel(settings: settings, appleStatus: { .ready }, makeBrain: { _, _ in nil })
        #expect(model.brainMenu.map(\.title) == ["Automatic", "Apple Intelligence (on this Mac)", "Gemini (sent to Google)", "Local LLM (your server)"])
        #expect(model.brainMenu.map(\.checked) == [true, false, false, false])
        model.choose(.gemini)
        #expect(model.brainMenu.map(\.checked) == [false, false, true, false])
        scratch.tearDown()
    }

    @Test func hidesApplesModelWhereItsUnsupported() {
        let settings = PillSettings(defaults: scratch.defaults, secrets: MemorySecretStore("k"))
        let model = PillModel(settings: settings, appleStatus: { .unsupported }, makeBrain: { _, _ in nil })
        #expect(model.brainMenu.map(\.preference) == [.automatic, .gemini, .local])
        scratch.tearDown()
    }
}
