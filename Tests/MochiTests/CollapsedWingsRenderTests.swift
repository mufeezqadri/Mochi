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

@MainActor
@Suite struct MeetingPeekRenderTests {
    @Test(arguments: [CGFloat(32), 16])
    func meetingPeekIsVisibleInTheCollapsedIsland(height: CGFloat) throws {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        let model = NotchViewModel(defaults: scratch.defaults, pasteboard: makePrivatePasteboard(), calendarAccess: .denied)
        model.notchSize = CGSize(width: 185, height: height)
        model.pulse(.meeting(title: "Design review", minutes: 5,
                             link: try #require(MeetingLink.find(in: ["https://meet.google.com/abc-defg-hij"])), id: "e"))

        let size = model.collapsedSize
        let renderer = ImageRenderer(content: NotchView(model: model).frame(width: size.width, height: size.height))
        renderer.scale = 2
        let bitmap = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
        var lit = 0
        for x in stride(from: 0, to: bitmap.pixelsWide, by: 2) {
            for y in stride(from: 0, to: bitmap.pixelsHigh, by: 2) {
                if let c = bitmap.colorAt(x: x, y: y), c.alphaComponent > 0.5, c.brightnessComponent > 0.3 { lit += 1 }
            }
        }
        #expect(lit > 20)
    }

    @Test(arguments: [CGFloat(32), 16])
    func meetingPeekTextFitsTheIsland(height: CGFloat) {
        let text = MeetingPeekText(title: "A very long meeting title that scrolls", minutes: 0, accent: Theme.daylight(at: .now))
        let fitted = NSHostingView(rootView: text.environment(\.wingHeight, height)).fittingSize
        #expect(fitted.height <= height)
        #expect(fitted.width <= MeetingPeekText.maxWidth)
        #expect(MeetingPeekText.maxWidth + NotchLayout.wideWingInset <= NotchViewModel.textWingWidth)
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

/// Wing text must fit the island's height: one line on a 16pt island (Macs
/// without a notch), name over caption beside a hardware notch.
@MainActor
@Suite struct WingTextHeightTests {
    private func height(_ view: some View, wing: CGFloat) -> CGFloat {
        NSHostingView(rootView: view.environment(\.wingHeight, wing)).fittingSize.height
    }

    @Test func peeksFitAShortIsland() {
        let accent = Theme.daylight(at: .now)
        #expect(height(TranscriptPeekText(app: "Zoom", text: "the LinkedIn post and launch", accent: accent), wing: 16) <= 16)
        #expect(height(DevicePeekName(name: "AirPods Pro", connected: true, accent: accent), wing: 16) <= 16)
        #expect(height(TranscriptPeekGlyph(source: SourceApp(bundleID: "com.apple.finder", name: "Finder"), accent: accent), wing: 16) <= 12)
    }

    @Test func peeksKeepTheirCaptionBesideANotch() {
        let accent = Theme.daylight(at: .now)
        let tall = height(DevicePeekName(name: "AirPods Pro", connected: true, accent: accent), wing: 32)
        let short = height(DevicePeekName(name: "AirPods Pro", connected: true, accent: accent), wing: 16)
        #expect(tall > short)
    }
}

/// App icons in the wings show only their coloured face: no transparent
/// margin, no light rim at the top or left edge.
@MainActor
@Suite struct AppIconFaceTests {
    @Test func iconFillsItsSlotWithoutTheRim() throws {
        // A macOS-style icon: 9% transparent margin, a white 2% rim, pink face.
        let n = 200
        let icon = makeImage(width: n, height: n) { x, y in
            let margin = 18, rim = 4
            if x < margin || y < margin || x >= n - margin || y >= n - margin { return (0, 0, 0, 0) }
            if x < margin + rim || y < margin + rim { return (255, 255, 255, 255) }
            return (240, 160, 195, 255)
        }
        let renderer = ImageRenderer(content: AppIconFace(image: icon, side: 12).background(Color.black))
        renderer.scale = 4
        let bitmap = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
        let mid = bitmap.pixelsWide / 2
        // Just inside the top and left edges (clear of the rounded corners).
        for (x, y) in [(mid, 1), (1, mid), (mid, bitmap.pixelsHigh - 2), (bitmap.pixelsWide - 2, mid)] {
            let c = try #require(bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
            #expect(c.redComponent > 0.8 && c.greenComponent < 0.75, "pixel \(x),\(y) should be the pink face")
        }
    }
}
