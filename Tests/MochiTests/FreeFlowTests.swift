import Foundation
import Testing
@testable import Mochi

@Suite("FreeFlow model and first-party history")
@MainActor
final class FreeFlowTests {
    private func apply(
        _ model: FreeFlowModel,
        phase: FreeFlowModel.Phase = .idle,
        message: String? = nil,
        isSetUp: Bool = true,
        accessibility: Bool = true,
        microphone: Bool = true,
        shortcutProblem: String? = nil,
        hold: String = "Fn",
        toggle: String = "⌘ Fn",
        commandMode: Bool = false
    ) {
        model.apply(
            phase: phase, level: 0, startedAt: nil, isToggle: false,
            isCommandMode: commandMode, message: message, isSetUp: isSetUp,
            hasAPIKey: isSetUp, hasAccessibility: accessibility,
            hasMicrophone: microphone, shortcutProblem: shortcutProblem,
            holdShortcut: hold, toggleShortcut: toggle
        )
    }

    @Test("Readiness names the first actionable permission or shortcut issue")
    func readiness() {
        let model = FreeFlowModel()
        apply(model, accessibility: false, microphone: false)
        #expect(model.readinessProblem == "Allow Accessibility")
        apply(model, microphone: false)
        #expect(model.readinessProblem == "Allow microphone")
        apply(model, shortcutProblem: "Input monitoring is off")
        #expect(model.readinessProblem == "Input monitoring is off")
        #expect(model.compactReadinessProblem == "Shortcuts")
        apply(model)
        #expect(model.readinessProblem == nil)
        #expect(model.compactReadinessProblem == nil)
        apply(model, accessibility: false)
        #expect(model.compactReadinessProblem == "Permissions")
        apply(model, microphone: false)
        #expect(model.compactReadinessProblem == "Mic access")
    }

    @Test("The compact hint names one shortcut for a one-column widget")
    func compactHint() {
        let model = FreeFlowModel()
        apply(model)
        #expect(model.shortcutHint == "Hold Fn or tap ⌘ Fn")
        #expect(model.compactShortcutHint == "Hold Fn")
        apply(model, hold: "nothing")
        #expect(model.compactShortcutHint == "Tap ⌘ Fn")
        apply(model, hold: "nothing", toggle: "nothing")
        #expect(model.compactShortcutHint == "Tap to start")
    }

    @Test("A raw-transcript warning is not a dictation failure")
    func warning() {
        let model = FreeFlowModel()
        apply(model, phase: .warning, message: "Cleanup unavailable — used raw transcript")
        #expect(!model.isActive)
        #expect(model.failureText == "Cleanup unavailable — used raw transcript")
        apply(model, phase: .failed, message: "No audio recorded")
        #expect(model.failureText == "No audio recorded")
    }

    @Test("Cleanup and context settings round trip into the observable model")
    func settings() {
        let model = FreeFlowModel()
        var settings = DictationSettings()
        settings.cleanupProvider = .appleIntelligence
        settings.contextCaptureEnabled = true
        model.apply(settings: settings)
        model.apply(appleStatus: .ready)
        #expect(model.settings.cleanupProvider == .appleIntelligence)
        #expect(model.settings.contextCaptureEnabled)
        #expect(model.appleStatus == .ready)
    }

    @Test("Command mode and local history are visible to the UI")
    func commandModeAndHistory() {
        let model = FreeFlowModel()
        apply(model, phase: .listening, commandMode: true)
        #expect(model.isCommandMode)
        #expect(model.isActive)

        let entry = DictationHistoryEntry(
            id: UUID(), date: Date(), text: "Make this shorter.",
            app: "Notes", isEdit: true
        )
        model.apply(history: [entry])
        #expect(model.history == [entry])
    }

    @Test("First-party transcripts include their destination and dedupe")
    func firstPartyTranscript() {
        let scratch = ScratchDefaults()
        let pasteboard = makePrivatePasteboard()
        defer {
            scratch.tearDown()
            pasteboard.releaseGlobally()
        }
        let date = Date()
        let store = ClipboardStore(
            pasteboard: pasteboard, defaults: scratch.defaults,
            now: { date }, recognizeText: { _ in nil }
        )
        let mochi = SourceApp(bundleID: "io.github.mufeezqadri.mochi", name: "Mochi")
        let mail = SourceApp(bundleID: "com.apple.mail", name: "Mail")
        #expect(store.ingestTranscript("See you Wednesday.", from: mochi, at: date, pastedInto: mail))
        #expect(store.items.count == 1)
        #expect(store.items[0].source == mochi)
        #expect(store.items[0].pastedInto == mail)
        #expect(!store.ingestTranscript("See you Wednesday.", from: mochi, at: date, pastedInto: mail))
        #expect(store.items.count == 1)

        let reloaded = ClipboardStore(
            pasteboard: pasteboard, defaults: scratch.defaults,
            now: { date }, recognizeText: { _ in nil }
        )
        #expect(reloaded.items.first?.pastedInto == mail)
    }
}
