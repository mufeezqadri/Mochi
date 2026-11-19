import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Extras for a finished recording: Trim, Export GIF, and Transcript. The
// planning (names, ranges, frame times, chunks) is pure and tested alone;
// the work runs off the main thread, reports progress, and stops when its
// task is cancelled.

/// Reports progress from 0 to 1 (called from any thread).
typealias ToolProgress = @Sendable (Double) -> Void

enum RecordingToolError: Error, LocalizedError, Equatable {
    case noAudio
    case onDeviceUnavailable
    case speechDenied
    case noSpeech
    case invalidRange
    case noVideo
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .noAudio: "This recording has no audio to transcribe."
        case .onDeviceUnavailable: "Transcription needs on-device speech recognition, which isn't available for your language on this Mac."
        case .speechDenied: "Speech recognition is off for Mochi. Turn it on in System Settings, Privacy & Security."
        case .noSpeech: "No speech was found in this recording."
        case .invalidRange: "That selection is too short to keep."
        case .noVideo: "This recording has no video."
        case .failed(let message): message
        }
    }
}

// MARK: - Output names

enum RecordingOutput {
    enum Kind: Sendable {
        case trimmed, gif, transcript
    }

    /// Where an output goes: next to `source`, named for it, never over an
    /// existing file ("… 2", "… 3").
    static func url(
        for source: URL, kind: Kind,
        exists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }
    ) -> URL {
        let folder = source.deletingLastPathComponent()
        let name = source.deletingPathExtension().lastPathComponent
        let stem: String
        let ext: String
        switch kind {
        case .trimmed:
            stem = "\(name) (trimmed)"
            ext = source.pathExtension.isEmpty ? "mov" : source.pathExtension
        case .gif:
            stem = name
            ext = "gif"
        case .transcript:
            stem = "\(name) transcript"
            ext = "txt"
        }
        var candidate = folder.appendingPathComponent("\(stem).\(ext)")
        var n = 2
        while exists(candidate) {
            candidate = folder.appendingPathComponent("\(stem) \(n).\(ext)")
            n += 1
        }
        return candidate
    }
}

// MARK: - Planning

enum TrimRange {
    /// The shortest selection worth keeping.
    static let minimumSeconds = 0.1

    /// `start...end` clamped into the movie, or nil when it is empty, too
    /// short or not a number.
    static func validated(start: Double, end: Double, duration: Double) -> CMTimeRange? {
        guard start.isFinite, end.isFinite, duration.isFinite, duration > 0 else { return nil }
        let lower = max(0, min(start, duration))
        let upper = max(0, min(end, duration))
        guard upper - lower >= minimumSeconds else { return nil }
        return CMTimeRange(start: CMTime(seconds: lower, preferredTimescale: 600),
                           end: CMTime(seconds: upper, preferredTimescale: 600))
    }
}

enum GIFPlan {
    static let defaultFPS = 12
    static let defaultMaxWidth = 800
    static let maxSeconds = 30.0

    /// Whether the GIF will stop short of the whole recording.
    static func isCapped(duration: Double) -> Bool { duration > maxSeconds }

    /// When each frame is taken: `fps` a second over at most `maxSeconds`.
    static func frameTimes(duration: Double, fps: Int = defaultFPS, maxSeconds: Double = GIFPlan.maxSeconds) -> [Double] {
        guard duration > 0, fps > 0 else { return [] }
        let count = max(1, Int((min(duration, maxSeconds) * Double(fps)).rounded(.down)))
        return (0..<count).map { Double($0) / Double(fps) }
    }

    /// The picture size: no wider than `maxWidth`, same shape, both sides even.
    static func size(width: Double, height: Double, maxWidth: Int = defaultMaxWidth) -> (width: Int, height: Int) {
        guard width > 0, height > 0 else { return (2, 2) }
        let scale = min(1, Double(maxWidth) / width)
        func even(_ value: Double) -> Int { max(2, Int(value) / 2 * 2) }
        return (even(width * scale), even(height * scale))
    }
}

enum TranscriptPlan {
    /// The most audio recognized at once.
    static let chunkSeconds = 55.0

    struct Chunk: Equatable, Sendable {
        var start: Double
        var duration: Double
    }

    static func chunks(duration: Double, length: Double = chunkSeconds) -> [Chunk] {
        guard duration > 0, duration.isFinite, length > 0 else { return [] }
        var result: [Chunk] = []
        var start = 0.0
        while start < duration {
            result.append(Chunk(start: start, duration: min(length, duration - start)))
            start += length
        }
        return result
    }

    /// "00:55", or "1:02:05" from an hour on.
    static func stamp(_ seconds: Double) -> String {
        let total = max(0, Int(seconds))
        let h = total / 3600, m = total % 3600 / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }

    /// One "[00:55] words" line per chunk that had words.
    static func document(_ parts: [(start: Double, text: String)]) -> String {
        parts
            .filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .map { "[\(stamp($0.start))] \($0.text.trimmingCharacters(in: .whitespacesAndNewlines))" }
            .joined(separator: "\n")
    }
}

// MARK: - Work

enum RecordingTools {
    // MARK: Trim

    static func trim(source: URL, range: CMTimeRange, progress: @escaping ToolProgress) async throws -> URL {
        let asset = AVURLAsset(url: source)
        let duration = try await asset.load(.duration).seconds
        guard let range = TrimRange.validated(start: range.start.seconds, end: range.end.seconds, duration: duration) else {
            throw RecordingToolError.invalidRange
        }
        let output = RecordingOutput.url(for: source, kind: .trimmed)
        let type: AVFileType = source.pathExtension.lowercased() == "mp4" ? .mp4 : .mov
        do {
            try await export(asset: asset, preset: AVAssetExportPresetPassthrough, type: type,
                             range: range, to: output, progress: progress)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            try? FileManager.default.removeItem(at: output)
            try await export(asset: asset, preset: AVAssetExportPresetHighestQuality, type: type,
                             range: range, to: output, progress: progress)
        }
        return output
    }

    /// Runs one export session to completion, polling its progress.
    static func export(
        asset: AVAsset, preset: String, type: AVFileType, range: CMTimeRange?,
        to url: URL, progress: @escaping ToolProgress
    ) async throws {
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else {
            throw RecordingToolError.failed("This recording can't be exported.")
        }
        session.outputURL = url
        session.outputFileType = session.supportedFileTypes.contains(type) ? type : (session.supportedFileTypes.first ?? type)
        if let range { session.timeRange = range }
        let box = SessionBox(session)
        let poller = Task {
            while !Task.isCancelled {
                progress(Double(box.session.progress))
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        defer { poller.cancel() }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                box.session.exportAsynchronously {
                    switch box.session.status {
                    case .completed: continuation.resume()
                    case .cancelled: continuation.resume(throwing: CancellationError())
                    default:
                        continuation.resume(throwing: RecordingToolError.failed(
                            box.session.error?.localizedDescription ?? "The export failed."))
                    }
                }
            }
        } onCancel: {
            box.session.cancelExport()
        }
        try Task.checkCancellation()
        progress(1)
    }

    private final class SessionBox: @unchecked Sendable {
        let session: AVAssetExportSession
        init(_ session: AVAssetExportSession) { self.session = session }
    }

    // MARK: GIF

    static func exportGIF(
        source: URL, fps: Int = GIFPlan.defaultFPS, maxWidth: Int = GIFPlan.defaultMaxWidth,
        progress: @escaping ToolProgress
    ) async throws -> URL {
        let asset = AVURLAsset(url: source)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw RecordingToolError.noVideo }
        let duration = try await asset.load(.duration).seconds
        let (naturalSize, transform) = try await track.load(.naturalSize, .preferredTransform)
        let shown = naturalSize.applying(transform)
        let size = GIFPlan.size(width: abs(shown.width), height: abs(shown.height), maxWidth: maxWidth)
        let times = GIFPlan.frameTimes(duration: duration, fps: fps)
        guard !times.isEmpty else { throw RecordingToolError.noVideo }

        let output = RecordingOutput.url(for: source, kind: .gif)
        guard let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.gif.identifier as CFString, times.count, nil) else {
            throw RecordingToolError.failed("Couldn't create the GIF file.")
        }
        CGImageDestinationSetProperties(destination, [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0],
        ] as CFDictionary)
        let frameProperties = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1.0 / Double(fps)]] as CFDictionary

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        generator.maximumSize = CGSize(width: size.width, height: size.height)

        do {
            var done = 0
            let requested = times.map { CMTime(seconds: $0, preferredTimescale: 600) }
            for await result in generator.images(for: requested) {
                if Task.isCancelled {
                    generator.cancelAllCGImageGeneration()
                    throw CancellationError()
                }
                let image = try result.image
                CGImageDestinationAddImage(destination, resized(image, to: size) ?? image, frameProperties)
                done += 1
                progress(Double(done) / Double(times.count) * 0.95)
            }
            try Task.checkCancellation()
            guard done == times.count else { throw RecordingToolError.failed("Some frames couldn't be read.") }
            guard CGImageDestinationFinalize(destination) else { throw RecordingToolError.failed("Couldn't write the GIF.") }
        } catch {
            try? FileManager.default.removeItem(at: output)
            throw error
        }
        progress(1)
        return output
    }

    /// The image at exactly `size` (the generator can be a pixel off).
    private static func resized(_ image: CGImage, to size: (width: Int, height: Int)) -> CGImage? {
        guard image.width != size.width || image.height != size.height,
              let context = CGContext(data: nil, width: size.width, height: size.height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: size.width, height: size.height))
        return context.makeImage()
    }

    // MARK: Transcript

    /// Transcribes the recording on this Mac, a chunk at a time, into
    /// "<name> transcript.txt". Returns the file and its text.
    static func transcribe(
        source: URL, transcriber: any ChunkTranscribing, progress: @escaping ToolProgress
    ) async throws -> (url: URL, text: String) {
        let asset = AVURLAsset(url: source)
        guard try await !asset.loadTracks(withMediaType: .audio).isEmpty else { throw RecordingToolError.noAudio }
        let duration = try await asset.load(.duration).seconds
        let chunks = TranscriptPlan.chunks(duration: duration)
        guard !chunks.isEmpty else { throw RecordingToolError.noAudio }
        try await transcriber.prepare()

        let scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("mochi-transcript-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }

        var parts: [(start: Double, text: String)] = []
        for (index, chunk) in chunks.enumerated() {
            try Task.checkCancellation()
            let file = scratch.appendingPathComponent("chunk-\(index).m4a")
            let range = CMTimeRange(start: CMTime(seconds: chunk.start, preferredTimescale: 600),
                                    duration: CMTime(seconds: chunk.duration, preferredTimescale: 600))
            try await export(asset: asset, preset: AVAssetExportPresetAppleM4A, type: .m4a,
                             range: range, to: file, progress: { _ in })
            let text = try await transcriber.transcribe(file)
            parts.append((chunk.start, text))
            try? FileManager.default.removeItem(at: file)
            progress(Double(index + 1) / Double(chunks.count))
        }
        let text = TranscriptPlan.document(parts)
        guard !text.isEmpty else { throw RecordingToolError.noSpeech }
        let output = RecordingOutput.url(for: source, kind: .transcript)
        try text.appending("\n").write(to: output, atomically: true, encoding: .utf8)
        return (output, text)
    }
}
