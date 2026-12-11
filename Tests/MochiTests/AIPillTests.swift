import AppKit
import Foundation
import Testing
@testable import Mochi

// MARK: - Fakes

/// In-memory secret (never the Keychain).
final class MemorySecretStore: SecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var value: String?
    private var readCount = 0
    var accepts = true

    init(_ value: String? = nil) { self.value = value }

    var reads: Int { lock.withLock { readCount } }
    var stored: String? { lock.withLock { value } }

    func read() -> String? {
        lock.withLock {
            readCount += 1
            return value
        }
    }

    @discardableResult
    func write(_ newValue: String?) -> Bool {
        guard accepts else { return false }
        let trimmed = newValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        lock.withLock { value = trimmed.isEmpty ? nil : trimmed }
        return true
    }
}

/// A brain the test drives by hand: each `reply` opens a stream the test
/// feeds through `send`/`finish`, and every call is recorded.
final class ControlledBrain: Brain, @unchecked Sendable {
    let kind: BrainKind
    private let lock = NSLock()
    private var continuations: [AsyncThrowingStream<String, Error>.Continuation] = []
    private var recorded: [(question: String, history: [ChatTurn])] = []
    private var terminated = 0

    init(_ kind: BrainKind = .gemini) { self.kind = kind }

    var calls: [(question: String, history: [ChatTurn])] { lock.withLock { recorded } }
    var terminations: Int { lock.withLock { terminated } }

    func reply(to question: String, history: [ChatTurn]) -> AsyncThrowingStream<String, Error> {
        let (stream, continuation) = AsyncThrowingStream<String, Error>.makeStream()
        continuation.onTermination = { [weak self] _ in
            guard let self else { return }
            self.lock.withLock { self.terminated += 1 }
        }
        lock.withLock {
            recorded.append((question, history))
            continuations.append(continuation)
        }
        return stream
    }

    func send(_ text: String) { lock.withLock { continuations.last }?.yield(text) }
    func finish() { lock.withLock { continuations.last }?.finish() }
    func fail(_ error: Error) { lock.withLock { continuations.last }?.finish(throwing: error) }
}

/// A transport that replays canned events and records the request.
final class FakeTransport: LineTransport, @unchecked Sendable {
    let events: [TransportEvent]
    let error: Error?
    private let lock = NSLock()
    private var sent: [URLRequest] = []

    init(_ events: [TransportEvent], error: Error? = nil) {
        self.events = events
        self.error = error
    }

    var requests: [URLRequest] { lock.withLock { sent } }

    func open(_ request: URLRequest) -> AsyncThrowingStream<TransportEvent, Error> {
        lock.withLock { sent.append(request) }
        let events = events
        let error = error
        return AsyncThrowingStream { continuation in
            for event in events { continuation.yield(event) }
            continuation.finish(throwing: error)
        }
    }

    static func sse(_ chunks: [String], status: Int = 200) -> FakeTransport {
        var events: [TransportEvent] = [.status(status)]
        for chunk in chunks {
            events.append(.line("data: \(chunk)"))
            events.append(.line(""))
        }
        return FakeTransport(events)
    }
}

/// Hold-to-talk without a microphone.
@MainActor
final class FakeListener: SpeechListener {
    var access: SpeechAccess
    var grantOnRequest: SpeechAccess = .granted
    var requests = 0
    var started = 0
    var cancelled = 0
    var heard = ""
    private var onWords: (@MainActor (String) -> Void)?
    private var onLevel: (@MainActor (Double) -> Void)?

    init(access: SpeechAccess) { self.access = access }

    func requestAccess() async -> SpeechAccess {
        requests += 1
        access = grantOnRequest
        return access
    }

    func start(onWords: @escaping @MainActor (String) -> Void) throws {
        try start(onWords: onWords, onLevel: { _ in })
    }

    func start(onWords: @escaping @MainActor (String) -> Void, onLevel: @escaping @MainActor (Double) -> Void) throws {
        started += 1
        self.onWords = onWords
        self.onLevel = onLevel
    }

    /// The microphone hears something this loud (0…1).
    func hear(level: Double) { onLevel?(level) }

    func say(_ words: String) {
        heard = words
        onWords?(words)
    }

    func stop() async -> String { heard }
    func cancel() { cancelled += 1 }
}

func sseChunk(_ text: String, finish: String? = nil, thought: Bool = false) -> String {
    var part: [String: Any] = ["text": text]
    if thought { part["thought"] = true }
    var candidate: [String: Any] = ["content": ["role": "model", "parts": [part]], "index": 0]
    if let finish { candidate["finishReason"] = finish }
    let data = try! JSONSerialization.data(withJSONObject: ["candidates": [candidate]])
    return String(decoding: data, as: UTF8.self)
}

func collect(_ stream: AsyncThrowingStream<String, Error>) async throws -> [String] {
    var out: [String] = []
    for try await text in stream { out.append(text) }
    return out
}

// MARK: - Tap vs hold

@Suite("Tap vs hold")
struct TapHoldTests {
    let t0 = Date(timeIntervalSinceReferenceDate: 1_000)

    @Test func quickPressIsATap() {
        var s = TapHold()
        let pressed = s.press(at: t0)
        #expect(pressed)
        let step1 = s.check(at: t0.addingTimeInterval(0.1))
        #expect(step1 == nil)
        let step2 = s.release(at: t0.addingTimeInterval(0.15))
        #expect(step2 == .tap)
        #expect(s.pressedAt == nil)
    }

    @Test func longPressIsAHold() {
        var s = TapHold()
        _ = s.press(at: t0)
        let step1 = s.check(at: t0.addingTimeInterval(TapHold.threshold))
        #expect(step1 == .holdBegan)
        #expect(s.isHolding)
        // Only once.
        let step2 = s.check(at: t0.addingTimeInterval(1))
        #expect(step2 == nil)
        let step3 = s.release(at: t0.addingTimeInterval(2))
        #expect(step3 == .holdEnded)
        #expect(!s.isHolding)
    }

    @Test func justUnderTheThresholdIsStillATap() {
        var s = TapHold()
        _ = s.press(at: t0)
        let step1 = s.check(at: t0.addingTimeInterval(TapHold.threshold - 0.01))
        #expect(step1 == nil)
        let step2 = s.release(at: t0.addingTimeInterval(TapHold.threshold - 0.01))
        #expect(step2 == .tap)
    }

    @Test func repeatedPressesWhileDownAreIgnored() {
        var s = TapHold()
        let pressed = s.press(at: t0)
        #expect(pressed)
        let step1 = s.press(at: t0.addingTimeInterval(0.2))
        #expect(!step1)
        // The original press time still counts.
        let step2 = s.check(at: t0.addingTimeInterval(0.31))
        #expect(step2 == .holdBegan)
        let step3 = s.press(at: t0.addingTimeInterval(0.5))
        #expect(!step3)
        let step4 = s.release(at: t0.addingTimeInterval(0.6))
        #expect(step4 == .holdEnded)
    }

    @Test func releaseWithoutPressIsIgnored() {
        var s = TapHold()
        let stray = s.release(at: t0)
        #expect(stray == nil)
        let step1 = s.check(at: t0.addingTimeInterval(5))
        #expect(step1 == nil)
    }

    @Test func eachPressStartsFresh() {
        var s = TapHold()
        _ = s.press(at: t0)
        _ = s.check(at: t0.addingTimeInterval(0.5))
        _ = s.release(at: t0.addingTimeInterval(0.6))
        let step1 = s.press(at: t0.addingTimeInterval(1))
        #expect(step1)
        let step2 = s.release(at: t0.addingTimeInterval(1.05))
        #expect(step2 == .tap)
    }

    @MainActor @Test func gestureEmitsTapOnQuickRelease() {
        let gesture = ShortcutGesture()
        var events: [String] = []
        gesture.onTap = { events.append("tap") }
        gesture.onHoldBegan = { events.append("hold") }
        gesture.onHoldEnded = { events.append("end") }
        gesture.pressed()
        gesture.released()
        #expect(events == ["tap"])
    }

    @MainActor @Test func gestureEmitsHoldAfterTheThreshold() async {
        let gesture = ShortcutGesture()
        var events: [String] = []
        gesture.onTap = { events.append("tap") }
        gesture.onHoldBegan = { events.append("hold") }
        gesture.onHoldEnded = { events.append("end") }
        gesture.pressed()
        #expect(await waitUntil { events == ["hold"] })
        gesture.released()
        #expect(events == ["hold", "end"])
    }
}

// MARK: - Stream parsing

@Suite("Server-sent events")
struct SSEParserTests {
    @Test func blankLineEndsAnEvent() {
        var p = SSEParser()
        #expect(p.feed("data: {\"a\":1}").isEmpty)
        #expect(p.feed("") == ["{\"a\":1}"])
        #expect(p.finish().isEmpty)
    }

    @Test func multiLineDataJoinsWithNewlines() {
        var p = SSEParser()
        #expect(p.feed("data: {\"a\":").isEmpty)
        #expect(p.feed("data: 1}").isEmpty)
        #expect(p.feed("") == ["{\"a\":\n1}"])
    }

    @Test func missingBlankLinesStillSplitCompleteEvents() {
        // Line readers that drop empty lines: a new data line closes a
        // complete JSON event.
        var p = SSEParser()
        #expect(p.feed("data: {\"a\":1}").isEmpty)
        #expect(p.feed("data: {\"b\":2}") == ["{\"a\":1}"])
        #expect(p.finish() == ["{\"b\":2}"])
    }

    @Test func ignoresCommentsFieldsAndCarriageReturns() {
        var p = SSEParser()
        #expect(p.feed(": keep-alive").isEmpty)
        #expect(p.feed("event: message").isEmpty)
        #expect(p.feed("id: 7").isEmpty)
        #expect(p.feed("data:{\"x\":true}\r").isEmpty)
        #expect(p.feed("\r") == ["{\"x\":true}"])
    }

    @Test func blankLinesAloneProduceNothing() {
        var p = SSEParser()
        #expect(p.feed("").isEmpty)
        #expect(p.feed("").isEmpty)
        #expect(p.finish().isEmpty)
    }
}

@Suite("Gemini wire format")
struct GeminiWireTests {
    @Test func readsTextAndSkipsThoughts() throws {
        let chunk = """
        {"candidates":[{"content":{"role":"model","parts":[{"text":"thinking…","thought":true},{"text":"Hello"},{"text":", world"}]}}]}
        """
        #expect(try GeminiWire.update(from: chunk) == .init(text: "Hello, world", blocked: false))
    }

    @Test func safetyFinishAndPromptBlockAreBlocked() throws {
        #expect(try GeminiWire.update(from: sseChunk("", finish: "SAFETY")).blocked)
        #expect(try GeminiWire.update(from: #"{"promptFeedback":{"blockReason":"PROHIBITED_CONTENT"}}"#).blocked)
        #expect(!(try GeminiWire.update(from: sseChunk("ok", finish: "STOP")).blocked))
    }

    @Test func usageOnlyAndJunkChunksAddNothing() throws {
        #expect(try GeminiWire.update(from: #"{"usageMetadata":{"totalTokenCount":5}}"#) == .init())
        #expect(try GeminiWire.update(from: "not json") == .init())
    }

    @Test func inStreamErrorThrows() {
        #expect(throws: BrainError.rateLimited) {
            try GeminiWire.update(from: #"{"error":{"code":429,"message":"Quota","status":"RESOURCE_EXHAUSTED"}}"#)
        }
    }

    @Test func httpErrorsMapToPlainWords() {
        let badKey = #"{"error":{"code":400,"message":"API key not valid. Please pass a valid API key.","status":"INVALID_ARGUMENT"}}"#
        #expect(GeminiWire.httpError(status: 400, body: badKey) == .badKey)
        #expect(GeminiWire.httpError(status: 403, body: "") == .badKey)
        let array = #"[{"error":{"code":429,"message":"Resource exhausted","status":"RESOURCE_EXHAUSTED"}}]"#
        #expect(GeminiWire.httpError(status: 429, body: array) == .rateLimited)
        let other = #"{"error":{"code":503,"message":"The model is overloaded.","status":"UNAVAILABLE"}}"#
        #expect(GeminiWire.httpError(status: 503, body: other) == .other("Gemini: The model is overloaded."))
        #expect(GeminiWire.httpError(status: 500, body: "<html>") == .other("Gemini couldn't answer (error 500). Try again."))
    }
}

@Suite("Gemini brain")
struct GeminiBrainTests {
    @Test func requestCarriesKeyInHeaderNotURL() throws {
        let brain = GeminiBrain(key: "test-key-123", transport: FakeTransport([]))
        let request = brain.request(question: "Hi", history: [])
        let url = try #require(request.url?.absoluteString)
        #expect(url == "https://generativelanguage.googleapis.com/v1beta/models/\(GeminiBrain.model):streamGenerateContent?alt=sse")
        #expect(!url.contains("test-key-123"))
        #expect(request.value(forHTTPHeaderField: "x-goog-api-key") == "test-key-123")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
    }

    @Test func bodyHasInstructionsHistoryAndQuestion() throws {
        let brain = GeminiBrain(key: "k", transport: FakeTransport([]))
        let history = [ChatTurn(question: "Name a cat", answer: "Mochi")]
        let data = try #require(brain.request(question: "Another?", history: history).httpBody)
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let contents = try #require(json["contents"] as? [[String: Any]])
        #expect(contents.map { $0["role"] as? String } == ["user", "model", "user"])
        let texts = contents.compactMap { ($0["parts"] as? [[String: Any]])?.first?["text"] as? String }
        #expect(texts == ["Name a cat", "Mochi", "Another?"])
        let system = try #require(json["systemInstruction"] as? [String: Any])
        #expect(((system["parts"] as? [[String: Any]])?.first?["text"] as? String) == BrainPrompt.instructions)
    }

    @Test func streamsCumulativeText() async throws {
        let transport = FakeTransport.sse([sseChunk("Mochi"), sseChunk(", Biscuit"), sseChunk(" or Pixel.", finish: "STOP")])
        let brain = GeminiBrain(key: "k", transport: transport)
        let out = try await collect(brain.reply(to: "Cat names?", history: []))
        #expect(out == ["Mochi", "Mochi, Biscuit", "Mochi, Biscuit or Pixel."])
        #expect(transport.requests.count == 1)
    }

    @Test func streamsWithoutBlankLines() async throws {
        let transport = FakeTransport([.status(200), .line("data: \(sseChunk("A"))"), .line("data: \(sseChunk("B"))")])
        let out = try await collect(GeminiBrain(key: "k", transport: transport).reply(to: "q", history: []))
        #expect(out == ["A", "AB"])
    }

    @Test func httpErrorBecomesBrainError() async {
        let transport = FakeTransport([.status(400), .line(#"{"error":{"code":400,"message":"API key not valid.","status":"INVALID_ARGUMENT"}}"#)])
        await #expect(throws: BrainError.badKey) {
            _ = try await collect(GeminiBrain(key: "bad", transport: transport).reply(to: "q", history: []))
        }
    }

    @Test func prettyPrintedErrorBodyIsRead() async {
        // What Google sends for a bad key: a pretty-printed object over many lines.
        let body = """
        {
          "error": {
            "code": 400,
            "message": "API key not valid. Please pass a valid API key.",
            "status": "INVALID_ARGUMENT",
            "details": [{"@type": "type.googleapis.com/google.rpc.ErrorInfo", "reason": "API_KEY_INVALID"}]
          }
        }
        """
        let events: [TransportEvent] = [.status(400)] + body.split(separator: "\n", omittingEmptySubsequences: false).map { .line(String($0)) }
        await #expect(throws: BrainError.badKey) {
            _ = try await collect(GeminiBrain(key: "bad", transport: FakeTransport(events)).reply(to: "q", history: []))
        }
    }

    @Test func blockedAnswerSaysSo() async {
        let transport = FakeTransport.sse([sseChunk("", finish: "SAFETY")])
        await #expect(throws: BrainError.blocked) {
            _ = try await collect(GeminiBrain(key: "k", transport: transport).reply(to: "q", history: []))
        }
    }

    @Test func networkErrorPassesThrough() async {
        let transport = FakeTransport([], error: URLError(.notConnectedToInternet))
        do {
            _ = try await collect(GeminiBrain(key: "k", transport: transport).reply(to: "q", history: []))
            Issue.record("expected an error")
        } catch {
            #expect(BrainError.describe(error) == BrainError.offline.errorDescription)
        }
    }

    @Test func instructionsAskForACompleteAnswer() {
        #expect(BrainPrompt.instructions.contains("complete, self-contained answer"))
        #expect(BrainPrompt.instructions.contains("never stop mid-sentence"))
    }

    @Test func historyIsTrimmedToTheMostRecentTurns() {
        let turns = (0..<30).map { ChatTurn(question: "q\($0)", answer: "a\($0)") }
        let kept = BrainPrompt.trimmed(turns, maxTurns: 20, maxCharacters: 24_000)
        #expect(kept.count == 20)
        #expect(kept.first?.question == "q10")
        #expect(kept.last?.question == "q29")
        let long = [ChatTurn(question: String(repeating: "x", count: 100), answer: ""), ChatTurn(question: "short", answer: "a")]
        #expect(BrainPrompt.trimmed(long, maxTurns: 10, maxCharacters: 50).map(\.question) == ["short"])
    }

    @Test func applePromptCarriesEarlierTurns() {
        #expect(AppleModel.prompt(question: "Hi", history: []) == "Hi")
        let prompt = AppleModel.prompt(question: "And dogs?", history: [ChatTurn(question: "Cat names?", answer: "Mochi")])
        #expect(prompt.contains("Q: Cat names?\nA: Mochi"))
        #expect(prompt.hasSuffix("And dogs?"))
    }
}

// MARK: - Brain choice

@Suite("Brain choice")
struct BrainChoiceTests {
    @Test func automaticPrefersAppleWhenReady() {
        #expect(BrainChoice.resolve(preference: .automatic, apple: .ready, hasGeminiKey: true) == .use(.apple, note: nil))
        #expect(BrainChoice.resolve(preference: .automatic, apple: .ready, hasGeminiKey: false) == .use(.apple, note: nil))
    }

    @Test func automaticFallsBackToGeminiWithAKey() {
        #expect(BrainChoice.resolve(preference: .automatic, apple: .notReady, hasGeminiKey: true)
                == .use(.gemini, note: "Apple's model is still getting ready"))
        #expect(BrainChoice.resolve(preference: .automatic, apple: .unsupported, hasGeminiKey: true) == .use(.gemini, note: nil))
        #expect(BrainChoice.resolve(preference: .automatic, apple: .notEnabled, hasGeminiKey: true) == .use(.gemini, note: nil))
    }

    @Test func nothingSetUpExplainsSetup() {
        for apple in [AppleModelStatus.notReady, .notEnabled, .unsupported] {
            let r = BrainChoice.resolve(preference: .automatic, apple: apple, hasGeminiKey: false)
            #expect(r == .setup(.nothingSetUp(apple: apple)))
            #expect(r.kind == nil)
        }
    }

    @Test func explicitAppleNeverQuietlyUsesGoogle() {
        #expect(BrainChoice.resolve(preference: .apple, apple: .notReady, hasGeminiKey: true)
                == .setup(.apple(.notReady, geminiReady: true)))
        #expect(BrainChoice.resolve(preference: .apple, apple: .notEnabled, hasGeminiKey: false)
                == .setup(.apple(.notEnabled, geminiReady: false)))
        // Not offered on this Mac at all: behaves like Automatic.
        #expect(BrainChoice.resolve(preference: .apple, apple: .unsupported, hasGeminiKey: true) == .use(.gemini, note: nil))
    }

    @Test func explicitGeminiNeedsAKey() {
        #expect(BrainChoice.resolve(preference: .gemini, apple: .ready, hasGeminiKey: true) == .use(.gemini, note: nil))
        #expect(BrainChoice.resolve(preference: .gemini, apple: .ready, hasGeminiKey: false) == .setup(.geminiKey))
    }

    @Test func setupStepsArePlain() {
        let steps = SetupHelp.nothingSetUp(apple: .unsupported).steps
        #expect(steps.count == 3)
        #expect(steps[0].contains("aistudio.google.com/apikey"))
        #expect(SetupHelp.nothingSetUp(apple: .unsupported).lead == nil)
        #expect(SetupHelp.nothingSetUp(apple: .notEnabled).lead?.contains("Apple Intelligence") == true)
        #expect(SetupHelp.nothingSetUp(apple: .notReady).lead?.contains("getting ready") == true)
        // Gemini is already set up: just say so, no key steps.
        let switchOver = SetupHelp.apple(.notReady, geminiReady: true)
        #expect(switchOver.steps.isEmpty)
        #expect(switchOver.lead?.contains("switch to Gemini") == true)
        #expect(SetupHelp.apple(.notEnabled, geminiReady: false).steps == SetupHelp.geminiSteps)
    }

    @Test func appleIsHiddenWhereUnsupported() {
        #expect(BrainChoice.offered(apple: .unsupported) == [.gemini, .local])
        #expect(BrainChoice.offered(apple: .notReady) == [.apple, .gemini, .local])
    }
}

// MARK: - The pill

@MainActor
@Suite("Pill model")
struct PillModelTests {
    let scratch = ScratchDefaults()

    func makeModel(apple: AppleModelStatus = .unsupported, key: String? = "k", brain: ControlledBrain = ControlledBrain(),
                   listener: SpeechListener? = nil) -> (PillModel, ControlledBrain) {
        let settings = PillSettings(defaults: scratch.defaults, secrets: MemorySecretStore(key))
        let model = PillModel(settings: settings, appleStatus: { apple }, makeBrain: { kind, _ in
            kind == brain.kind ? brain : nil
        }, listener: listener, handOff: { _, _ in true })
        return (model, brain)
    }

    @Test func streamsTheAnswerIn() async {
        let (model, brain) = makeModel()
        model.draft = "  Cat names?  "
        model.submit()
        #expect(model.isOpen)
        #expect(model.draft.isEmpty)
        #expect(model.question == "Cat names?")
        #expect(model.phase == .thinking)
        #expect(model.answeringBrain == .gemini)
        #expect(await waitUntil { brain.calls.count == 1 })
        brain.send("Mochi")
        #expect(await waitUntil { model.answer == "Mochi" && model.phase == .answering })
        brain.send("Mochi or Pixel.")
        brain.finish()
        #expect(await waitUntil { model.phase == .idle })
        #expect(model.answer == "Mochi or Pixel.")
        #expect(model.history == [ChatTurn(question: "Cat names?", answer: "Mochi or Pixel.")])
        scratch.tearDown()
    }

    @Test func followUpsCarryContext() async {
        let (model, brain) = makeModel()
        model.ask("Cat names?")
        #expect(await waitUntil { brain.calls.count == 1 })
        brain.send("Mochi")
        brain.finish()
        #expect(await waitUntil { model.phase == .idle })
        model.ask("And dogs?")
        #expect(await waitUntil { brain.calls.count == 2 })
        #expect(brain.calls[1].history == [ChatTurn(question: "Cat names?", answer: "Mochi")])
        // Only the latest exchange is on show.
        #expect(model.question == "And dogs?")
        #expect(model.answer.isEmpty)
        scratch.tearDown()
    }

    @Test func closingForgetsEverything() async {
        let (model, brain) = makeModel()
        model.ask("Cat names?")
        #expect(await waitUntil { brain.calls.count == 1 })
        brain.send("Mochi")
        brain.finish()
        #expect(await waitUntil { model.history.count == 1 })
        model.draft = "half typed"
        model.close()
        #expect(!model.isOpen)
        #expect(model.history.isEmpty)
        #expect(model.question.isEmpty && model.answer.isEmpty && model.draft.isEmpty)
        #expect(model.phase == .idle)
        #expect(model.answeringBrain == nil)
        // A new session starts with no context.
        model.ask("Hello?")
        #expect(await waitUntil { brain.calls.count == 2 })
        #expect(brain.calls[1].history.isEmpty)
        scratch.tearDown()
    }

    @Test func closingCancelsAStreamAndIgnoresLateText() async {
        let (model, brain) = makeModel()
        model.ask("Long one")
        #expect(await waitUntil { brain.calls.count == 1 })
        brain.send("Part")
        #expect(await waitUntil { model.answer == "Part" })
        model.close()
        #expect(await waitUntil { brain.terminations == 1 })
        brain.send("Part and more")
        try? await Task.sleep(for: .milliseconds(60))
        #expect(model.answer.isEmpty)
        #expect(model.history.isEmpty)
        scratch.tearDown()
    }

    @Test func askingAgainMidStreamKeepsThePartialAsContext() async {
        let (model, brain) = makeModel()
        model.ask("First")
        #expect(await waitUntil { brain.calls.count == 1 })
        brain.send("Partial")
        #expect(await waitUntil { model.answer == "Partial" })
        model.ask("Second")
        #expect(await waitUntil { brain.calls.count == 2 })
        #expect(brain.calls[1].history == [ChatTurn(question: "First", answer: "Partial")])
        scratch.tearDown()
    }

    @Test func stopKeepsWhatArrived() async {
        let (model, brain) = makeModel()
        model.ask("q")
        #expect(await waitUntil { brain.calls.count == 1 })
        brain.send("Some")
        #expect(await waitUntil { model.phase == .answering })
        model.stop()
        #expect(model.phase == .idle)
        #expect(model.answer == "Some")
        #expect(model.history == [ChatTurn(question: "q", answer: "Some")])
        scratch.tearDown()
    }

    @Test func errorsAreShownInPlainWords() async {
        let (model, brain) = makeModel()
        model.ask("q")
        #expect(await waitUntil { brain.calls.count == 1 })
        brain.fail(BrainError.rateLimited)
        #expect(await waitUntil { model.phase == .failed(BrainError.rateLimited.errorDescription!) })
        #expect(model.history.isEmpty)
        scratch.tearDown()
    }

    @Test func withoutAnyBrainItExplainsSetup() {
        let (model, brain) = makeModel(apple: .unsupported, key: nil)
        model.ask("Hello?")
        #expect(model.phase == .setup(.nothingSetUp(apple: .unsupported)))
        #expect(model.question == "Hello?")
        #expect(brain.calls.isEmpty)
        #expect(model.labelBrain == nil)
        scratch.tearDown()
    }

    @Test func appleIsUsedWhenReady() async {
        let apple = ControlledBrain(.apple)
        let (model, _) = makeModel(apple: .ready, key: "k", brain: apple)
        #expect(model.labelBrain == .apple)
        model.ask("q")
        #expect(model.answeringBrain == .apple)
        #expect(await waitUntil { apple.calls.count == 1 })
        scratch.tearDown()
    }

    @Test func fallbackToGeminiShowsANote() {
        let (model, _) = makeModel(apple: .notReady, key: "k")
        model.ask("q")
        #expect(model.answeringBrain == .gemini)
        #expect(model.note == "Apple's model is still getting ready")
        scratch.tearDown()
    }

    @Test func choosingABrainRetriesAQuestionWaitingOnSetup() async {
        let (model, brain) = makeModel(apple: .notReady, key: "k")
        model.choose(.apple)
        model.ask("q")
        #expect(model.phase == .setup(.apple(.notReady, geminiReady: true)))
        model.choose(.gemini)
        #expect(model.phase == .thinking)
        #expect(await waitUntil { brain.calls.map(\.question) == ["q"] })
        #expect(model.settings.preference == .gemini)
        scratch.tearDown()
    }

    @Test func savingAKeyRetriesTheQuestion() async {
        let (model, brain) = makeModel(apple: .unsupported, key: nil)
        model.ask("q")
        #expect(model.phase == .setup(.nothingSetUp(apple: .unsupported)))
        model.settings.setGeminiKey("new-key")
        model.settingsChanged()
        #expect(model.phase == .thinking)
        #expect(await waitUntil { brain.calls.count == 1 })
        scratch.tearDown()
    }

    @Test func emptyDraftIsNotSent() {
        let (model, brain) = makeModel()
        model.draft = "   "
        model.submit()
        #expect(model.phase == .idle)
        #expect(brain.calls.isEmpty)
        scratch.tearDown()
    }

    @Test func handOffUsesTheQuestionOrTheDraft() {
        var sent: [(HandOff, String)] = []
        let settings = PillSettings(defaults: scratch.defaults, secrets: MemorySecretStore(nil))
        let model = PillModel(settings: settings, appleStatus: { .unsupported }, makeBrain: { _, _ in nil },
                              handOff: { sent.append(($0, $1)); return $0 == .chatGPT })
        model.draft = "typed only"
        model.handOff(to: .claude)
        model.draft = ""
        model.ask("asked")
        model.handOff(to: .chatGPT)
        #expect(sent.map(\.1) == ["typed only", "asked"])
        #expect(sent.map(\.0) == [.claude, .chatGPT])
        #expect(model.note == "Question copied too")
        scratch.tearDown()
    }

    // MARK: Hold to talk

    @Test func holdListensAndReleaseSends() async {
        let listener = FakeListener(access: .granted)
        let (model, brain) = makeModel(listener: listener)
        model.holdBegan()
        #expect(model.isOpen)
        #expect(model.phase == .listening)
        listener.say("what's a good")
        #expect(model.draft == "what's a good")
        listener.say("what's a good name for a cat")
        model.holdEnded()
        #expect(await waitUntil { brain.calls.count == 1 })
        #expect(brain.calls[0].question == "what's a good name for a cat")
        #expect(model.draft.isEmpty)
        scratch.tearDown()
    }

    @Test func silentHoldSendsNothing() async {
        let listener = FakeListener(access: .granted)
        let (model, brain) = makeModel(listener: listener)
        model.holdBegan()
        model.holdEnded()
        #expect(await waitUntil { model.phase == .idle })
        #expect(brain.calls.isEmpty)
        #expect(model.note == "Didn't catch that. Hold and speak.")
        scratch.tearDown()
    }

    @Test func firstHoldAsksForAccessOnly() async {
        let listener = FakeListener(access: .undetermined)
        let (model, _) = makeModel(listener: listener)
        model.holdBegan()
        #expect(await waitUntil { listener.requests == 1 })
        // Still held when access arrives: listening starts.
        #expect(await waitUntil { model.phase == .listening })
        #expect(listener.started == 1)
        scratch.tearDown()
    }

    @Test func accessGrantedAfterReleaseAsksToHoldAgain() async {
        let listener = FakeListener(access: .undetermined)
        let (model, _) = makeModel(listener: listener)
        model.holdBegan()
        model.holdEnded()
        #expect(await waitUntil { model.note?.hasPrefix("All set.") == true })
        #expect(listener.started == 0)
        scratch.tearDown()
    }

    @Test func deniedAccessExplains() async {
        let listener = FakeListener(access: .denied)
        let (model, _) = makeModel(listener: listener)
        model.holdBegan()
        #expect(model.phase == .needsPermission)
        #expect(listener.requests == 0)
        let asking = FakeListener(access: .undetermined)
        asking.grantOnRequest = .denied
        let (second, _) = makeModel(listener: asking)
        second.holdBegan()
        #expect(await waitUntil { second.phase == .needsPermission })
        scratch.tearDown()
    }

    @Test func closingWhileListeningStopsTheMicrophone() {
        let listener = FakeListener(access: .granted)
        let (model, _) = makeModel(listener: listener)
        model.holdBegan()
        model.close()
        #expect(listener.cancelled == 1)
        #expect(model.phase == .idle)
        scratch.tearDown()
    }
}

// MARK: - Settings

@MainActor
@Suite("Pill settings")
struct PillSettingsTests {
    let scratch = ScratchDefaults()

    @Test func defaultsToAutomaticAndOptionSpace() {
        let s = PillSettings(defaults: scratch.defaults, secrets: MemorySecretStore())
        #expect(s.preference == .automatic)
        #expect(s.shortcut == .askAI)
        #expect(s.shortcut.display == "⌥Space")
        scratch.tearDown()
    }

    @Test func persistsChoiceAndShortcut() {
        let s = PillSettings(defaults: scratch.defaults, secrets: MemorySecretStore())
        s.preference = .gemini
        s.shortcut = Shortcut(keyCode: 40, modifiers: UInt32(0x0100 | 0x0800), keyName: "K")
        let again = PillSettings(defaults: scratch.defaults, secrets: MemorySecretStore())
        #expect(again.preference == .gemini)
        #expect(again.shortcut.display == "⌥⌘K")
        scratch.tearDown()
    }

    @Test func keyGoesOnlyToTheSecretStore() throws {
        let secrets = MemorySecretStore()
        let s = PillSettings(defaults: scratch.defaults, secrets: secrets)
        #expect(!s.hasGeminiKey)
        #expect(s.setGeminiKey("  AIza-secret-1234 \n"))
        #expect(secrets.stored == "AIza-secret-1234")
        #expect(s.geminiKey == "AIza-secret-1234")
        #expect(s.maskedKey == "••••1234")
        // Nothing in UserDefaults mentions it.
        let dump = scratch.defaults.dictionaryRepresentation().description
        #expect(!dump.contains("AIza-secret-1234"))
        #expect(s.setGeminiKey(""))
        #expect(secrets.stored == nil)
        #expect(!s.hasGeminiKey)
        scratch.tearDown()
    }

    @Test func keyIsReadOnceAndOnlyWhenNeeded() {
        let secrets = MemorySecretStore("abc")
        let s = PillSettings(defaults: scratch.defaults, secrets: secrets)
        #expect(secrets.reads == 0)
        #expect(s.hasGeminiKey)
        #expect(s.geminiKey == "abc")
        #expect(secrets.reads == 1)
        scratch.tearDown()
    }

    @Test func refusedWriteKeepsTheOldKey() {
        let secrets = MemorySecretStore("old")
        let s = PillSettings(defaults: scratch.defaults, secrets: secrets)
        secrets.accepts = false
        #expect(!s.setGeminiKey("new"))
        #expect(s.geminiKey == "old")
        scratch.tearDown()
    }

    @Test func shortcutsNeedAModifier() {
        #expect(Shortcut.askAI.isUsable)
        #expect(!Shortcut(keyCode: 40, modifiers: UInt32(0x0200), keyName: "K").isUsable) // shift only
        #expect(Shortcut.name(forKeyCode: 49, characters: " ") == "Space")
        #expect(Shortcut.name(forKeyCode: 40, characters: "k") == "K")
        #expect(Shortcut.name(forKeyCode: 122, characters: nil) == "F1")
    }
}

// MARK: - Placement

@Suite("Pill placement")
struct PillPlacementTests {
    let main = PillPlacementStore.Screen(id: "MAIN", visible: CGRect(x: 0, y: 0, width: 1440, height: 875))
    let side = PillPlacementStore.Screen(id: "SIDE", visible: CGRect(x: 1440, y: 0, width: 1920, height: 1055))
    let size = CGSize(width: 360, height: 80)
    let fallback = CGPoint(x: 720, y: 860)

    @Test func savesAndLoads() {
        let scratch = ScratchDefaults()
        #expect(PillPlacementStore.load(from: scratch.defaults) == nil)
        let p = PillPlacement(display: "SIDE", point: CGPoint(x: 2000, y: 500))
        PillPlacementStore.save(p, to: scratch.defaults)
        #expect(PillPlacementStore.load(from: scratch.defaults) == p)
        PillPlacementStore.clear(in: scratch.defaults)
        #expect(PillPlacementStore.load(from: scratch.defaults) == nil)
        scratch.tearDown()
    }

    @Test func restoresOnItsDisplay() {
        let saved = PillPlacement(display: "SIDE", point: CGPoint(x: 2000, y: 500))
        #expect(PillPlacementStore.resolve(saved: saved, screens: [main, side], fallback: fallback, size: size) == CGPoint(x: 2000, y: 500))
    }

    @Test func nothingSavedUsesTheNotch() {
        #expect(PillPlacementStore.resolve(saved: nil, screens: [main], fallback: fallback, size: size) == fallback)
    }

    @Test func missingDisplayFallsBackToTheNotch() {
        let saved = PillPlacement(display: "SIDE", point: CGPoint(x: 2000, y: 500))
        #expect(PillPlacementStore.resolve(saved: saved, screens: [main], fallback: fallback, size: size) == fallback)
    }

    @Test func unknownDisplayButVisiblePointIsKept() {
        let saved = PillPlacement(display: nil, point: CGPoint(x: 300, y: 400))
        #expect(PillPlacementStore.resolve(saved: saved, screens: [main], fallback: fallback, size: size) == CGPoint(x: 300, y: 400))
    }

    @Test func keepsThePillOnScreen() {
        // Dragged so far right that half the pill would hang off, and so low
        // that its bottom would be under the Dock.
        let saved = PillPlacement(display: "MAIN", point: CGPoint(x: 1430, y: 20))
        let point = PillPlacementStore.resolve(saved: saved, screens: [main, side], fallback: fallback, size: size)
        #expect(point == CGPoint(x: 1440 - 180, y: 80))
        let high = PillPlacementStore.clamp(CGPoint(x: -50, y: 2000), size: size, in: main.visible)
        #expect(high == CGPoint(x: 180, y: 875))
    }
}

// MARK: - Hand-off

@Suite("Open in Claude and ChatGPT")
struct HandOffTests {
    @Test func claudeAppUsesTheDocumentedDeepLink() throws {
        let route = try #require(HandOff.claude.route(for: "what's a good name for a cat?", hasClaudeApp: true))
        #expect(route.url.absoluteString == "claude://claude.ai/new?q=what%27s%20a%20good%20name%20for%20a%20cat%3F")
        #expect(!route.copiesQuestion)
    }

    @Test func webRoutesAlsoCopy() throws {
        let claude = try #require(HandOff.claude.route(for: "a & b = c #1 +", hasClaudeApp: false))
        #expect(claude.url.absoluteString == "https://claude.ai/new?q=a%20%26%20b%20%3D%20c%20%231%20%2B")
        #expect(claude.copiesQuestion)
        let chat = try #require(HandOff.chatGPT.route(for: "héllo\nthere", hasClaudeApp: true))
        #expect(chat.url.absoluteString == "https://chatgpt.com/?q=h%C3%A9llo%0Athere")
        #expect(chat.copiesQuestion)
    }

    @Test func blankQuestionsGoNowhereAndLongOnesAreCut() throws {
        #expect(HandOff.claude.route(for: "  \n", hasClaudeApp: true) == nil)
        let long = String(repeating: "a", count: 20_000)
        let route = try #require(HandOff.chatGPT.route(for: long, hasClaudeApp: false))
        #expect(route.url.absoluteString.count < 12_100)
    }
}

// MARK: - Window spring and shortcut plumbing

@Suite("Pill motion and shortcut")
struct PillMotionTests {
    @Test func springStartsAtZeroAndSettlesAtOne() {
        for (response, damping) in [SpringCurve.flow, SpringCurve.settle] {
            #expect(SpringCurve.progress(at: 0, response: response, damping: damping) == 0)
            let end = SpringCurve.settleTime(response: response, damping: damping)
            #expect(end > 0.2 && end < 1.2)
            #expect(abs(SpringCurve.progress(at: end, response: response, damping: damping) - 1) < 0.005)
        }
    }

    @Test func flowOvershootsAndSettleDoesNot() {
        let samples = stride(from: 0.0, through: 1.5, by: 0.005)
        let flowPeak = samples.map { SpringCurve.progress(at: $0, response: SpringCurve.flow.response, damping: SpringCurve.flow.damping) }.max()!
        let settlePeak = samples.map { SpringCurve.progress(at: $0, response: SpringCurve.settle.response, damping: SpringCurve.settle.damping) }.max()!
        #expect(flowPeak > 1.01 && flowPeak < 1.1) // a whisper of overshoot
        #expect(settlePeak <= 1.0001)
    }

    @Test func carbonAndAppKitModifiersRoundTrip() {
        let flags: NSEvent.ModifierFlags = [.option, .command]
        let carbon = Shortcut.carbonModifiers(flags)
        #expect(HotKey.modifierFlags(carbon) == flags)
        #expect(Shortcut.carbonModifiers([.shift]) == 0x0200)
    }

    @Test func shortcutFromAKeyEvent() throws {
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [.option], timestamp: 0, windowNumber: 0,
            context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49
        ))
        let shortcut = Shortcut(event: event)
        #expect(shortcut == .askAI)
        #expect(shortcut.display == "⌥Space")
    }
}
