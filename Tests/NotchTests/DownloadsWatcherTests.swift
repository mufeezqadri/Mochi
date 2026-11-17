import Foundation
import Testing
@testable import Notch

/// Drives `DownloadsWatcher.handle(_:)` with real files in a temp directory,
/// feeding the same path batches FSEvents would deliver.
@Suite("DownloadsWatcher")
@MainActor
final class DownloadsWatcherTests {
    let dir: URL
    let clock = TestClock(Date())
    let watcher: DownloadsWatcher
    var finished: [String] = []

    init() throws {
        dir = try makeTemporaryDirectory()
        let clock = self.clock
        watcher = DownloadsWatcher(folder: dir, now: { clock.now })
        watcher.onFinished = { [unowned self] in finished.append($0.lastPathComponent) }
    }

    isolated deinit {
        watcher.stop()
        removeTemporaryDirectory(dir)
    }

    private func path(_ name: String) -> String { dir.appendingPathComponent(name).path }

    private func create(_ name: String, _ contents: String = "data") throws {
        try contents.write(toFile: path(name), atomically: false, encoding: .utf8)
    }

    private func move(_ from: String, _ to: String) throws {
        try FileManager.default.moveItem(atPath: path(from), toPath: path(to))
    }

    @Test("Chrome: .crdownload renamed to its final name", arguments: ["crdownload", "part", "partial", "opdownload", "CRDOWNLOAD"])
    func renameFinishes(ext: String) throws {
        try create("report.pdf.\(ext)")
        watcher.handle([path("report.pdf.\(ext)")])
        #expect(finished.isEmpty)
        try move("report.pdf.\(ext)", "report.pdf")
        watcher.handle([path("report.pdf.\(ext)"), path("report.pdf")])
        #expect(finished == ["report.pdf"])
        // A repeated event for the same file is not reported twice.
        watcher.handle([path("report.pdf")])
        #expect(finished == ["report.pdf"])
    }

    @Test("Safari: the file moves out of its .download bundle")
    func safariBundle() throws {
        let bundle = path("movie.mov.download")
        try FileManager.default.createDirectory(atPath: bundle, withIntermediateDirectories: false)
        try "x".write(toFile: bundle + "/movie.mov", atomically: false, encoding: .utf8)
        watcher.handle([bundle, bundle + "/movie.mov"])
        #expect(finished.isEmpty)
        try FileManager.default.moveItem(atPath: bundle + "/movie.mov", toPath: path("movie.mov"))
        try FileManager.default.removeItem(atPath: bundle)
        watcher.handle([bundle + "/movie.mov", bundle, path("movie.mov")])
        #expect(finished == ["movie.mov"])
    }

    @Test("Firefox: the empty placeholder isn't reported, the finished file is")
    func firefoxPlaceholder() throws {
        try create("song.mp3", "")
        try create("song.mp3.part")
        watcher.handle([path("song.mp3"), path("song.mp3.part")])
        #expect(finished.isEmpty)
        try FileManager.default.removeItem(atPath: path("song.mp3"))
        try move("song.mp3.part", "song.mp3")
        watcher.handle([path("song.mp3.part"), path("song.mp3")])
        #expect(finished == ["song.mp3"])
    }

    @Test("Chrome 'Unconfirmed' partial renamed to a fresh, unrelated name")
    func unconfirmedRename() throws {
        try create("Unconfirmed 123456.crdownload")
        watcher.handle([path("Unconfirmed 123456.crdownload")])
        try move("Unconfirmed 123456.crdownload", "installer.dmg")
        watcher.handle([path("Unconfirmed 123456.crdownload"), path("installer.dmg")])
        #expect(finished == ["installer.dmg"])
    }

    @Test("The rename window closes after 4s")
    func renameWindow() throws {
        try create("Unconfirmed 1.crdownload")
        watcher.handle([path("Unconfirmed 1.crdownload")])
        try FileManager.default.removeItem(atPath: path("Unconfirmed 1.crdownload"))
        watcher.handle([path("Unconfirmed 1.crdownload")])
        clock.advance(5)
        try create("later.zip")
        watcher.handle([path("later.zip")])
        #expect(finished.isEmpty)
    }

    @Test("A download that starts and finishes within one event batch is reported")
    func singleBatch() throws {
        // FSEvents coalesces ~0.4s: a small download's create + rename arrive together,
        // and by then the partial no longer exists.
        try create("tiny.json")
        watcher.handle([path("tiny.json.crdownload"), path("tiny.json")])
        #expect(finished == ["tiny.json"])
    }

    @Test("Unrelated files, hidden files and subfolders are ignored")
    func ignored() throws {
        try create("random.txt")
        try create(".DS_Store")
        try FileManager.default.createDirectory(atPath: path("sub"), withIntermediateDirectories: false)
        try "x".write(toFile: path("sub") + "/inner.zip", atomically: false, encoding: .utf8)
        watcher.handle([path("random.txt"), path(".DS_Store"), path("sub") + "/inner.zip", path("missing.zip")])
        #expect(finished.isEmpty)
    }

    @Test("A cancelled download (partial deleted, no final) reports nothing")
    func cancelled() throws {
        try create("big.iso.crdownload")
        watcher.handle([path("big.iso.crdownload")])
        try FileManager.default.removeItem(atPath: path("big.iso.crdownload"))
        watcher.handle([path("big.iso.crdownload")])
        #expect(finished.isEmpty)
    }

    @Test("A later file with an old download's name isn't reported early")
    func staleNames() throws {
        // First download of data.zip finishes normally.
        try create("data.zip.crdownload")
        watcher.handle([path("data.zip.crdownload")])
        try move("data.zip.crdownload", "data.zip")
        watcher.handle([path("data.zip.crdownload"), path("data.zip")])
        #expect(finished == ["data.zip"])
        try FileManager.default.removeItem(atPath: path("data.zip"))

        // A minute later Firefox starts the same file again: placeholder + .part.
        clock.advance(60)
        try create("data.zip", "")
        try create("data.zip.part")
        watcher.handle([path("data.zip"), path("data.zip.part")])
        #expect(finished == ["data.zip"], "the placeholder was reported as finished")

        try FileManager.default.removeItem(atPath: path("data.zip"))
        try move("data.zip.part", "data.zip")
        watcher.handle([path("data.zip.part"), path("data.zip")])
        #expect(finished == ["data.zip", "data.zip"])
    }

    @Test("A symlinked Downloads folder still matches the real paths FSEvents reports")
    func symlinkedFolder() throws {
        let real = dir.appendingPathComponent("real", isDirectory: true)
        let link = dir.appendingPathComponent("link")
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: false)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        let linked = DownloadsWatcher(folder: link, now: { [clock] in clock.now })
        var reported: [String] = []
        linked.onFinished = { reported.append($0.lastPathComponent) }

        let partial = real.appendingPathComponent("photo.heic.crdownload").path
        let final = real.appendingPathComponent("photo.heic").path
        try "x".write(toFile: partial, atomically: false, encoding: .utf8)
        linked.handle([realPath(real) + "/photo.heic.crdownload"])
        try FileManager.default.moveItem(atPath: partial, toPath: final)
        linked.handle([realPath(real) + "/photo.heic.crdownload", realPath(real) + "/photo.heic"])
        #expect(reported == ["photo.heic"])
    }

    @Test("Live FSEvents: a .crdownload renamed in a temp folder is reported")
    func liveFSEvents() async throws {
        let live = DownloadsWatcher(folder: dir)
        var reported: [String] = []
        live.onFinished = { reported.append($0.lastPathComponent) }
        live.start()
        defer { live.stop() }
        try await Task.sleep(for: .milliseconds(100))
        try create("live.bin.crdownload")
        try await Task.sleep(for: .milliseconds(500))
        try move("live.bin.crdownload", "live.bin")
        #expect(await waitUntil(timeout: 4) { reported == ["live.bin"] })
    }

    @Test("start/stop are idempotent")
    func startStop() {
        watcher.start()
        watcher.start()
        watcher.stop()
        watcher.stop()
    }
}
