import Foundation

// MARK: - Transport

/// What a streaming HTTP request yields: the status first, then body lines.
enum TransportEvent: Equatable, Sendable {
    case status(Int)
    case line(String)
}

/// Sends a request and streams the response body line by line. The app uses
/// URLSession; tests use a fake, so they never touch the network.
protocol LineTransport: Sendable {
    func open(_ request: URLRequest) -> AsyncThrowingStream<TransportEvent, Error>
}

struct URLSessionTransport: LineTransport {
    var session: URLSession = .shared

    func open(_ request: URLRequest) -> AsyncThrowingStream<TransportEvent, Error> {
        let session = session
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let (bytes, response) = try await session.bytes(for: request)
                    continuation.yield(.status((response as? HTTPURLResponse)?.statusCode ?? 0))
                    for try await line in bytes.lines {
                        continuation.yield(.line(line))
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

// MARK: - Server-sent events

/// Splits a server-sent event stream into event payloads (the joined `data:`
/// lines). An event normally ends at a blank line; because some line readers
/// drop blank lines, a new `data:` line also ends the previous event once the
/// buffered data is already a complete JSON value.
struct SSEParser {
    private var data: [String] = []

    /// Feeds one line (without its newline) and returns finished payloads.
    mutating func feed(_ rawLine: String) -> [String] {
        let line = rawLine.hasSuffix("\r") ? String(rawLine.dropLast()) : rawLine
        if line.isEmpty { return flush() }
        if line.hasPrefix(":") { return [] } // comment / keep-alive
        guard line.hasPrefix("data:") else { return [] } // event:, id:, retry:
        var value = line.dropFirst(5)
        if value.first == " " { value = value.dropFirst() }
        var finished: [String] = []
        if !data.isEmpty, Self.isCompleteJSON(data.joined(separator: "\n")) {
            finished = flush()
        }
        data.append(String(value))
        return finished
    }

    /// Ends the stream: returns whatever event was still open.
    mutating func finish() -> [String] { flush() }

    private mutating func flush() -> [String] {
        guard !data.isEmpty else { return [] }
        let payload = data.joined(separator: "\n")
        data.removeAll()
        return [payload]
    }

    private static func isCompleteJSON(_ text: String) -> Bool {
        (try? JSONSerialization.jsonObject(with: Data(text.utf8), options: [.fragmentsAllowed])) != nil
    }
}

// MARK: - Gemini wire format

/// Decodes Gemini `GenerateContentResponse` chunks and error bodies.
enum GeminiWire {
    struct Chunk: Decodable {
        var candidates: [Candidate]?
        var promptFeedback: Feedback?
        var error: APIError?
    }

    struct Candidate: Decodable {
        var content: Content?
        var finishReason: String?
    }

    struct Content: Decodable {
        var parts: [Part]?
    }

    struct Part: Decodable {
        var text: String?
        var thought: Bool?
    }

    struct Feedback: Decodable {
        var blockReason: String?
    }

    struct APIError: Decodable {
        var code: Int?
        var message: String?
        var status: String?
    }

    private struct ErrorBody: Decodable {
        var error: APIError
    }

    /// What one streamed chunk adds.
    struct Update: Equatable {
        var text = ""
        var blocked = false
    }

    /// Finish reasons that mean the answer was withheld.
    static let blockingReasons: Set<String> = ["SAFETY", "PROHIBITED_CONTENT", "BLOCKLIST", "SPII", "RECITATION", "IMAGE_SAFETY"]

    /// Reads one SSE payload. Thought summaries are skipped; an error object
    /// inside the stream throws.
    static func update(from payload: String) throws -> Update {
        guard let chunk = try? JSONDecoder().decode(Chunk.self, from: Data(payload.utf8)) else {
            return Update() // not a response chunk (e.g. a stray keep-alive)
        }
        if let error = chunk.error {
            throw brainError(status: error.code ?? 0, error: error)
        }
        var update = Update()
        if chunk.promptFeedback?.blockReason != nil { update.blocked = true }
        if let candidate = chunk.candidates?.first {
            for part in candidate.content?.parts ?? [] where part.thought != true {
                update.text += part.text ?? ""
            }
            if let reason = candidate.finishReason, blockingReasons.contains(reason) {
                update.blocked = true
            }
        }
        return update
    }

    /// Maps an HTTP error response (status and body) to a `BrainError`.
    static func httpError(status: Int, body: String) -> BrainError {
        let data = Data(body.utf8)
        let decoded = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.error
            ?? (try? JSONDecoder().decode([ErrorBody].self, from: data))?.first?.error
        return brainError(status: status, error: decoded ?? APIError(code: status, message: nil, status: nil))
    }

    static func brainError(status: Int, error: APIError) -> BrainError {
        let message = error.message ?? ""
        let code = error.status ?? ""
        if status == 401 || status == 403 || code == "PERMISSION_DENIED" || code == "UNAUTHENTICATED"
            || message.localizedCaseInsensitiveContains("API key") {
            return .badKey
        }
        if status == 429 || code == "RESOURCE_EXHAUSTED" { return .rateLimited }
        if message.isEmpty { return .other("Gemini couldn't answer (error \(status)). Try again.") }
        return .other("Gemini: \(message)")
    }
}

// MARK: - Shared prompt

enum BrainPrompt {
    static let instructions = """
        You answer inside a floating pill on a Mac. Give a complete, self-contained answer: \
        finish the thought, never stop mid-sentence, and never trail off. Keep it plain and \
        easy to scan: short paragraphs, with a list only when it helps. If the question is \
        simple, answer in a few sentences; if it needs detail, give the detail.
        """

    /// The most recent turns that fit in `maxCharacters`, oldest first.
    static func trimmed(_ history: [ChatTurn], maxTurns: Int, maxCharacters: Int) -> [ChatTurn] {
        var kept: [ChatTurn] = []
        var used = 0
        for turn in history.reversed() {
            let size = turn.question.count + turn.answer.count
            if kept.count == maxTurns || used + size > maxCharacters { break }
            kept.append(turn)
            used += size
        }
        return kept.reversed()
    }
}

// MARK: - Brain

/// Gemini over REST with the user's own free Google AI Studio key.
///
/// Uses `models/{model}:streamGenerateContent?alt=sse`, which streams one
/// `GenerateContentResponse` per SSE event. The key travels in the
/// `x-goog-api-key` header, never in the URL.
struct GeminiBrain: Brain {
    /// Stable, free on the Standard tier, and Google's recommended fast
    /// model for new projects (Nov 2026).
    static let model = "gemini-3.5-flash-lite"
    static let baseURL = URL(string: "https://generativelanguage.googleapis.com/v1beta/models")!
    /// Where people get a free key.
    static let keyPage = URL(string: "https://aistudio.google.com/apikey")!

    let kind = BrainKind.gemini
    let key: String
    var transport: LineTransport = URLSessionTransport()
    var model: String = GeminiBrain.model

    func request(question: String, history: [ChatTurn]) -> URLRequest {
        let url = Self.baseURL.appendingPathComponent("\(model):streamGenerateContent")
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "alt", value: "sse")]
        var request = URLRequest(url: components.url!)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body(question: question, history: history))
        return request
    }

    func body(question: String, history: [ChatTurn]) -> [String: Any] {
        func content(_ role: String, _ text: String) -> [String: Any] {
            ["role": role, "parts": [["text": text]]]
        }
        var contents: [[String: Any]] = []
        for turn in BrainPrompt.trimmed(history, maxTurns: 20, maxCharacters: 24_000) {
            contents.append(content("user", turn.question))
            contents.append(content("model", turn.answer))
        }
        contents.append(content("user", question))
        return [
            "systemInstruction": ["parts": [["text": BrainPrompt.instructions]]],
            "contents": contents,
        ]
    }

    func reply(to question: String, history: [ChatTurn]) -> AsyncThrowingStream<String, Error> {
        let request = request(question: question, history: history)
        let transport = transport
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var status = 200
                    var errorBody: [String] = []
                    var parser = SSEParser()
                    var answer = ""
                    var blocked = false
                    func take(_ payloads: [String]) throws {
                        for payload in payloads {
                            let update = try GeminiWire.update(from: payload)
                            blocked = blocked || update.blocked
                            guard !update.text.isEmpty else { continue }
                            answer += update.text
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
                        throw GeminiWire.httpError(status: status, body: errorBody.joined(separator: "\n"))
                    }
                    try take(parser.finish())
                    if answer.isEmpty {
                        throw blocked ? BrainError.blocked : BrainError.other("Gemini sent an empty answer. Try again.")
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
