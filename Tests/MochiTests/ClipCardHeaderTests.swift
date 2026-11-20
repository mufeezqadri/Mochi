import AppKit
import SwiftUI
import Testing
@testable import Mochi

/// A clipboard card's header: the source app's icon and name, and, while
/// the card is hovered, Ask AI, Pin and Delete. The buttons sit in their
/// own trailing cluster, so the name truncates before it reaches them, at
/// every card width and for any app name.
@Suite("Clipboard card header")
@MainActor
final class ClipCardHeaderTests {
    let scratch = ScratchDefaults()
    let pasteboard = makePrivatePasteboard()

    isolated deinit {
        pasteboard.releaseGlobally()
        scratch.tearDown()
    }

    nonisolated private static let shortName = "Notes"
    nonisolated private static let longName = "Extraordinarily Long Application Name Pro Max Ultra"

    private func item(source name: String, pinned: Bool) -> ClipboardStore.Item {
        ClipboardStore.Item(id: UUID(), kind: .text, text: "Some copied words", thumbnail: nil, imageData: nil,
                            pinned: pinned, date: Date(), key: UUID().uuidString,
                            source: SourceApp(bundleID: nil, name: name))
    }

    /// Lays the header out in an offscreen window at `width` and returns
    /// where each of its parts landed (as `ClipCardHeader.Part` publishes
    /// them), keyed by the part's label.
    private func frames(of view: some View, width: CGFloat) -> [String: CGRect] {
        let box = FrameBox()
        let measured = view
            .frame(width: width)
            .overlayPreferenceValue(ClipCardHeader.PartFrames.self) { anchors in
                GeometryReader { geo in
                    let _ = anchors.forEach { box.frames[$0.key] = geo[$0.value] }
                    Color.clear
                }
            }
            .environment(\.colorScheme, .dark)
        let host = NSHostingView(rootView: measured)
        host.frame = CGRect(x: 0, y: 0, width: width, height: 40)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) { host.cacheDisplay(in: host.bounds, to: rep) }
        window.close()
        return box.frames
    }

    @Test(arguments: [shortName, longName], [ClipCardHeader.narrowestCard, ClipCardHeader.widestCard])
    func hoverButtonsNeverCoverTheName(name: String, width: CGFloat) throws {
        let store = ClipboardStore(pasteboard: pasteboard, defaults: scratch.defaults)
        for pinned in [false, true] {
            let header = ClipCardHeader(item: item(source: name, pinned: pinned), store: store, accent: Accent(hex: 0x8AB4FF, 0xC58AFF),
                                        copied: false, showsActions: true)
            let found = frames(of: header, width: width)
            let title = try #require(found[name], "no name in \(found.keys.sorted())")
            let buttons = ["Ask AI about this text", pinned ? "Unpin" : "Pin", "Delete"]
            for button in buttons {
                let frame = try #require(found[button], "no \(button) in \(found.keys.sorted())")
                #expect(!title.intersects(frame), "\(name) at \(width): name \(title) under \(button) \(frame)")
                #expect(frame.maxX <= width + 0.5, "\(button) spills out of the card")
            }
            #expect(title.minX >= 0 && title.width > 8, "\(name) at \(width): name squeezed to \(title)")
        }
    }

    /// At rest the buttons (still in the tree for the keyboard) take no
    /// room: a long name runs on toward the edge, and gives way to them on
    /// hover.
    @Test func restingNameTakesTheWholeRow() throws {
        let store = ClipboardStore(pasteboard: pasteboard, defaults: scratch.defaults)
        let clip = item(source: Self.longName, pinned: false)
        let accent = Accent(hex: 0x8AB4FF, 0xC58AFF)
        let width = ClipCardHeader.narrowestCard
        let resting = try #require(frames(of: ClipCardHeader(item: clip, store: store, accent: accent, copied: false,
                                                             showsActions: false), width: width)[Self.longName])
        let hovered = try #require(frames(of: ClipCardHeader(item: clip, store: store, accent: accent, copied: false,
                                                             showsActions: true), width: width)[Self.longName])
        #expect(resting.maxX > width - 16)
        #expect(hovered.maxX < resting.maxX - 40)
    }
}

private final class FrameBox {
    var frames: [String: CGRect] = [:]
}
