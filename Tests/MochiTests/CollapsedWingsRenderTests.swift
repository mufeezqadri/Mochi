import AppKit
import SwiftUI
import Testing
@testable import Mochi

/// The collapsed island must show what its wings hold. A decorative layer
/// taller than the island once got the whole stack centred in it, pushing
/// the wings' content out of the clip: the island widened but stayed blank.
@MainActor
@Suite struct CollapsedWingsRenderTests {
    @Test func volumePeekIsVisibleInTheCollapsedIsland() throws {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        let model = NotchViewModel(defaults: scratch.defaults, pasteboard: makePrivatePasteboard(), calendarAccess: .denied)
        model.notchSize = CGSize(width: 185, height: 32)
        model.pulse(.volume(level: 0.6, muted: false))

        let size = model.collapsedSize
        let renderer = ImageRenderer(content: NotchView(model: model).frame(width: size.width, height: size.height))
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        let bitmap = NSBitmapImageRep(cgImage: image)

        // Something lit (the speaker glyph, the level bar) inside the island.
        var lit = 0
        for x in stride(from: 0, to: bitmap.pixelsWide, by: 2) {
            for y in stride(from: 0, to: bitmap.pixelsHigh, by: 2) {
                if let c = bitmap.colorAt(x: x, y: y), c.alphaComponent > 0.5, c.brightnessComponent > 0.3 { lit += 1 }
            }
        }
        #expect(lit > 20)
    }
}

/// The wing artwork must fit inside the island, whatever its height.
@Suite struct WingArtworkSizeTests {
    @Test func fullSizeBesideAHardwareNotch() {
        #expect(NotchLayout.wingArtworkSide(notchHeight: 32) == 20)
        #expect(NotchLayout.wingArtworkSide(notchHeight: 38) == 20)
    }

    @Test func fitsTheShortDrawnIsland() {
        // Macs without a notch draw a 16pt island.
        let side = NotchLayout.wingArtworkSide(notchHeight: 16)
        #expect(side <= 16 - 4)
        #expect(NotchLayout.wingArtworkRadius(side: side) < NotchLayout.wingArtworkRadius)
    }
}
