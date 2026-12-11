import AppKit
import Testing
@testable import Mochi

/// "Mochi 2026" in clear black on white, as PNG data.
func textPNG(_ text: String = "Mochi 2026", size: CGSize = CGSize(width: 640, height: 200)) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor.white.setFill()
    NSRect(origin: .zero, size: size).fill()
    (text as NSString).draw(at: NSPoint(x: 30, y: 60), withAttributes: [
        .font: NSFont.systemFont(ofSize: 90, weight: .bold), .foregroundColor: NSColor.black,
    ])
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

@Suite("Clipboard pins")
@MainActor
final class ClipboardPinTests {
    let scratch = ScratchDefaults()
    let pasteboard = makePrivatePasteboard()
    var store: ClipboardStore

    init() {
        store = ClipboardStore(pasteboard: pasteboard, defaults: scratch.defaults)
    }

    isolated deinit {
        pasteboard.releaseGlobally()
        scratch.tearDown()
    }

    private func copy(_ s: String) {
        pasteboard.clearContents()
        pasteboard.setString(s, forType: .string)
        store.poll()
    }

    private func item(_ s: String) -> ClipboardStore.Item { store.items.first { $0.text == s }! }

    @Test func pinnedItemsComeFirstInPinOrder() {
        for s in ["a", "b", "c", "d"] { copy(s) }   // d c b a
        store.togglePin(item("b"))
        store.togglePin(item("a"))
        #expect(store.items.map(\.text) == ["b", "a", "d", "c"])
        // A new copy lands below the pins.
        copy("e")
        #expect(store.items.map(\.text) == ["b", "a", "e", "d", "c"])
        // Re-copying a pinned item doesn't move it.
        copy("a")
        #expect(store.items.map(\.text) == ["b", "a", "e", "d", "c"])
        #expect(item("a").pinned)
        // Unpinning drops it back by date.
        store.togglePin(item("b"))
        #expect(store.items.first?.text == "a")
        #expect(!item("b").pinned)
    }

    @Test func pinsSurviveLimitEviction() {
        copy("keep me")
        store.togglePin(item("keep me"))
        for n in 0..<(ClipboardStore.maxItems + 10) { copy("clip \(n)") }
        #expect(store.items.count == ClipboardStore.maxItems)
        #expect(store.items.first?.text == "keep me")
    }

    @Test func pinsSurviveClear() {
        copy("one"); copy("two"); copy("three")
        store.togglePin(item("two"))
        store.clearUnpinned()
        #expect(store.items.map(\.text) == ["two"])
    }

    @Test func pinsPersistInOrder() {
        for s in ["a", "b", "c"] { copy(s) }
        store.togglePin(item("a"))
        store.togglePin(item("c"))
        let reloaded = ClipboardStore(pasteboard: pasteboard, defaults: scratch.defaults)
        #expect(reloaded.items.map(\.text) == ["a", "c", "b"])
        #expect(reloaded.items.map(\.pinned) == [true, true, false])
    }

    @Test func oldFormatHistoryStillLoads() {
        let json = """
        [{"id":"D0C0FFEE-0000-4000-8000-000000000001","kind":"text","text":"old pinned","pinned":true,"date":700000000},
         {"id":"D0C0FFEE-0000-4000-8000-000000000002","kind":"link","text":"https://example.com","pinned":false,"date":700000100,
          "source":{"bundleID":"com.apple.Safari","name":"Safari"}},
         {"id":"D0C0FFEE-0000-4000-8000-000000000003","kind":"file","text":"/tmp/a.txt","pinned":true,"date":700000200,"transcript":true}]
        """
        scratch.defaults.set(Data(json.utf8), forKey: "clipboard.history.v1")
        let loaded = ClipboardStore(pasteboard: pasteboard, defaults: scratch.defaults)
        #expect(loaded.items.map(\.text) == ["old pinned", "/tmp/a.txt", "https://example.com"])
        #expect(loaded.items[2].source?.name == "Safari")
        #expect(loaded.items.allSatisfy { $0.ocrText == nil })
        #expect(loaded.items[1].key == "f:/tmp/a.txt")
    }
}

@Suite("Clipboard search")
struct ClipboardSearchTests {
    private func item(_ text: String, kind: ClipboardStore.Kind = .text, app: String? = nil, ocr: String? = nil) -> ClipboardStore.Item {
        ClipboardStore.Item(id: UUID(), kind: kind, text: text, thumbnail: nil, imageData: nil, pinned: false,
                            date: .now, key: "t:" + text, source: app.map { SourceApp(bundleID: nil, name: $0) }, ocrText: ocr)
    }

    @Test(arguments: [
        ("Hello World", "hello", true),
        ("Hello World", "WORLD", true),
        ("Café crème", "cafe creme", true),
        ("Cafe", "café", true),
        ("alpha beta gamma", "gamma alpha", true),
        ("alpha beta", "alpha delta", false),
        ("alpha", "beta", false),
        ("anything", "   ", true),
    ])
    func textMatching(text: String, query: String, expected: Bool) {
        #expect(ClipboardStore.matches(item(text), query: query) == expected)
    }

    @Test func matchesAppLinkFileAndOCR() {
        #expect(ClipboardStore.matches(item("x", app: "Safari"), query: "safari"))
        #expect(ClipboardStore.matches(item("x", app: "Safari"), query: "x saf"))
        #expect(ClipboardStore.matches(item("https://example.com/docs", kind: .link), query: "example docs"))
        #expect(ClipboardStore.matches(item("/Users/me/Reports/Budget 2026.pdf", kind: .file), query: "budget pdf"))
        #expect(ClipboardStore.matches(item("", kind: .image, ocr: "Invoice Résumé 42"), query: "invoice resume"))
        #expect(!ClipboardStore.matches(item("", kind: .image, ocr: "Invoice"), query: "receipt"))
        #expect(!ClipboardStore.matches(item("x", app: "Safari"), query: "chrome"))
    }
}

@Suite("Text from images")
@MainActor
final class ImageTextTests {
    let scratch = ScratchDefaults()
    let pasteboard = makePrivatePasteboard()

    isolated deinit {
        pasteboard.releaseGlobally()
        scratch.tearDown()
    }

    @Test func skipRulesArePureLogic() {
        #expect(ImageTextRecognizer.plan(pixelWidth: 0, pixelHeight: 10) == nil)
        #expect(ImageTextRecognizer.plan(pixelWidth: 5_000, pixelHeight: 4_001) == nil)   // over 20 MP
        #expect(ImageTextRecognizer.plan(pixelWidth: 800, pixelHeight: 600)! == (800, 600))
        let big = ImageTextRecognizer.plan(pixelWidth: 4_000, pixelHeight: 3_000)!
        #expect(big == (2_000, 1_500))
        #expect(ImageTextRecognizer.recognize(imageData: Data("not an image".utf8)) == nil)
    }

    @Test func visionReadsGeneratedText() async {
        // Off the main actor, like the store does, so other tests' timers aren't starved.
        let text = await Task.detached { ImageTextRecognizer.recognize(imageData: textPNG()) }.value
        #expect(text?.lowercased().contains("mochi") == true, "got \(text ?? "nil")")
    }

    @Test func copiedImageGetsTextAndIsSearchable() async throws {
        let store = ClipboardStore(pasteboard: pasteboard, defaults: scratch.defaults)
        pasteboard.clearContents()
        pasteboard.setData(textPNG(), forType: .png)
        store.poll()
        #expect(store.items.first?.kind == .image)
        #expect(store.items.first?.ocrText == nil)   // the poll never waits for Vision
        #expect(await waitUntil(timeout: 20) { store.items.first?.ocrText != nil })
        let item = try #require(store.items.first)
        #expect(ClipboardStore.matches(item, query: "mochi"))
        // Saved with the item and reloaded.
        let reloaded = ClipboardStore(pasteboard: pasteboard, defaults: scratch.defaults)
        #expect(reloaded.items.first?.ocrText == item.ocrText)
        #expect(reloaded.items.first?.kind == .image)
    }

    @Test func imagesAreReadOneAtATime() async {
        let probe = GatedOCRProbe()
        let store = ClipboardStore(pasteboard: pasteboard, defaults: scratch.defaults, recognizeText: { _ in
            probe.run { "text" }
        })
        for n in 0..<3 {
            pasteboard.clearContents()
            pasteboard.setData(textPNG("Img \(n)", size: CGSize(width: 100 + n, height: 60)), forType: .png)
            store.poll()
        }
        // The first read is in flight, blocked on the gate. The other two
        // cannot have started: the queue runs one at a time and this read has
        // not returned yet — true however long the machine takes, so there is
        // nothing to sleep through.
        #expect(await waitUntil(timeout: 10) { probe.startedCount >= 1 })
        #expect(probe.startedCount == 1)
        probe.releaseOne()
        #expect(await waitUntil(timeout: 10) { probe.startedCount >= 2 })
        #expect(probe.startedCount == 2)
        probe.releaseOne()
        #expect(await waitUntil(timeout: 10) { probe.startedCount >= 3 })
        #expect(probe.startedCount == 3)
        probe.releaseOne()
        #expect(await waitUntil(timeout: 10) { store.items.allSatisfy { $0.ocrText != nil } })
        #expect(probe.maxConcurrent == 1)
    }

    @Test func copyTextWritesPasteboardWithoutNewItem() async throws {
        let store = ClipboardStore(pasteboard: pasteboard, defaults: scratch.defaults, recognizeText: { _ in "Recognized words" })
        pasteboard.clearContents()
        pasteboard.setData(textPNG(), forType: .png)
        store.poll()
        #expect(await waitUntil { store.items.first?.ocrText != nil })
        let item = try #require(store.items.first)
        store.copyRecognizedText(item)
        #expect(pasteboard.string(forType: .string) == "Recognized words")
        store.poll()
        #expect(store.items.count == 1)
        // An image without text copies nothing.
        var plain = item
        plain.ocrText = nil
        pasteboard.clearContents()
        store.copyRecognizedText(plain)
        #expect(pasteboard.string(forType: .string) == nil)
    }
}

/// Blocks each read until the test releases it, so "one at a time" is
/// observable without any sleeping: a read cannot return — and therefore the
/// next cannot start — until `releaseOne()` is called.
final class GatedOCRProbe: @unchecked Sendable {
    private let condition = NSCondition()
    private var started = 0
    private var released = 0
    private var current = 0
    private var peak = 0

    var startedCount: Int {
        condition.lock(); defer { condition.unlock() }
        return started
    }

    var maxConcurrent: Int {
        condition.lock(); defer { condition.unlock() }
        return peak
    }

    func run<T>(_ body: () -> T) -> T {
        condition.lock()
        started += 1
        current += 1
        peak = max(peak, current)
        let ticket = started
        while released < ticket { condition.wait() }
        current -= 1
        condition.unlock()
        return body()
    }

    func releaseOne() {
        condition.lock()
        released += 1
        condition.broadcast()
        condition.unlock()
    }
}
