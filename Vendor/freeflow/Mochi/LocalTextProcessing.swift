import Foundation

// Mochi-owned. A text-only model supplied by the host app. Keeping the
// Foundation Models implementation outside this Swift 5 module lets Mochi
// reuse its existing Apple Intelligence availability and error handling.

/// Runs one text-only request. The first argument is the system instruction;
/// the second is the user prompt. Implementations must not perform network IO
/// when the selected cleanup provider is Apple Intelligence.
public typealias FreeFlowTextProcessor = @Sendable (_ instructions: String, _ prompt: String) async throws -> String

/// Which model cleans dictation and summarizes its text-based app context.
public enum FreeFlowCleanupProvider: String, Sendable, Equatable, CaseIterable {
    case cloud
    case appleIntelligence

    public var title: String {
        switch self {
        case .cloud: "Cloud"
        case .appleIntelligence: "Apple Intelligence"
        }
    }
}

enum FreeFlowLocalProcessing {
    static let appleModelName = "Apple Intelligence"
}

enum FreeFlowProviderURL {
    /// A validated OpenAI-compatible chat endpoint, shared by cleanup and
    /// context so a malformed saved URL is an error instead of a force-unwrap.
    static func chatCompletions(from baseURL: String) throws -> URL {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = components.host, !host.isEmpty,
              components.query == nil, components.fragment == nil else {
            throw URLError(.badURL)
        }
        components.scheme = scheme
        components.path = components.path.replacingOccurrences(
            of: "/+$", with: "", options: .regularExpression
        )
        guard let normalized = components.url else { throw URLError(.badURL) }
        return normalized.appendingPathComponent("chat/completions")
    }
}
