import AppKit
import Foundation
import Observation

/// The AI pill's state: what's being typed or heard, the latest question and
/// its streaming answer, and the conversation so far (memory only, cleared
/// when the pill closes).
@MainActor
@Observable
final class PillModel {
    enum Phase: Equatable {
        /// Waiting for a question (or showing a finished answer).
        case idle
        /// Hold-to-talk: the words appear in `draft` as they're heard.
        case listening
        /// Asked; nothing back yet.
        case thinking
        /// The answer is streaming in.
        case answering
        /// No brain is set up (or the picked one can't answer): show the steps.
        case setup(SetupHelp)
        /// Microphone or speech access was refused.
        case needsPermission
        /// Something went wrong, in plain words.
        case failed(String)
    }

    private(set) var isOpen = false
    /// The text field (or the live words while listening).
    var draft = ""
    private(set) var question = ""
    /// Copied text attached as context (the chip), if any.
    private(set) var attachment: PillAttachment?
    /// The last question asked in words (typed or spoken), for ↑ to recall.
    private(set) var lastQuestion: String?
    private(set) var answer = ""
    private(set) var phase: Phase = .idle {
        didSet { if phase != .listening, micLevel != 0 { micLevel = 0 } }
    }
    /// How loud the microphone is while listening (0…1), for the glow.
    private(set) var micLevel: Double = 0
    /// Word-by-word reveal of `answer`, timed by `now` as chunks arrive.
    private(set) var reveal = StreamReveal()
    /// Finished turns of this session, the context for follow-ups.
    private(set) var history: [ChatTurn] = []
    /// The brain that's answering (or answered) the current question.
    private(set) var answeringBrain: BrainKind?
    /// A small line beside the label: a fallback reason, "Also copied"…
    private(set) var note: String?
    /// Apple's model as last checked (on open and before each question), so
    /// views don't ask the system on every streamed word.
    private(set) var apple: AppleModelStatus = .unsupported

    let settings: PillSettings

    // Seams: the app passes the real ones; tests pass fakes.
    @ObservationIgnored var appleStatus: @MainActor () -> AppleModelStatus
    @ObservationIgnored var makeBrain: @MainActor (BrainKind, PillSettings) -> Brain?
    @ObservationIgnored var listener: SpeechListener?
    @ObservationIgnored var openHandOff: @MainActor (HandOff, String) -> Bool
    /// The clock the reveal runs on.
    @ObservationIgnored var now: @MainActor () -> Date = { Date() }
    /// Puts text on the pasteboard without recording it as a clip.
    @ObservationIgnored var copyText: @MainActor (String) -> Void = { text in
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
    @ObservationIgnored private var lastAction: ClipboardAIAction?
    /// What the brain was last sent (the display question, or a full prompt).
    @ObservationIgnored private var lastPrompt: String?

    @ObservationIgnored private var task: Task<Void, Never>?
    /// Bumped by every ask, stop and close, so a stale stream can't write.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var isHolding = false

    init(
        settings: PillSettings,
        appleStatus: @escaping @MainActor () -> AppleModelStatus = AppleModel.status,
        makeBrain: @escaping @MainActor (BrainKind, PillSettings) -> Brain? = PillModel.liveBrain,
        listener: SpeechListener? = nil,
        handOff: @escaping @MainActor (HandOff, String) -> Bool = { $0.open($1) }
    ) {
        self.settings = settings
        self.appleStatus = appleStatus
        self.makeBrain = makeBrain
        self.listener = listener
        openHandOff = handOff
        apple = appleStatus()
    }

    static func liveBrain(_ kind: BrainKind, _ settings: PillSettings) -> Brain? {
        switch kind {
        case .apple: AppleModel.brain()
        case .gemini: settings.geminiKey.map { GeminiBrain(key: $0) }
        case .local:
            if settings.hasLocalModel {
                LocalBrain(baseURL: settings.localBaseURL, model: settings.localModel,
                           apiKey: settings.localKey)
            } else {
                nil
            }
        }
    }

    // MARK: Derived

    /// Which brain the next question goes to, or the help to show.
    var resolution: BrainResolution {
        BrainChoice.resolve(preference: settings.preference, apple: apple,
                            hasGeminiKey: settings.hasGeminiKey, hasLocalModel: settings.hasLocalModel)
    }

    /// Re-reads Apple's model status (it changes as the model downloads).
    func refreshAppleStatus() {
        let status = appleStatus()
        if status != apple { apple = status }
    }

    /// The label in the pill: the brain answering, else the one that would.
    var labelBrain: BrainKind? { answeringBrain ?? resolution.kind }

    var isBusy: Bool { phase == .thinking || phase == .answering }

    /// Something to hand to Claude or ChatGPT.
    var handOffText: String {
        let typed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        return question.isEmpty || (!typed.isEmpty && phase != .listening) ? typed : question
    }

    // MARK: Open / close

    func open() {
        refreshAppleStatus()
        guard !isOpen else { return }
        isOpen = true
    }

    /// Closes the pill and forgets the conversation.
    func close() {
        generation += 1
        task?.cancel()
        task = nil
        listener?.cancel()
        isHolding = false
        isOpen = false
        draft = ""
        question = ""
        attachment = nil
        lastQuestion = nil
        lastAction = nil
        lastPrompt = nil
        answer = ""
        reveal = StreamReveal()
        history = []
        answeringBrain = nil
        note = nil
        phase = .idle
    }

    // MARK: Asking

    /// Sends the text field.
    func submit() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, phase != .listening else { return }
        draft = ""
        ask(text)
    }

    func ask(_ text: String) {
        lastQuestion = text
        if attachment != nil {
            run(.ask(text))
        } else {
            begin(display: text, prompt: text, action: nil)
        }
    }

    // MARK: Attached text

    /// Attaches copied text as context for the next questions (shown as a chip).
    func attach(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        open()
        attachment = PillAttachment(text: trimmed)
        note = nil
    }

    /// Drops the chip: later questions go out without the text.
    func removeAttachment() {
        attachment = nil
    }

    /// Runs an action on the attached text. A question needs no attachment
    /// to be sent, but the other actions do nothing without one.
    func run(_ action: ClipboardAIAction) {
        guard let attachment else {
            if case .ask(let text) = action { begin(display: text, prompt: text, action: nil) }
            return
        }
        begin(display: action.title, prompt: action.prompt(for: attachment.text), action: action)
    }

    /// The clipboard had no text: say so for a moment.
    func showNoClipboardText() {
        open()
        let message = "Nothing to ask about: the clipboard has no text."
        note = message
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, self.note == message else { return }
            self.note = nil
        }
    }

    /// Writes the answer to the pasteboard (not recorded as a new clip).
    func copyAnswer() {
        guard !answer.isEmpty, !isBusy else { return }
        copyText(answer)
        note = "Copied"
    }

    var canCopyAnswer: Bool { !answer.isEmpty && !isBusy }

    /// Asks again after setup changed, the same way it was first asked.
    private func reask() {
        if let lastAction, let attachment {
            begin(display: question, prompt: lastAction.prompt(for: attachment.text), action: lastAction)
        } else {
            begin(display: question, prompt: lastPrompt ?? question, action: nil)
        }
    }

    private func begin(display text: String, prompt: String, action: ClipboardAIAction?) {
        open()
        refreshAppleStatus()
        finishCurrent()
        question = text
        lastPrompt = prompt
        lastAction = action
        answer = ""
        reveal = StreamReveal()
        note = nil
        switch resolution {
        case .setup(let help):
            answeringBrain = nil
            phase = .setup(help)
        case .use(let kind, let fallbackNote):
            guard let brain = makeBrain(kind, settings) else {
                answeringBrain = nil
                phase = .setup(.nothingSetUp(apple: apple))
                return
            }
            answeringBrain = kind
            note = fallbackNote
            phase = .thinking
            stream(brain, question: prompt, history: history)
        }
    }

    /// Stops a streaming answer, keeping what arrived.
    func stop() {
        guard isBusy else { return }
        finishCurrent()
        phase = .idle
    }

    /// Picks a brain from the label menu or settings. A question that was
    /// waiting on setup is asked again with it.
    func choose(_ preference: BrainPreference) {
        settings.preference = preference
        if case .setup = phase, !question.isEmpty {
            reask()
        } else if !isBusy {
            answeringBrain = nil
            note = nil
        }
    }

    /// Re-checks setup after the key was saved or Apple's model got ready.
    func settingsChanged() {
        refreshAppleStatus()
        if case .setup = phase, !question.isEmpty { reask() }
    }

    func handOff(to target: HandOff) {
        let text = handOffText
        guard !text.isEmpty else { return }
        note = openHandOff(target, text) ? "Question copied too" : nil
    }

    private func stream(_ brain: Brain, question: String, history: [ChatTurn]) {
        generation += 1
        let current = generation
        task = Task { [weak self] in
            do {
                for try await text in brain.reply(to: question, history: history) {
                    guard let self, self.generation == current else { return }
                    self.answer = text
                    self.reveal.update(to: text, at: self.now())
                    self.phase = .answering
                }
                guard let self, self.generation == current else { return }
                self.history.append(ChatTurn(question: question, answer: self.answer))
                self.phase = .idle
                self.task = nil
            } catch {
                guard let self, self.generation == current, !Task.isCancelled else { return }
                self.phase = .failed(BrainError.describe(error))
                self.task = nil
            }
        }
    }

    /// Cancels a stream in flight; a partial answer still counts as context.
    private func finishCurrent() {
        guard let task else { return }
        generation += 1
        task.cancel()
        self.task = nil
        if isBusy, !answer.isEmpty {
            history.append(ChatTurn(question: lastPrompt ?? question, answer: answer))
        }
    }

    // MARK: Hold to talk

    /// The shortcut is held: listen (asking for access the first time).
    func holdBegan() {
        isHolding = true
        open()
        guard let listener else { return }
        switch listener.access {
        case .granted:
            startListening(listener)
        case .denied:
            phase = .needsPermission
        case .undetermined:
            note = "Allow the microphone to talk to the pill"
            Task { [weak self] in
                let access = await listener.requestAccess()
                guard let self, self.isOpen else { return }
                switch access {
                case .granted where self.isHolding:
                    self.note = nil
                    self.startListening(listener)
                case .granted:
                    self.note = "All set. Hold \(self.settings.shortcut.display) and speak."
                case .denied, .undetermined:
                    self.note = nil
                    self.phase = .needsPermission
                }
            }
        }
    }

    /// The shortcut came up: send what was heard.
    func holdEnded() {
        isHolding = false
        guard phase == .listening, let listener else { return }
        let current = generation
        Task { [weak self] in
            let words = await listener.stop()
            guard let self, self.generation == current, self.phase == .listening else { return }
            let text = words.trimmingCharacters(in: .whitespacesAndNewlines)
            self.draft = ""
            if text.isEmpty {
                self.phase = .idle
                self.note = "Didn't catch that. Hold and speak."
            } else {
                self.ask(text)
            }
        }
    }

    private func startListening(_ listener: SpeechListener) {
        finishCurrent()
        draft = ""
        note = nil
        do {
            try listener.start { [weak self] words in
                guard let self, self.phase == .listening else { return }
                self.draft = words
            } onLevel: { [weak self] level in
                guard let self, self.phase == .listening else { return }
                let clamped = min(max(level, 0), 1)
                // Small wobbles aren't worth a redraw.
                if abs(clamped - self.micLevel) >= 0.02 || (clamped == 0) != (self.micLevel == 0) { self.micLevel = clamped }
            }
            micLevel = 0
            phase = .listening
        } catch {
            phase = .failed(BrainError.describe(error))
        }
    }

    // MARK: Debug

    #if DEBUG
    /// Shows a finished sample exchange without calling a brain (screenshots).
    func showSample(question: String, answer: String, brain: BrainKind) {
        open()
        self.question = question
        self.answer = answer
        reveal = StreamReveal(showing: answer)
        answeringBrain = brain
        phase = .idle
    }

    /// Shows the listening state with sample words (screenshots).
    func showListening(_ words: String) {
        open()
        draft = words
        phase = .listening
    }
    #endif
}
