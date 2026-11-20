import AppKit
import Foundation
import Testing
@testable import Mochi

/// A throwaway `UserDefaults` suite, removed again by `tearDown()`.
///
/// The suite is named by an absolute path in the temporary folder, so it
/// never lands in `~/Library/Preferences`. (Named suites did, and every test
/// run left hundreds of empty `notch.tests.*.plist` files there: about ten
/// thousand by the time macOS's preferences service stopped saving.)
final class ScratchDefaults: @unchecked Sendable {
    static let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("mochi-tests-defaults", isDirectory: true)

    let name: String
    let defaults: UserDefaults

    init() {
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        name = Self.folder.appendingPathComponent(UUID().uuidString).path
        defaults = UserDefaults(suiteName: name)!
    }

    func tearDown() {
        defaults.removePersistentDomain(forName: name)
        try? FileManager.default.removeItem(atPath: name + ".plist")
    }
}

/// A page nothing can make room on: eight Small widgets (already their
/// smallest size), none of them holding the Shelf's or the Clipboard's role.
func packedSmallWidgets() -> [WidgetItem] {
    (0..<8).map { n in
        WidgetItem(kind: n.isMultiple(of: 2) ? .battery : .clock, size: .small,
                   position: GridPosition(column: n % 4, row: n / 4))
    }
}

/// A private, uniquely named pasteboard (never the user's clipboard).
func makePrivatePasteboard() -> NSPasteboard {
    NSPasteboard(name: NSPasteboard.Name("notch.tests.\(UUID().uuidString)"))
}

/// A fresh temporary directory, removed by the caller with `removeTemporaryDirectory`.
func makeTemporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("notch-tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

func removeTemporaryDirectory(_ url: URL) {
    try? FileManager.default.removeItem(at: url)
}

/// The path with every symlink resolved, including `/var` → `/private/var`
/// (what FSEvents reports). `URL.resolvingSymlinksInPath` strips `/private`.
func realPath(_ url: URL) -> String {
    guard let resolved = realpath(url.path, nil) else { return url.path }
    defer { free(resolved) }
    return String(cString: resolved)
}

/// A clock tests can move by hand.
@MainActor
final class TestClock {
    var now: Date
    init(_ start: Date = Date(timeIntervalSinceReferenceDate: 800_000_000)) { now = start }
    func advance(_ seconds: TimeInterval) { now = now.addingTimeInterval(seconds) }
}

/// Polls `condition` on the main actor until it holds or `timeout` passes.
/// Each wait is short (20ms); the total is bounded by `timeout`. It returns
/// the moment the condition holds, so a generous default costs passing
/// tests nothing; 2s made timing tests fail at random on a busy Mac.
@MainActor
@discardableResult
func waitUntil(timeout: TimeInterval = 10, _ condition: @MainActor () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition() {
        if Date() > deadline { return false }
        try? await Task.sleep(for: .milliseconds(20))
    }
    return true
}

/// A solid or multi-colour bitmap image built pixel by pixel.
func makeImage(width: Int = 40, height: Int = 40, pixel: (Int, Int) -> (UInt8, UInt8, UInt8, UInt8)) -> NSImage {
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    for y in 0..<height {
        for x in 0..<width {
            let (r, g, b, a) = pixel(x, y)
            let i = (y * width + x) * 4
            bytes[i] = r; bytes[i + 1] = g; bytes[i + 2] = b; bytes[i + 3] = a
        }
    }
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let provider = CGDataProvider(data: Data(bytes) as CFData)!
    let cg = CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
        space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
    )!
    return NSImage(cgImage: cg, size: NSSize(width: width, height: height))
}

func solidImage(_ hex: UInt32) -> NSImage {
    let r = UInt8((hex >> 16) & 0xFF), g = UInt8((hex >> 8) & 0xFF), b = UInt8(hex & 0xFF)
    return makeImage { _, _ in (r, g, b, 255) }
}

/// WCAG relative luminance of a gamma-encoded sRGB colour.
func relativeLuminance(_ r: Double, _ g: Double, _ b: Double) -> Double {
    func lin(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
    return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
}

func contrastRatio(_ a: Double, _ b: Double) -> Double {
    (max(a, b) + 0.05) / (min(a, b) + 0.05)
}

func rgb(_ hex: UInt32) -> (Double, Double, Double) {
    (Double((hex >> 16) & 0xFF) / 255, Double((hex >> 8) & 0xFF) / 255, Double(hex & 0xFF) / 255)
}

/// Resolves a SwiftUI/AppKit colour to sRGB components under `appearance`.
func resolvedRGBA(_ color: NSColor, appearance: NSAppearance.Name = .darkAqua) -> (r: Double, g: Double, b: Double, a: Double) {
    var out = (0.0, 0.0, 0.0, 1.0)
    NSAppearance(named: appearance)!.performAsCurrentDrawingAppearance {
        let c = color.usingColorSpace(.sRGB)!
        out = (Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent), Double(c.alphaComponent))
    }
    return out
}

func oklabDistance(_ x: OKLab, _ y: OKLab) -> Double { x.distanceSquared(to: y).squareRoot() }

extension Accent {
    func isClose(to other: Accent, tolerance: Double = 1e-6) -> Bool {
        oklabDistance(fromLCH.lab, other.fromLCH.lab) < tolerance
            && oklabDistance(toLCH.lab, other.toLCH.lab) < tolerance
            && abs(glow - other.glow) < tolerance
    }
}

extension PageLayout {
    /// The version 2 default, saved as version 3: Home (Now Playing and
    /// Glance), then Shelf, Clipboard and Timer pages, each one Full widget.
    /// The separate Shelf and Clipboard stay supported, so suites written
    /// around four pages use this instead of `.standard`.
    static var separateFeatures: PageLayout {
        func id(_ n: Int) -> UUID { UUID(uuidString: String(format: "D0C0FFEE-0000-4000-8000-%012d", n))! }
        let home = Page(id: id(1), name: "Home", symbol: "sparkles", widgets: [
            WidgetItem(id: id(101), kind: .nowPlaying, size: .extraLarge, position: .origin),
            WidgetItem(id: id(102), kind: .glance, size: .tall, position: GridPosition(column: 3, row: 0)),
        ])
        let features: [WidgetKind] = [.shelf, .clipboard, .timer]
        return PageLayout(pages: [home] + features.enumerated().map { i, kind in
            Page.fullPage(id: id(2 + i), kind: kind)
        })
    }

    /// Saves this layout where `LayoutStore` reads it.
    @MainActor func save(to defaults: UserDefaults) {
        defaults.set(try! JSONEncoder().encode(self), forKey: LayoutStore.key)
    }
}
