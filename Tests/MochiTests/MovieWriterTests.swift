import AVFoundation
import CoreMedia
import Testing
@testable import Mochi

/// The writer and the mixer, fed synthetic frames and sound (no capture):
/// an H.264 + AAC .mp4 comes out, a pause is cut out of it, and the two
/// audio tracks fold into one.
@Suite("Movie writer")
struct MovieWriterTests {
    static let fps = 30

    /// A solid BGRA frame at `time`.
    static func frame(at time: CMTime, shade: UInt8) throws -> CMSampleBuffer {
        var pixels: CVPixelBuffer?
        CVPixelBufferCreate(kCFAllocatorDefault, 320, 200, kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pixels)
        let buffer = try #require(pixels)
        CVPixelBufferLockBaseAddress(buffer, [])
        memset(CVPixelBufferGetBaseAddress(buffer), Int32(shade), CVPixelBufferGetDataSize(buffer))
        CVPixelBufferUnlockBaseAddress(buffer, [])
        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: buffer, formatDescriptionOut: &format)
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: CMTimeScale(fps)),
                                        presentationTimeStamp: time, decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: buffer,
                                                 formatDescription: try #require(format), sampleTiming: &timing,
                                                 sampleBufferOut: &sample)
        return try #require(sample)
    }

    /// `frames` of a quiet sine in `format`, starting at `time`.
    static func tone(at time: CMTime, format: AVAudioFormat, frames: Int) throws -> CMSampleBuffer {
        let pcm = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)))
        pcm.frameLength = AVAudioFrameCount(frames)
        for channel in 0..<Int(format.channelCount) {
            let data = try #require(pcm.floatChannelData)[channel]
            for i in 0..<frames { data[i] = 0.1 * sin(Float(i) * 0.05) }
        }
        return try #require(AudioFormatConverter.sampleBuffer(from: pcm, at: time))
    }

    @Test func writesCutsPausesAndMixes() async throws {
        let dir = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(dir) }
        let url = dir.appendingPathComponent("raw.mp4")
        let writer = try MovieWriter(url: url, width: 320, height: 200, frameRate: Self.fps,
                                     systemAudio: true, microphone: true)
        let system = try #require(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 2, interleaved: false))
        // A microphone in another format, so the converter has work to do.
        let mic = try #require(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 44_100, channels: 2, interleaved: false))

        // Three seconds on the host clock from 1000 s; paused from 1.0 s to 2.0 s.
        let start = 1000.0
        func host(_ seconds: Double) -> CMTime { CMTime(seconds: start + seconds, preferredTimescale: 90_000) }
        for n in 0..<(3 * Self.fps) {
            let t = Double(n) / Double(Self.fps)
            if n == Self.fps { writer.pause(at: host(1.0)) }
            if n == 2 * Self.fps { writer.resume(at: host(2.0)) }
            let video = try Self.frame(at: host(t), shade: UInt8(n * 2))
            let sound = try Self.tone(at: host(t), format: system, frames: 1600)
            let voice = try Self.tone(at: host(t), format: mic, frames: 1470)
            writer.queue.sync {
                writer.append(video, to: .video)
                writer.append(sound, to: .system)
                writer.append(voice, to: .microphone)
            }
            try await Task.sleep(for: .milliseconds(2))
        }
        try await writer.finish(at: host(3.0))

        let raw = AVURLAsset(url: url)
        let rawDuration = try await raw.load(.duration).seconds
        #expect(abs(rawDuration - 2.0) < 0.1, "a 3 s recording with a 1 s pause lasts about 2 s, not \(rawDuration)")
        #expect(try await raw.loadTracks(withMediaType: .video).count == 1)
        #expect(try await raw.loadTracks(withMediaType: .audio).count == 2)

        let mixed = dir.appendingPathComponent("mixed.mp4")
        try await AudioMixer.mixAudioTracks(of: url, into: mixed)
        let movie = AVURLAsset(url: mixed)
        #expect(abs(try await movie.load(.duration).seconds - 2.0) < 0.1)
        let videoTracks = try await movie.loadTracks(withMediaType: .video)
        let audioTracks = try await movie.loadTracks(withMediaType: .audio)
        #expect(videoTracks.count == 1)
        #expect(audioTracks.count == 1)
        let videoFormat = try #require(try await videoTracks.first?.load(.formatDescriptions).first)
        #expect(CMFormatDescriptionGetMediaSubType(videoFormat) == kCMVideoCodecType_H264)
        let audioFormat = try #require(try await audioTracks.first?.load(.formatDescriptions).first)
        #expect(CMFormatDescriptionGetMediaSubType(audioFormat) == kAudioFormatMPEG4AAC)
        #expect(CMVideoFormatDescriptionGetDimensions(videoFormat).width == 320)
    }

    @Test func nothingRecordedLeavesNoFile() async throws {
        let dir = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(dir) }
        let url = dir.appendingPathComponent("empty.mp4")
        let writer = try MovieWriter(url: url, width: 320, height: 200, frameRate: 30, systemAudio: false, microphone: false)
        await #expect(throws: RecordingFailure.nothingRecorded) {
            try await writer.finish(at: CMTime(seconds: 5, preferredTimescale: 600))
        }
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func cancelRemovesTheFile() async throws {
        let dir = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(dir) }
        let url = dir.appendingPathComponent("gone.mp4")
        let writer = try MovieWriter(url: url, width: 320, height: 200, frameRate: 30, systemAudio: false, microphone: false)
        let frame = try Self.frame(at: CMTime(seconds: 1, preferredTimescale: 600), shade: 40)
        writer.queue.sync { writer.append(frame, to: .video) }
        await writer.cancel()
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func retimingMovesEveryTimestamp() throws {
        let frame = try Self.frame(at: CMTime(seconds: 10, preferredTimescale: 600), shade: 0)
        let moved = try #require(MovieWriter.retimed(frame, by: CMTime(seconds: 4, preferredTimescale: 600)))
        #expect(moved.presentationTimeStamp == CMTime(seconds: 6, preferredTimescale: 600))
        #expect(MovieWriter.retimed(frame, by: .zero) === frame)
    }
}
