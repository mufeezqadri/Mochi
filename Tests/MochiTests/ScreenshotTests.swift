import AppKit
import Foundation
import SwiftUI
import Testing
@testable import Mochi

@Suite("ScreenshotWatcher folder and names")
@MainActor
struct ScreenshotNamingTests {
    @Test func customLocationExpandsTilde() {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        scratch.defaults.set("~/Pictures/Shots", forKey: "location")
        let folder = ScreenshotWatcher.systemFolder(defaults: scratch.defaults)
        #expect(folder.path == NSHomeDirectory() + "/Pictures/Shots")
    }

    @Test func absoluteLocationIsKept() {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        scratch.defaults.set("/Volumes/Work/Shots", forKey: "location")
        #expect(ScreenshotWatcher.systemFolder(defaults: scratch.defaults).path == "/Volumes/Work/Shots")
    }

    @Test func missingKeyMeansDesktop() {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first!.path
        #expect(ScreenshotWatcher.systemFolder(defaults: scratch.defaults).path == desktop)
        scratch.defaults.set("  ", forKey: "location")
        #expect(ScreenshotWatcher.systemFolder(defaults: scratch.defaults).path == desktop)
    }

    @Test(arguments: [
        ("Screenshot 2026-11-20 at 10.32.11.png", true),
        ("Screenshot 2026-11-20 at 10.32.11 AM.png", true),
        ("Screen Shot 2019-04-02 at 9.15.00 PM.png", true),
        ("Screen Recording 2026-11-20 at 10.32.11.mov", true),
        ("Bildschirmfoto 2026-11-20 um 10.32.11.png", true),
        ("Capture d’écran 2026-11-20 à 10.32.11.png", true),
        ("スクリーンショット 2026-11-20 10.32.11.png", true),
        ("Captura 2026-11-20 a las 10.32.11.heic", true),
        (".Screenshot 2026-11-20 at 10.32.11.png", false),
        (".Screenshot 2026-11-20 at 10.32.11.png.sb-abc123", false),
        ("Screenshot 2026-11-20 at 10.32.11.png.download", false),
        ("vacation.png", false),
        ("IMG_1234.jpg", false),
        ("Screenshot notes.txt", false),
        ("Screenshots.zip", false),
    ])
    func nameRecognition(name: String, expected: Bool) {
        #expect(ScreenshotWatcher.isScreenshot(name: name) == expected)
    }

    @Test func metadataFlagVouchesForImagesButNotDotFilesOrOtherTypes() {
        #expect(ScreenshotWatcher.isScreenshot(name: "vacation.png", metadataFlag: true))
        #expect(ScreenshotWatcher.isScreenshot(name: "clip.mov", metadataFlag: true))
        #expect(!ScreenshotWatcher.isScreenshot(name: ".vacation.png", metadataFlag: true))
        #expect(!ScreenshotWatcher.isScreenshot(name: "notes.txt", metadataFlag: true))
    }

    @Test func recordingsAreMovies() {
        #expect(ScreenshotWatcher.isRecording(URL(fileURLWithPath: "/x/Screen Recording 1.mov")))
        #expect(!ScreenshotWatcher.isRecording(URL(fileURLWithPath: "/x/Screenshot 1.png")))
    }
}

@Suite("ScreenshotWatcher")
@MainActor
final class ScreenshotWatcherTests {
    let dir: URL
    let clock = TestClock(Date())
    let watcher: ScreenshotWatcher
    var found: [String] = []

    init() throws {
        dir = try makeTemporaryDirectory()
        let clock = self.clock
        watcher = ScreenshotWatcher(folder: dir, stableFor: 1, now: { clock.now })
        watcher.onScreenshot = { [unowned self] in found.append($0.lastPathComponent) }
    }

    isolated deinit { removeTemporaryDirectory(dir) }

    private func path(_ name: String) -> String { dir.appendingPathComponent(name).path }
    private func write(_ name: String, _ text: String = "data") throws {
        try text.write(toFile: path(name), atomically: false, encoding: .utf8)
    }

    @Test func firesOnceAfterTheSizeSettles() throws {
        try write("Screenshot 2026-11-20 at 10.32.11.png")
        watcher.handle([path("Screenshot 2026-11-20 at 10.32.11.png")])
        #expect(found.isEmpty)
        clock.advance(1.2)
        watcher.checkPending()
        #expect(found == ["Screenshot 2026-11-20 at 10.32.11.png"])
        // More events and time: still once.
        watcher.handle([path("Screenshot 2026-11-20 at 10.32.11.png")])
        clock.advance(3)
        watcher.checkPending()
        #expect(found.count == 1)
    }

    @Test func tempDotFileIsIgnoredAndTheRenameCounts() throws {
        try write(".Screenshot 2026-11-20 at 10.32.11.png")
        watcher.handle([path(".Screenshot 2026-11-20 at 10.32.11.png")])
        clock.advance(2)
        watcher.checkPending()
        #expect(found.isEmpty)
        try FileManager.default.moveItem(atPath: path(".Screenshot 2026-11-20 at 10.32.11.png"),
                                         toPath: path("Screenshot 2026-11-20 at 10.32.11.png"))
        watcher.handle([path(".Screenshot 2026-11-20 at 10.32.11.png"), path("Screenshot 2026-11-20 at 10.32.11.png")])
        clock.advance(1.2)
        watcher.checkPending()
        #expect(found == ["Screenshot 2026-11-20 at 10.32.11.png"])
    }

    @Test func waitsWhileTheFileIsStillGrowing() throws {
        let name = "Screenshot 2026-11-20 at 10.32.11.png"
        try write(name, "a")
        watcher.handle([path(name)])
        clock.advance(0.8)
        try write(name, "a bigger file now")
        watcher.checkPending()
        clock.advance(0.8)
        watcher.checkPending()
        #expect(found.isEmpty)
        clock.advance(0.5)
        watcher.checkPending()
        #expect(found == [name])
    }

    @Test func ordinaryImagesAreIgnoredButFlaggedOnesCount() throws {
        try write("vacation.png")
        watcher.handle([path("vacation.png")])
        clock.advance(2)
        watcher.checkPending()
        #expect(found.isEmpty)
        watcher.handle([path("vacation.png")], flagged: true)
        clock.advance(2)
        watcher.checkPending()
        #expect(found == ["vacation.png"])
    }

    @Test func oldFilesAndOtherFoldersAreIgnored() throws {
        try write("Screenshot 2020-01-01 at 1.00.00.png")
        let url = dir.appendingPathComponent("Screenshot 2020-01-01 at 1.00.00.png")
        try FileManager.default.setAttributes([.creationDate: Date(timeIntervalSinceNow: -3600),
                                               .modificationDate: Date(timeIntervalSinceNow: -3600)], ofItemAtPath: url.path)
        watcher.handle([url.path, "/elsewhere/Screenshot 2026-11-20 at 10.32.11.png"])
        clock.advance(2)
        watcher.checkPending()
        #expect(found.isEmpty)
    }

    @Test func recordingsAreReportedAsMovies() throws {
        try write("Screen Recording 2026-11-20 at 10.32.11.mov")
        watcher.handle([path("Screen Recording 2026-11-20 at 10.32.11.mov")])
        clock.advance(1.2)
        var urls: [URL] = []
        watcher.onScreenshot = { urls.append($0) }
        watcher.checkPending()
        #expect(urls.count == 1)
        #expect(urls.first.map(ScreenshotWatcher.isRecording) == true)
    }
}

@Suite("Screenshot peek model")
@MainActor
struct ScreenshotModelTests {
    let scratch = ScratchDefaults()
    let model: NotchViewModel
    let file = URL(fileURLWithPath: "/tmp/mochi-test-shot/Screenshot 2026-11-20 at 10.32.11.png")

    init() {
        model = NotchViewModel(defaults: scratch.defaults, pasteboard: makePrivatePasteboard(), calendarAccess: .denied)
    }

    @Test func defaultsAndPersistence() {
        defer { scratch.tearDown() }
        #expect(model.screenshotPeeks)
        #expect(model.screenshotsToShelf)
        model.screenshotPeeks = false
        model.screenshotsToShelf = false
        #expect(scratch.defaults.bool(forKey: "notch.peek.screenshots") == false)
        #expect(scratch.defaults.bool(forKey: "notch.screenshots.shelf") == false)
    }

    @Test func screenshotPeeksAndLandsOnTheShelf() {
        defer { scratch.tearDown() }
        model.screenshotTaken(file)
        #expect(model.transientActivity == .screenshot(file))
        #expect(model.shelf.items.map(\.url) == [file])
        let activity = NotchViewModel.Activity.screenshot(file)
        #expect(activity.priority == 45)
        #expect(activity.duration == 4)
        #expect(model.wingWidth(for: activity) == max(model.wingWidth, NotchViewModel.wideTextWingWidth))
    }

    @Test func shelfSettingOffKeepsTheShelfEmpty() {
        defer { scratch.tearDown() }
        model.screenshotsToShelf = false
        model.screenshotTaken(file)
        #expect(model.shelf.items.isEmpty)
        #expect(model.transientActivity == .screenshot(file))
    }

    @Test func peekSettingOffStillShelves() {
        defer { scratch.tearDown() }
        model.screenshotPeeks = false
        model.screenshotTaken(file)
        #expect(model.transientActivity == nil)
        #expect(model.shelf.items.map(\.url) == [file])
    }

    @Test func rankedBetweenDownloadAndTrackChange() {
        defer { scratch.tearDown() }
        model.pulse(.download(file))
        model.pulse(.screenshot(file))
        #expect(model.transientActivity == .download(file))
        model.pulse(.trackChange("a"))
        #expect(model.transientActivity == .download(file))
        let screenshot = NotchViewModel.Activity.screenshot(file)
        #expect(screenshot.priority < NotchViewModel.Activity.download(file).priority)
        #expect(screenshot.priority > NotchViewModel.Activity.trackChange("a").priority)
    }

    @Test func clickDuringTheScreenshotPeekOpensTheShelf() {
        defer { scratch.tearDown() }
        var expanded = 0
        model.onRequestExpand = { expanded += 1 }
        model.screenshotTaken(file)
        #expect(model.handleCollapsedClick())
        #expect(expanded == 1)
        #expect(model.transientActivity == nil)
        #expect(model.currentPage.contains(.shelf) || model.currentPage.contains(.shelfAndClipboard))
        #expect(model.shelfClipboardPane == .files)
        // Nothing to act on now.
        #expect(!model.handleCollapsedClick())
        #expect(expanded == 1)
    }

    @Test func meetingClickStillJoins() throws {
        defer { scratch.tearDown() }
        let opener = FakeMeetingOpener()
        model.meetingOpener = opener
        model.pulse(.meeting(title: "Standup", minutes: 5,
                             link: try #require(MeetingLink.find(in: ["https://meet.google.com/abc-defg-hij"])), id: "e1"))
        var expanded = 0
        model.onRequestExpand = { expanded += 1 }
        #expect(model.handleCollapsedClick())
        #expect(opener.opened.map(\.absoluteString) == ["https://meet.google.com/abc-defg-hij"])
        #expect(expanded == 0)
        #expect(model.transientActivity == nil)
    }

    @Test func otherPeeksIgnoreClicks() {
        defer { scratch.tearDown() }
        model.pulse(.volume(level: 0.5, muted: false))
        #expect(!model.handleCollapsedClick())
        #expect(model.transientActivity != nil)
    }
}

@MainActor
@Suite struct ScreenshotPeekRenderTests {
    @Test(arguments: [CGFloat(32), 16])
    func screenshotPeekIsVisibleInTheCollapsedIsland(height: CGFloat) throws {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        let dir = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(dir) }
        let image = makeImage(width: 120, height: 80) { x, _ in x < 60 ? (255, 90, 40, 255) : (40, 160, 255, 255) }
        let file = dir.appendingPathComponent("Screenshot 2026-11-20 at 10.32.11.png")
        let tiff = try #require(image.tiffRepresentation)
        let rep = try #require(NSBitmapImageRep(data: tiff))
        let png = try #require(rep.representation(using: .png, properties: [:]))
        try png.write(to: file)

        let model = NotchViewModel(defaults: scratch.defaults, pasteboard: makePrivatePasteboard(), calendarAccess: .denied)
        model.notchSize = CGSize(width: 185, height: height)
        model.pulse(.screenshot(file))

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
    func screenshotPeekFitsTheIsland(height: CGFloat) {
        let url = URL(fileURLWithPath: "/tmp/none/Screenshot.png")
        let accent = Theme.daylight(at: .now)
        let glyph = NSHostingView(rootView: ScreenshotPeekGlyph(url: url, accent: accent).environment(\.wingHeight, height)).fittingSize
        #expect(glyph.height <= height - 2)
        let name = NSHostingView(rootView: ScreenshotPeekName(url: url, accent: accent).environment(\.wingHeight, height)).fittingSize
        #expect(name.height <= height)
        #expect(name.width <= 80)
    }
}
