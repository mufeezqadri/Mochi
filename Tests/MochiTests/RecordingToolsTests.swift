import AVFoundation
import CoreMedia
import ImageIO
import Speech
import Testing
@testable import Mochi

/// A real two-second movie (and one with sound) made in a temp folder.
enum TestMovie {
    /// 320 × 240, 30 fps, a new solid colour every half second. Every frame
    /// is a keyframe, so trimming lands exactly.
    static func make(in dir: URL, name: String = "clip.mov", seconds: Int = 2, audio: Bool = false) async throws -> URL {
        let url = dir.appendingPathComponent(name)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 240,
            AVVideoCompressionPropertiesKey: [AVVideoMaxKeyFrameIntervalKey: 1],
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 320, kCVPixelBufferHeightKey as String: 240,
        ])
        writer.add(video)
        var sound: AVAssetWriterInput?
        if audio {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1,
            ])
            writer.add(input)
            sound = input
        }
        #expect(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        // Sound first: the writer holds video back until audio has caught up.
        if let sound {
            let format = try #require(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 44_100, channels: 1, interleaved: false))
            let frames = 44_100 * seconds
            let sample = try MovieWriterTests.tone(at: .zero, format: format, frames: frames)
            while !sound.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(2)) }
            sound.append(sample)
            sound.markAsFinished()
        }
        let fps = 30
        for n in 0..<(seconds * fps) {
            while !video.isReadyForMoreMediaData {
                try #require(writer.status == .writing, "writer: \(String(describing: writer.error))")
                try await Task.sleep(for: .milliseconds(2))
            }
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(kCFAllocatorDefault, 320, 240, kCVPixelFormatType_32BGRA, nil, &buffer)
            let pixels = try #require(buffer)
            CVPixelBufferLockBaseAddress(pixels, [])
            memset(CVPixelBufferGetBaseAddress(pixels), Int32(40 + (n / 15) * 50 % 200), CVPixelBufferGetDataSize(pixels))
            CVPixelBufferUnlockBaseAddress(pixels, [])
            #expect(adaptor.append(pixels, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: CMTimeScale(fps))))
        }
        video.markAsFinished()
        await writer.finishWriting()
        #expect(writer.status == .completed)
        return url
    }
}

@Suite("Recording tools: planning")
struct RecordingToolsPlanTests {
    @Test func namesAreNextToTheOriginal() throws {
        let dir = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(dir) }
        let movie = dir.appendingPathComponent("Screen 1.mov")
        #expect(RecordingOutput.url(for: movie, kind: .trimmed).lastPathComponent == "Screen 1 (trimmed).mov")
        #expect(RecordingOutput.url(for: movie, kind: .gif).lastPathComponent == "Screen 1.gif")
        #expect(RecordingOutput.url(for: movie, kind: .transcript).lastPathComponent == "Screen 1 transcript.txt")
        let mp4 = dir.appendingPathComponent("a.mp4")
        #expect(RecordingOutput.url(for: mp4, kind: .trimmed).lastPathComponent == "a (trimmed).mp4")
    }

    @Test func existingFilesAreNeverOverwritten() throws {
        let dir = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(dir) }
        let movie = dir.appendingPathComponent("Screen.mov")
        for name in ["Screen (trimmed).mov", "Screen (trimmed) 2.mov", "Screen.gif", "Screen transcript.txt"] {
            try Data().write(to: dir.appendingPathComponent(name))
        }
        #expect(RecordingOutput.url(for: movie, kind: .trimmed).lastPathComponent == "Screen (trimmed) 3.mov")
        #expect(RecordingOutput.url(for: movie, kind: .gif).lastPathComponent == "Screen 2.gif")
        #expect(RecordingOutput.url(for: movie, kind: .transcript).lastPathComponent == "Screen transcript 2.txt")
    }

    @Test func trimRangesAreValidated() throws {
        let range = try #require(TrimRange.validated(start: 0.5, end: 1.5, duration: 2))
        #expect(range.start.seconds == 0.5 && abs(range.end.seconds - 1.5) < 0.001)
        let clamped = try #require(TrimRange.validated(start: -3, end: 99, duration: 2))
        #expect(clamped.start.seconds == 0 && abs(clamped.end.seconds - 2) < 0.001)
        #expect(TrimRange.validated(start: 1, end: 1, duration: 2) == nil)
        #expect(TrimRange.validated(start: 1.5, end: 1, duration: 2) == nil)
        #expect(TrimRange.validated(start: 1, end: 1.05, duration: 2) == nil)
        #expect(TrimRange.validated(start: .nan, end: 1, duration: 2) == nil)
        #expect(TrimRange.validated(start: 0, end: 1, duration: 0) == nil)
    }

    @Test func gifFramesAndSize() {
        #expect(GIFPlan.frameTimes(duration: 2).count == 24)
        #expect(GIFPlan.frameTimes(duration: 100).count == 360)
        #expect(GIFPlan.frameTimes(duration: 0.01).count == 1)
        #expect(GIFPlan.frameTimes(duration: 0).isEmpty)
        #expect(GIFPlan.frameTimes(duration: 1, fps: 10).last == 0.9)
        #expect(GIFPlan.isCapped(duration: 31) && !GIFPlan.isCapped(duration: 30))
        let big = GIFPlan.size(width: 2880, height: 1801)
        #expect(big.width == 800 && big.height % 2 == 0 && big.height == 500)
        let small = GIFPlan.size(width: 321, height: 241)
        #expect(small.width == 320 && small.height == 240)
    }

    @Test func transcriptChunks() {
        #expect(TranscriptPlan.chunks(duration: 0).isEmpty)
        #expect(TranscriptPlan.chunks(duration: 30) == [.init(start: 0, duration: 30)])
        #expect(TranscriptPlan.chunks(duration: 55) == [.init(start: 0, duration: 55)])
        #expect(TranscriptPlan.chunks(duration: 56) == [.init(start: 0, duration: 55), .init(start: 55, duration: 1)])
        #expect(TranscriptPlan.chunks(duration: 170) == [
            .init(start: 0, duration: 55), .init(start: 55, duration: 55),
            .init(start: 110, duration: 55), .init(start: 165, duration: 5),
        ])
    }

    @Test func transcriptDocument() {
        #expect(TranscriptPlan.stamp(55) == "00:55")
        #expect(TranscriptPlan.stamp(3725) == "1:02:05")
        let text = TranscriptPlan.document([(0, " Hello there. "), (55, "  "), (110, "Bye.")])
        #expect(text == "[00:00] Hello there.\n[01:50] Bye.")
    }
}

@Suite("Recording tools: real files")
struct RecordingToolsFileTests {
    @Test func gifExportMatchesThePlan() async throws {
        let dir = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(dir) }
        let movie = try await TestMovie.make(in: dir)
        let gif = try await RecordingTools.exportGIF(source: movie, progress: { _ in })
        #expect(gif.lastPathComponent == "clip.gif")
        let source = try #require(CGImageSourceCreateWithURL(gif as CFURL, nil))
        #expect(abs(CGImageSourceGetCount(source) - 24) <= 1)
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(image.width <= 800 && image.width % 2 == 0 && image.height % 2 == 0)
        let properties = try #require(CGImageSourceCopyProperties(source, nil) as? [CFString: Any])
        let gifProperties = try #require(properties[kCGImagePropertyGIFDictionary] as? [CFString: Any])
        #expect(gifProperties[kCGImagePropertyGIFLoopCount] as? Int == 0)
        // A second export never overwrites the first.
        let again = try await RecordingTools.exportGIF(source: movie, progress: { _ in })
        #expect(again.lastPathComponent == "clip 2.gif")
    }

    @Test func trimKeepsTheSelection() async throws {
        let dir = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(dir) }
        let movie = try await TestMovie.make(in: dir)
        let range = try #require(TrimRange.validated(start: 0.5, end: 1.5, duration: 2))
        let trimmed = try await RecordingTools.trim(source: movie, range: range, progress: { _ in })
        #expect(trimmed.lastPathComponent == "clip (trimmed).mov")
        let duration = try await AVURLAsset(url: trimmed).load(.duration).seconds
        #expect(abs(duration - 1.0) <= 0.1)
        #expect(FileManager.default.fileExists(atPath: movie.path))
        let second = try await RecordingTools.trim(source: movie, range: range, progress: { _ in })
        #expect(second.lastPathComponent == "clip (trimmed) 2.mov")
    }

    @Test func aCancelledGIFLeavesNothingBehind() async throws {
        let dir = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(dir) }
        let movie = try await TestMovie.make(in: dir)
        let task = Task { try await RecordingTools.exportGIF(source: movie, progress: { _ in }) }
        task.cancel()
        _ = try? await task.value
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("clip.gif").path))
    }

    @Test func transcriptWithoutAudioSaysSo() async throws {
        let dir = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(dir) }
        let movie = try await TestMovie.make(in: dir)
        await #expect(throws: RecordingToolError.noAudio) {
            _ = try await RecordingTools.transcribe(source: movie, transcriber: FakeTranscriber(words: ["x"]), progress: { _ in })
        }
        #expect(RecordingToolError.noAudio.errorDescription?.contains("no audio") == true)
    }

    @Test func transcriptJoinsChunksWithTimestamps() async throws {
        let dir = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(dir) }
        let movie = try await TestMovie.make(in: dir, name: "talk.mov", seconds: 3, audio: true)
        let fake = FakeTranscriber(words: ["Hello world."])
        let result = try await RecordingTools.transcribe(source: movie, transcriber: fake, progress: { _ in })
        #expect(result.url.lastPathComponent == "talk transcript.txt")
        #expect(result.text == "[00:00] Hello world.")
        #expect(try String(contentsOf: result.url, encoding: .utf8) == "[00:00] Hello world.\n")
        #expect(fake.calls == 1)
    }

    /// Needs Speech access that was already granted and an on-device
    /// recognizer; never asks, so it never prompts.
    static let canRecognizeHere = SFSpeechRecognizer.authorizationStatus() == .authorized
        && OnDeviceTranscriber.makeRecognizer() != nil

    @Test(.enabled(if: RecordingToolsFileTests.canRecognizeHere))
    func onDeviceRecognitionOfSynthesizedSpeech() async throws {
        let dir = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(dir) }
        let audio = dir.appendingPathComponent("speech.caf")
        try await Self.synthesize("The quick brown fox jumps over the lazy dog", to: audio)
        let text = try await OnDeviceTranscriber().transcribeForTest(audio)
        #expect(text.lowercased().contains("fox"))
    }

    @MainActor
    static func synthesize(_ phrase: String, to url: URL) async throws {
        let synthesizer = AVSpeechSynthesizer()
        let utterance = AVSpeechUtterance(string: phrase)
        var file: AVAudioFile?
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            var resumed = false
            synthesizer.write(utterance) { buffer in
                guard let pcm = buffer as? AVAudioPCMBuffer else { return }
                if pcm.frameLength == 0 {
                    if !resumed { resumed = true; continuation.resume() }
                    return
                }
                if file == nil { file = try? AVAudioFile(forWriting: url, settings: pcm.format.settings) }
                try? file?.write(from: pcm)
            }
        }
    }
}

extension OnDeviceTranscriber {
    /// Skips `prepare()`'s authorization request: the test already checked it.
    fileprivate func transcribeForTest(_ audio: URL) async throws -> String {
        try await prepare()
        return try await transcribe(audio)
    }
}

final class FakeTranscriber: ChunkTranscribing, @unchecked Sendable {
    private let lock = NSLock()
    private var words: [String]
    private(set) var calls = 0
    init(words: [String]) { self.words = words }
    func prepare() async throws {}
    func transcribe(_ audio: URL) async throws -> String {
        lock.withLock {
            calls += 1
            return words.isEmpty ? "" : words.removeFirst()
        }
    }
}

@MainActor
@Suite("Recording tools: model")
struct RecordingToolsModelTests {
    let source = URL(fileURLWithPath: "/tmp/never-read/clip.mov")
    let output = URL(fileURLWithPath: "/tmp/never-read/clip.gif")

    func settle() async { for _ in 0..<20 { await Task.yield() } }

    func model(
        gif: @escaping @Sendable (URL, @escaping ToolProgress) async throws -> URL,
        transcript: @escaping @Sendable (URL, @escaping ToolProgress) async throws -> (url: URL, text: String) = { _, _ in throw RecordingToolError.noAudio },
        range: CMTimeRange? = nil
    ) -> RecordingToolsModel {
        RecordingToolsModel(runners: RecordingToolRunners(
            chooseTrim: { _ in range },
            trim: { url, _, _ in url },
            gif: gif, transcript: transcript))
    }

    @Test func runsThenFinishes() async {
        let model = model(gif: { _, progress in
            progress(0.5)
            try await Task.sleep(for: .milliseconds(50))
            return URL(fileURLWithPath: "/tmp/never-read/clip.gif")
        })
        #expect(model.state(.gif) == .idle && !model.isEngaged)
        model.start(.gif, for: source)
        #expect(model.state(.gif) == .running(0) && model.isRunning)
        #expect(await waitUntil { model.state(.gif) == .done(output) })
        #expect(!model.isRunning && model.isEngaged)
        model.clear(.gif)
        #expect(model.state(.gif) == .idle)
    }

    @Test func failureCarriesTheMessage() async {
        let model = model(gif: { _, _ in throw RecordingToolError.noVideo })
        model.start(.gif, for: source)
        #expect(await waitUntil { model.state(.gif) == .failed(RecordingToolError.noVideo.errorDescription!) })
        #expect(model.state(.gif) == .failed(RecordingToolError.noVideo.errorDescription!))
    }

    @Test func cancelReturnsToIdleAndIgnoresLateResults() async {
        // Runs until cancelled (a fixed 5s finished on its own on a busy Mac).
        let model = model(gif: { _, _ in
            try await Task.sleep(for: .seconds(600))
            return URL(fileURLWithPath: "/tmp/never-read/clip.gif")
        })
        model.start(.gif, for: source)
        await settle()
        #expect(model.state(.gif).isRunning)
        model.cancel(.gif)
        #expect(model.state(.gif) == .idle)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(model.state(.gif) == .idle)
    }

    @Test func transcriptKeepsItsTextForSummarize() async {
        let file = URL(fileURLWithPath: "/tmp/never-read/clip transcript.txt")
        let model = model(gif: { _, _ in throw RecordingToolError.noVideo },
                          transcript: { _, _ in (file, "[00:00] Hi.") })
        model.start(.transcript, for: source)
        #expect(await waitUntil { model.state(.transcript) == .done(file) })
        #expect(model.transcript == "[00:00] Hi.")
        model.reset()
        #expect(model.transcript == nil && !model.isEngaged)
    }

    @Test func aCancelledTrimPickerIsIdle() async {
        let model = model(gif: { _, _ in throw RecordingToolError.noVideo }, range: nil)
        model.start(.trim, for: source)
        // Idle again once the picker said no (it was running for a moment).
        #expect(await waitUntil { !model.isRunning })
        #expect(model.state(.trim) == .idle)
    }

    @Test func aChosenRangeTrims() async {
        let range = TrimRange.validated(start: 0, end: 1, duration: 2)
        let model = model(gif: { _, _ in throw RecordingToolError.noVideo }, range: range)
        model.start(.trim, for: source)
        #expect(await waitUntil { model.state(.trim) == .done(source) })
    }
}
