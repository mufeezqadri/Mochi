import Carbon.HIToolbox
import Foundation
import Testing
@testable import Mochi

@Suite("Notch shortcut settings")
@MainActor
struct NotchSettingsTests {
    @Test("Defaults to option-command-N and persists a change")
    func persists() {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }

        let settings = NotchSettings(defaults: scratch.defaults)
        #expect(settings.shortcut == .toggleNotch)
        #expect(settings.shortcut.display == "⌥⌘N")

        let custom = Shortcut(
            keyCode: UInt32(kVK_ANSI_K),
            modifiers: UInt32(cmdKey | optionKey | shiftKey),
            keyName: "K"
        )
        settings.shortcut = custom

        let reloaded = NotchSettings(defaults: scratch.defaults)
        #expect(reloaded.shortcut == custom)
        #expect(reloaded.shortcut.display == "⌥⇧⌘K")
    }

    @Test("Refuses modifier-less keys and shortcuts another feature owns")
    func conflicts() {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        let settings = NotchSettings(defaults: scratch.defaults)

        let plain = Shortcut(keyCode: UInt32(kVK_ANSI_K), modifiers: 0, keyName: "K")
        #expect(settings.problem(for: plain, otherShortcuts: []) != nil)

        let taken = Shortcut(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey), keyName: "Space")
        let problem = settings.problem(for: taken, otherShortcuts: [.askAI])
        #expect(problem == "⌥Space is already used by another Mochi shortcut.")

        let free = Shortcut(keyCode: UInt32(kVK_ANSI_K), modifiers: UInt32(cmdKey | optionKey), keyName: "K")
        #expect(settings.problem(for: free, otherShortcuts: [.askAI]) == nil)
    }
}
