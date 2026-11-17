#!/usr/bin/env swift
// Renders the Notch app icon and packs it into an .icns.
//
//   swift scripts/make_icon.swift Resources
//
// writes <outdir>/AppIcon.icns and <outdir>/AppIcon-1024.png. Pass
// `--keep-iconset` as a second argument to also keep <outdir>/AppIcon.iconset.
//
// The icon is drawn from scratch (no source artwork): a cool graphite squircle,
// the pure-black hardware notch at the top, and a pearlescent Moonstone droplet
// swelling out of it. The droplet is an implicit surface (smooth union of signed
// distance fields) shaded per pixel, so the output is deterministic.

import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - Geometry (1024 canvas, y grows downward)

let canvas = 1024
let size = Double(canvas)
let bodyInset = 100.0
let bodySide = size - bodyInset * 2          // 824
let center = size / 2

/// Notch silhouette hanging from the top edge of the body.
let notchHalfWidth = 176.0
let notchBottom = bodyInset + 112
let notchRadius = 46.0
let notchShoulder = 22.0

/// Droplet: liquid welling out from under the notch (a source hidden behind
/// it) and gathering into a wide hanging pearl, melted together with a smooth union.
let sourceCenterY = 310.0, sourceHalfWidth = 158.0, sourceHalfHeight = 170.0, sourceRadius = 80.0
let dropCenterY = 492.0, dropRadiusX = 228.0, dropRadiusY = 164.0
let liquidBlend = 110.0
let bevel = 56.0

// MARK: - Small math helpers

struct RGB {
    var r, g, b: Double
    init(_ r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }
    init(hex: UInt32) {
        self.init(Double((hex >> 16) & 0xFF) / 255, Double((hex >> 8) & 0xFF) / 255, Double(hex & 0xFF) / 255)
    }
    func mixed(_ other: RGB, _ t: Double) -> RGB {
        RGB(r + (other.r - r) * t, g + (other.g - g) * t, b + (other.b - b) * t)
    }
    func scaled(_ k: Double) -> RGB { RGB(r * k, g * k, b * k) }
    func cg(_ alpha: Double = 1) -> CGColor {
        CGColor(srgbRed: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: CGFloat(alpha))
    }
}

func clamp01(_ x: Double) -> Double { min(1, max(0, x)) }
func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
    let t = clamp01((x - a) / (b - a))
    return t * t * (3 - 2 * t)
}

/// Signed distance to a rounded box (negative inside).
func roundedBox(_ x: Double, _ y: Double, cx: Double, cy: Double, hw: Double, hh: Double, r: Double) -> Double {
    let qx = abs(x - cx) - (hw - r), qy = abs(y - cy) - (hh - r)
    let ox = max(qx, 0), oy = max(qy, 0)
    return (ox * ox + oy * oy).squareRoot() + min(max(qx, qy), 0) - r
}

/// Polynomial smooth minimum: melts two shapes together like liquid.
func smoothMin(_ a: Double, _ b: Double, _ k: Double) -> Double {
    let h = max(k - abs(a - b), 0) / k
    return min(a, b) - h * h * k * 0.25
}

func liquid(_ x: Double, _ y: Double) -> Double {
    let source = roundedBox(x, y, cx: center, cy: sourceCenterY, hw: sourceHalfWidth, hh: sourceHalfHeight, r: sourceRadius)
    // Ellipse distance (first-order approximation, exact enough at the edge).
    let dx = x - center, dy = y - dropCenterY
    let k0 = ((dx / dropRadiusX) * (dx / dropRadiusX) + (dy / dropRadiusY) * (dy / dropRadiusY)).squareRoot()
    let ex = dx / (dropRadiusX * dropRadiusX), ey = dy / (dropRadiusY * dropRadiusY)
    let k1 = max((ex * ex + ey * ey).squareRoot(), 1e-9)
    let drop = k0 < 1e-6 ? -min(dropRadiusX, dropRadiusY) : k0 * (k0 - 1) / k1
    return smoothMin(source, drop, liquidBlend)
}

/// Deterministic per-pixel noise in 0...1.
func noise(_ x: Int, _ y: Int, seed: UInt32) -> Double {
    var h = UInt32(truncatingIfNeeded: x) &* 374_761_393 &+ UInt32(truncatingIfNeeded: y) &* 668_265_263 &+ seed &* 2_246_822_519
    h = (h ^ (h >> 13)) &* 1_274_126_177
    h ^= h >> 16
    return Double(h & 0xFFFF) / 65535
}

// MARK: - Palette (Moonstone)

let seaGlass = RGB(hex: 0xA6D4CA)
let pearlAqua = RGB(hex: 0xCADFE6)
let moonstone = RGB(hex: 0x9FB2E2)
let champagne = RGB(hex: 0xE4D2B4)
let roseGold = RGB(hex: 0xDFB09D)
let graphiteTop = RGB(hex: 0x30343F)
let graphiteBottom = RGB(hex: 0x0E0F15)

// MARK: - Bitmap helpers

let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue

func makeContext(_ side: Int) -> CGContext {
    CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
              space: colorSpace, bitmapInfo: bitmapInfo)!
}

/// Builds an image from a per-pixel shader returning straight (non-premultiplied) RGBA.
/// Rows are stored bottom-up so the image lands upright in the y-down context.
func shadedImage(_ shade: (Int, Int) -> (RGB, Double)) -> CGImage {
    var bytes = [UInt8](repeating: 0, count: canvas * canvas * 4)
    for y in 0..<canvas {
        let row = (canvas - 1 - y) * canvas * 4
        for x in 0..<canvas {
            let (c, a) = shade(x, y)
            guard a > 0 else { continue }
            let i = row + x * 4
            bytes[i] = UInt8(clamp01(c.r) * a * 255 + 0.5)
            bytes[i + 1] = UInt8(clamp01(c.g) * a * 255 + 0.5)
            bytes[i + 2] = UInt8(clamp01(c.b) * a * 255 + 0.5)
            bytes[i + 3] = UInt8(a * 255 + 0.5)
        }
    }
    let provider = CGDataProvider(data: Data(bytes) as CFData)!
    return CGImage(width: canvas, height: canvas, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: canvas * 4,
                   space: colorSpace, bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo), provider: provider,
                   decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
}

// MARK: - Shapes

/// Continuous-corner rounded square (superellipse), the macOS icon body.
func squirclePath(inset: Double = 0) -> CGPath {
    let half = bodySide / 2 - inset
    let exponent = 5.0
    let path = CGMutablePath()
    let steps = 720
    for i in 0..<steps {
        let t = Double(i) / Double(steps) * 2 * .pi
        let c = cos(t), s = sin(t)
        let x = center + half * (c < 0 ? -1 : 1) * pow(abs(c), 2 / exponent)
        let y = center + half * (s < 0 ? -1 : 1) * pow(abs(s), 2 / exponent)
        if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
    }
    path.closeSubpath()
    return path
}

/// The hardware-notch silhouette: flared shoulders into the top edge, round bottom corners.
func notchPath() -> CGPath {
    let top = bodyInset - 4, l = center - notchHalfWidth, r = center + notchHalfWidth
    let p = CGMutablePath()
    p.move(to: CGPoint(x: l - notchShoulder, y: top))
    p.addLine(to: CGPoint(x: l - notchShoulder, y: bodyInset))
    p.addQuadCurve(to: CGPoint(x: l, y: bodyInset + notchShoulder), control: CGPoint(x: l, y: bodyInset))
    p.addLine(to: CGPoint(x: l, y: notchBottom - notchRadius))
    p.addQuadCurve(to: CGPoint(x: l + notchRadius, y: notchBottom), control: CGPoint(x: l, y: notchBottom))
    p.addLine(to: CGPoint(x: r - notchRadius, y: notchBottom))
    p.addQuadCurve(to: CGPoint(x: r, y: notchBottom - notchRadius), control: CGPoint(x: r, y: notchBottom))
    p.addLine(to: CGPoint(x: r, y: bodyInset + notchShoulder))
    p.addQuadCurve(to: CGPoint(x: r + notchShoulder, y: bodyInset), control: CGPoint(x: r, y: bodyInset))
    p.addLine(to: CGPoint(x: r + notchShoulder, y: top))
    p.closeSubpath()
    return p
}

// MARK: - Droplet shader

let lightDir: (Double, Double, Double) = {
    let v = (-0.42, -0.62, 0.66)
    let n = (v.0 * v.0 + v.1 * v.1 + v.2 * v.2).squareRoot()
    return (v.0 / n, v.1 / n, v.2 / n)
}()
let halfVector: (Double, Double, Double) = {
    let v = (lightDir.0, lightDir.1, lightDir.2 + 1)
    let n = (v.0 * v.0 + v.1 * v.1 + v.2 * v.2).squareRoot()
    return (v.0 / n, v.1 / n, v.2 / n)
}()

func dropletPixel(_ px: Int, _ py: Int) -> (RGB, Double) {
    let x = Double(px) + 0.5, y = Double(py) + 0.5
    let d = liquid(x, y)
    let alpha = clamp01(0.5 - d)
    guard alpha > 0 else { return (RGB(0, 0, 0), 0) }

    // Surface normal from the field gradient; the drop is a soft dome.
    let e = 1.0
    var gx = liquid(x + e, y) - liquid(x - e, y), gy = liquid(x, y + e) - liquid(x, y - e)
    let gl = max((gx * gx + gy * gy).squareRoot(), 1e-6)
    gx /= gl; gy /= gl
    // A beveled rim from the field, plus a broad dome over the hanging drop, so the
    // interior stays smooth (the field's gradient creases along the medial axis).
    let rimSlope = 1 - smoothstep(0, bevel, -d)
    let domeWeight = (1 - rimSlope) * smoothstep(dropCenterY - 270, dropCenterY - 20, y) * 0.55
    let dx = (x - center) / dropRadiusX, dy = (y - dropCenterY) / dropRadiusY
    let nx = gx * rimSlope * 0.9 + dx * domeWeight, ny = gy * rimSlope * 0.9 + dy * domeWeight
    let nz = max(1 - nx * nx - ny * ny, 0.02).squareRoot()

    // Pearlescent body: sea glass (top left) → pearl aqua → moonstone (bottom right).
    let t = clamp01(((x - center) * 0.55 + (y - dropCenterY) * 0.85) / 330 + 0.5)
    var color = t < 0.5 ? seaGlass.mixed(pearlAqua, smoothstep(0, 0.5, t)) : pearlAqua.mixed(moonstone, smoothstep(0.5, 1, t))

    // Champagne warmth pooling on the lit shoulder, a breath of rose gold low on the right.
    let hx = x - (center - 78), hy = y - (dropCenterY - 62)
    color = color.mixed(champagne, 0.62 * exp(-(hx * hx + hy * hy) / (2 * 105 * 105)))
    let rx = x - (center + 150), ry = y - (dropCenterY + 96)
    color = color.mixed(roseGold, 0.22 * exp(-(rx * rx + ry * ry) / (2 * 90 * 90)))

    // Lighting: soft diffuse, inner glow toward the core, a gentle specular.
    let diffuse = nx * lightDir.0 + ny * lightDir.1 + nz * lightDir.2
    color = color.scaled(0.70 + 0.40 * max(diffuse, 0))
    let cx = (x - center) / dropRadiusX, cy = (y - (dropCenterY - 20)) / dropRadiusY
    color = color.mixed(RGB(1, 1, 1), 0.17 * exp(-(cx * cx + cy * cy) * 1.6))
    let spec = pow(max(nx * halfVector.0 + ny * halfVector.1 + nz * halfVector.2, 0), 70)
    color = color.mixed(RGB(1, 1, 1), 0.55 * spec * smoothstep(0, 14, -d))

    // A soft glint on the lit shoulder.
    let sx = (x - (center - 104)) * 0.82 + (y - (dropCenterY - 78)) * 0.57
    let sy = -(x - (center - 104)) * 0.57 + (y - (dropCenterY - 78)) * 0.82
    color = color.mixed(RGB(1, 1, 1), 0.50 * exp(-(sx * sx) / (2 * 15 * 15) - (sy * sy) / (2 * 46 * 46)))

    // Thin bright meniscus along the lower rim, as if light passes through water.
    let rim = (1 - smoothstep(2, 26, -d)) * max(gy * 0.8 + gx * 0.35, 0)
    color = color.mixed(RGB(1, 1, 1), 0.34 * rim)

    // The top of the liquid sinks into the notch's shadow.
    color = color.scaled(0.60 + 0.40 * smoothstep(notchBottom - 10, notchBottom + 130, y))

    let grain = (noise(px, py, seed: 7) - 0.5) * 0.022
    return (RGB(color.r + grain, color.g + grain, color.b + grain), alpha)
}

// MARK: - Render

func renderMaster() -> CGImage {
    let ctx = makeContext(canvas)
    ctx.translateBy(x: 0, y: CGFloat(canvas))
    ctx.scaleBy(x: 1, y: -1)
    ctx.interpolationQuality = .high
    let full = CGRect(x: 0, y: 0, width: canvas, height: canvas)
    let body = squirclePath()

    // Body with the soft drop shadow underneath (shadow offsets are in device space: -y is down).
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 30, color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.38))
    ctx.addPath(body)
    ctx.setFillColor(graphiteBottom.cg())
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(body)
    ctx.clip()

    // Cool graphite, lighter at the top so the black notch reads.
    let bodyGradient = CGGradient(colorsSpace: colorSpace,
                                  colors: [graphiteTop.cg(), RGB(hex: 0x1C1E26).cg(), graphiteBottom.cg()] as CFArray,
                                  locations: [0, 0.5, 1])!
    ctx.drawLinearGradient(bodyGradient, start: CGPoint(x: center, y: bodyInset),
                           end: CGPoint(x: center, y: size - bodyInset), options: [])

    // Light spilling from the droplet onto the body, like a glow through water.
    func glow(_ color: RGB, _ alpha: Double, at point: CGPoint, radius: Double) {
        let g = CGGradient(colorsSpace: colorSpace,
                           colors: [color.cg(alpha), color.cg(alpha * 0.35), color.cg(0)] as CFArray,
                           locations: [0, 0.5, 1])!
        ctx.drawRadialGradient(g, startCenter: point, startRadius: 0, endCenter: point, endRadius: CGFloat(radius), options: [])
    }
    glow(moonstone, 0.30, at: CGPoint(x: center + 40, y: dropCenterY + 60), radius: 430)
    glow(seaGlass, 0.20, at: CGPoint(x: center - 90, y: dropCenterY - 20), radius: 360)

    // Fine grain to stop banding.
    let grainImage = shadedImage { x, y in
        let n = noise(x, y, seed: 3)
        return n > 0.5 ? (RGB(1, 1, 1), (n - 0.5) * 0.085) : (RGB(0, 0, 0), (0.5 - n) * 0.11)
    }
    ctx.draw(grainImage, in: full)

    // Top-edge highlight: a hairline of light on the upper rim.
    ctx.saveGState()
    ctx.addPath(body)
    ctx.addPath(squirclePath(inset: 3))
    ctx.clip(using: .evenOdd)
    let rimGradient = CGGradient(colorsSpace: colorSpace,
                                 colors: [pearlAqua.cg(0.34), pearlAqua.cg(0.05), pearlAqua.cg(0)] as CFArray,
                                 locations: [0, 0.4, 1])!
    ctx.drawLinearGradient(rimGradient, start: CGPoint(x: center, y: bodyInset),
                           end: CGPoint(x: center, y: size - bodyInset), options: [])
    ctx.restoreGState()

    // Droplet, with a luminous halo and a soft contact shadow.
    let droplet = shadedImage(dropletPixel)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 46, color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.42))
    ctx.draw(droplet, in: full)
    ctx.restoreGState()
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 70, color: pearlAqua.cg(0.30))
    ctx.draw(droplet, in: full)
    ctx.restoreGState()

    // The notch: pure black, where the app meets the hardware.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 18, color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.55))
    ctx.addPath(notchPath())
    ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.restoreGState()
    return ctx.makeImage()!
}

func resized(_ image: CGImage, to side: Int) -> CGImage {
    guard side != image.width else { return image }
    let ctx = makeContext(side)
    ctx.interpolationQuality = .high
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
    return ctx.makeImage()!
}

func writePNG(_ image: CGImage, to url: URL) throws {
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw CocoaError(.fileWriteUnknown)
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else { throw CocoaError(.fileWriteUnknown) }
}

// MARK: - Main

let arguments = CommandLine.arguments
guard arguments.count >= 2 else {
    FileHandle.standardError.write(Data("usage: swift scripts/make_icon.swift <outdir> [--keep-iconset]\n".utf8))
    exit(2)
}
let outDir = URL(fileURLWithPath: arguments[1], isDirectory: true)
let keepIconset = arguments.dropFirst(2).contains("--keep-iconset")
let iconset = outDir.appendingPathComponent("AppIcon.iconset", isDirectory: true)
let icns = outDir.appendingPathComponent("AppIcon.icns")

do {
    let fm = FileManager.default
    try? fm.removeItem(at: iconset)
    try fm.createDirectory(at: iconset, withIntermediateDirectories: true)

    let master = renderMaster()
    for points in [16, 32, 128, 256, 512] {
        try writePNG(resized(master, to: points), to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
        try writePNG(resized(master, to: points * 2), to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
    }
    try writePNG(master, to: outDir.appendingPathComponent("AppIcon-1024.png"))

    let iconutil = Process()
    iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    iconutil.arguments = ["-c", "icns", "-o", icns.path, iconset.path]
    try iconutil.run()
    iconutil.waitUntilExit()
    guard iconutil.terminationStatus == 0 else {
        FileHandle.standardError.write(Data("iconutil failed (\(iconutil.terminationStatus))\n".utf8))
        exit(1)
    }
    if !keepIconset { try? fm.removeItem(at: iconset) }
    print("Wrote \(icns.path) and \(outDir.appendingPathComponent("AppIcon-1024.png").path)")
} catch {
    FileHandle.standardError.write(Data("make_icon: \(error)\n".utf8))
    exit(1)
}
