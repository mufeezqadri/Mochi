import Combine
import Foundation

// Mochi-owned. Stands in for FreeFlow's `RecordingOverlay.swift` (not vendored).
//
// Upstream, this manager owns a borderless panel that drops down from the
// notch with a waveform, timer and stop button. Mochi owns the notch, so the
// panel is gone: the manager only keeps the state of the current dictation
// and `FreeFlowBridge` hands it to Mochi, which shows it inside the notch.
//
// The method signatures and their main-queue hops match upstream exactly, so
// `AppState.swift` is vendored unmodified.

// MARK: - State

final class RecordingOverlayState: ObservableObject {
    @Published var phase: OverlayPhase = .idle
    @Published var recordingStartedAt: ContinuousClock.Instant?
    @Published var showsRecordingTimer = RecordingTimerPreference.defaultEnabled
    @Published var audioLevel: Float = 0.0
    @Published var recordingTriggerMode: RecordingTriggerMode = .hold
    @Published var isCommandMode = false
    @Published var updateVersion: String = ""
    @Published var errorMessage: String?
    @Published var toastID: UUID?
}

enum OverlayPhase {
    /// Nothing is shown (upstream has no idle case; its panel is simply gone).
    case idle
    case initializing
    case recording
    case transcribing
    /// Cleanup failed safely; the raw transcript was still inserted.
    case warning
    /// A bare failure mark, or an error toast in `errorMessage`.
    case feedback
    case updateAvailable
}

// MARK: - Manager

final class RecordingOverlayManager {
    private let overlayState = RecordingOverlayState()

    var onStopButtonPressed: (() -> Void)?
    var onUpdateOverlayPressed: (() -> Void)?

    func showInitializing(mode: RecordingTriggerMode = .hold, isCommandMode: Bool = false) {
        DispatchQueue.main.async {
            self.overlayState.recordingTriggerMode = mode
            self.overlayState.isCommandMode = isCommandMode
            self.overlayState.recordingStartedAt = nil
            self.overlayState.phase = .initializing
            self.overlayState.audioLevel = 0
        }
    }

    func showRecording(
        mode: RecordingTriggerMode = .hold,
        isCommandMode: Bool = false,
        startedAt: ContinuousClock.Instant = .now,
        showsRecordingTimer: Bool
    ) {
        DispatchQueue.main.async {
            self.overlayState.recordingTriggerMode = mode
            self.overlayState.isCommandMode = isCommandMode
            self.beginRecordingTimer(startedAt: startedAt, showsRecordingTimer: showsRecordingTimer)
            self.overlayState.phase = .recording
            self.overlayState.audioLevel = 0
        }
    }

    func transitionToRecording(
        mode: RecordingTriggerMode = .hold,
        isCommandMode: Bool = false,
        startedAt: ContinuousClock.Instant = .now,
        showsRecordingTimer: Bool
    ) {
        DispatchQueue.main.async {
            self.overlayState.recordingTriggerMode = mode
            self.overlayState.isCommandMode = isCommandMode
            self.beginRecordingTimer(startedAt: startedAt, showsRecordingTimer: showsRecordingTimer)
            self.overlayState.phase = .recording
        }
    }

    private func beginRecordingTimer(startedAt: ContinuousClock.Instant, showsRecordingTimer: Bool) {
        overlayState.showsRecordingTimer = showsRecordingTimer
        overlayState.recordingStartedAt = startedAt
    }

    func setRecordingTriggerMode(_ mode: RecordingTriggerMode, animated: Bool) {
        DispatchQueue.main.async {
            self.overlayState.recordingTriggerMode = mode
        }
    }

    func updateAudioLevel(_ level: Float) {
        DispatchQueue.main.async {
            self.overlayState.audioLevel = level
        }
    }

    func showTranscribing() {
        DispatchQueue.main.async {
            self.setTranscribingPhase()
        }
    }

    func showFailureIndicator() {
        DispatchQueue.main.async {
            self.overlayState.errorMessage = "Cleanup unavailable — used raw transcript"
            self.overlayState.phase = .warning
        }
    }

    /// Surface a transient error for a few seconds. Upstream truncates the
    /// message so its pill doesn't stretch across the menu bar; the limit
    /// stays so Mochi's notch shows the same text.
    private static let maxToastMessageLength = 90

    func showError(_ message: String) {
        let truncated: String = {
            if message.count <= Self.maxToastMessageLength { return message }
            let cutoff = message.index(message.startIndex, offsetBy: Self.maxToastMessageLength - 1)
            return String(message[..<cutoff]) + "…"
        }()
        DispatchQueue.main.async { [self] in
            let toastID = UUID()
            self.overlayState.errorMessage = truncated
            self.overlayState.toastID = toastID
            self.overlayState.phase = .feedback
            DispatchQueue.main.asyncAfter(deadline: .now() + 6.0) { [weak self] in
                guard let self else { return }
                guard self.overlayState.phase == .feedback,
                      self.overlayState.errorMessage == truncated,
                      self.overlayState.toastID == toastID else {
                    return
                }
                self.dismissAll()
            }
        }
    }

    /// Never called: Mochi updates itself (Sparkle), and `UpdateManager` here is a stub.
    func showUpdateAvailable(version: String) {
        DispatchQueue.main.async {
            self.overlayState.isCommandMode = false
            self.overlayState.updateVersion = version
            self.overlayState.phase = .updateAvailable
        }
    }

    func dismiss() {
        DispatchQueue.main.async {
            self.dismissAll()
        }
    }

    private func setTranscribingPhase() {
        overlayState.phase = .transcribing
    }

    private func dismissAll() {
        overlayState.phase = .idle
        overlayState.recordingStartedAt = nil
        overlayState.isCommandMode = false
        overlayState.updateVersion = ""
        overlayState.errorMessage = nil
        overlayState.toastID = nil
    }
}

// MARK: - Mochi

extension RecordingOverlayManager {
    /// The current state of the dictation, for `FreeFlowBridge`. Main thread only.
    var mochiState: RecordingOverlayState { overlayState }
}
