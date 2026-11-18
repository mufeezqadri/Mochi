import AVFoundation
import CoreMedia

/// Maps capture times to movie times across pauses. Pure, so it is tested
/// directly. Every capture clock here is the host clock.
struct PauseTimeline: Equatable, Sendable {
    /// Total time spent paused so far; subtracted from every sample.
    private(set) var offset: CMTime = .zero
    private(set) var pausedAt: CMTime?
    /// Samples captured before this moment (during or before the last
    /// pause) are dropped, so nothing recorded while paused slips in late.
    private(set) var resumedAt: CMTime = .negativeInfinity

    var isPaused: Bool { pausedAt != nil }

    mutating func pause(at time: CMTime) {
        guard pausedAt == nil else { return }
        pausedAt = time
    }

    mutating func resume(at time: CMTime) {
        guard let paused = pausedAt else { return }
        offset = offset + max(.zero, time - paused)
        pausedAt = nil
        resumedAt = time
    }

    /// The movie time for a sample captured at `time`, or nil to drop it.
    func map(_ time: CMTime) -> CMTime? {
        if let paused = pausedAt, time >= paused { return nil }
        if time < resumedAt { return nil }
        return time - offset
    }

    /// Where the movie ends when it is stopped at `time`.
    func end(at time: CMTime) -> CMTime {
        (pausedAt ?? time) - offset
    }
}

/// Writes H.264 video and AAC audio to an .mp4 with AVAssetWriter. All work
/// happens on `queue`, which is also the queue the capture callbacks use, so
/// appends never race with pause, resume or finish.
///
/// Up to two audio tracks: system audio and the microphone. When both are
/// recorded, `AudioMixer` folds them into one track after recording.
final class MovieWriter: @unchecked Sendable {
    enum Track: Hashable, Sendable {
        case video, system, microphone
    }

    let queue = DispatchQueue(label: "notch.recorder.writer", qos: .userInitiated)
    let url: URL
    /// Called once, on `queue`, when the writer fails (disk full, encoder error).
    var onFailure: (@Sendable (Error) -> Void)?

    private let writer: AVAssetWriter
    private let video: AVAssetWriterInput
    private let system: AVAssetWriterInput?
    private let microphone: AVAssetWriterInput?
    private let micConverter = AudioFormatConverter(
        target: AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 1, interleaved: false)!
    )
    private var timeline = PauseTimeline()
    private var sessionStart: CMTime?
    private var lastVideo: CMTime?
    private var audioEnd: [Track: CMTime] = [:]
    private var failed = false

    var hasMicrophone: Bool { microphone != nil }
    var hasSystemAudio: Bool { system != nil }

    init(url: URL, width: Int, height: Int, frameRate: Int, systemAudio: Bool, microphone: Bool) throws {
        self.url = url
        try? FileManager.default.removeItem(at: url)
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true

        video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: VideoDimensions.bitRate(width: width, height: height, frameRate: frameRate),
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoMaxKeyFrameIntervalKey: frameRate * 2,
                // Still screens send few frames, so cap the gap in time too.
                AVVideoMaxKeyFrameIntervalDurationKey: 2,
                AVVideoExpectedSourceFrameRateKey: frameRate,
                AVVideoAllowFrameReorderingKey: false,
            ] as [String: Any],
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
        ])
        video.expectsMediaDataInRealTime = true
        writer.add(video)

        if systemAudio {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: Self.aac(channels: 2))
            input.expectsMediaDataInRealTime = true
            writer.add(input)
            system = input
        } else {
            system = nil
        }
        if microphone {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: Self.aac(channels: 1))
            input.expectsMediaDataInRealTime = true
            writer.add(input)
            self.microphone = input
        } else {
            self.microphone = nil
        }

        guard writer.startWriting() else {
            throw writer.error ?? RecordingFailure.captureFailed("The movie file couldn't be created.")
        }
    }

    static func aac(channels: Int) -> [String: Any] {
        [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: channels,
            AVEncoderBitRateKey: channels == 1 ? 96_000 : 160_000,
        ]
    }

    // MARK: Samples (on `queue`)

    func append(_ buffer: CMSampleBuffer, to track: Track) {
        guard !failed else { return }
        guard writer.status == .writing else { return fail(writer.error) }
        guard buffer.isValid, let time = timeline.map(buffer.presentationTimeStamp) else { return }

        switch track {
        case .video:
            if sessionStart == nil {
                writer.startSession(atSourceTime: time)
                sessionStart = time
            }
            if let lastVideo, time <= lastVideo { return }
            guard video.isReadyForMoreMediaData,
                  let timed = Self.retimed(buffer, by: timeline.offset) else { return }
            if video.append(timed) { lastVideo = time } else { fail(writer.error) }

        case .system, .microphone:
            guard let start = sessionStart, time >= start,
                  let input = track == .system ? system : microphone else { return }
            // Overlaps happen around a resume; a later buffer wins only if it moves forward.
            if let end = audioEnd[track], time + CMTime(value: 1, timescale: 1000) < end { return }
            let source = track == .microphone ? micConverter.convert(buffer) : buffer
            guard let source, input.isReadyForMoreMediaData,
                  let timed = Self.retimed(source, by: timeline.offset) else { return }
            if input.append(timed) {
                audioEnd[track] = time + source.duration
            } else {
                fail(writer.error)
            }
        }
    }

    private func fail(_ error: Error?) {
        guard !failed else { return }
        failed = true
        onFailure?(error ?? RecordingFailure.captureFailed("The movie couldn't be written."))
    }

    // MARK: Control

    func pause(at time: CMTime) {
        queue.async { self.timeline.pause(at: time) }
    }

    func resume(at time: CMTime) {
        queue.async { self.timeline.resume(at: time) }
    }

    /// Ends the movie at `time` (host clock) and writes it out.
    func finish(at time: CMTime) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async { [self] in
                guard sessionStart != nil else {
                    if writer.status == .writing { writer.cancelWriting() }
                    try? FileManager.default.removeItem(at: url)
                    continuation.resume(throwing: RecordingFailure.nothingRecorded)
                    return
                }
                guard writer.status == .writing else {
                    continuation.resume(throwing: writer.error ?? RecordingFailure.captureFailed("The movie couldn't be written."))
                    return
                }
                var end = timeline.end(at: time)
                if let lastVideo, end < lastVideo { end = lastVideo }
                writer.endSession(atSourceTime: end)
                video.markAsFinished()
                system?.markAsFinished()
                microphone?.markAsFinished()
                writer.finishWriting { [self] in
                    if writer.status == .completed {
                        continuation.resume()
                    } else {
                        continuation.resume(throwing: writer.error ?? RecordingFailure.captureFailed("The movie couldn't be finished."))
                    }
                }
            }
        }
    }

    /// Stops writing and removes the file.
    func cancel() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            queue.async { [self] in
                failed = true
                if writer.status == .writing { writer.cancelWriting() }
                try? FileManager.default.removeItem(at: url)
                continuation.resume()
            }
        }
    }

    // MARK: Helpers

    /// A copy of `buffer` moved earlier by `offset` (time spent paused).
    static func retimed(_ buffer: CMSampleBuffer, by offset: CMTime) -> CMSampleBuffer? {
        guard offset != .zero else { return buffer }
        var count: CMItemCount = 0
        guard CMSampleBufferGetSampleTimingInfoArray(buffer, entryCount: 0, arrayToFill: nil, entriesNeededOut: &count) == noErr,
              count > 0 else { return nil }
        var timings = [CMSampleTimingInfo](repeating: CMSampleTimingInfo(), count: count)
        guard CMSampleBufferGetSampleTimingInfoArray(buffer, entryCount: count, arrayToFill: &timings, entriesNeededOut: &count) == noErr else {
            return nil
        }
        for i in timings.indices {
            timings[i].presentationTimeStamp = timings[i].presentationTimeStamp - offset
            if timings[i].decodeTimeStamp.isValid {
                timings[i].decodeTimeStamp = timings[i].decodeTimeStamp - offset
            }
        }
        var copy: CMSampleBuffer?
        let status = CMSampleBufferCreateCopyWithNewTiming(
            allocator: kCFAllocatorDefault, sampleBuffer: buffer,
            sampleTimingEntryCount: count, sampleTimingArray: &timings, sampleBufferOut: &copy
        )
        return status == noErr ? copy : nil
    }
}

/// Converts audio sample buffers of any PCM format (a microphone's native
/// format varies: mono or stereo, 16–96 kHz) into one fixed format, so the
/// AAC encoder always gets what it was set up for.
final class AudioFormatConverter: @unchecked Sendable {
    let target: AVAudioFormat
    private var converter: AVAudioConverter?
    private var source: AVAudioFormat?

    init(target: AVAudioFormat) {
        self.target = target
    }

    func convert(_ buffer: CMSampleBuffer) -> CMSampleBuffer? {
        guard let description = buffer.formatDescription else { return nil }
        let format = AVAudioFormat(cmAudioFormatDescription: description)
        let frames = AVAudioFrameCount(CMSampleBufferGetNumSamples(buffer))
        guard frames > 0, let input = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return nil }
        input.frameLength = frames
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(
            buffer, at: 0, frameCount: Int32(frames), into: input.mutableAudioBufferList
        ) == noErr else { return nil }

        if format == target {
            return Self.sampleBuffer(from: input, at: buffer.presentationTimeStamp)
        }
        if converter == nil || source != format {
            converter = AVAudioConverter(from: format, to: target)
            source = format
        }
        guard let converter else { return nil }
        let capacity = AVAudioFrameCount(Double(frames) * target.sampleRate / format.sampleRate) + 64
        guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return nil }
        final class Fed: @unchecked Sendable { var done = false }
        let fed = Fed()
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, outStatus in
            if fed.done {
                outStatus.pointee = .noDataNow
                return nil
            }
            fed.done = true
            outStatus.pointee = .haveData
            return input
        }
        guard status != .error, output.frameLength > 0 else { return nil }
        return Self.sampleBuffer(from: output, at: buffer.presentationTimeStamp)
    }

    static func sampleBuffer(from pcm: AVAudioPCMBuffer, at time: CMTime) -> CMSampleBuffer? {
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: CMTimeScale(pcm.format.sampleRate)),
            presentationTimeStamp: time,
            decodeTimeStamp: .invalid
        )
        var buffer: CMSampleBuffer?
        guard CMSampleBufferCreate(
            allocator: kCFAllocatorDefault, dataBuffer: nil, dataReady: false,
            makeDataReadyCallback: nil, refcon: nil, formatDescription: pcm.format.formatDescription,
            sampleCount: CMItemCount(pcm.frameLength), sampleTimingEntryCount: 1, sampleTimingArray: &timing,
            sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &buffer
        ) == noErr, let buffer else { return nil }
        guard CMSampleBufferSetDataBufferFromAudioBufferList(
            buffer, blockBufferAllocator: kCFAllocatorDefault, blockBufferMemoryAllocator: kCFAllocatorDefault,
            flags: 0, bufferList: pcm.audioBufferList
        ) == noErr else { return nil }
        return buffer
    }
}
