import Combine
import Foundation

// Mochi-owned. Replaces FreeFlow's `UpdateManager.swift` (not vendored).
//
// Upstream, this checks the FreeFlow GitHub releases on a timer and can
// download and install a FreeFlow build in place. Inside Mochi that would
// replace Mochi with FreeFlow, so it is a stub: nothing is ever available.
// Mochi updates itself through Sparkle.
//
// Only the members `AppState.swift` uses are kept, unmodified upstream.

@MainActor
final class UpdateManager: ObservableObject {
    static let shared = UpdateManager()

    @Published var updateAvailable = false
    @Published var latestReleaseVersion: String = ""

    /// No FreeFlow update is ever offered, so no reminder after dictation.
    func shouldShowPostTranscriptionReminder() -> Bool { false }

    func markPostTranscriptionReminderShown() {}

    func showUpdateAlert() {}
}
