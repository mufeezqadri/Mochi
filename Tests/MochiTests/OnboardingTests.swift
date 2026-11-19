import AppKit
import Carbon.HIToolbox
import SwiftUI
import Testing
@testable import Mochi

@MainActor
private final class FakeProbe: PermissionProbing {
    var statuses: [OnboardingPermission: OnboardingPermissionStatus] = [
        .screen: .notDetermined, .microphone: .granted, .camera: .denied, .calendar: .notDetermined, .speech: .granted,
    ]
    /// What a prompt ends up as.
    var answer: OnboardingPermissionStatus = .granted
    private(set) var requested: [OnboardingPermission] = []
    private(set) var opened: [OnboardingPermission] = []

    func status(of permission: OnboardingPermission) -> OnboardingPermissionStatus { statuses[permission] ?? .notDetermined }
    func request(_ permission: OnboardingPermission) async {
        requested.append(permission)
        statuses[permission] = answer
    }
    func openSettings(for permission: OnboardingPermission) { opened.append(permission) }
}

private final class NoSecrets: SecretStore, @unchecked Sendable {
    func read() throws -> String? { nil }
    func write(_ value: String?) -> Bool { true }
}

@MainActor
private struct Fixture {
    let scratch = ScratchDefaults()
    let probe = FakeProbe()
    let pill: PillSettings
    let recorder: RecorderSettings
    let model: OnboardingModel

    init() {
        pill = PillSettings(defaults: scratch.defaults, secrets: NoSecrets())
        recorder = RecorderSettings(defaults: scratch.defaults)
        model = OnboardingModel(defaults: scratch.defaults, probe: probe, pillSettings: pill, recorderSettings: recorder)
    }
}

@MainActor
@Suite struct OnboardingTests {
    @Test func stepsRunInOrderAndStopAtTheEnds() {
        let f = Fixture(); defer { f.scratch.tearDown() }
        let m = f.model
        #expect(m.step == .welcome)
        #expect(!m.canGoBack)
        m.back()
        #expect(m.step == .welcome)
        var seen = [m.step]
        while !m.isLast { m.next(); seen.append(m.step) }
        #expect(seen == [.welcome, .askAI, .record, .permissions, .done])
        m.next()
        #expect(m.step == .done)
        #expect(m.canGoBack)
        m.back()
        #expect(m.step == .permissions)
    }

    @Test func finishPersists() {
        let f = Fixture(); defer { f.scratch.tearDown() }
        #expect(f.scratch.defaults.object(forKey: OnboardingModel.completedKey) == nil)
        f.model.finish()
        #expect(f.scratch.defaults.bool(forKey: OnboardingModel.completedKey))
    }

    @Test func showsAtLaunchOnlyOnAFreshInstall() {
        let fresh = ScratchDefaults(); defer { fresh.tearDown() }
        #expect(OnboardingModel.shouldShowAtLaunch(defaults: fresh.defaults))

        let done = ScratchDefaults(); defer { done.tearDown() }
        done.defaults.set(true, forKey: OnboardingModel.completedKey)
        #expect(!OnboardingModel.shouldShowAtLaunch(defaults: done.defaults))

        let existing = ScratchDefaults(); defer { existing.tearDown() }
        existing.defaults.set(Data("{}".utf8), forKey: LayoutStore.key)
        #expect(!OnboardingModel.shouldShowAtLaunch(defaults: existing.defaults))
        #expect(existing.defaults.bool(forKey: OnboardingModel.completedKey))
    }

    @Test func rowsReflectTheProbeAndRequestUpdatesThem() async {
        let f = Fixture(); defer { f.scratch.tearDown() }
        #expect(f.model.rows.map(\.permission) == OnboardingPermission.allCases)
        #expect(f.model.status(of: .microphone) == .granted)
        #expect(f.model.status(of: .screen) == .notDetermined)
        await f.model.request(.screen)
        #expect(f.probe.requested == [.screen])
        #expect(f.model.status(of: .screen) == .granted)
    }

    @Test func aDeniedRowOpensSettingsInsteadOfAsking() async {
        let f = Fixture(); defer { f.scratch.tearDown() }
        await f.model.request(.camera)
        #expect(f.probe.opened == [.camera])
        #expect(f.probe.requested.isEmpty)
        #expect(f.model.status(of: .camera) == .denied)
    }

    @Test func settingsPanesAreDistinct() {
        let urls = OnboardingPermission.allCases.map(\.settingsURL)
        #expect(Set(urls).count == urls.count)
        #expect(urls.allSatisfy { $0.scheme == "x-apple.systempreferences" })
    }

    @Test func shortcutsComeFromTheSettings() {
        let f = Fixture(); defer { f.scratch.tearDown() }
        #expect(f.model.askShortcut == f.pill.shortcut.display)
        #expect(f.model.recordShortcut == f.recorder.shortcut.display)
        #expect(f.model.toggleShortcut == "⌥⌘N")
        f.pill.shortcut = Shortcut(keyCode: UInt32(kVK_ANSI_J), modifiers: UInt32(controlKey | optionKey), keyName: "J")
        f.recorder.shortcut = Shortcut(keyCode: UInt32(kVK_ANSI_K), modifiers: UInt32(cmdKey | shiftKey), keyName: "K")
        #expect(f.model.askShortcut == "⌃⌥J")
        #expect(f.model.recordShortcut == "⇧⌘K")
    }

    @Test func keycapsSplitModifiersFromTheKey() {
        #expect(Keycaps.keys(of: "⌥⌘N") == ["⌥", "⌘", "N"])
        #expect(Keycaps.keys(of: "⌥Space") == ["⌥", "Space"])
    }

    @Test func everyStepRenders() {
        let f = Fixture(); defer { f.scratch.tearDown() }
        for step in OnboardingModel.Step.allCases {
            #expect(f.model.step == step)
            let view = OnboardingView(model: f.model, onFinish: {}, onClose: {}, showcase: true)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 1
            let image = renderer.cgImage
            #expect((image?.width ?? 0) > 0 && (image?.height ?? 0) > 0, "\(step) rendered nothing")
            f.model.next()
        }
    }
}
