import Foundation

/// Decodes OpenAI-compatible streaming chunks (`/chat/completions` with
/// `"stream": true`): one JSON object per SSE event, ending with `[DONE]`.
enum OpenAIWire {
    struct Chunk: Decodable {
        var choices: [Choice]?
        var error: APIError?
    }

    struct Choice: Decodable {
        var delta: Delta?
        var message: Message?
        var finishReason: String?

        enum CodingKeys: String, CodingKey {
            case delta, message
            case finishReason = "finish_reason"
        }
    }

    struct Delta: Decodable {
        var content: String?
    }

    struct Message: Decodable {
        var content: String?
    }

    struct APIError: Decodable {
        var message: String?
        var code: String?

        init(message: String?, code: String?) {
            self.message = message
            self.code = code
        }

        enum CodingKeys: String, CodingKey { case message, code }

        init(from decoder: Decoder) throws {
            // `code` is a number on some servers, a string on others.
            let container = try decoder.container(keyedBy: CodingKeys.self)
            message = try? container.decode(String.self, forKey: .message)
            if let text = try? container.decode(String.self, forKey: .code) {
                code = text
            } else if let number = try? container.decode(Int.self, forKey: .code) {
                code = String(number)
            }
        }
    }

    private struct ErrorBody: Decodable {
        var error: APIError
    }

    /// The `data: [DONE]` sentinel that ends the stream.
    static func isDone(_ payload: String) -> Bool {
        payload.trimmingCharacters(in: .whitespaces) == "[DONE]"
    }

    /// The text one chunk adds (streaming uses `delta`; a few servers answer
    /// with a whole `message` even when streaming was asked for).
    static func text(from payload: String) throws -> String {
        guard let chunk = try? JSONDecoder().decode(Chunk.self, from: Data(payload.utf8)) else {
            return ""
        }
        if let error = chunk.error {
            throw brainError(status: 0, error: error)
        }
        guard let choice = chunk.choices?.first else { return "" }
        return choice.delta?.content ?? choice.message?.content ?? ""
    }

    /// Maps an HTTP error response (status and body) to a `BrainError`.
    static func httpError(status: Int, body: String) -> BrainError {
        let decoded = (try? JSONDecoder().decode(ErrorBody.self, from: Data(body.utf8)))?.error
        return brainError(status: status, error: decoded ?? APIError(message: nil, code: nil))
    }

    static func brainError(status: Int, error: APIError) -> BrainError {
        let message = error.message ?? ""
        if status == 401 || status == 403 {
            return .other("Your local server didn't accept the key. Check it in AI Settings, or remove it — most local servers need none.")
        }
        if status == 404 {
            return .other(message.isEmpty
                ? "Your local server doesn't know that model. Check the model name in AI Settings."
                : "Your local server: \(message)")
        }
        if status == 429 { return .other("Your local server is busy right now. Try again in a moment.") }
        if status != 0 {
            return .other(message.isEmpty
                ? "Your local server couldn't answer (error \(status))."
                : "Your local server: \(message)")
        }
        return .other(message.isEmpty ? "Your local server sent an error." : "Your local server: \(message)")
    }
}

/// An OpenAI-compatible server the user runs themselves — Ollama, LM Studio,
/// llama.cpp, a gateway, … — over `POST {base}/chat/completions` with
/// streaming server-sent events. The base URL and model live in Settings;
/// the API key is optional (most local servers ignore it) and, when set,
/// only ever leaves the Keychain for that one server.
struct LocalBrain: Brain {
    /// Ollama's default OpenAI-compatible address.
    static let defaultBaseURL = "http://localhost:11434/v1"

    let kind = BrainKind.local
    let baseURL: String
    let model: String
    var apiKey: String?
    var transport: LineTransport = URLSessionTransport()

    init(baseURL: String, model: String, apiKey: String? = nil,
         transport: LineTransport = URLSessionTransport()) {
        self.baseURL = baseURL
        self.model = model
        self.apiKey = apiKey
        self.transport = transport
    }

    /// The chat-completions URL for a base the user typed: trailing slashes
    /// are trimmed, and a base already ending in `/chat/completions` is used
    /// as given.
    static func endpoint(baseURL: String) -> URL? {
        var base = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        guard !base.isEmpty else { return nil }
        let path = base.hasSuffix("/chat/completions") ? base : base + "/chat/completions"
        return URL(string: path)
    }

    func request(question: String, history: [ChatTurn]) -> URLRequest? {
        guard let url = Self.endpoint(baseURL: baseURL) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let apiKey, !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try? JSONSerialization.data(withJSONObject: body(question: question, history: history))
        return request
    }

    func body(question: String, history: [ChatTurn]) -> [String: Any] {
        var messages: [[String: Any]] = [["role": "system", "content": BrainPrompt.instructions]]
        for turn in BrainPrompt.trimmed(history, maxTurns: 20, maxCharacters: 24_000) {
            messages.append(["role": "user", "content": turn.question])
            messages.append(["role": "assistant", "content": turn.answer])
        }
        messages.append(["role": "user", "content": question])
        return [
            "model": model,
            "stream": true,
            "messages": messages,
        ]
    }

    func reply(to question: String, history: [ChatTurn]) -> AsyncThrowingStream<String, Error> {
        guard let request = request(question: question, history: history) else {
            return AsyncThrowingStream { $0.finish(throwing: BrainError.other("Enter your local server's address in AI Settings.")) }
        }
        let transport = transport
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var status = 200
                    var errorBody: [String] = []
                    var parser = SSEParser()
                    var answer = ""
                    func take(_ payloads: [String]) throws {
                        for payload in payloads {
                            if OpenAIWire.isDone(payload) { continue }
                            let text = try OpenAIWire.text(from: payload)
                            guard !text.isEmpty else { continue }
                            answer += text
                            continuation.yield(answer)
                        }
                    }
                    for try await event in transport.open(request) {
                        switch event {
                        case .status(let code):
                            status = code
                        case .line(let line):
                            if status == 200 {
                                try take(parser.feed(line))
                            } else {
                                errorBody.append(line)
                            }
                        }
                    }
                    if status != 200 {
                        throw OpenAIWire.httpError(status: status, body: errorBody.joined(separator: "\n"))
                    }
                    try take(parser.finish())
                    if answer.isEmpty {
                        throw BrainError.other("Your local server sent an empty answer. Is the model \(model) loaded?")
                    }
                    continuation.finish()
                } catch let error as BrainError {
                    continuation.finish(throwing: error)
                } catch {
                    continuation.finish(throwing: BrainError.other("Couldn't reach your local server at \(baseURL). Is it running?"))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
