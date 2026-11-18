import AppKit

/// Hands the current question to Claude or ChatGPT, where the person can carry
/// on with their own account.
///
/// - Claude: the desktop app's documented deep link
///   `claude://claude.ai/new?q=…` prefills a new chat without sending it.
///   Without the app, `https://claude.ai/new?q=…` in the browser.
/// - ChatGPT: `https://chatgpt.com/?q=…` in the browser.
///
/// Neither company documents web prefill, so the web routes also copy the
/// question to the clipboard as a safety net.
enum HandOff: String, CaseIterable, Sendable {
    case claude, chatGPT

    var title: String {
        switch self {
        case .claude: "Open in Claude"
        case .chatGPT: "Open in ChatGPT"
        }
    }

    var shortTitle: String {
        switch self {
        case .claude: "Claude"
        case .chatGPT: "ChatGPT"
        }
    }

    static let claudeBundleID = "com.anthropic.claudefordesktop"
    /// The Claude app truncates `q` at about 14,000 characters.
    static let maxQueryLength = 12_000

    /// Where to send `question`, and whether to copy it as well.
    struct Route: Equatable {
        var url: URL
        var copiesQuestion: Bool
    }

    func route(for question: String, hasClaudeApp: Bool) -> Route? {
        let text = String(question.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxQueryLength))
        guard !text.isEmpty else { return nil }
        let query = [URLQueryItem(name: "q", value: text)]
        switch self {
        case .claude where hasClaudeApp:
            return Self.url("claude://claude.ai/new", query).map { Route(url: $0, copiesQuestion: false) }
        case .claude:
            return Self.url("https://claude.ai/new", query).map { Route(url: $0, copiesQuestion: true) }
        case .chatGPT:
            return Self.url("https://chatgpt.com/", query).map { Route(url: $0, copiesQuestion: true) }
        }
    }

    /// URL-encodes the query strictly (`+`, `&`, `=` and `#` included).
    private static func url(_ base: String, _ query: [URLQueryItem]) -> URL? {
        var components = URLComponents(string: base)
        components?.percentEncodedQueryItems = query.map {
            URLQueryItem(name: $0.name, value: $0.value?.addingPercentEncoding(withAllowedCharacters: .strictQueryValue))
        }
        return components?.url
    }

    /// Opens the route. Returns true when the question was also copied.
    @MainActor @discardableResult
    func open(_ question: String, workspace: NSWorkspace = .shared, pasteboard: NSPasteboard = .general) -> Bool {
        let hasApp = workspace.urlForApplication(withBundleIdentifier: Self.claudeBundleID) != nil
        guard let route = route(for: question, hasClaudeApp: hasApp) else { return false }
        if route.copiesQuestion {
            pasteboard.clearContents()
            pasteboard.setString(question, forType: .string)
        }
        workspace.open(route.url)
        return route.copiesQuestion
    }
}

extension CharacterSet {
    /// Unreserved characters only (RFC 3986), safe inside a query value.
    static let strictQueryValue: CharacterSet = {
        var set = CharacterSet.alphanumerics.intersection(CharacterSet(charactersIn: Unicode.Scalar(0)...Unicode.Scalar(127)))
        set.insert(charactersIn: "-._~")
        return set
    }()
}
