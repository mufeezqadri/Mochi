import Foundation
import Testing
@testable import Mochi

@Suite("Local LLM brain")
struct LocalBrainTests {
    private func collect(_ stream: AsyncThrowingStream<String, Error>) async throws -> [String] {
        var values: [String] = []
        for try await value in stream { values.append(value) }
        return values
    }

    private func chunk(_ content: String) -> String {
        #"{"choices":[{"delta":{"content":"\#(content)"}}]}"#
    }

    @Test("Endpoints are normalized from what the user typed")
    func endpoint() {
        #expect(LocalBrain.endpoint(baseURL: "http://localhost:11434/v1")?.absoluteString
            == "http://localhost:11434/v1/chat/completions")
        #expect(LocalBrain.endpoint(baseURL: "http://localhost:1234/v1/")?.absoluteString
            == "http://localhost:1234/v1/chat/completions")
        #expect(LocalBrain.endpoint(baseURL: "http://localhost:8000/chat/completions")?.absoluteString
            == "http://localhost:8000/chat/completions")
        #expect(LocalBrain.endpoint(baseURL: "  ") == nil)
    }

    @Test("The request carries model, history and stream; the key only as a bearer token")
    func requestShape() throws {
        let plain = LocalBrain(baseURL: "http://localhost:11434/v1", model: "llama3.2")
        let request = try #require(plain.request(
            question: "Again?", history: [ChatTurn(question: "Hi", answer: "Hello!")]))
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "http://localhost:11434/v1/chat/completions")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)

        let body = try #require(JSONSerialization.jsonObject(with: request.httpBody!) as? [String: Any])
        #expect(body["model"] as? String == "llama3.2")
        #expect((body["stream"] as? NSNumber)?.boolValue == true)
        let messages = try #require(body["messages"] as? [[String: Any]])
        #expect(messages.compactMap { $0["role"] as? String } == ["system", "user", "assistant", "user"])
        #expect(messages.compactMap { $0["content"] as? String } == [BrainPrompt.instructions, "Hi", "Hello!", "Again?"])

        let keyed = LocalBrain(baseURL: "https://api.example.com/v1", model: "m", apiKey: "sk-test")
        let keyedRequest = try #require(keyed.request(question: "Q", history: []))
        #expect(keyedRequest.value(forHTTPHeaderField: "Authorization") == "Bearer sk-test")
    }

    @Test("Streamed chunks grow the answer and [DONE] ends it")
    func streaming() async throws {
        let transport = FakeTransport.sse([chunk("Hel"), chunk("lo"), "[DONE]"])
        let brain = LocalBrain(baseURL: "http://localhost:11434/v1", model: "llama3.2", transport: transport)
        let values = try await collect(brain.reply(to: "Hi", history: []))
        #expect(values == ["Hel", "Hello"])
        #expect(transport.requests.count == 1)
    }

    @Test("A whole-message reply (no delta) is still read")
    func wholeMessage() async throws {
        let transport = FakeTransport.sse([#"{"choices":[{"message":{"content":"Done."}}]}"#])
        let brain = LocalBrain(baseURL: "http://localhost:11434/v1", model: "m", transport: transport)
        #expect(try await collect(brain.reply(to: "Hi", history: [])) == ["Done."])
    }

    @Test("An unreachable server says so, without naming a cloud service")
    func unreachable() async {
        let transport = FakeTransport([], error: URLError(.cannotConnectToHost))
        let brain = LocalBrain(baseURL: "http://localhost:9999/v1", model: "m", transport: transport)
        do {
            _ = try await collect(brain.reply(to: "Hi", history: []))
            #expect(Bool(false), "should have thrown")
        } catch let error as BrainError {
            #expect(error == .other("Couldn't reach your local server at http://localhost:9999/v1. Is it running?"))
        } catch {
            #expect(Bool(false), "wrong error: \(error)")
        }
    }

    @Test("HTTP errors map to local, actionable words")
    func httpErrors() {
        #expect(OpenAIWire.httpError(status: 401, body: "")
            == .other("Your local server didn't accept the key. Check it in AI Settings, or remove it — most local servers need none."))
        #expect(OpenAIWire.httpError(status: 404, body: #"{"error":{"message":"model 'x' not found"}}"#)
            == .other("Your local server: model 'x' not found"))
        #expect(OpenAIWire.httpError(status: 500, body: "oops")
            == .other("Your local server couldn't answer (error 500)."))
    }

    @Test("An error inside the stream surfaces the server's words")
    func streamError() async {
        let transport = FakeTransport.sse([#"{"error":{"message":"boom"}}"#])
        let brain = LocalBrain(baseURL: "http://localhost:11434/v1", model: "m", transport: transport)
        do {
            _ = try await collect(brain.reply(to: "Hi", history: []))
            #expect(Bool(false), "should have thrown")
        } catch let error as BrainError {
            #expect(error == .other("Your local server: boom"))
        } catch {
            #expect(Bool(false), "wrong error: \(error)")
        }
    }

    @Test("An empty stream is an explanation, not a blank pill")
    func emptyAnswer() async {
        let transport = FakeTransport.sse(["[DONE]"])
        let brain = LocalBrain(baseURL: "http://localhost:11434/v1", model: "llama3.2", transport: transport)
        do {
            _ = try await collect(brain.reply(to: "Hi", history: []))
            #expect(Bool(false), "should have thrown")
        } catch let error as BrainError {
            #expect(error == .other("Your local server sent an empty answer. Is the model llama3.2 loaded?"))
        } catch {
            #expect(Bool(false), "wrong error: \(error)")
        }
    }
}

@Suite("Local LLM choice and settings")
@MainActor
struct LocalBrainChoiceTests {
    @Test("Automatic prefers Apple, then a configured local server, then Gemini")
    func automaticOrder() {
        #expect(BrainChoice.resolve(preference: .automatic, apple: .ready, hasGeminiKey: true, hasLocalModel: true)
            == .use(.apple, note: nil))
        #expect(BrainChoice.resolve(preference: .automatic, apple: .notEnabled, hasGeminiKey: true, hasLocalModel: true)
            == .use(.local, note: nil))
        #expect(BrainChoice.resolve(preference: .automatic, apple: .notEnabled, hasGeminiKey: true, hasLocalModel: false)
            == .use(.gemini, note: nil))
        #expect(BrainChoice.resolve(preference: .automatic, apple: .unsupported, hasGeminiKey: false, hasLocalModel: false)
            == .setup(.nothingSetUp(apple: .unsupported)))
    }

    @Test("Explicit Local respects configuration")
    func explicitLocal() {
        #expect(BrainChoice.resolve(preference: .local, apple: .ready, hasGeminiKey: false, hasLocalModel: true)
            == .use(.local, note: nil))
        #expect(BrainChoice.resolve(preference: .local, apple: .ready, hasGeminiKey: true, hasLocalModel: false)
            == .setup(.localModel))
    }

    @Test("Local is offered with and without Apple Intelligence")
    func offered() {
        #expect(BrainChoice.offered(apple: .ready) == [.apple, .gemini, .local])
        #expect(BrainChoice.offered(apple: .unsupported) == [.gemini, .local])
    }

    @Test("Local settings persist; the key stays in its own secret store")
    func settings() {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        let geminiSecrets = MemorySecretStore()
        let localSecrets = MemorySecretStore()
        let settings = PillSettings(defaults: scratch.defaults, secrets: geminiSecrets, localSecrets: localSecrets)

        #expect(settings.localBaseURL == "http://localhost:11434/v1")
        #expect(settings.localModel == "")
        #expect(!settings.hasLocalModel)

        settings.localBaseURL = "http://localhost:1234/v1"
        settings.localModel = "  qwen3  "
        #expect(settings.hasLocalModel)
        #expect(settings.setLocalKey("local-secret-9999"))
        #expect(localSecrets.stored == "local-secret-9999")
        #expect(geminiSecrets.stored == nil)
        #expect(scratch.defaults.dictionaryRepresentation().description.contains("local-secret-9999") == false)

        let again = PillSettings(defaults: scratch.defaults, secrets: geminiSecrets, localSecrets: localSecrets)
        #expect(again.localBaseURL == "http://localhost:1234/v1")
        #expect(again.localModel == "  qwen3  ")
        #expect(again.maskedLocalKey == "••••9999")
    }
}
