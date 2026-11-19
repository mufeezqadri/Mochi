import AppKit
import Carbon.HIToolbox
import Foundation
import Testing
@testable import Mochi

private let english = "The quick brown fox jumps over the lazy dog, and then it walks back home through the quiet forest."
private let spanish = "El rápido zorro marrón salta sobre el perro perezoso y luego vuelve a casa por el bosque tranquilo."
private let urdu = "یہ ایک سادہ سا جملہ ہے جو اردو زبان میں لکھا گیا ہے اور اس کا مطلب بہت آسان ہے۔"

@Suite("Clipboard AI prompts")
struct ClipboardAIPromptTests {
    @Test func everyActionDelimitsTheTextAndGivesAnInstruction() {
        let text = "Meeting moved to Thursday."
        let expectations: [(ClipboardAIAction, String)] = [
            (.summarize, "Summarize"), (.explain, "Explain"), (.translate(), "Translate"),
            (.fixGrammar, "Fix the spelling and grammar"), (.ask("When is it?"), "When is it?"),
        ]
        for (action, phrase) in expectations {
            let prompt = action.prompt(for: text, preferredLanguages: ["en-US"])
            #expect(prompt.contains(phrase), "\(action)")
            #expect(prompt.contains("<<<COPIED TEXT\n\(text)\nCOPIED TEXT>>>"), "\(action)")
            #expect(!prompt.contains("only the first"), "\(action)")
        }
    }

    @Test func longTextIsCappedWithANote() {
        let text = String(repeating: "a", count: ClipboardAIAction.characterCap) + "TAIL"
        let prompt = ClipboardAIAction.summarize.prompt(for: text)
        #expect(!prompt.contains("TAIL"))
        #expect(prompt.contains(String(repeating: "a", count: ClipboardAIAction.characterCap)))
        #expect(prompt.contains("only the first \(ClipboardAIAction.characterCap) are shown"))
    }

    @Test func textAtTheCapIsNotTruncated() {
        let text = String(repeating: "b", count: ClipboardAIAction.characterCap)
        let prompt = ClipboardAIAction.explain.prompt(for: text)
        #expect(!prompt.contains("only the first"))
    }

    @Test func translatesNonEnglishIntoEnglish() {
        #expect(ClipboardAIAction.translationTarget(for: spanish, preferredLanguages: ["fr-FR", "en-US"]) == "English")
        #expect(ClipboardAIAction.translationTarget(for: urdu, preferredLanguages: ["fr-FR"]) == "English")
        #expect(ClipboardAIAction.translate().prompt(for: spanish, preferredLanguages: ["fr-FR"]).contains("into English"))
    }

    @Test func translatesEnglishIntoThePreferredLanguage() {
        #expect(ClipboardAIAction.translationTarget(for: english, preferredLanguages: ["en-US", "fr-FR"]) == "French")
        #expect(ClipboardAIAction.translate().prompt(for: english, preferredLanguages: ["ur-PK"]).contains("into Urdu"))
        // Nothing else preferred: English stays English.
        #expect(ClipboardAIAction.translationTarget(for: english, preferredLanguages: ["en-GB"]) == "English")
    }

    @Test func anExplicitTargetWins() {
        let prompt = ClipboardAIAction.translate(to: "German").prompt(for: spanish, preferredLanguages: ["fr-FR"])
        #expect(prompt.contains("into German"))
    }

    @Test func menuActionsAreOneShot() {
        #expect(ClipboardAIAction.menuActions.map(\.title) == ["Summarize", "Explain", "Translate", "Fix Grammar"])
        #expect(ClipboardAIAction.menuActions.allSatisfy { $0.isOneShot })
        #expect(!ClipboardAIAction.ask("x").isOneShot)
    }

    @Test func theAIMenuIsOfferedOnlyForText() {
        #expect(ClipboardAIAction.isOffered(for: .text))
        #expect(!ClipboardAIAction.isOffered(for: .link))
        #expect(!ClipboardAIAction.isOffered(for: .image))
        #expect(!ClipboardAIAction.isOffered(for: .file))
    }

    @Test func attachmentChipShowsFirstLineAndCount() {
        let attachment = PillAttachment(text: "\n  Hello there\nsecond")
        #expect(attachment.firstLine == "Hello there")
        #expect(attachment.characterCount == 21)
    }
}

@MainActor
@Suite("Clipboard AI in the pill")
struct ClipboardAIPillTests {
    let scratch = ScratchDefaults()

    func makeModel(key: String? = "k", brain: ControlledBrain = ControlledBrain()) -> (PillModel, ControlledBrain) {
        let settings = PillSettings(defaults: scratch.defaults, secrets: MemorySecretStore(key))
        let model = PillModel(settings: settings, appleStatus: { .unsupported },
                              makeBrain: { kind, _ in kind == brain.kind ? brain : nil },
                              handOff: { _, _ in true })
        model.copyText = { _ in Issue.record("unexpected pasteboard write") }
        return (model, brain)
    }

    @Test func aOneShotActionProducesTheAnswer() async {
        let (model, brain) = makeModel()
        model.attach("Bonjour tout le monde")
        model.run(.translate(to: "English"))
        #expect(model.question == "Translate")
        #expect(await waitUntil { brain.calls.count == 1 })
        let prompt = brain.calls[0].question
        #expect(prompt.contains("Bonjour tout le monde"))
        #expect(prompt.contains("into English"))
        brain.send("Hello everyone")
        brain.finish()
        #expect(await waitUntil { model.phase == .idle && model.answer == "Hello everyone" })
        #expect(model.history.count == 1)
        scratch.tearDown()
    }

    @Test func attachedContextIsIncludedInATypedQuestion() async {
        let (model, brain) = makeModel()
        model.attach("Invoice #42 is due Friday")
        model.draft = "When is it due?"
        model.submit()
        #expect(model.question == "When is it due?")
        #expect(await waitUntil { brain.calls.count == 1 })
        #expect(brain.calls[0].question.contains("When is it due?"))
        #expect(brain.calls[0].question.contains("Invoice #42 is due Friday"))
        scratch.tearDown()
    }

    @Test func removingTheChipRemovesTheContext() async {
        let (model, brain) = makeModel()
        model.attach("secret context")
        #expect(model.attachment?.text == "secret context")
        model.removeAttachment()
        #expect(model.attachment == nil)
        model.draft = "Plain question"
        model.submit()
        #expect(await waitUntil { brain.calls.count == 1 })
        #expect(brain.calls[0].question == "Plain question")
        scratch.tearDown()
    }

    @Test func closingForgetsTheAttachment() {
        let (model, _) = makeModel()
        model.attach("text")
        model.close()
        #expect(model.attachment == nil)
        scratch.tearDown()
    }

    @Test func blankTextIsNotAttached() {
        let (model, _) = makeModel()
        model.attach("  \n ")
        #expect(model.attachment == nil)
        scratch.tearDown()
    }

    @Test func withoutABrainTheActionShowsSetupAndRetriesOnceSet() async {
        let brain = ControlledBrain()
        let settings = PillSettings(defaults: scratch.defaults, secrets: MemorySecretStore(nil))
        let model = PillModel(settings: settings, appleStatus: { .unsupported },
                              makeBrain: { _, _ in brain }, handOff: { _, _ in true })
        model.attach("Some text")
        model.run(.summarize)
        guard case .setup = model.phase else {
            Issue.record("expected the setup steps, got \(model.phase)")
            return
        }
        #expect(brain.calls.isEmpty)
        #expect(settings.setGeminiKey("key"))
        model.settingsChanged()
        #expect(await waitUntil { brain.calls.count == 1 })
        #expect(brain.calls[0].question.contains("Summarize"))
        #expect(brain.calls[0].question.contains("Some text"))
        scratch.tearDown()
    }

    @Test func brainErrorsShowThroughTheSamePath() async {
        let (model, brain) = makeModel()
        model.attach("Some text")
        model.run(.explain)
        #expect(await waitUntil { brain.calls.count == 1 })
        brain.fail(BrainError.rateLimited)
        #expect(await waitUntil { model.phase == .failed(BrainError.rateLimited.errorDescription!) })
        scratch.tearDown()
    }

    @Test func copyWritesTheAnswerWithoutAddingAClip() async {
        let pasteboard = makePrivatePasteboard()
        let store = ClipboardStore(pasteboard: pasteboard, defaults: scratch.defaults)
        let (model, brain) = makeModel()
        model.copyText = { store.copyText($0) }
        model.attach("teh cat sat")
        model.run(.fixGrammar)
        #expect(await waitUntil { brain.calls.count == 1 })
        brain.send("The cat sat.")
        #expect(await waitUntil { model.answer == "The cat sat." })
        #expect(!model.canCopyAnswer)
        brain.finish()
        #expect(await waitUntil { model.canCopyAnswer })

        model.copyAnswer()
        #expect(pasteboard.string(forType: .string) == "The cat sat.")
        store.poll()
        #expect(store.items.isEmpty)

        // Control: a copy from anyone else is recorded.
        pasteboard.clearContents()
        pasteboard.setString("someone else copied this", forType: .string)
        store.poll()
        #expect(store.items.map(\.text) == ["someone else copied this"])
        scratch.tearDown()
    }

    @Test func currentTextReadsThePasteboard() {
        let pasteboard = makePrivatePasteboard()
        let store = ClipboardStore(pasteboard: pasteboard, defaults: scratch.defaults)
        #expect(store.currentText == nil)
        pasteboard.clearContents()
        pasteboard.setString("  hello \n", forType: .string)
        #expect(store.currentText == "hello")
        scratch.tearDown()
    }

    @Test func askingAboutAnEmptyClipboardSaysSo() {
        let (model, _) = makeModel()
        let flow = PillFlow(model: model, defaults: scratch.defaults)
        flow.askAbout(nil)
        #expect(model.attachment == nil)
        #expect(model.note?.contains("no text") == true)
        scratch.tearDown()
    }

    @Test func askingAboutTextAttachesItAndRunsAOneShot() async {
        let (model, brain) = makeModel()
        let flow = PillFlow(model: model, defaults: scratch.defaults)
        flow.askAbout("copied words")
        #expect(model.attachment?.text == "copied words")
        #expect(model.phase == .idle)
        #expect(brain.calls.isEmpty)
        flow.askAbout("copied words", action: .summarize)
        #expect(await waitUntil { brain.calls.count == 1 })
        scratch.tearDown()
    }
}

@MainActor
@Suite("Clipboard AI shortcut")
struct ClipboardAIShortcutTests {
    let scratch = ScratchDefaults()

    @Test func defaultsToOptionShiftSpaceAndDiffersFromAskAI() {
        let settings = PillSettings(defaults: scratch.defaults, secrets: MemorySecretStore(nil))
        #expect(settings.clipboardShortcut.keyCode == UInt32(kVK_Space))
        #expect(settings.clipboardShortcut.modifiers == UInt32(optionKey | shiftKey))
        #expect(settings.clipboardShortcut.display == "⌥⇧Space")
        #expect(!settings.clipboardShortcut.sameKeys(as: settings.shortcut))
        scratch.tearDown()
    }

    @Test func persistsAChange() {
        let settings = PillSettings(defaults: scratch.defaults, secrets: MemorySecretStore(nil))
        let new = Shortcut(keyCode: UInt32(kVK_ANSI_K), modifiers: UInt32(cmdKey | shiftKey), keyName: "K")
        #expect(settings.setClipboardShortcut(new))
        let again = PillSettings(defaults: scratch.defaults, secrets: MemorySecretStore(nil))
        #expect(again.clipboardShortcut == new)
        #expect(again.shortcut == .askAI)
        scratch.tearDown()
    }

    @Test func settingItEqualToAskAIIsRefused() {
        let settings = PillSettings(defaults: scratch.defaults, secrets: MemorySecretStore(nil))
        let before = settings.clipboardShortcut
        #expect(!settings.setClipboardShortcut(settings.shortcut))
        #expect(settings.clipboardShortcut == before)
        // Without a command, option or control key it can't be global either.
        #expect(!settings.setClipboardShortcut(Shortcut(keyCode: 0, modifiers: UInt32(shiftKey), keyName: "A")))
        scratch.tearDown()
    }
}
