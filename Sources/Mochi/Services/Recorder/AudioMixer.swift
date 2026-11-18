import AVFoundation

/// Folds a movie's audio tracks (system audio and the microphone) into one
/// AAC track, copying the video as is. One track is what Slack, Mail and
/// most players expect; many play only the first of several.
///
/// Runs after recording: decoding and re-encoding audio is quick, and the
/// video is never re-encoded.
enum AudioMixer {
    /// The system sound sits under the voice; together they stay below full
    /// scale so loud speech over loud audio doesn't clip.
    static let systemVolume: Float = 0.6
    static let microphoneVolume: Float = 0.85

    static func mixAudioTracks(of source: URL, into destination: URL) async throws {
        let asset = AVURLAsset(url: source)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        guard let videoTrack = videoTracks.first, audioTracks.count >= 2 else {
            throw RecordingFailure.captureFailed("Nothing to mix.")
        }
        let videoFormat = try await videoTrack.load(.formatDescriptions).first
        let transform = try await videoTrack.load(.preferredTransform)

        let reader = try AVAssetReader(asset: asset)
        let videoOut = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: nil)
        videoOut.alwaysCopiesSampleData = false
        let audioOut = AVAssetReaderAudioMixOutput(audioTracks: audioTracks, audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false,
            AVLinearPCMIsBigEndianKey: false,
        ])
        // The writer adds system audio first, then the microphone.
        let mix = AVMutableAudioMix()
        mix.inputParameters = audioTracks.enumerated().map { index, track in
            let parameters = AVMutableAudioMixInputParameters(track: track)
            parameters.setVolume(index == 0 ? systemVolume : microphoneVolume, at: .zero)
            return parameters
        }
        audioOut.audioMix = mix
        guard reader.canAdd(videoOut), reader.canAdd(audioOut) else {
            throw RecordingFailure.captureFailed("The recording couldn't be read back.")
        }
        reader.add(videoOut)
        reader.add(audioOut)

        try? FileManager.default.removeItem(at: destination)
        let writer = try AVAssetWriter(outputURL: destination, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        let videoIn = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: videoFormat)
        videoIn.transform = transform
        let audioIn = AVAssetWriterInput(mediaType: .audio, outputSettings: MovieWriter.aac(channels: 2))
        guard writer.canAdd(videoIn), writer.canAdd(audioIn) else {
            throw RecordingFailure.captureFailed("The mixed recording couldn't be written.")
        }
        writer.add(videoIn)
        writer.add(audioIn)

        guard reader.startReading() else {
            throw reader.error ?? RecordingFailure.captureFailed("The recording couldn't be read back.")
        }
        guard writer.startWriting() else {
            reader.cancelReading()
            throw writer.error ?? RecordingFailure.captureFailed("The mixed recording couldn't be written.")
        }
        writer.startSession(atSourceTime: .zero)

        let job = MixJob(reader: reader, writer: writer)
        try await job.run(pairs: [(videoOut, videoIn), (audioOut, audioIn)])
    }
}

/// Pumps reader outputs into writer inputs. Each pair runs on its own queue;
/// the job finishes when every pair has run dry.
private final class MixJob: @unchecked Sendable {
    let reader: AVAssetReader
    let writer: AVAssetWriter

    init(reader: AVAssetReader, writer: AVAssetWriter) {
        self.reader = reader
        self.writer = writer
    }

    func run(pairs: [(AVAssetReaderOutput, AVAssetWriterInput)]) async throws {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let group = DispatchGroup()
            for (index, (output, input)) in pairs.enumerated() {
                group.enter()
                let queue = DispatchQueue(label: "notch.recorder.mix.\(index)")
                let pair = Pair(output: output, input: input)
                input.requestMediaDataWhenReady(on: queue) { [self] in
                    guard !pair.done else { return }
                    while pair.input.isReadyForMoreMediaData {
                        if reader.status == .reading, let buffer = pair.output.copyNextSampleBuffer() {
                            if !pair.input.append(buffer) {
                                // The writer stopped (failed or cancelled): this track is over.
                                pair.done = true
                                group.leave()
                                return
                            }
                        } else {
                            pair.done = true
                            pair.input.markAsFinished()
                            group.leave()
                            return
                        }
                    }
                    if writer.status == .failed, !pair.done {
                        pair.done = true
                        group.leave()
                    }
                }
            }
            group.notify(queue: .global()) { continuation.resume() }
        }

        if reader.status == .failed || writer.status == .failed {
            reader.cancelReading()
            writer.cancelWriting()
            throw writer.error ?? reader.error ?? RecordingFailure.captureFailed("Mixing the audio failed.")
        }
        await writer.finishWriting()
        if writer.status != .completed {
            throw writer.error ?? RecordingFailure.captureFailed("Mixing the audio failed.")
        }
    }

    private final class Pair: @unchecked Sendable {
        let output: AVAssetReaderOutput
        let input: AVAssetWriterInput
        var done = false

        init(output: AVAssetReaderOutput, input: AVAssetWriterInput) {
            self.output = output
            self.input = input
        }
    }
}
