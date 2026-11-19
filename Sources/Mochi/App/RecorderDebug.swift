#if DEBUG
import AppKit
import SwiftUI

/// Debug-only ways to see the recorder without recording the screen.
///
/// - `NOTCH_RECORDER_DEMO=1`: the recorder runs on a stand-in engine that
///   captures nothing and asks for no permission, so the setup panel,
///   countdown, live wings, header controls and finished peek can be seen
///   (and screenshotted) without Screen Recording access.
/// - `NOTCH_RENDER_RECORDER=<folder>`: draws the Record widget in every
///   state, the header controls, the countdown and the finished peek to
///   PNGs there (offscreen), then quits.
enum RecorderDebug {
    static var isDemo: Bool { ProcessInfo.processInfo.environment["NOTCH_RECORDER_DEMO"] == "1" }

    @MainActor
    static func demoRecorder(defaults: UserDefaults) -> RecorderModel {
        RecorderModel(settings: RecorderSettings(defaults: defaults), engine: DemoRecorderEngine(),
                      permissions: GrantedPermissions(), diskCheckInterval: 0)
    }

    @MainActor
    static func render(model: NotchViewModel) -> Bool {
        guard let folder = ProcessInfo.processInfo.environment["NOTCH_RENDER_RECORDER"] else { return false }
        let out = URL(fileURLWithPath: folder)
        func save(_ view: some View, _ name: String) {
            let renderer = ImageRenderer(content: view.padding(12).background(Theme.base).environment(\.colorScheme, .dark))
            renderer.scale = 2
            guard let image = renderer.cgImage else { return }
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
                .write(to: out.appendingPathComponent("\(name).png"))
        }

        let states: [(String, RecordFaceState)] = [
            ("ready", .ready(preparing: false)), ("preparing", .ready(preparing: true)),
            ("live", .live(elapsed: 754, paused: false)), ("paused", .live(elapsed: 754, paused: true)),
            ("long", .live(elapsed: 36_000, paused: false)),
        ]
        for size in WidgetKind.record.sizes {
            let frame = WidgetGrid.frame(for: size, at: .origin, in: model.pageSize, gap: Theme.grid)
            for (name, state) in states {
                let face = RecordWidgetFace(state: state, size: size, accent: model.accent, shortcut: "⌥⇧R",
                                            microphone: true, systemAudio: true, camera: false)
                save(face.frame(width: frame.width, height: frame.height), "record-\(size.rawValue)-\(name)")
            }
        }

        let recorder = demoRecorder(defaults: UserDefaults(suiteName: "notch.recorder.render")!)
        recorder.settings.microphoneOn = false
        Task { @MainActor in
            recorder.openSetup()
            recorder.begin()
            while recorder.phase != .recording { try? await Task.sleep(for: .milliseconds(50)) }
            save(RecordingControls(recorder: recorder, accent: model.accent), "controls-recording")
            recorder.pause()
            save(RecordingControls(recorder: recorder, accent: model.accent), "controls-paused")
            await recorder.stop(note: RecordingInterruption.sourceLost.note)
            save(RecorderResultView(recorder: recorder, accent: model.accent, actions: RecorderPanelActions(),
                                        tools: RecordingToolsModel(runners: .live { _ in nil })), "result-done")
            UserDefaults.standard.removePersistentDomain(forName: "notch.recorder.render")
            NSApp.terminate(nil)
        }
        let countdown = demoRecorder(defaults: UserDefaults(suiteName: "notch.recorder.render")!)
        save(RecorderCountdownView(recorder: countdown), "countdown")
        return true
    }
}

/// Captures nothing. Finishing leaves an empty file in the temporary folder.
@MainActor
private final class DemoRecorderEngine: ScreenRecorderEngine {
    var onInterruption: ((RecordingInterruption) -> Void)?

    func start(_ request: RecordingRequest, finalURL url: URL) async throws {
        try await Task.sleep(for: .milliseconds(150))
    }

    func pause() {}
    func resume() {}

    func finish() async throws -> URL {
        try await Task.sleep(for: .milliseconds(600))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Demo Recording.mp4")
        FileManager.default.createFile(atPath: url.path, contents: Data())
        return url
    }

    func cancel() async {}

    func windows() async throws -> [WindowChoice] {
        [WindowChoice(id: 1, appName: "Safari", title: "Demo"), WindowChoice(id: 2, appName: "Finder", title: "")]
    }
}

@MainActor
private final class GrantedPermissions: RecorderPermissionChecking {
    /// The camera stays off: a real camera would ask for permission.
    func state(of permission: RecorderPermission) -> PermissionState { permission == .camera ? .denied : .granted }
    func request(_ permission: RecorderPermission) async -> Bool { permission != .camera }
}
#endif
