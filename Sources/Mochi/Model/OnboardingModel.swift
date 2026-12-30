import AppKit
import AVFoundation
import EventKit
import Foundation
import Observation
import Speech

/// One of the things Mochi can ask macOS for. Every one is optional.
enum OnboardingPermission: String, CaseIterable, Identifiable, Sendable {
    case screen, microphone, camera, calendar, speech, location

    var id: String { rawValue }

    /// Shown in the Welcome Tour. Localized through `Localizable.xcstrings`
    /// (see docs/localization.md); the English text is the catalog key.
    var title: String {
        switch self {
        case .screen: String(localized: "Screen Recording", bundle: .module)
        case .microphone: String(localized: "Microphone", bundle: .module)
        case .camera: String(localized: "Camera", bundle: .module)
        case .calendar: String(localized: "Calendar", bundle: .module)
        case .speech: String(localized: "Speech Recognition", bundle: .module)
        case .location: String(localized: "Location", bundle: .module)
        }
    }

    /// One line on why, in the same spirit as the Info.plist usage strings.
    var reason: String {
        switch self {
        case .screen: String(localized: "To record your screen.", bundle: .module)
        case .microphone: String(localized: "To ask by voice and add your voice to recordings.", bundle: .module)
        case .camera: String(localized: "For the round camera bubble in recordings.", bundle: .module)
        case .calendar: String(localized: "To show your next event in the notch.", bundle: .module)
        case .speech: String(localized: "To turn your voice into text, on this Mac.", bundle: .module)
        case .location: String(localized: "To show local weather. Approximate only.", bundle: .module)
        }
    }

    var symbol: String {
        switch self {
        case .screen: "rectangle.dashed.badge.record"
        case .microphone: "mic.fill"
        case .camera: "camera.fill"
        case .calendar: "calendar"
        case .speech: "waveform"
        case .location: "location.fill"
        }
    }

    /// The System Settings pane that holds the switch.
    var settingsURL: URL {
        let anchor = switch self {
        case .screen: "Privacy_ScreenCapture"
        case .microphone: "Privacy_Microphone"
        case .camera: "Privacy_Camera"
        case .calendar: "Privacy_Calendars"
        case .speech: "Privacy_SpeechRecognition"
        case .location: "Privacy_LocationServices"
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!
    }
}

enum OnboardingPermissionStatus: Sendable, Equatable {
    case granted, notDetermined, denied
}

/// Reads and asks for permissions. The live one uses the app's real checks;
/// tests and the render hook use a fake so nothing prompts.
@MainActor
protocol PermissionProbing: AnyObject {
    func status(of permission: OnboardingPermission) -> OnboardingPermissionStatus
    /// Shows the system prompt where macOS still allows one.
    func request(_ permission: OnboardingPermission) async
    func openSettings(for permission: OnboardingPermission)
}

/// The Welcome Tour's state: which step is showing, the permission rows,
/// and whether the tour has been seen. The shortcuts shown are read from the
/// live settings, so a changed shortcut is never taught wrongly.
@MainActor
@Observable
final class OnboardingModel {
    enum Step: Int, CaseIterable, Sendable {
        case welcome, askAI, record, permissions, done
    }

    struct Row: Identifiable, Equatable {
        var permission: OnboardingPermission
        var status: OnboardingPermissionStatus
        var id: String { permission.id }
    }

    static let completedKey = "mochi.onboarding.completed"

    private(set) var step: Step = .welcome
    private(set) var rows: [Row]

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let probe: PermissionProbing
    @ObservationIgnored private let pillSettings: PillSettings
    @ObservationIgnored private let recorderSettings: RecorderSettings

    init(defaults: UserDefaults, probe: PermissionProbing, pillSettings: PillSettings, recorderSettings: RecorderSettings) {
        self.defaults = defaults
        self.probe = probe
        self.pillSettings = pillSettings
        self.recorderSettings = recorderSettings
        rows = OnboardingPermission.allCases.map { Row(permission: $0, status: probe.status(of: $0)) }
    }

    // MARK: Shortcuts

    /// The notch's own toggle shortcut (fixed).
    var toggleShortcut: String { Shortcut.toggleNotch.display }
    var askShortcut: String { pillSettings.shortcut.display }
    var recordShortcut: String { recorderSettings.shortcut.display }

    // MARK: Steps

    var canGoBack: Bool { step != .welcome }
    var isLast: Bool { step == .done }

    func next() {
        guard let following = Step(rawValue: step.rawValue + 1) else { return }
        step = following
        if step == .permissions { refresh() }
    }

    func back() {
        guard let previous = Step(rawValue: step.rawValue - 1) else { return }
        step = previous
    }

    /// Remembers that the tour was seen (finishing and closing both count).
    func finish() {
        defaults.set(true, forKey: Self.completedKey)
    }

    // MARK: Permissions

    func status(of permission: OnboardingPermission) -> OnboardingPermissionStatus {
        rows.first { $0.permission == permission }?.status ?? .notDetermined
    }

    /// Re-reads every row (the user may have flipped a switch in Settings).
    func refresh() {
        rows = rows.map { Row(permission: $0.permission, status: probe.status(of: $0.permission)) }
    }

    /// Asks for the permission, or opens its System Settings pane when macOS
    /// won't show the prompt again.
    func request(_ permission: OnboardingPermission) async {
        if status(of: permission) == .denied {
            probe.openSettings(for: permission)
            return
        }
        await probe.request(permission)
        refresh()
    }

    // MARK: Launch

    /// Whether to open the tour at launch: only on a fresh install. Someone
    /// who already has a saved layout is an existing user updating, so they
    /// are marked as done instead of being interrupted.
    static func shouldShowAtLaunch(defaults: UserDefaults) -> Bool {
        if defaults.bool(forKey: completedKey) { return false }
        let layoutKeys = [LayoutStore.key] + LayoutStore.previousKeys
        if layoutKeys.contains(where: { defaults.object(forKey: $0) != nil }) {
            defaults.set(true, forKey: completedKey)
            return false
        }
        return true
    }
}

/// The real permission checks, reusing the recorder's and the calendar's.
@MainActor
final class LivePermissionProbe: PermissionProbing {
    private let recorder = LiveRecorderPermissions()
    private let location = LiveLocationProvider()

    func status(of permission: OnboardingPermission) -> OnboardingPermissionStatus {
        switch permission {
        case .screen: Self.map(recorder.state(of: .screen))
        case .microphone: Self.map(recorder.state(of: .microphone))
        case .camera: Self.map(recorder.state(of: .camera))
        case .calendar:
            switch EKEventStore.authorizationStatus(for: .event) {
            case .fullAccess: .granted
            case .notDetermined: .notDetermined
            default: .denied
            }
        case .speech:
            switch SFSpeechRecognizer.authorizationStatus() {
            case .authorized: .granted
            case .notDetermined: .notDetermined
            default: .denied
            }
        case .location:
            switch location.authorization {
            case .authorized: .granted
            case .notDetermined: .notDetermined
            case .denied: .denied
            }
        }
    }

    func request(_ permission: OnboardingPermission) async {
        switch permission {
        case .screen: _ = await recorder.request(.screen)
        case .microphone: _ = await recorder.request(.microphone)
        case .camera: _ = await recorder.request(.camera)
        case .calendar: _ = try? await EKEventStore().requestFullAccessToEvents()
        case .speech: _ = await LiveSpeechListener().requestAccess()
        case .location: location.requestAuthorization()
        }
    }

    func openSettings(for permission: OnboardingPermission) {
        NSWorkspace.shared.open(permission.settingsURL)
    }

    private static func map(_ state: PermissionState) -> OnboardingPermissionStatus {
        switch state {
        case .granted: .granted
        case .denied: .denied
        case .undetermined: .notDetermined
        }
    }
}
