import AVFoundation
import Foundation

/// A short-lived input meter for the "Test setup" section of FreeFlow
/// Settings. It opens the microphone, reports a normalized level and closes
/// again; it never records or writes audio.
@MainActor
@Observable
final class MicLevelTester {
    private(set) var level: Double = 0
    private(set) var isTesting = false
    private(set) var problem: String?

    private var engine: AVAudioEngine?

    func start() {
        guard !isTesting else { return }
        problem = nil
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else {
            problem = "No microphone is available."
            return
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            guard let channel = buffer.floatChannelData?[0] else { return }
            let count = Int(buffer.frameLength)
            guard count > 0 else { return }
            var sum: Float = 0
            for index in 0..<count {
                let sample = channel[index]
                sum += sample * sample
            }
            let rms = sqrt(sum / Float(count))
            // -60 dB (quiet room) … 0 dB (very loud), for the bars.
            let decibels = 20 * log10(max(rms, 0.000_001))
            let normalized = Double(min(max((decibels + 60) / 60, 0), 1))
            Task { @MainActor [weak self] in
                self?.level = normalized
            }
        }
        do {
            engine.prepare()
            try engine.start()
            self.engine = engine
            isTesting = true
        } catch {
            input.removeTap(onBus: 0)
            problem = "Couldn't open the microphone: \(error.localizedDescription)"
        }
    }

    func stop() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        isTesting = false
        level = 0
    }
}
