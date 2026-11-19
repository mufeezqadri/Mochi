import AppKit
import SwiftUI
import Testing
@testable import Mochi

/// The album artwork in the closed notch belongs to the left wing on every
/// frame, not only once things settle. It used to be pulled onto a slot in
/// the wing by a matched-geometry effect; on the frame the two appeared
/// together (music starting, any peek ending) the slot had no geometry yet,
/// so the artwork laid itself out across the whole island and then sprang
/// from there toward the wing, its leading edge riding in the far-left ear.
@Suite("Wing artwork stays in the wing", .serialized)
@MainActor
struct WingArtworkPlacementTests {
    /// Holds every animation in its transaction at `progress` for as long as
    /// the test looks, so a frame "mid-animation" is the same on any machine.
    struct Frozen: CustomAnimation {
        let progress: Double
        func animate<V: VectorArithmetic>(value: V, time: TimeInterval, context: inout AnimationContext<V>) -> V? {
            value.scaled(by: progress)
        }
    }

    static func redPNG() -> Data {
        let image = makeImage(width: 64, height: 64) { _, _ in (255, 0, 0, 255) }
        let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
        return rep.representation(using: .png, properties: [:])!
    }

    /// What the hosted island shows: its left edge, and the extent of the
    /// red artwork's pixels (design points, top-left origin).
    struct Frame {
        var islandLeft: CGFloat?
        var islandRight: CGFloat?
        var art: CGRect?
    }

    /// Draws the hosting view's layers (as on screen, mid-animation included).
    static func capture(_ host: NSView) -> Frame {
        let s = 2
        let width = Int(host.bounds.width) * s, height = 80 * s
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let layer = host.layer, let data = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return Frame() }
        ctx.scaleBy(x: CGFloat(s), y: CGFloat(s))
        (layer.presentation() ?? layer).render(in: ctx)
        // The host is flipped: its top row is the bitmap's last.
        func pixel(_ x: Int, _ y: Int) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
            let i = ((height - 1 - y) * width + x) * 4
            return (data[i], data[i + 1], data[i + 2], data[i + 3])
        }
        var frame = Frame()
        var minX = Int.max, maxX = -1, minY = Int.max, maxY = -1
        for x in 0..<width {
            if pixel(x, 0).a > 128 {
                frame.islandLeft = frame.islandLeft ?? CGFloat(x) / CGFloat(s)
                frame.islandRight = CGFloat(x + 1) / CGFloat(s)
            }
            for y in 0..<height {
                let p = pixel(x, y)
                guard p.a > 128, p.r > 100, p.g < 30, p.b < 30 else { continue }
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        if maxX >= 0 {
            frame.art = CGRect(x: CGFloat(minX) / CGFloat(s), y: CGFloat(minY) / CGFloat(s),
                               width: CGFloat(maxX - minX + 1) / CGFloat(s), height: CGFloat(maxY - minY + 1) / CGFloat(s))
        }
        return frame
    }

    @Test(arguments: [false, true])
    func artworkStaysInTheLeftWingWhileMusicStarts(hardwareNotch: Bool) async throws {
        _ = NSApplication.shared
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        let model = NotchViewModel(defaults: scratch.defaults, pasteboard: makePrivatePasteboard(), calendarAccess: .denied)
        model.notchSize = hardwareNotch ? CGSize(width: 185, height: 32) : CGSize(width: 150, height: 16)
        model.hasHardwareNotch = hardwareNotch
        model.themeFollowsArtwork = false
        model.nowPlaying.backend = .universal
        // The song and its artwork are known; it isn't playing yet.
        var paused = remoteUpdate(title: "Chalo Na", playing: false)
        paused.artwork = .set(Self.redPNG())
        model.nowPlaying.apply(paused)
        #expect(model.activity == nil)

        // A panel far off screen (nothing flashes on the display).
        let pad = Theme.PanelShadow.padding
        let panel = NotchPanel()
        let host = NotchHostingView(rootView: ScaledNotchView(model: model))
        panel.contentView = host
        panel.setFrame(CGRect(x: -20_000, y: -20_000, width: model.expandedSize.width + 2 * pad,
                              height: model.expandedSize.height + pad), display: true)
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        // Laid out in place first (the window's first layout starts it in a corner).
        let idle = model.collapsedSize.width
        let settled = await waitUntil {
            guard let left = Self.capture(host).islandLeft else { return false }
            return abs(left - (host.bounds.width - idle) / 2) < 3
        }
        try #require(settled, "the idle island never settled at the top centre")

        // Play: the wings and the artwork arrive. Held halfway there.
        withAnimation(Animation(Frozen(progress: 0.5))) {
            model.nowPlaying.apply(remoteDiff(playing: true))
        }
        #expect(model.activity == .media)
        let halfway = (idle + model.collapsedSize.width) / 2
        var shown = Frame()
        let drawn = await waitUntil {
            shown = Self.capture(host)
            guard let left = shown.islandLeft, let right = shown.islandRight else { return false }
            return abs((right - left) - halfway) < 6 && shown.art != nil
        }
        try #require(drawn, "the island never reached its halfway width with the artwork showing: \(shown)")
        let art = try #require(shown.art)
        let left = (host.bounds.width - halfway) / 2

        // The left wing: past the ear (the body starts where the ear ends),
        // short of the wing's inner edge.
        let wingStart = left + model.wingEdgeInset
        let wingEnd = wingStart + model.wingWidth(for: .media)
        #expect(art.minX >= wingStart - 0.5, "artwork starts \(art.minX - left) pt from the island's edge, in the ear")
        #expect(art.maxX <= wingEnd + 0.5, "artwork runs to \(art.maxX - left) pt, past the wing (ends at \(wingEnd - left))")
        #expect(art.maxY <= model.notchSize.height, "artwork reaches \(art.maxY) pt down a \(model.notchSize.height) pt island")
    }

    /// At rest the artwork is drawn exactly where the wing leaves room for it,
    /// in the compact wing and in the wide one beside a camera housing.
    @Test(arguments: [(false, false), (true, false), (true, true)])
    func restingArtworkFillsItsWingSlot(hardwareNotch: Bool, trackChange: Bool) throws {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        let model = NotchViewModel(defaults: scratch.defaults, pasteboard: makePrivatePasteboard(), calendarAccess: .denied)
        model.notchSize = hardwareNotch ? CGSize(width: 185, height: 32) : CGSize(width: 150, height: 16)
        model.hasHardwareNotch = hardwareNotch
        model.themeFollowsArtwork = false
        model.nowPlaying.backend = .universal
        var playing = remoteUpdate(title: "Chalo Na", playing: true)
        playing.artwork = .set(Self.redPNG())
        model.nowPlaying.apply(playing)
        if trackChange { model.pulse(.trackChange("next"), seconds: 1000) }
        let activity = try #require(model.activity)

        let size = model.collapsedSize
        let renderer = ImageRenderer(content: NotchView(model: model).frame(width: size.width, height: size.height))
        renderer.scale = 2
        let bitmap = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
        var red = CGRect.null
        for x in 0..<bitmap.pixelsWide {
            for y in 0..<bitmap.pixelsHigh {
                guard let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                      c.redComponent > 0.8, c.greenComponent < 0.15, c.blueComponent < 0.15 else { continue }
                red = red.union(CGRect(x: CGFloat(x) / 2, y: CGFloat(y) / 2, width: 0.5, height: 0.5))
            }
        }
        let slot = model.wingArtworkFrame(for: activity)
        #expect(!red.isNull)
        #expect(abs(red.minX - slot.minX) <= 1 && abs(red.maxX - slot.maxX) <= 1, "artwork at \(red), slot \(slot)")
        #expect(abs(red.minY - slot.minY) <= 1 && abs(red.maxY - slot.maxY) <= 1, "artwork at \(red), slot \(slot)")
        #expect(slot.minX >= model.wingEdgeInset && slot.maxX <= model.wingEdgeInset + model.wingWidth(for: activity))
    }
}
