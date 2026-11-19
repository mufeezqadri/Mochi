import AVFoundation
import Foundation
import Observation

enum RecordingToolAction: CaseIterable, Sendable {
    case trim, gif, transcript

    var title: String {
        switch self {
        case .trim: "Trim…"
        case .gif: "Export GIF"
        case .transcript: "Transcript"
        }
    }

    var symbol: String {
        switch self {
        case .trim: "scissors"
        case .gif: "photo.stack"
        case .transcript: "text.alignleft"
        }
    }

    /// What is being made, for the progress line.
    var working: String {
        switch self {
        case .trim: "Trimming…"
        case .gif: "Making the GIF…"
        case .transcript: "Transcribing…"
        }
    }
}

enum ToolState: Equatable, Sendable {
    case idle
    case running(Double)
    case done(URL)
    case failed(String)

    var isRunning: Bool {
        if case .running = self { return true }
        return false
    }
}

/// How the tools do their work; the app's are the live ones, tests pass fakes.
struct RecordingToolRunners: Sendable {
    /// Lets the user pick what to keep; nil when they cancel. Runs on the main actor.
    var chooseTrim: @MainActor @Sendable (URL) async -> CMTimeRange?
    var trim: @Sendable (URL, CMTimeRange, @escaping ToolProgress) async throws -> URL
    var gif: @Sendable (URL, @escaping ToolProgress) async throws -> URL
    var transcript: @Sendable (URL, @escaping ToolProgress) async throws -> (url: URL, text: String)

    static func live(chooseTrim: @escaping @MainActor @Sendable (URL) async -> CMTimeRange?) -> RecordingToolRunners {
        RecordingToolRunners(
            chooseTrim: chooseTrim,
            trim: { try await RecordingTools.trim(source: $0, range: $1, progress: $2) },
            gif: { try await RecordingTools.exportGIF(source: $0, progress: $1) },
            transcript: { try await RecordingTools.transcribe(source: $0, transcriber: OnDeviceTranscriber(), progress: $1) }
        )
    }
}

/// The state of Trim, Export GIF and Transcript for the recording on screen:
/// idle, running with progress, done with the output file, or failed.
@MainActor
@Observable
final class RecordingToolsModel {
    private(set) var states: [RecordingToolAction: ToolState] = [:]
    /// The text of the last transcript, for Summarize.
    private(set) var transcript: String?

    @ObservationIgnored private let runners: RecordingToolRunners
    @ObservationIgnored private var tasks: [RecordingToolAction: Task<Void, Never>] = [:]
    @ObservationIgnored private var generations: [RecordingToolAction: Int] = [:]

    init(runners: RecordingToolRunners) {
        self.runners = runners
    }

    func state(_ action: RecordingToolAction) -> ToolState { states[action] ?? .idle }

    /// Something is working (the finished peek stays up).
    var isRunning: Bool { states.values.contains { $0.isRunning } }
    /// Something is working or has something to show.
    var isEngaged: Bool { states.values.contains { $0 != .idle } }

    /// Starts `action` on the movie at `url`. Ignored while it is already running.
    func start(_ action: RecordingToolAction, for url: URL) {
        guard !state(action).isRunning else { return }
        let generation = (generations[action] ?? 0) + 1
        generations[action] = generation
        if action == .transcript { transcript = nil }
        states[action] = .running(0)
        let runners = runners
        let progress: ToolProgress = { [weak self] value in
            Task { @MainActor in self?.progressed(action, generation, value) }
        }
        tasks[action] = Task { [weak self] in
            do {
                switch action {
                case .trim:
                    guard let range = await runners.chooseTrim(url) else { throw CancellationError() }
                    self?.finish(action, generation, .done(try await runners.trim(url, range, progress)))
                case .gif:
                    self?.finish(action, generation, .done(try await runners.gif(url, progress)))
                case .transcript:
                    let result = try await runners.transcript(url, progress)
                    self?.setTranscript(result.text, generation)
                    self?.finish(action, generation, .done(result.url))
                }
            } catch is CancellationError {
                self?.finish(action, generation, .idle)
            } catch {
                self?.finish(action, generation, .failed(error.localizedDescription))
            }
        }
    }

    /// Stops a running action and returns it to idle.
    func cancel(_ action: RecordingToolAction) {
        tasks[action]?.cancel()
        tasks[action] = nil
        generations[action, default: 0] += 1
        states[action] = .idle
    }

    /// Dismisses a finished or failed action's line.
    func clear(_ action: RecordingToolAction) {
        guard !state(action).isRunning else { return }
        states[action] = .idle
    }

    /// Stops everything and forgets it (another recording, or the peek closed).
    func reset() {
        for action in RecordingToolAction.allCases { cancel(action) }
        states = [:]
        transcript = nil
    }

    private func progressed(_ action: RecordingToolAction, _ generation: Int, _ value: Double) {
        guard generations[action] == generation, case .running(let current) = state(action) else { return }
        states[action] = .running(max(current, min(1, max(0, value))))
    }

    private func setTranscript(_ text: String, _ generation: Int) {
        guard generations[.transcript] == generation else { return }
        transcript = text
    }

    private func finish(_ action: RecordingToolAction, _ generation: Int, _ state: ToolState) {
        guard generations[action] == generation else { return }
        tasks[action] = nil
        states[action] = state
    }
}
