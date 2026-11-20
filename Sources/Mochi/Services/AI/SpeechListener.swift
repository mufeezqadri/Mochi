import AVFoundation
import Speech

/// Microphone plus speech recognition permission, combined.
enum SpeechAccess: Equatable, Sendable {
    case granted
    /// Never asked: the first hold-to-talk asks.
    case undetermined
    case denied

    static func combine(microphone: AVAuthorizationStatus, speech: SFSpeechRecognizerAuthorizationStatus) -> SpeechAccess {
        if microphone == .denied || microphone == .restricted || speech == .denied || speech == .restricted {
            return .denied
        }
        if microphone == .authorized && speech == .authorized { return .granted }
        return .undetermined
    }
}

/// Hold-to-talk dictation. The live one listens on this Mac; tests use a fake.
@MainActor
protocol SpeechListener: AnyObject {
    /// The current permission, without asking.
    var access: SpeechAccess { get }
    /// Asks for whatever hasn't been decided yet (shows the system prompts).
    func requestAccess() async -> SpeechAccess
    /// Starts listening. `onWords` gets the words so far as they change.
    func start(onWords: @escaping @MainActor (String) -> Void) throws
    /// Also reports how loud the microphone is (0…1) as it changes.
    func start(onWords: @escaping @MainActor (String) -> Void, onLevel: @escaping @MainActor (Double) -> Void) throws
    /// Stops listening and returns the final words.
    func stop() async -> String
    /// Stops without waiting for a result.
    func cancel()
}

extension SpeechListener {
    /// Listeners without a meter report no level.
    func start(onWords: @escaping @MainActor (String) -> Void, onLevel: @escaping @MainActor (Double) -> Void) throws {
        try start(onWords: onWords)
    }
}

enum SpeechError: Error, LocalizedError {
    case unavailable
    case noMicrophone

    var errorDescription: String? {
        switch self {
        case .unavailable: "Speech recognition isn't available for your language right now."
        case .noMicrophone: "No microphone found."
        }
    }
}

/// On-device speech recognition with `SFSpeechRecognizer` (it falls back to
/// Apple's server only where the language has no on-device model).
@MainActor
final class LiveSpeechListener: SpeechListener {
    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var words = ""
    private var isFinal = false

    var access: SpeechAccess {
        SpeechAccess.combine(
            microphone: AVCaptureDevice.authorizationStatus(for: .audio),
            speech: SFSpeechRecognizer.authorizationStatus()
        )
    }

    func requestAccess() async -> SpeechAccess {
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            _ = await AVCaptureDevice.requestAccess(for: .audio)
        }
        if SFSpeechRecognizer.authorizationStatus() == .notDetermined {
            _ = await Self.requestSpeechAuthorization()
        }
        return access
    }

    /// The system calls back on its own queue, so the callback is formed
    /// outside the main actor (a main-actor closure there would trap).
    nonisolated private static func requestSpeechAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
    }

    func start(onWords: @escaping @MainActor (String) -> Void) throws {
        try start(onWords: onWords, onLevel: { _ in })
    }

    func start(onWords: @escaping @MainActor (String) -> Void, onLevel: @escaping @MainActor (Double) -> Void) throws {
        cancel()
        guard let recognizer = SFSpeechRecognizer(locale: .current) ?? SFSpeechRecognizer(),
              recognizer.isAvailable else { throw SpeechError.unavailable }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
        request.addsPunctuation = true

        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else { throw SpeechError.noMicrophone }
        input.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.tap(appendingTo: Box(request), level: onLevel))
        engine.prepare()
        try engine.start()

        words = ""
        isFinal = false
        self.engine = engine
        self.request = request
        task = recognizer.recognitionTask(with: request, resultHandler: Self.handler { [weak self] text, final in
            guard let self else { return }
            if let text {
                words = text
                onWords(text)
            }
            if final { isFinal = true }
        })
    }

    func stop() async -> String {
        guard engine != nil else { return words }
        stopAudio()
        // The last words arrive shortly after the audio ends.
        let deadline = Date().addingTimeInterval(1.2)
        while !isFinal, Date() < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
        task?.finish()
        task = nil
        return words
    }

    func cancel() {
        stopAudio()
        task?.cancel()
        task = nil
    }

    private func stopAudio() {
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        engine = nil
        request?.endAudio()
        request = nil
    }

    // These closures run on the audio and recognition threads, so they are
    // built outside the main actor and only hop back with plain values.

    private final class Box<T>: @unchecked Sendable {
        let value: T
        init(_ value: T) { self.value = value }
    }

    /// Feeds the recognizer, and reports the buffer's loudness (the glow).
    nonisolated private static func tap(
        appendingTo request: Box<SFSpeechAudioBufferRecognitionRequest>,
        level deliver: @escaping @MainActor (Double) -> Void
    ) -> AVAudioNodeTapBlock {
        { buffer, _ in
            request.value.append(buffer)
            guard let channel = buffer.floatChannelData?[0] else { return }
            let level = MicLevel.level(rms: MicLevel.rms(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))))
            Task { @MainActor in deliver(level) }
        }
    }

    nonisolated private static func handler(
        _ deliver: @escaping @MainActor (String?, Bool) -> Void
    ) -> @Sendable (SFSpeechRecognitionResult?, Error?) -> Void {
        { result, error in
            let text = result?.bestTranscription.formattedString
            let final = (result?.isFinal ?? false) || error != nil
            Task { @MainActor in deliver(text, final) }
        }
    }
}
