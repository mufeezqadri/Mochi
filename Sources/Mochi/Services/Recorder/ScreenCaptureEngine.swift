import AppKit
import AVFoundation
import os
import ScreenCaptureKit

/// Records with ScreenCaptureKit into `MovieWriter`.
///
/// - Video: an `SCStream` of the display (Mochi's own windows left out,
///   except the camera bubble), one window, or a dragged area.
/// - System audio: the same stream (`capturesAudio`), without Mochi's own sounds.
/// - Microphone: on macOS 15 the same stream (`captureMicrophone`); on
///   macOS 14 a separate `AVCaptureSession` (`MicrophoneCapture`).
///
/// `SCRecordingOutput` (macOS 15) is not used: it can't pause and it keeps
/// the microphone and system audio as separate tracks. One `AVAssetWriter`
/// path serves every version instead, and `AudioMixer` mixes the two audio
/// tracks into one when both were recorded.
@MainActor
final class ScreenCaptureEngine: ScreenRecorderEngine {
    var onInterruption: ((RecordingInterruption) -> Void)?

    private var stream: SCStream?
    private var sink: StreamSink?
    private var writer: MovieWriter?
    private var microphone: MicrophoneCapture?
    private var finalURL: URL?
    /// Window recordings with the camera: keeps the crop on the window as it moves.
    private var windowFollow: Task<Void, Never>?

    /// Debug: `NOTCH_RECORDER_LEGACY_MIC=1` records the microphone through
    /// AVCaptureSession (the macOS 14 path) on newer systems too.
    private let forceLegacyMicrophone = ProcessInfo.processInfo.environment["NOTCH_RECORDER_LEGACY_MIC"] == "1"

    func start(_ request: RecordingRequest, finalURL url: URL) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let (filter, pixelSize, sourceRect) = try Self.filter(for: request, in: content)

        let size = VideoDimensions.fit(width: pixelSize.width, height: pixelSize.height)
        let config = SCStreamConfiguration()
        config.width = size.width
        config.height = size.height
        if let sourceRect { config.sourceRect = sourceRect }
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(request.frameRate))
        // The encoder's own format (no per-frame BGRA → YUV conversion, half
        // the memory), tagged BT.709 like the movie.
        config.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        config.colorMatrix = CGDisplayStream.yCbCrMatrix_ITU_R_709_2
        config.colorSpaceName = CGColorSpace.itur_709
        config.showsCursor = true
        config.queueDepth = 8
        config.capturesAudio = request.systemAudio
        config.excludesCurrentProcessAudio = true
        config.sampleRate = 48_000
        config.channelCount = 2

        var streamMicrophone = false
        if let micID = request.microphoneID, !forceLegacyMicrophone, #available(macOS 15.0, *) {
            config.captureMicrophone = true
            if let device = MicrophoneCapture.device(id: micID) {
                config.microphoneCaptureDeviceID = device.uniqueID
            }
            streamMicrophone = true
        }

        let partial = RecordingFiles.partialURL(for: url)
        let writer = try MovieWriter(
            url: partial, width: size.width, height: size.height, frameRate: request.frameRate,
            systemAudio: request.systemAudio, microphone: request.microphoneID != nil
        )
        writer.onFailure = { [weak self] error in
            let ns = error as NSError
            let diskFull = (ns.domain == NSCocoaErrorDomain && ns.code == NSFileWriteOutOfSpaceError)
                || (ns.domain == NSPOSIXErrorDomain && ns.code == Int(ENOSPC))
            let detail = error.localizedDescription
            Task { @MainActor in
                self?.onInterruption?(diskFull ? .diskFull : .failed(detail))
            }
        }

        let sink = StreamSink(writer: writer) { [weak self] in
            Task { @MainActor in self?.onInterruption?(.sourceLost) }
        }
        let stream = SCStream(filter: filter, configuration: config, delegate: sink)
        var microphone: MicrophoneCapture?
        do {
            try stream.addStreamOutput(sink, type: .screen, sampleHandlerQueue: writer.queue)
            if request.systemAudio {
                try stream.addStreamOutput(sink, type: .audio, sampleHandlerQueue: writer.queue)
            }
            if streamMicrophone, #available(macOS 15.0, *) {
                try stream.addStreamOutput(sink, type: .microphone, sampleHandlerQueue: writer.queue)
            }
            if let micID = request.microphoneID, !streamMicrophone {
                microphone = try MicrophoneCapture(deviceID: micID, writer: writer)
            }
            try await stream.startCapture()
        } catch {
            // Nothing half-written is left behind.
            await writer.cancel()
            throw error
        }
        microphone?.start()
        if case .window(let id) = request.target, let sourceRect {
            follow(window: id, from: sourceRect, display: content.displays, config: config, stream: stream, sink: sink)
        }
        self.stream = stream
        self.sink = sink
        self.writer = writer
        self.microphone = microphone
        finalURL = url
    }

    func pause() {
        writer?.pause(at: Self.hostNow())
    }

    func resume() {
        writer?.resume(at: Self.hostNow())
    }

    func finish() async throws -> URL {
        let end = Self.hostNow()
        guard let writer, let finalURL else { throw RecordingFailure.nothingRecorded }
        await tearDownCapture()
        self.writer = nil
        do {
            try await writer.finish(at: end)
        } catch {
            try? FileManager.default.removeItem(at: writer.url)
            throw error
        }

        var movie = writer.url
        if writer.hasMicrophone && writer.hasSystemAudio {
            let mixed = movie.deletingLastPathComponent()
                .appendingPathComponent(".\(UUID().uuidString).mixing.mp4")
            do {
                try await AudioMixer.mixAudioTracks(of: movie, into: mixed)
                try? FileManager.default.removeItem(at: movie)
                movie = mixed
            } catch {
                // Keep the two-track movie: still complete and playable.
                try? FileManager.default.removeItem(at: mixed)
            }
        }

        // The dated name may have been taken while recording.
        let destination = FileManager.default.fileExists(atPath: finalURL.path)
            ? RecordingFiles.url(in: finalURL.deletingLastPathComponent(), date: Date())
            : finalURL
        try FileManager.default.moveItem(at: movie, to: destination)
        self.finalURL = nil
        return destination
    }

    func cancel() async {
        await tearDownCapture()
        await writer?.cancel()
        writer = nil
        finalURL = nil
    }

    /// Moves the crop with the window (checked four times a second), holds
    /// the last picture while the window is hidden (minimized or on another
    /// Space, which would otherwise record black), and stops the recording,
    /// keeping what it has, if the window closes.
    private func follow(window id: CGWindowID, from start: CGRect, display displays: [SCDisplay],
                        config: SCStreamConfiguration, stream: SCStream, sink: StreamSink) {
        // The display the window was on when the stream started (the one the
        // filter captures): its window-server frame holds the window's middle.
        guard let window = WindowCrop.frame(of: id),
              let display = displays.first(where: { $0.frame.contains(CGPoint(x: window.midX, y: window.midY)) })
                ?? displays.first(where: { $0.frame.intersects(window) }) else { return }
        let displayFrame = display.frame
        nonisolated(unsafe) let config = config
        nonisolated(unsafe) let stream = stream
        windowFollow = Task { [weak self] in
            var current = start
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                guard let state = WindowCrop.state(of: id) else {
                    self?.onInterruption?(.sourceLost)
                    return
                }
                sink.holdsPicture = !state.onScreen
                guard let rect = WindowCrop.rect(window: state.frame, display: displayFrame), rect != current else { continue }
                guard !Task.isCancelled else { return }
                current = rect
                config.sourceRect = rect
                try? await stream.updateConfiguration(config)
            }
        }
    }

    private func tearDownCapture() async {
        windowFollow?.cancel()
        windowFollow = nil
        await microphone?.stop()
        microphone = nil
        if let stream {
            try? await stream.stopCapture()
        }
        stream = nil
        sink = nil
    }

    func windows() async throws -> [WindowChoice] {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        let own = ProcessInfo.processInfo.processIdentifier
        let screens = NSScreen.screens
        return content.windows
            .filter { window in
                guard let app = window.owningApplication, app.processID != own else { return false }
                return window.windowLayer == 0 && window.frame.width >= 80 && window.frame.height >= 60
                    && !app.applicationName.isEmpty
            }
            .map { window in
                let center = CGPoint(x: window.frame.midX, y: window.frame.midY)
                let display = screens.first { $0.cgFrame.contains(center) }?.displayID
                return WindowChoice(id: window.windowID, appName: window.owningApplication?.applicationName ?? "",
                                    title: window.title ?? "", displayID: display)
            }
            .sorted { ($0.appName.localizedLowercase, $0.title) < ($1.appName.localizedLowercase, $1.title) }
    }

    // MARK: Filter

    /// The content filter, the source's size in pixels, and the area to crop to.
    private static func filter(
        for request: RecordingRequest, in content: SCShareableContent
    ) throws -> (SCContentFilter, CGSize, CGRect?) {
        switch request.target {
        case .window(let id):
            guard let window = content.windows.first(where: { $0.windowID == id }) else {
                throw RecordingFailure.sourceUnavailable
            }
            let kept = content.windows.filter { request.keepWindowIDs.contains($0.windowID) }
            // With the camera on, a window-only filter can't show the bubble
            // (another window), so record that window plus the bubble from
            // its display, cropped to the window.
            if !kept.isEmpty, let display = content.displays.first(where: { $0.frame.contains(CGPoint(x: window.frame.midX, y: window.frame.midY)) })
                ?? content.displays.first(where: { $0.frame.intersects(window.frame) }) {
                let filter = SCContentFilter(display: display, including: [window] + kept)
                let scale = CGFloat(filter.pointPixelScale)
                guard let rect = WindowCrop.rect(window: window.frame, display: display.frame) else {
                    throw RecordingFailure.sourceUnavailable
                }
                return (filter, CGSize(width: rect.width * scale, height: rect.height * scale), rect)
            }
            let filter = SCContentFilter(desktopIndependentWindow: window)
            let scale = CGFloat(filter.pointPixelScale)
            return (filter, CGSize(width: filter.contentRect.width * scale, height: filter.contentRect.height * scale), nil)

        case .display, .area:
            guard let id = request.target.displayID,
                  let display = content.displays.first(where: { $0.displayID == id }) else {
                throw RecordingFailure.sourceUnavailable
            }
            // Leave Mochi out (the notch, the setup panel, the pill and its
            // ball), except the windows asked for: the camera bubble.
            let own = ProcessInfo.processInfo.processIdentifier
            let apps = content.applications.filter { $0.processID == own }
            let kept = content.windows.filter { request.keepWindowIDs.contains($0.windowID) }
            let filter = SCContentFilter(display: display, excludingApplications: apps, exceptingWindows: kept)
            let scale = CGFloat(filter.pointPixelScale)
            if case .area(let area) = request.target {
                let bounds = CGRect(x: 0, y: 0, width: display.width, height: display.height)
                let rect = area.rect.intersection(bounds).integral
                guard rect.width >= 16, rect.height >= 16 else { throw RecordingFailure.sourceUnavailable }
                return (filter, CGSize(width: rect.width * scale, height: rect.height * scale), rect)
            }
            return (filter, CGSize(width: CGFloat(display.width) * scale, height: CGFloat(display.height) * scale), nil)
        }
    }

    static func hostNow() -> CMTime {
        CMClockGetTime(CMClockGetHostTimeClock())
    }
}

/// Receives the stream's samples on the writer's queue.
private final class StreamSink: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let writer: MovieWriter
    private let onStop: @Sendable () -> Void
    private let hold = OSAllocatedUnfairLock(initialState: false)

    /// While true, new pictures are dropped and the movie holds the last one.
    var holdsPicture: Bool {
        get { hold.withLock { $0 } }
        set { hold.withLock { $0 = newValue } }
    }

    init(writer: MovieWriter, onStop: @escaping @Sendable () -> Void) {
        self.writer = writer
        self.onStop = onStop
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        switch type {
        case .screen:
            // Only complete frames carry a new picture; idle ones repeat the last.
            guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                    as? [[SCStreamFrameInfo: Any]],
                  let raw = attachments.first?[.status] as? Int,
                  SCFrameStatus(rawValue: raw) == .complete, !holdsPicture else { return }
            writer.append(sampleBuffer, to: .video)
        case .audio:
            writer.append(sampleBuffer, to: .system)
        default:
            if #available(macOS 15.0, *), type == .microphone {
                writer.append(sampleBuffer, to: .microphone)
            }
        }
    }

    /// The display was unplugged, the window closed, or the user stopped
    /// sharing from the menu bar: keep what was recorded.
    func stream(_ stream: SCStream, didStopWithError error: Error) {
        onStop()
    }
}

/// The microphone through AVCaptureSession, for macOS 14 (macOS 15 records
/// it in the SCStream). Samples go to the writer's queue; their times are
/// moved onto the host clock that ScreenCaptureKit uses.
final class MicrophoneCapture: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let session = AVCaptureSession()
    private let writer: MovieWriter

    /// The device for `id`, or the system default input for "" (or an unknown id).
    static func device(id: String) -> AVCaptureDevice? {
        (id.isEmpty ? nil : AVCaptureDevice(uniqueID: id)) ?? AVCaptureDevice.default(for: .audio)
    }

    init(deviceID: String, writer: MovieWriter) throws {
        self.writer = writer
        super.init()
        guard let device = Self.device(id: deviceID) else {
            throw RecordingFailure.captureFailed("No microphone was found.")
        }
        let input = try AVCaptureDeviceInput(device: device)
        let output = AVCaptureAudioDataOutput()
        output.audioSettings = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: true,
            AVLinearPCMIsBigEndianKey: false,
        ]
        output.setSampleBufferDelegate(self, queue: writer.queue)
        session.beginConfiguration()
        guard session.canAddInput(input), session.canAddOutput(output) else {
            session.commitConfiguration()
            throw RecordingFailure.captureFailed("The microphone couldn't be used.")
        }
        session.addInput(input)
        session.addOutput(output)
        session.commitConfiguration()
    }

    func start() {
        nonisolated(unsafe) let session = session
        DispatchQueue.global(qos: .userInitiated).async { session.startRunning() }
    }

    /// Stops the session off the main thread (stopRunning can take a while,
    /// longer still with a USB or Bluetooth microphone).
    func stop() async {
        nonisolated(unsafe) let session = session
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                session.stopRunning()
                done.resume()
            }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let clock = session.synchronizationClock else { return }
        let host = CMClockGetHostTimeClock()
        let time = CMSyncConvertTime(sampleBuffer.presentationTimeStamp, from: clock, to: host)
        guard time.isValid, let moved = MovieWriter.retimed(sampleBuffer, by: sampleBuffer.presentationTimeStamp - time) else { return }
        writer.append(moved, to: .microphone)
    }
}
