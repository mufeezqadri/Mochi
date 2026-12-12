import AppKit
import FreeFlow
import SwiftUI

/// Connects the vendored FreeFlow engine to Mochi: starts its global
/// shortcuts at launch, copies what it's doing into the notch's model (the
/// wings and the widget read that), and shows FreeFlow Settings under the
/// notch.
///
/// The engine's own overlay, menu bar item, settings and setup windows are
/// not part of the build (see `Vendor/freeflow/README.md`): the notch shows
/// dictation instead.
@MainActor
final class FreeFlowController {
    let model: FreeFlowModel
    private let bridge: FreeFlowBridge
    private let notch: NotchController
    private var settingsPanel: PillPanel?
    private var settingsSize = CGSize.zero
    private var activationObserver: NSObjectProtocol?
    private let placement = NotchPlacement()

    init(model: FreeFlowModel, notch: NotchController) {
        self.model = model
        self.notch = notch
        // Reads FreeFlow's saved settings; starts nothing.
        bridge = FreeFlowBridge()
        bridge.setLocalTextProcessor { instructions, prompt in
            try await AppleDictationCleaner.clean(instructions: instructions, prompt: prompt)
        }
        model.apply(appleStatus: AppleModel.status())
        bridge.onChange = { [weak self] snapshot in self?.apply(snapshot) }
        bridge.onSettingsChange = { [weak self] settings in
            guard let self else { return }
            self.model.apply(settings: Self.settings(from: settings))
        }
        bridge.onTranscript = { [weak self] transcript in
            guard let self else { return }
            let destination = (transcript.destinationName ?? transcript.destinationBundleID).map {
                SourceApp(bundleID: transcript.destinationBundleID, name: $0)
            }
            self.notch.model.clipboard.ingestTranscript(
                transcript.text,
                from: SourceApp(bundleID: Bundle.main.bundleIdentifier, name: "Mochi"),
                at: Date(),
                pastedInto: destination
            )
        }
        model.onToggle = { [weak self] in self?.toggle() }
        model.onFinish = { [weak self] in self?.bridge.finish() }
        model.onOpenSettings = { [weak self] in self?.openSettings() }
        // Returning from System Settings activates Mochi; re-read the
        // permissions then, instead of polling while the panel is open.
        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshAccessIfOpen() }
        }
    }

    // The controller lives for the app's lifetime; the activation observer
    // only holds a weak reference and needs no teardown.

    /// After the notch is up: the shortcuts start if FreeFlow was set up.
    func install() {
        model.apply(appleStatus: AppleModel.status())
        bridge.start()
        apply(bridge.snapshot)
        refreshHistory()
    }

    // MARK: Entry points

    /// The widget, or "Dictate" in the menu: start dictating, or stop and
    /// type while listening. Without Accessibility there's nothing FreeFlow
    /// could do with the words, so the settings open on that instead.
    func toggle() {
        switch model.phase {
        case .initializing, .listening:
            bridge.finish()
        default:
            guard model.hasAccessibility else {
                openSettings()
                return
            }
            guard model.isSetUp else {
                openSettings()
                return
            }
            bridge.toggle()
        }
    }

    /// "Dictate…" / "Stop Dictating" / "Cancel Dictating" in the status menu.
    func menuChosen() {
        if model.phase == .transcribing {
            bridge.cancel()
        } else {
            toggle()
        }
    }

    var menuItemTitle: String {
        switch model.phase {
        case .initializing, .listening: "Stop Dictating"
        case .transcribing: "Cancel Dictating"
        case .idle, .warning, .failed: model.isSetUp ? "Dictate…" : "Set Up FreeFlow…"
        }
    }

    /// True while a menu title should follow the dictation.
    var isLive: Bool { model.isActive }

    func openSettings() {
        if settingsPanel?.isVisible == true {
            settingsPanel?.makeKey()
            return
        }
        closeSettings()
        model.apply(appleStatus: AppleModel.status())
        bridge.retryShortcuts()
        apply(bridge.snapshot)
        refreshHistory()
        let panel = PillPanel()
        panel.onCancel = { [weak self] in _ = self?.closeSettings() }
        let notch = self.notch
        let view = FreeFlowSettingsView(freeFlow: model, actions: FreeFlowSettingsActions(
            saveProvider: { [weak self] key, url, model in
                self?.bridge.saveProvider(apiKey: key, baseURL: url, model: model) ?? nil
            },
            setCleanupProvider: { [weak self] provider in
                self?.bridge.setCleanupProvider(Self.engineCleanupProvider(provider))
            },
            setContextCaptureEnabled: { [weak self] enabled in
                self?.bridge.setContextCaptureEnabled(enabled)
            },
            setLanguage: { [weak self] code in
                _ = self?.bridge.setLanguage(code)
            },
            setShortcut: { [weak self] shortcut, hold in
                guard let self else { return "FreeFlow isn't available." }
                return self.bridge.setShortcut(Self.engineShortcut(shortcut), hold: hold)
            },
            setVocabulary: { [weak self] words in
                _ = self?.bridge.setVocabulary(words)
            },
            clearHistory: { [weak self] in
                guard let self else { return nil }
                let problem = self.bridge.clearHistory()
                self.refreshHistory()
                return problem
            },
            deleteHistoryEntry: { [weak self] id in
                guard let self else { return }
                self.bridge.deleteHistoryEntry(id: id)
                self.refreshHistory()
            },
            requestAccessibility: { [weak self] in
                _ = self?.bridge.requestAccessibility()
            },
            requestMicrophone: { [weak self] in
                _ = self?.bridge.requestMicrophone { [weak self] _ in
                    guard let self else { return }
                    self.apply(self.bridge.snapshot)
                }
            },
            refreshAccess: { [weak self] in self?.refreshAccessIfOpen() },
            done: { [weak self] in
                _ = self?.closeSettings()
            }
        ), accent: notch.model.accent)
        .padding(EdgeInsets(top: 4, leading: 0, bottom: 0, trailing: 0))
        let size = NSHostingView(rootView: view).fittingSize
        settingsSize = size
        panel.contentView = NotchHostingView(rootView: view)
        placement.place(panel, size: size, on: notch.currentScreen)
        panel.orderFrontRegardless()
        panel.makeKey()
        settingsPanel = panel
    }

    func closeSettings() {
        settingsPanel?.orderOut(nil)
        settingsPanel = nil
    }

    /// Reads permissions and shortcut state again while the panel is open.
    private func refreshAccessIfOpen() {
        guard settingsPanel?.isVisible == true else { return }
        bridge.refreshAccess()
        apply(bridge.snapshot)
        refreshHistory()
    }

    private func refreshHistory() {
        model.apply(history: bridge.history.map {
            DictationHistoryEntry(
                id: $0.id, date: $0.date, text: $0.text,
                app: $0.app, isEdit: $0.isEdit
            )
        })
    }

    /// Displays came or went: the panel follows the notch's screen.
    func screensChanged() {
        guard let settingsPanel, settingsPanel.isVisible else { return }
        placement.place(settingsPanel, size: settingsSize, on: notch.currentScreen)
    }

    // MARK: Sync

    /// Copies the engine's state into the model the notch and widget read.
    private func apply(_ snapshot: FreeFlowSnapshot) {
        let phase: FreeFlowModel.Phase = switch snapshot.phase {
        case .idle: .idle
        case .initializing: .initializing
        case .listening: .listening
        case .transcribing: .transcribing
        case .warning: .warning
        case .failed: .failed
        }
        model.apply(
            phase: phase, level: Double(snapshot.level), startedAt: snapshot.startedAt,
            isToggle: snapshot.isToggle, isCommandMode: snapshot.isCommandMode, message: snapshot.message,
            isSetUp: snapshot.isSetUp, hasAPIKey: snapshot.hasAPIKey, hasAccessibility: snapshot.hasAccessibility,
            hasMicrophone: snapshot.hasMicrophone, shortcutProblem: snapshot.shortcutProblem,
            holdShortcut: snapshot.holdShortcut, toggleShortcut: snapshot.toggleShortcut
        )
        model.apply(settings: Self.settings(from: bridge.settings))
        // A failure: the notch says why for a moment (the same reason updates in place).
        if phase == .failed {
            notch.model.pulse(.dictationFailed(model.failureText))
        }
    }

    private static func settings(from source: FreeFlowSettings) -> DictationSettings {
        DictationSettings(
            hasAPIKey: source.hasAPIKey,
            cleanupProvider: cleanupProvider(source.cleanupProvider),
            contextCaptureEnabled: source.contextCaptureEnabled,
            baseURL: source.baseURL,
            transcriptionModel: source.transcriptionModel,
            language: source.language,
            hold: shortcut(source.hold),
            toggle: shortcut(source.toggle),
            vocabulary: source.vocabulary
        )
    }

    private static func cleanupProvider(_ source: FreeFlowCleanupProvider) -> DictationCleanupProvider {
        switch source {
        case .cloud: .cloud
        case .appleIntelligence: .appleIntelligence
        }
    }

    private static func engineCleanupProvider(_ source: DictationCleanupProvider) -> FreeFlowCleanupProvider {
        switch source {
        case .cloud: .cloud
        case .appleIntelligence: .appleIntelligence
        }
    }

    private static func shortcut(_ source: FreeFlowShortcut) -> DictationShortcut {
        switch source {
        case .fn: .fn
        case .rightOption: .rightOption
        case .f5: .f5
        case .commandFn: .commandFn
        case .custom(let name): .custom(name)
        case .off: .off
        }
    }

    private static func engineShortcut(_ source: DictationShortcut) -> FreeFlowShortcut {
        switch source {
        case .fn: .fn
        case .rightOption: .rightOption
        case .f5: .f5
        case .commandFn: .commandFn
        case .custom: .fn
        case .off: .off
        }
    }
}

/// Hangs a panel just under the notch, its top edge fixed as the panel
/// resizes (the same spot the recorder's setup panel uses).
@MainActor
private struct NotchPlacement {
    /// The panel's frame for a content of `size` under the notch on `screen`.
    func place(_ panel: PillPanel, size: CGSize, on screen: NSScreen?) {
        guard size.width > 0, size.height > 0, let screen else { return }
        let geometry = NotchGeometry(screen: screen)
        let top = screen.frame.maxY - geometry.topInset - geometry.notchSize.height - 10
        var frame = CGRect(x: screen.frame.midX - size.width / 2, y: top - size.height,
                           width: size.width, height: size.height)
        frame.origin.y = max(frame.minY, screen.visibleFrame.minY)
        panel.setFrame(frame.integral, display: true)
    }
}
