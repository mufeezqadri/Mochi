// Draws the DMG window background: a pale pearl wash, a soft arrow from the
// app to Applications, and a first-launch hint for builds that aren't
// notarized. Writes background.png (1x) and background@2x.png into <out-dir>.
//
//   swift scripts/make_dmg_background.swift <out-dir>
//
// Geometry must match the Finder layout in scripts/make_dmg.sh: a 640x420
// window, 112pt icons centred at (170, 200) and (470, 200).
import AppKit

let width: CGFloat = 640
let height: CGFloat = 420
let appCenter = CGPoint(x: 170, y: 200)
let appsCenter = CGPoint(x: 470, y: 200)

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha)
}

func rounded(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
    let base = NSFont.systemFont(ofSize: size, weight: weight)
    guard let descriptor = base.fontDescriptor.withDesign(.rounded) else { return base }
    return NSFont(descriptor: descriptor, size: size) ?? base
}

func drawCentered(_ text: String, font: NSFont, color: NSColor, y: CGFloat) {
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = .center
    let attributes: [NSAttributedString.Key: Any] = [
        .font: font, .foregroundColor: color, .paragraphStyle: paragraph,
    ]
    NSAttributedString(string: text, attributes: attributes)
        .draw(in: CGRect(x: 0, y: y, width: width, height: font.pointSize * 1.5))
}

func render(scale: CGFloat) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(width * scale), pixelsHigh: Int(height * scale),
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = CGSize(width: width, height: height)

    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    let cg = context.cgContext
    // Top-left origin, like Finder's icon positions.
    cg.translateBy(x: 0, y: height)
    cg.scaleBy(x: 1, y: -1)
    let flipped = NSGraphicsContext(cgContext: cg, flipped: true)
    NSGraphicsContext.current = flipped

    // Pearl wash: cool aqua at the top melting into warm pearl.
    let wash = NSGradient(colors: [color(0xEEF4F3), color(0xF6F2F1), color(0xF3EEF4)],
                          atLocations: [0, 0.55, 1], colorSpace: .sRGB)!
    wash.draw(in: CGRect(x: 0, y: 0, width: width, height: height), angle: 90)

    // Soft pools of light under each icon, like light through water.
    for (center, tint) in [(appCenter, color(0xA8D8C8, 0.38)), (appsCenter, color(0xC78FD0, 0.22))] {
        let pool = NSGradient(colors: [tint, tint.withAlphaComponent(0)])!
        pool.draw(fromCenter: center, radius: 0, toCenter: center, radius: 118, options: [])
    }

    // Arrow: a gentle arc from the app towards Applications.
    let start = CGPoint(x: appCenter.x + 82, y: appCenter.y)
    let end = CGPoint(x: appsCenter.x - 86, y: appsCenter.y)
    let arc = NSBezierPath()
    arc.move(to: start)
    arc.curve(to: end,
              controlPoint1: CGPoint(x: start.x + 40, y: start.y - 26),
              controlPoint2: CGPoint(x: end.x - 40, y: end.y - 26))
    arc.lineWidth = 3
    arc.lineCapStyle = .round
    arc.setLineDash([0.1, 9], count: 2, phase: 0)
    color(0x6E6A7C, 0.55).setStroke()
    arc.stroke()

    let head = NSBezierPath()
    head.move(to: CGPoint(x: end.x - 11, y: end.y - 10))
    head.line(to: end)
    head.line(to: CGPoint(x: end.x - 13, y: end.y + 5))
    head.lineWidth = 3
    head.lineCapStyle = .round
    head.lineJoinStyle = .round
    head.stroke()

    drawCentered("Drag Mochi into Applications", font: rounded(19, .semibold),
                 color: color(0x2B2935), y: 46)

    drawCentered("Opening it for the first time? If macOS says it can’t check Mochi,",
                 font: rounded(11.5, .regular), color: color(0x6B6878), y: 352)
    drawCentered("open System Settings › Privacy & Security and click Open Anyway.",
                 font: rounded(11.5, .regular), color: color(0x6B6878), y: 370)

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let args = CommandLine.arguments
guard args.count == 2 else {
    FileHandle.standardError.write(Data("usage: make_dmg_background.swift <out-dir>\n".utf8))
    exit(2)
}
let out = URL(fileURLWithPath: args[1], isDirectory: true)
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
try render(scale: 1).write(to: out.appendingPathComponent("background.png"))
try render(scale: 2).write(to: out.appendingPathComponent("background@2x.png"))
