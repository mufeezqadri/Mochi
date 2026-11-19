import AppKit
import Testing
@testable import Mochi

/// Keys reach the pill before its text field: the pill takes the ones it
/// maps (`PillKey`) and hands back the rest.
@Suite("Pill panel keys")
@MainActor
struct PillPanelKeyTests {
    private func panel() -> PillPanel {
        let panel = PillPanel()
        panel.setFrame(CGRect(x: 0, y: 0, width: 300, height: 120), display: false)
        panel.contentView = NSView(frame: CGRect(x: 0, y: 0, width: 300, height: 120))
        return panel
    }

    private func key(_ characters: String, code: UInt16, _ flags: NSEvent.ModifierFlags = [], in window: NSWindow) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                         windowNumber: window.windowNumber, context: nil, characters: characters,
                         charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
    }

    @Test func plainKeysGoToThePillFirst() {
        let panel = panel()
        var seen: [UInt16] = []
        panel.onKey = { seen.append($0.keyCode); return true }
        panel.sendEvent(key("\r", code: 36, in: panel))
        panel.sendEvent(key("\u{1b}", code: 53, in: panel))
        #expect(seen == [36, 53])
    }

    @Test func commandKeysGoToThePillBeforeTheEditingKeys() {
        let panel = panel()
        var seen: [String] = []
        panel.onKey = { event in
            seen.append(event.charactersIgnoringModifiers ?? "")
            return event.charactersIgnoringModifiers == "k"
        }
        #expect(panel.performKeyEquivalent(with: key("k", code: 40, .command, in: panel)))
        #expect(seen == ["k"])
    }

    @Test func aKeyThePillDoesntWantCarriesOn() {
        let panel = panel()
        var asked = 0
        panel.onKey = { _ in
            asked += 1
            return false
        }
        // ⌘J isn't the pill's, and nothing else claims it either.
        #expect(!panel.performKeyEquivalent(with: key("j", code: 38, .command, in: panel)))
        panel.sendEvent(key("a", code: 0, in: panel))
        #expect(asked == 2)
    }
}
