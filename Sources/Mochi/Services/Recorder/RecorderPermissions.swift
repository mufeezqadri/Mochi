import AppKit
import AVFoundation
import CoreGraphics

/// The real permission checks. Nothing is asked for until a recording (or
/// the camera or microphone switch) first needs it.
@MainActor
final class LiveRecorderPermissions: RecorderPermissionChecking {
    private let defaults: UserDefaults
    /// Screen Recording has no "not determined" state of its own; this
    /// remembers whether Mochi already asked, so the second time the help
    /// shows instead of a prompt that macOS would not show again.
    static let askedScreenKey = "notch.recorder.askedScreen"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func state(of permission: RecorderPermission) -> PermissionState {
        switch permission {
        case .screen:
            if CGPreflightScreenCaptureAccess() { return .granted }
            return defaults.bool(forKey: Self.askedScreenKey) ? .denied : .undetermined
        case .microphone:
            return Self.state(AVCaptureDevice.authorizationStatus(for: .audio))
        case .camera:
            return Self.state(AVCaptureDevice.authorizationStatus(for: .video))
        }
    }

    func request(_ permission: RecorderPermission) async -> Bool {
        switch permission {
        case .screen:
            defaults.set(true, forKey: Self.askedScreenKey)
            // Shows the system prompt the first time; it returns at once
            // (false until the user turns Mochi on in System Settings).
            return CGRequestScreenCaptureAccess()
        case .microphone:
            return await AVCaptureDevice.requestAccess(for: .audio)
        case .camera:
            return await AVCaptureDevice.requestAccess(for: .video)
        }
    }

    nonisolated static func state(_ status: AVAuthorizationStatus) -> PermissionState {
        switch status {
        case .authorized: .granted
        case .notDetermined: .undetermined
        default: .denied
        }
    }

    static func openSettings(for permission: RecorderPermission) {
        NSWorkspace.shared.open(permission.settingsURL)
    }

    /// Quits and opens Mochi again (a Screen Recording grant needs it).
    static func relaunch() {
        let path = Bundle.main.bundlePath
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", path]
        try? task.run()
        NSApp.terminate(nil)
    }
}

/// A microphone or camera for the setup panel's pickers.
struct CaptureDeviceChoice: Identifiable, Hashable, Sendable {
    var id: String
    var name: String
}

/// Lists microphones and cameras. Listing needs no permission.
enum CaptureDevices {
    static func microphones() -> [CaptureDeviceChoice] {
        let types: [AVCaptureDevice.DeviceType] = [.microphone, .external]
        return AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .audio, position: .unspecified)
            .devices.map { CaptureDeviceChoice(id: $0.uniqueID, name: $0.localizedName) }
    }

    static func cameras() -> [CaptureDeviceChoice] {
        let types: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera, .external, .continuityCamera]
        return AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .unspecified)
            .devices.map { CaptureDeviceChoice(id: $0.uniqueID, name: $0.localizedName) }
    }

    static var defaultMicrophoneName: String? {
        AVCaptureDevice.default(for: .audio)?.localizedName
    }

    static var defaultCameraName: String? {
        AVCaptureDevice.default(for: .video)?.localizedName
    }
}
