import Carbon.HIToolbox
import Foundation
import Observation

extension Shortcut {
    /// ⌥⇧R starts and stops a screen recording. ⌥Space belongs to the AI pill
    /// and ⌥⌘N to the notch.
    static let recordScreen = Shortcut(keyCode: UInt32(kVK_ANSI_R), modifiers: UInt32(optionKey | shiftKey), keyName: "R")

    /// ⌥⌘N, the notch's own shortcut.
    static let toggleNotch = Shortcut(keyCode: UInt32(kVK_ANSI_N), modifiers: UInt32(cmdKey | optionKey), keyName: "N")

    /// Same keys, whatever name was captured.
    func sameKeys(as other: Shortcut) -> Bool {
        keyCode == other.keyCode && modifiers == other.modifiers
    }
}

/// The recorder's choices, remembered between recordings.
@MainActor
@Observable
final class RecorderSettings {
    enum Keys {
        static let mode = "notch.recorder.mode"
        static let microphone = "notch.recorder.microphone"
        static let microphoneID = "notch.recorder.microphoneID"
        static let systemAudio = "notch.recorder.systemAudio"
        static let camera = "notch.recorder.camera"
        static let cameraID = "notch.recorder.cameraID"
        static let shortcut = "notch.recorder.shortcut"
    }

    var mode: CaptureMode {
        didSet { defaults.set(mode.rawValue, forKey: Keys.mode) }
    }
    /// Loom-style: your voice is on unless you turn it off. The permission
    /// is asked for when a recording first starts with it on.
    var microphoneOn: Bool {
        didSet { defaults.set(microphoneOn, forKey: Keys.microphone) }
    }
    /// nil follows the system's default input.
    var microphoneID: String? {
        didSet { defaults.set(microphoneID, forKey: Keys.microphoneID) }
    }
    var systemAudioOn: Bool {
        didSet { defaults.set(systemAudioOn, forKey: Keys.systemAudio) }
    }
    var cameraOn: Bool {
        didSet { defaults.set(cameraOn, forKey: Keys.camera) }
    }
    /// nil uses the default camera.
    var cameraID: String? {
        didSet { defaults.set(cameraID, forKey: Keys.cameraID) }
    }
    var shortcut: Shortcut {
        didSet {
            if let data = try? JSONEncoder().encode(shortcut) { defaults.set(data, forKey: Keys.shortcut) }
        }
    }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        mode = defaults.string(forKey: Keys.mode).flatMap(CaptureMode.init(rawValue:)) ?? .display
        microphoneOn = defaults.object(forKey: Keys.microphone) as? Bool ?? true
        microphoneID = defaults.string(forKey: Keys.microphoneID)
        systemAudioOn = defaults.object(forKey: Keys.systemAudio) as? Bool ?? true
        cameraOn = defaults.object(forKey: Keys.camera) as? Bool ?? false
        cameraID = defaults.string(forKey: Keys.cameraID)
        shortcut = defaults.data(forKey: Keys.shortcut)
            .flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .recordScreen
    }
}
