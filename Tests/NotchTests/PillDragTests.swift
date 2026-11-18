import AppKit
import Testing
@testable import Notch

/// The pill is dragged at the window level (`PillPanel.sendEvent`), because
/// a SwiftUI drag gesture stops reporting once the window follows the pointer.
@Suite("Pill drag")
@MainActor
struct PillDragTests {
    private func panel(withField: Bool) -> (PillPanel, [Bool]) {
        let panel = PillPanel()
        panel.setFrame(CGRect(x: 0, y: 0, width: 300, height: 120), display: false)
        let content = NSView(frame: CGRect(x: 0, y: 0, width: 300, height: 120))
        if withField {
            content.addSubview(NSTextField(frame: CGRect(x: 0, y: 0, width: 300, height: 40)))
        }
        panel.contentView = content
        return (panel, [])
    }

    private func send(_ type: NSEvent.EventType, _ point: NSPoint, to panel: NSWindow) {
        let event = NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: 0,
            windowNumber: panel.windowNumber, context: nil, eventNumber: 0,
            clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1
        )!
        panel.sendEvent(event)
    }

    @Test("A press that moves drags the pill, and the release ends the drag")
    func dragsFromGlass() {
        let (panel, _) = panel(withField: false)
        var calls: [Bool] = []
        panel.onDrag = { calls.append($0) }
        send(.leftMouseDown, NSPoint(x: 150, y: 100), to: panel)
        send(.leftMouseDragged, NSPoint(x: 160, y: 100), to: panel)
        send(.leftMouseDragged, NSPoint(x: 170, y: 104), to: panel)
        send(.leftMouseUp, NSPoint(x: 170, y: 104), to: panel)
        #expect(calls == [false, false, true])
    }

    @Test("A click without movement isn't a drag")
    func clickIsNotDrag() {
        let (panel, _) = panel(withField: false)
        var calls: [Bool] = []
        panel.onDrag = { calls.append($0) }
        send(.leftMouseDown, NSPoint(x: 150, y: 100), to: panel)
        send(.leftMouseDragged, NSPoint(x: 151, y: 101), to: panel)
        send(.leftMouseUp, NSPoint(x: 151, y: 101), to: panel)
        #expect(calls.isEmpty)
    }

    @Test("Dragging in the text field selects text instead of moving the pill")
    func fieldDoesNotDrag() {
        let (panel, _) = panel(withField: true)
        var calls: [Bool] = []
        panel.onDrag = { calls.append($0) }
        send(.leftMouseDown, NSPoint(x: 150, y: 20), to: panel)
        send(.leftMouseDragged, NSPoint(x: 200, y: 20), to: panel)
        send(.leftMouseUp, NSPoint(x: 200, y: 20), to: panel)
        #expect(calls.isEmpty)
    }
}
