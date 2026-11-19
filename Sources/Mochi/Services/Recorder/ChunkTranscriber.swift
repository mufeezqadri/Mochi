import Foundation
import Speech

/// Turns one short audio file into words.
protocol ChunkTranscribing: Sendable {
    /// Checks everything that could stop transcription (and asks for Speech
    /// access the first time), before any audio is handled.
    func prepare() async throws
    func transcribe(_ audio: URL) async throws -> String
}

/// On-device `SFSpeechURLRecognitionRequest`. Audio never leaves the Mac:
/// without on-device support for the language, it stops instead.
final class OnDeviceTranscriber: ChunkTranscribing, @unchecked Sendable {
    private let lock = NSLock()
    private var recognizer: SFSpeechRecognizer?

    /// The system language's recognizer, else US English, whichever can
    /// recognize on the device.
    static func makeRecognizer() -> SFSpeechRecognizer? {
        for locale in [Locale.current, Locale(identifier: "en-US")] {
            if let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable,
               recognizer.supportsOnDeviceRecognition { return recognizer }
        }
        return nil
    }

    func prepare() async throws {
        guard let recognizer = Self.makeRecognizer() else { throw RecordingToolError.onDeviceUnavailable }
        if SFSpeechRecognizer.authorizationStatus() == .notDetermined {
            _ = await Self.requestAuthorization()
        }
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else { throw RecordingToolError.speechDenied }
        lock.withLock { self.recognizer = recognizer }
    }

    nonisolated private static func requestAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
    }

    func transcribe(_ audio: URL) async throws -> String {
        guard let recognizer = lock.withLock({ self.recognizer }) else { throw RecordingToolError.onDeviceUnavailable }
        let request = SFSpeechURLRecognitionRequest(url: audio)
        request.requiresOnDeviceRecognition = true
        request.addsPunctuation = true
        request.shouldReportPartialResults = false
        let finish = Once()
        let holder = TaskHolder()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
                let task = recognizer.recognitionTask(with: request) { result, error in
                    if let result, result.isFinal {
                        finish.once { continuation.resume(returning: result.bestTranscription.formattedString) }
                    } else if let error {
                        finish.once {
                            if Self.isNoSpeech(error) {
                                continuation.resume(returning: "")
                            } else {
                                continuation.resume(throwing: RecordingToolError.failed(error.localizedDescription))
                            }
                        }
                    }
                }
                holder.set(task)
            }
        } onCancel: {
            holder.cancel()
        }
    }

    /// A stretch of silence ends the request with these codes: an empty chunk, not a failure.
    private static func isNoSpeech(_ error: Error) -> Bool {
        let ns = error as NSError
        return ns.domain == "kAFAssistantErrorDomain" && [1100, 1101, 1107, 1110].contains(ns.code)
    }

    private final class TaskHolder: @unchecked Sendable {
        private let lock = NSLock()
        private var task: SFSpeechRecognitionTask?
        private var cancelled = false
        func set(_ task: SFSpeechRecognitionTask) {
            lock.lock(); defer { lock.unlock() }
            self.task = task
            if cancelled { task.cancel() }
        }
        func cancel() {
            lock.lock(); defer { lock.unlock() }
            cancelled = true
            task?.cancel()
        }
    }

    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var fired = false
        func once(_ body: () -> Void) {
            lock.lock()
            let first = !fired
            fired = true
            lock.unlock()
            if first { body() }
        }
    }
}
