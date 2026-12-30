#!/usr/bin/env swift
// Builds docs/assets/mochi-demo.gif (and optionally a composed Home-panel
// still) from Mochi's offscreen preview renders — no screen recording, no
// TCC permissions, no synthetic input. Scenes follow
// launch/demo-video-script.md; the dictation scene shows FreeFlow's real
// listening UI rather than faking typed text.
//
// Generate the renders first:
//   MOCHI_WIDGET_RENDERS=<renders>/widgets swift test --filter WidgetRenderTests
//   MOCHI_PILL_RENDERS=<renders>/pill swift test --filter PillRenderTests
//   NOTCH_RENDER_RECORDER=<renders>/recorder build/Mochi.app/Contents/MacOS/Mochi
//
// Usage:
//   swift launch/demo-gif.swift <renders-dir> <output.gif> [home-still.png]
//
// <renders-dir> holds widgets/, pill/ and recorder/ subfolders.

import AppKit
import Foundation
import ImageIO

// MARK: - Setup

let args = CommandLine.arguments
guard args.count >= 3 else {
    fputs("usage: swift launch/demo-gif.swift <renders-dir> <output.gif> [home-still.png]\n", stderr)
    exit(1)
}
let root = URL(fileURLWithPath: args[1], isDirectory: true)
let outGIF = URL(fileURLWithPath: args[2])
let stillPath = args.count > 2 ? URL(fileURLWithPath: args[3]) : nil
let iconPath = URL(fileURLWithPath: "Resources/AppIcon-1024.png")

let W = 1000
let H = 620
let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

func path(_ name: String, _ sub: String) -> URL {
    root.appendingPathComponent(sub).appendingPathComponent(name)
}

func loadImage(_ url: URL) -> CGImage {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
        fputs("missing render: \(url.path)\n", stderr)
        exit(1)
    }
    return image
}

/// Crops `inset` pixels from every side (the renders' padding + margin).
func cropped(_ image: CGImage, inset: Int) -> CGImage {
    let rect = CGRect(x: inset, y: inset, width: image.width - inset * 2, height: image.height - inset * 2)
    // CGImage crop rects are measured from the top-left.
    return image.cropping(to: rect) ?? image
}

/// The top `fraction` of an image (crop rects are measured from the top-left).
func topCropped(_ image: CGImage, fraction: CGFloat) -> CGImage {
    let h = Int(CGFloat(image.height) * fraction)
    let rect = CGRect(x: 0, y: 0, width: image.width, height: h)
    return image.cropping(to: rect) ?? image
}

func widget(_ name: String) -> CGImage { cropped(loadImage(path(name, "widgets")), inset: 28) }
func recorder(_ name: String) -> CGImage { cropped(loadImage(path(name, "recorder")), inset: 24) }
func pill(_ name: String) -> CGImage { loadImage(path(name, "pill")) }

// MARK: - Drawing helpers (y-up coordinates)

func makeContext(width: Int, height: Int) -> CGContext {
    CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
              space: srgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}

extension CGFloat {
    var cf: CGFloat { self }
}

/// A rect by its top-left corner (layout is written top-down).
func rect(fromTopX x: CGFloat, top yFromTop: CGFloat, w: CGFloat, h: CGFloat, canvasH: CGFloat) -> CGRect {
    CGRect(x: x, y: canvasH - yFromTop - h, width: w, height: h)
}

func rounded(_ ctx: CGContext, _ rect: CGRect, _ radius: CGFloat) {
    let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    ctx.addPath(path)
}

/// A rect with only its bottom corners rounded (the hardware notch shape).
func roundedBottomPath(x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, radius: CGFloat) -> CGPath {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: x, y: y + h))
    path.addLine(to: CGPoint(x: x + w, y: y + h))
    path.addLine(to: CGPoint(x: x + w, y: y + radius))
    path.addArc(center: CGPoint(x: x + w - radius, y: y + radius), radius: radius,
                startAngle: 0, endAngle: -CGFloat.pi / 2, clockwise: true)
    path.addLine(to: CGPoint(x: x + radius, y: y))
    path.addArc(center: CGPoint(x: x + radius, y: y + radius), radius: radius,
                startAngle: -CGFloat.pi / 2, endAngle: CGFloat.pi, clockwise: true)
    path.closeSubpath()
    return path
}

func fillVerticalGradient(_ ctx: CGContext, rect: CGRect, top: CGColor, bottom: CGColor) {
    let gradient = CGGradient(colorsSpace: srgb, colors: [bottom, top] as CFArray, locations: [0, 1])!
    ctx.saveGState()
    rounded(ctx, rect, rect.width > 0 ? 0 : 0)
    ctx.clip()
    ctx.drawLinearGradient(gradient, start: CGPoint(x: rect.minX, y: rect.minY),
                           end: CGPoint(x: rect.minX, y: rect.maxY), options: [])
    ctx.restoreGState()
}

/// The shared backdrop: warm dark vertical gradient with a soft radial glow.
func backdropImage(width: Int, height: Int, glow: Bool) -> CGImage {
    let ctx = makeContext(width: width, height: height)
    let full = CGRect(x: 0, y: 0, width: width, height: height)
    fillVerticalGradient(ctx, rect: full,
                         top: CGColor(red: 0.20, green: 0.16, blue: 0.15, alpha: 1),
                         bottom: CGColor(red: 0.07, green: 0.055, blue: 0.05, alpha: 1))
    if glow {
        let colors = [CGColor(red: 0.85, green: 0.55, blue: 0.45, alpha: 0.20),
                      CGColor(red: 0.85, green: 0.55, blue: 0.45, alpha: 0)] as CFArray
        let gradient = CGGradient(colorsSpace: srgb, colors: colors, locations: [0, 1])!
        ctx.drawRadialGradient(gradient, startCenter: CGPoint(x: CGFloat(width) / 2, y: CGFloat(height)),
                               startRadius: 0, endCenter: CGPoint(x: CGFloat(width) / 2, y: CGFloat(height)),
                               endRadius: CGFloat(height) * 1.1, options: [])
    }
    return ctx.makeImage()!
}

func drawImage(_ ctx: CGContext, _ image: CGImage, in rect: CGRect, alpha: CGFloat = 1) {
    ctx.saveGState()
    ctx.setAlpha(alpha)
    ctx.draw(image, in: rect)
    ctx.restoreGState()
}

/// Draws `image` scaled to `width`, centered horizontally at `cx`, with its
/// vertical center at `cy` (both in y-down layout points from the top).
func drawCard(_ ctx: CGContext, _ image: CGImage, width: CGFloat, centerX: CGFloat, centerYFromTop: CGFloat,
              canvasH: CGFloat, alpha: CGFloat = 1, shadow: Bool = true, radiusPx: CGFloat = 44) {
    let scale = width / CGFloat(image.width)
    let h = CGFloat(image.height) * scale
    let rect = rect(fromTopX: centerX - width / 2, top: centerYFromTop - h / 2, w: width, h: h, canvasH: canvasH)
    if shadow {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 26,
                      color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.45))
        ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        rounded(ctx, rect.insetBy(dx: 8, dy: 8), 30)
        ctx.fillPath()
        ctx.restoreGState()
    }
    // Clip to the card's own corner radius (in source-render pixels; the
    // wide one-row faces round further) so the render's margin corners —
    // outside the rounded card — never show.
    ctx.saveGState()
    ctx.setAlpha(alpha)
    let radius = min(radiusPx * scale, h * 0.5)
    rounded(ctx, rect, radius)
    ctx.clip()
    ctx.draw(image, in: rect)
    ctx.restoreGState()
}

func lineWidth(_ ctLine: CTLine) -> CGFloat {
    var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
    return CGFloat(CTLineGetTypographicBounds(ctLine, &ascent, &descent, &leading))
}

func drawCaption(_ ctx: CGContext, _ text: String, alpha: CGFloat, canvasW: CGFloat, canvasH: CGFloat) {
    guard alpha > 0 else { return }
    let font = NSFont.systemFont(ofSize: 27, weight: .semibold)
    func line(_ string: String, _ colorAlpha: CGFloat) -> CTLine {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor(white: 1, alpha: colorAlpha),
        ]
        return CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attrs))
    }
    let maxWidth: CGFloat = 780
    var lines: [CTLine] = []
    var current = ""
    for word in text.split(separator: " ") {
        let candidate = current.isEmpty ? String(word) : current + " " + word
        if lineWidth(line(candidate, alpha)) <= maxWidth || current.isEmpty {
            current = candidate
        } else {
            lines.append(line(current, alpha * 0.96))
            current = String(word)
        }
    }
    if !current.isEmpty { lines.append(line(current, alpha * 0.96)) }

    // Lines stack upward from a bottom margin (y-up coordinates).
    let lineHeight: CGFloat = 36
    var y = 64 + CGFloat(lines.count - 1) * lineHeight
    for ctLine in lines {
        ctx.saveGState()
        ctx.translateBy(x: 48, y: y)
        CTLineDraw(ctLine, ctx)
        ctx.restoreGState()
        y -= lineHeight
    }
}

func drawCenteredText(_ ctx: CGContext, _ text: String, font: NSFont, color: NSColor, centerX: CGFloat, baselineY: CGFloat) {
    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
    ctx.saveGState()
    ctx.textMatrix = CGAffineTransform(translationX: centerX - lineWidth(line) / 2, y: baselineY)
    CTLineDraw(line, ctx)
    ctx.textMatrix = .identity
    ctx.restoreGState()
}

// MARK: - Scenes (each paints one still frame)

let backdrop = backdropImage(width: W, height: H, glow: true)
let backdropPlain = backdropImage(width: W, height: H, glow: false)

let nowPlayingXL = widget("nowPlaying-extraLarge.png")
let glanceTall = widget("glance-tall.png")
let nowPlayingLarge = widget("nowPlaying-large.png")
let glanceLarge = widget("glance-large.png")
let weatherWide = widget("weather-wide.png")
let clockSmall = widget("clock-small.png")
let inspector = topCropped(loadImage(path("inspector-nowPlaying.png", "widgets")), fraction: 0.52)
let pillAnswering = pill("pill-answering-dark.png")
let pillBall = cropped(pill("ball-dark.png"), inset: 30)
let recordLive = recorder("record-wide-live.png")
let recordControls = recorder("controls-recording.png")
let freeFlowListening = widget("freeFlow-wide-listening.png")

func paintBackdrop(_ ctx: CGContext, _ image: CGImage) {
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: W, height: H))
}

/// The black hardware notch with a hint of wing content.
func drawNotch(_ ctx: CGContext, alpha: CGFloat, canvasH: CGFloat = CGFloat(H)) {
    let notchW: CGFloat = 350
    let notchH: CGFloat = 58
    let x = (CGFloat(W) - notchW) / 2
    let y = canvasH - notchH
    ctx.saveGState()
    ctx.setAlpha(alpha)
    ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
    ctx.addPath(roundedBottomPath(x: x, y: y, w: notchW, h: notchH, radius: 20))
    ctx.fillPath()
    // Left wing: a little artwork tile and level bars.
    let tile = rect(fromTopX: x + 22, top: 16, w: 26, h: 26, canvasH: canvasH)
    ctx.setFillColor(CGColor(red: 0.92, green: 0.62, blue: 0.68, alpha: 1))
    rounded(ctx, tile, 6)
    ctx.fillPath()
    let bars: [(CGFloat, CGFloat)] = [(40, 1), (26, 0.65), (48, 1)]
    var barY: CGFloat = 22
    for (barW, level) in bars {
        ctx.setFillColor(level > 0.8
            ? CGColor(red: 0.95, green: 0.72, blue: 0.62, alpha: 1)
            : CGColor(red: 0.55, green: 0.5, blue: 0.47, alpha: 1))
        rounded(ctx, rect(fromTopX: x + 60, top: barY, w: barW, h: 5, canvasH: canvasH), 2.5)
        ctx.fillPath()
        barY += 11
    }
    ctx.restoreGState()
}

/// The expanded panel (gradient surface, notch on top, two cards in a row).
func drawPanel(_ ctx: CGContext, alpha: CGFloat, scale: CGFloat, canvasH: CGFloat, panelFrac: CGFloat = 0.88) {
    let panelW = CGFloat(W) * panelFrac
    let pad: CGFloat = 20
    let gap: CGFloat = 16
    let innerW = panelW - pad * 2
    let s = innerW / (CGFloat(nowPlayingXL.width) + gap + CGFloat(glanceTall.width))
    let cardH = max(CGFloat(nowPlayingXL.height), CGFloat(glanceTall.height)) * s
    let topZone: CGFloat = 80 // headroom so the notch pill clears the cards
    let panelH = topZone + cardH + pad
    let panelRect = rect(fromTopX: (CGFloat(W) - panelW) / 2, top: 0, w: panelW, h: panelH, canvasH: canvasH)

    ctx.saveGState()
    ctx.setAlpha(alpha)
    // Grow from the top-centre anchor.
    let anchor = CGPoint(x: CGFloat(W) / 2, y: canvasH)
    ctx.translateBy(x: anchor.x, y: anchor.y)
    ctx.scaleBy(x: scale, y: scale)
    ctx.translateBy(x: -anchor.x, y: -anchor.y)

    let gradient = CGGradient(colorsSpace: srgb, colors: [
        CGColor(red: 0.24, green: 0.19, blue: 0.165, alpha: 1),
        CGColor(red: 0.13, green: 0.105, blue: 0.095, alpha: 1),
    ] as CFArray, locations: [0, 1])!
    ctx.saveGState()
    rounded(ctx, panelRect, 24)
    ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 34,
                  color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.4))
    ctx.clip()
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: panelRect.minY),
                           end: CGPoint(x: 0, y: panelRect.maxY), options: [])
    ctx.restoreGState()

    let yTop = topZone
    let first = rect(fromTopX: panelRect.minX + pad, top: yTop,
                     w: CGFloat(nowPlayingXL.width) * s, h: CGFloat(nowPlayingXL.height) * s, canvasH: canvasH)
    drawPanelCard(ctx, nowPlayingXL, in: first, radius: 44 * s)
    let secondX = first.maxX + gap
    let second = rect(fromTopX: secondX, top: yTop + (cardH - CGFloat(glanceTall.height) * s) / 2,
                     w: CGFloat(glanceTall.width) * s, h: CGFloat(glanceTall.height) * s, canvasH: canvasH)
    drawPanelCard(ctx, glanceTall, in: second, radius: 44 * s)
    ctx.restoreGState()

    // The hardware notch sits on the panel's top edge.
    drawNotch(ctx, alpha: alpha, canvasH: canvasH)
}

/// A card clipped to its corner radius (render margin corners never show).
func drawPanelCard(_ ctx: CGContext, _ image: CGImage, in rect: CGRect, radius: CGFloat) {
    ctx.saveGState()
    rounded(ctx, rect, min(radius, rect.height * 0.5))
    ctx.clip()
    ctx.draw(image, in: rect)
    ctx.restoreGState()
}

func frame(_ paint: (CGContext) -> Void) -> CGImage {
    let ctx = makeContext(width: W, height: H)
    paint(ctx)
    return ctx.makeImage()!
}

// MARK: - Timeline

struct Frame { var image: CGImage; var delay: Double }
var frames: [Frame] = []

/// ImageIO's GIF writer ignores per-frame delays (it writes 0.1s), so holds
/// are expressed as repeated identical frames — they compress to almost
/// nothing and the duration comes out right everywhere.
let frameDelay = 0.1

func hold(_ image: CGImage, _ seconds: Double) {
    for _ in 0..<max(1, Int((seconds / frameDelay).rounded())) {
        frames.append(Frame(image: image, delay: frameDelay))
    }
}

func easeOutCubic(_ t: Double) -> CGFloat { let t = min(max(t, 0), 1); return CGFloat(1 - pow(1 - t, 3)) }

/// Composites two finished frames with a fade.
func blend(_ a: CGImage, _ b: CGImage, _ p: CGFloat) -> CGImage {
    let ctx = makeContext(width: W, height: H)
    drawImage(ctx, a, in: CGRect(x: 0, y: 0, width: W, height: H), alpha: 1)
    drawImage(ctx, b, in: CGRect(x: 0, y: 0, width: W, height: H), alpha: p)
    return ctx.makeImage()!
}

/// Fades from the current last frame to `next` (the hold before it stays).
func fadeTo(_ next: CGImage, _ seconds: Double = 0.45) {
    guard let last = frames.last?.image else { hold(next, seconds); return }
    let steps = 5
    for i in 1...steps {
        let p = CGFloat(i) / CGFloat(steps)
        frames.append(Frame(image: blend(last, next, p), delay: seconds / Double(steps)))
    }
}

func captionFrame(_ caption: String?, _ paint: (CGContext) -> Void) -> CGImage {
    frame { ctx in
        paint(ctx)
        if let caption { drawCaption(ctx, caption, alpha: 1, canvasW: CGFloat(W), canvasH: CGFloat(H)) }
    }
}

// Scene endpoints (finished stills, captions included).
let closedCaption = "Mochi lives in your MacBook notch."
let closedFrame = captionFrame(closedCaption) { ctx in
    paintBackdrop(ctx, backdrop)
    drawNotch(ctx, alpha: 1)
}

let panelCaption = "Hover the notch to open it — or press ⌥⌘N anywhere."
func panelFrame(scale: CGFloat, alpha: CGFloat) -> CGImage {
    frame { ctx in
        paintBackdrop(ctx, backdrop)
        drawPanel(ctx, alpha: alpha, scale: scale, canvasH: CGFloat(H))
        drawCaption(ctx, panelCaption, alpha: alpha, canvasW: CGFloat(W), canvasH: CGFloat(H))
    }
}

let musicFrame = captionFrame("Universal music controls, themed by the artwork.") { ctx in
    paintBackdrop(ctx, backdropPlain)
    drawCard(ctx, nowPlayingLarge, width: 780, centerX: CGFloat(W) / 2, centerYFromTop: 270, canvasH: CGFloat(H))
}
let glanceFrame = captionFrame("Your day at a glance — next event, weather and timers.") { ctx in
    paintBackdrop(ctx, backdropPlain)
    drawCard(ctx, glanceLarge, width: 760, centerX: CGFloat(W) / 2, centerYFromTop: 270, canvasH: CGFloat(H))
}
let weatherFrame = captionFrame("Weather, and a clock with an optional second city.") { ctx in
    paintBackdrop(ctx, backdropPlain)
    let totalW: CGFloat = 560 + 24 + 264
    let startX = (CGFloat(W) - totalW) / 2
    drawCard(ctx, weatherWide, width: 560, centerX: startX + 280, centerYFromTop: 270, canvasH: CGFloat(H))
    drawCard(ctx, clockSmall, width: 264, centerX: startX + 560 + 24 + 132, centerYFromTop: 270, canvasH: CGFloat(H))
}
let editFrame = captionFrame("Edit Widgets… (⌘,) — every page is yours to arrange.") { ctx in
    paintBackdrop(ctx, backdropPlain)
    drawCard(ctx, inspector, width: 920, centerX: CGFloat(W) / 2, centerYFromTop: 260, canvasH: CGFloat(H), radiusPx: 36)
}
let pillFrame = captionFrame("⌥Space — ask anything, right from the notch.") { ctx in
    // Full-bleed: the render's own gradient backdrop, cover-cropped.
    let scale = max(CGFloat(W) / CGFloat(pillAnswering.width), CGFloat(H) / CGFloat(pillAnswering.height))
    let w = CGFloat(pillAnswering.width) * scale
    let h = CGFloat(pillAnswering.height) * scale
    drawImage(ctx, pillAnswering, in: CGRect(x: (CGFloat(W) - w) / 2, y: (CGFloat(H) - h) / 2, width: w, height: h))
}
let ballCaption = "Finished? Tuck it into a mini ball."
func ballFrame(scale: CGFloat) -> CGImage {
    frame { ctx in
        paintBackdrop(ctx, backdropPlain)
        let size: CGFloat = 300 * scale
        let rect = rect(fromTopX: (CGFloat(W) - size) / 2, top: 270 - size / 2, w: size, h: size, canvasH: CGFloat(H))
        // Clip to the ball itself (the render's backdrop corners would show).
        ctx.saveGState()
        let ballD = size * 0.68
        let ballRect = CGRect(x: rect.midX - ballD / 2, y: rect.midY - ballD / 2, width: ballD, height: ballD)
        ctx.addEllipse(in: ballRect)
        ctx.clip()
        drawImage(ctx, pillBall, in: rect)
        ctx.restoreGState()
        drawCaption(ctx, ballCaption, alpha: 1, canvasW: CGFloat(W), canvasH: CGFloat(H))
    }
}
let recordCaption = "⌥⇧R — record with mic, system audio and a camera bubble."
let recordFrame = captionFrame(recordCaption) { ctx in
    paintBackdrop(ctx, backdropPlain)
    drawCard(ctx, recordLive, width: 860, centerX: CGFloat(W) / 2, centerYFromTop: 250, canvasH: CGFloat(H), radiusPx: 40)
}
let controlsFrame = captionFrame(recordCaption) { ctx in
    paintBackdrop(ctx, backdropPlain)
    drawCard(ctx, recordControls, width: 720, centerX: CGFloat(W) / 2, centerYFromTop: 270, canvasH: CGFloat(H), radiusPx: 26)
}
let freeFlowFrame = captionFrame("Hold Fn and speak — FreeFlow types it where you're writing.") { ctx in
    paintBackdrop(ctx, backdropPlain)
    drawCard(ctx, freeFlowListening, width: 860, centerX: CGFloat(W) / 2, centerYFromTop: 270, canvasH: CGFloat(H), radiusPx: 40)
}
func outroFrame(alpha: CGFloat) -> CGImage {
    frame { ctx in
        paintBackdrop(ctx, backdrop)
        let icon = loadImage(iconPath)
        let iconSize: CGFloat = 210
        drawImage(ctx, icon, in: rect(fromTopX: (CGFloat(W) - iconSize) / 2, top: 96, w: iconSize, h: iconSize, canvasH: CGFloat(H)), alpha: alpha)
        drawCenteredText(ctx, "Mochi", font: NSFont.systemFont(ofSize: 64, weight: .semibold),
                         color: NSColor(white: 1, alpha: alpha), centerX: CGFloat(W) / 2, baselineY: CGFloat(H) - 386)
        drawCenteredText(ctx, "Free & open source for macOS", font: NSFont.systemFont(ofSize: 26, weight: .regular),
                         color: NSColor(white: 1, alpha: alpha * 0.75), centerX: CGFloat(W) / 2, baselineY: CGFloat(H) - 430)
        drawCenteredText(ctx, "github.com/mufeezqadri/Mochi", font: NSFont.systemFont(ofSize: 24, weight: .medium),
                         color: NSColor(red: 0.95, green: 0.72, blue: 0.62, alpha: alpha), centerX: CGFloat(W) / 2, baselineY: CGFloat(H) - 472)
    }
}

// Assemble: holds are single long-delay frames; only motion is animated.
hold(closedFrame, 2.6)
for i in 1...8 {
    let p = Double(i) / 8
    frames.append(Frame(image: panelFrame(scale: 0.92 + 0.08 * easeOutCubic(p), alpha: easeOutCubic(p)), delay: 0.09))
}
hold(panelFrame(scale: 1, alpha: 1), 2.2)

fadeTo(musicFrame); hold(musicFrame, 2.8)
fadeTo(glanceFrame); hold(glanceFrame, 2.6)
fadeTo(weatherFrame); hold(weatherFrame, 2.6)
fadeTo(editFrame); hold(editFrame, 3.0)
fadeTo(pillFrame); hold(pillFrame, 2.8)

fadeTo(ballFrame(scale: 1))
for i in 1...6 {
    let p = Double(i) / 6
    frames.append(Frame(image: ballFrame(scale: 1 + 0.07 * sin(p * .pi)), delay: 0.12))
}
hold(ballFrame(scale: 1), 1.6)

fadeTo(recordFrame); hold(recordFrame, 2.0)
hold(controlsFrame, 1.8)
fadeTo(freeFlowFrame); hold(freeFlowFrame, 3.2)

let outroImage = outroFrame(alpha: 1)
if let base = frames.last?.image {
    for i in 1...6 {
        let p = CGFloat(i) / 6
        frames.append(Frame(image: blend(base, outroImage, p), delay: 0.08))
    }
}
hold(outroImage, 3.0)

// MARK: - Write GIF

/// One fixed noise pattern, added to every frame at encode time: it breaks
/// GIF palette banding on gradients without temporal shimmer (the pattern
/// never changes between frames).
let noisePattern: [Int] = (0..<(W * H)).map { _ in Int.random(in: -7...7) }

func dithered(_ image: CGImage) -> CGImage {
    let ctx = makeContext(width: image.width, height: image.height)
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    guard let data = ctx.data else { return image }
    let bytes = data.assumingMemoryBound(to: UInt8.self)
    let rowBytes = ctx.bytesPerRow
    for y in 0..<image.height {
        let row = y * rowBytes
        let noiseRow = y * W
        for x in 0..<image.width {
            let n = noisePattern[min(noiseRow + x, noisePattern.count - 1)]
            let o = row + x * 4
            bytes[o] = UInt8(clamping: Int(bytes[o]) + n)
            bytes[o + 1] = UInt8(clamping: Int(bytes[o + 1]) + n)
            bytes[o + 2] = UInt8(clamping: Int(bytes[o + 2]) + n)
        }
    }
    return ctx.makeImage() ?? image
}

guard let destination = CGImageDestinationCreateWithURL(outGIF as CFURL, "com.compuserve.gif" as CFString, frames.count, nil) else {
    fputs("could not create GIF destination\n", stderr); exit(1)
}
for (index, frame) in frames.enumerated() {
    var props: [CFString: Any] = [kCGImagePropertyGIFDelayTime: frame.delay]
    if index == 0 { props[kCGImagePropertyGIFLoopCount] = 0 }
    CGImageDestinationAddImage(destination, dithered(frame.image), props as CFDictionary)
}
guard CGImageDestinationFinalize(destination) else {
    fputs("GIF finalize failed\n", stderr); exit(1)
}
let total = Double(frames.count) * frameDelay
print("wrote \(outGIF.path): \(frames.count) frames, \(String(format: "%.1f", total))s")

// MARK: - Optional Home-panel still

if let stillPath {
    let sw = 1760, sh = 800
    let ctx = makeContext(width: sw, height: sh)
    let bg = backdropImage(width: sw, height: sh, glow: true)
    ctx.draw(bg, in: CGRect(x: 0, y: 0, width: sw, height: sh))
    // Reuse the panel layout at 2x by scaling the context space.
    ctx.saveGState()
    ctx.translateBy(x: CGFloat(sw) / 2, y: 0)
    ctx.scaleBy(x: CGFloat(sw) / CGFloat(W), y: CGFloat(sw) / CGFloat(W))
    ctx.translateBy(x: -CGFloat(W) / 2, y: 0)
    drawPanel(ctx, alpha: 1, scale: 1, canvasH: CGFloat(sh) * CGFloat(W) / CGFloat(sw))
    ctx.restoreGState()
    let image = ctx.makeImage()!
    let dest = CGImageDestinationCreateWithURL(stillPath as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, image, nil)
    CGImageDestinationFinalize(dest)
    print("wrote \(stillPath.path)")
}
