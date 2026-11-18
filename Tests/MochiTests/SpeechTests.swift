import AppKit
import Foundation
import SQLite3
import Testing
@testable import Mochi

// MARK: - Fixtures

let safari = SourceApp(bundleID: "com.apple.Safari", name: "Safari")
let notes = SourceApp(bundleID: "com.apple.Notes", name: "Notes")

func running(_ app: SpeechApp, bundleID: String? = nil, name: String? = nil) -> RunningSpeechApp {
    RunningSpeechApp(app: app, source: SourceApp(bundleID: bundleID ?? app.bundleIDs.first, name: name ?? app.name), pid: 42)
}

func speechApp(_ id: String) -> SpeechApp { SpeechApps.known.first { $0.id == id }! }

/// Mutable stand-ins for NSWorkspace, injected into the store.
@MainActor
final class FakeWorkspace {
    var running: [RunningSpeechApp] = []
    var frontmost: SourceApp? = safari
}

// MARK: - Registry

@Suite("SpeechApps")
struct SpeechAppsTests {
    @Test("Matches known apps by bundle id, fragment or name", arguments: [
        ("com.pais.handy", nil, "handy"),
        ("com.prakashjoshipax.VoiceInk", nil, "voiceink"),
        ("com.electron.wispr-flow", nil, "wispr"),
        ("com.superduper.superwhisper", nil, "superwhisper"),
        ("com.goodsnooze.MacWhisper", nil, "macwhisper"),
        (nil, "Wispr Flow", "wispr"),
        (nil, "Aqua Voice", "aqua"),
        (nil, "Willow Voice", "willow"),
        (nil, "Spokenly", "spokenly"),
        (nil, "Voibe", "voibe"),
        (nil, "handy", "handy"),
        ("com.example.whisperthing", nil, "whisper"),
    ] as [(String?, String?, String)])
    func matches(bundleID: String?, name: String?, id: String) {
        #expect(SpeechApps.match(bundleID: bundleID, name: name)?.id == id)
    }

    @Test("Ordinary apps are not dictation apps", arguments: [
        ("com.apple.Safari", "Safari"), ("com.apple.Notes", "Notes"), ("com.example.handyman", "Handyman Pro"),
        ("com.apple.finder", "Finder"),
    ])
    func nonMatches(bundleID: String, name: String) {
        #expect(SpeechApps.match(bundleID: bundleID, name: name) == nil)
        #expect(!SpeechApps.isSpeechApp(SourceApp(bundleID: bundleID, name: name)))
    }

    @Test("VoiceInk's private paste type identifies it")
    func markerTypes() {
        #expect(SpeechApps.match(pasteboardTypes: ["public.utf8-plain-text", "com.VoiceInk.PasteSession"])?.id == "voiceink")
        #expect(SpeechApps.match(pasteboardTypes: ["public.utf8-plain-text"]) == nil)
    }

    @Test("Running apps are classified once per app, preferring the main bundle over helpers")
    func classify() {
        let result = SpeechAppMonitor.classify([
            (bundleID: "com.apple.Safari", name: "Safari", pid: 1),
            (bundleID: "com.electron.wispr-flow.helper", name: "Wispr Flow Helper", pid: 2),
            (bundleID: "com.electron.wispr-flow", name: "Wispr Flow", pid: 3),
            (bundleID: "com.pais.handy", name: "Handy", pid: 4),
        ])
        #expect(result.map(\.app.id) == ["wispr", "handy"])
        #expect(result[0].pid == 3)
        #expect(result[0].source.bundleID == "com.electron.wispr-flow")
    }

    @Test("A generic Whisper app keeps its own name")
    func genericName() {
        let result = SpeechAppMonitor.classify([(bundleID: "com.x.whisperpro", name: "Whisper Pro", pid: 9)])
        #expect(result.first?.source.name == "Whisper Pro")
    }
}

// MARK: - Attribution (pure)

@Suite("ClipboardStore attribution")
struct AttributionTests {
    typealias Store = ClipboardStore
    let plain: Set<String> = ["public.utf8-plain-text"]
    let transient: Set<String> = ["public.utf8-plain-text", "org.nspasteboard.TransientType"]

    @Test("org.nspasteboard.source names the writer")
    func declaredSource() {
        let a = Store.attribute(types: plain, declaredSource: "com.prakashjoshipax.VoiceInk", running: [],
                                frontmost: safari, changeJump: 1)
        #expect(a.isTranscript)
        #expect(a.source?.name == "VoiceInk")
        #expect(a.pastedInto == safari)

        let b = Store.attribute(types: plain, declaredSource: "com.example.editor", running: [], frontmost: safari,
                                changeJump: 1, nameForBundleID: { _ in "Editor" })
        #expect(!b.isTranscript)
        #expect(b.source == SourceApp(bundleID: "com.example.editor", name: "Editor"))
    }

    @Test("A dictation app's private type marks a transcript even when not seen running")
    func customType() {
        let a = Store.attribute(types: plain.union(["com.VoiceInk.PasteSession"]), declaredSource: nil, running: [],
                                frontmost: notes, changeJump: 1)
        #expect(a.isTranscript)
        #expect(a.source?.bundleID == "com.prakashjoshipax.VoiceInk")
    }

    @Test("Running dictation app + transient marker → transcript")
    func transientWhileRunning() {
        let a = Store.attribute(types: transient, declaredSource: nil, running: [running(SpeechApps.handy)],
                                frontmost: safari, changeJump: 1)
        #expect(a == .init(source: running(SpeechApps.handy).source, isTranscript: true, pastedInto: safari))
    }

    @Test("Running dictation app + a double change-count jump of plain text → transcript")
    func jump() {
        let handy = [running(SpeechApps.handy)]
        #expect(Store.attribute(types: plain, declaredSource: nil, running: handy, frontmost: safari, changeJump: 2).isTranscript)
        // A single step is an ordinary copy from the frontmost app.
        let one = Store.attribute(types: plain, declaredSource: nil, running: handy, frontmost: safari, changeJump: 1)
        #expect(one == .init(source: safari, isTranscript: false))
        // Rich copies (editors doing clear + declare) don't count.
        let rich = plain.union(["public.rtf", "public.html"])
        #expect(!Store.attribute(types: rich, declaredSource: nil, running: handy, frontmost: safari, changeJump: 2).isTranscript)
    }

    @Test("When the dictation app itself is in front, copies are its own (still transcripts)")
    func dictationAppFrontmost() {
        let handySource = running(SpeechApps.handy).source
        let a = Store.attribute(types: transient, declaredSource: nil, running: [running(SpeechApps.handy)],
                                frontmost: handySource, changeJump: 3)
        #expect(a.source == handySource)
        #expect(a.isTranscript)
        #expect(a.pastedInto == nil)
    }

    @Test("No dictation app running → frontmost app, never a transcript")
    func noDictation() {
        let a = Store.attribute(types: transient, declaredSource: nil, running: [], frontmost: notes, changeJump: 5)
        #expect(a == .init(source: notes, isTranscript: false))
        #expect(Store.attribute(types: plain, declaredSource: nil, running: [], frontmost: nil, changeJump: 1)
            == .init(source: nil, isTranscript: false))
    }

    @Test("Plain-text-only check")
    func plainOnly() {
        #expect(Store.isPlainTextOnly(["public.utf8-plain-text"]))
        #expect(Store.isPlainTextOnly(["public.utf8-plain-text", "NSStringPboardType", "org.nspasteboard.source"]))
        #expect(!Store.isPlainTextOnly(["public.utf8-plain-text", "public.rtf"]))
        #expect(!Store.isPlainTextOnly(["public.png"]))
    }

    @Test("Adaptive poll interval")
    func interval() {
        #expect(Store.pollInterval(speechAppRunning: true) == 0.04)
        #expect(Store.pollInterval(speechAppRunning: false) == 0.5)
    }
}

// MARK: - Store with dictation

@Suite("ClipboardStore transcripts", .serialized)
@MainActor
final class TranscriptStoreTests {
    let scratch = ScratchDefaults()
    let pasteboard = makePrivatePasteboard()
    let workspace = FakeWorkspace()
    let clock = TestClock(Date())
    var store: ClipboardStore!

    init() {
        store = makeStore()
    }

    isolated deinit {
        store.stop()
        pasteboard.releaseGlobally()
        scratch.tearDown()
    }

    func makeStore() -> ClipboardStore {
        let ws = workspace, clock = clock
        return ClipboardStore(pasteboard: pasteboard, defaults: scratch.defaults,
                              runningSpeechApps: { ws.running }, frontmostApp: { ws.frontmost },
                              now: { clock.now })
    }

    private func write(_ string: String, extraTypes: [String] = [], source: String? = nil) {
        var types = [NSPasteboard.PasteboardType.string] + extraTypes.map { NSPasteboard.PasteboardType($0) }
        if source != nil { types.append(NSPasteboard.PasteboardType(ClipboardStore.sourceMarker)) }
        pasteboard.declareTypes(types, owner: nil)
        pasteboard.setString(string, forType: .string)
        for type in extraTypes { pasteboard.setData(Data(), forType: NSPasteboard.PasteboardType(type)) }
        if let source { pasteboard.setString(source, forType: NSPasteboard.PasteboardType(ClipboardStore.sourceMarker)) }
    }

    @Test("Every clip records the frontmost app as its source")
    func sourceRecorded() {
        workspace.frontmost = notes
        write("note text")
        store.poll()
        #expect(store.items.first?.source == notes)
        #expect(store.items.first?.isTranscript == false)
        #expect(store.sources == [notes])
    }

    @Test("Transient copies are accepted only from dictation apps", arguments: [
        "org.nspasteboard.TransientType", "org.nspasteboard.AutoGeneratedType", "org.nspasteboard.ConcealedType",
    ])
    func transientOnlyForSTT(marker: String) {
        write("secret", extraTypes: [marker])
        store.poll()
        #expect(store.items.isEmpty)

        workspace.running = [running(SpeechApps.handy)]
        write("hello from my voice", extraTypes: [marker])
        store.poll()
        let item = store.items.first
        #expect(item?.text == "hello from my voice")
        #expect(item?.isTranscript == true)
        #expect(item?.source?.name == "Handy")
        #expect(item?.pastedInto == safari)
    }

    @Test("Password-manager copies are skipped even while dictating")
    func secretsSkipped() {
        workspace.running = [running(SpeechApps.handy)]
        write("hunter2", extraTypes: ["com.agilebits.onepassword", "org.nspasteboard.TransientType"])
        store.poll()
        #expect(store.items.isEmpty)
    }

    @Test("Declared source from a dictation app is a transcript even when nothing is running")
    func declaredVoiceInk() {
        write("dictated", extraTypes: ["com.VoiceInk.PasteSession"], source: "com.prakashjoshipax.VoiceInk")
        store.poll()
        #expect(store.items.first?.isTranscript == true)
        #expect(store.items.first?.source?.bundleID == "com.prakashjoshipax.VoiceInk")
    }

    @Test("A change-count jump of two while dictating is a transcript")
    func jumpCapture() {
        workspace.running = [running(SpeechApps.handy)]
        pasteboard.clearContents()
        write("spoken words") // clear + declare: +2 since the last poll
        store.poll()
        #expect(store.items.first?.isTranscript == true)
    }

    @Test("The clipboard restore after a dictated paste doesn't reorder history")
    func restoreIgnored() {
        workspace.frontmost = notes
        write("old clip")
        store.poll()
        workspace.running = [running(SpeechApps.handy)]
        workspace.frontmost = safari
        write("fresh transcript", extraTypes: ["org.nspasteboard.TransientType"])
        store.poll()
        clock.advance(2)
        write("old clip", extraTypes: ["org.nspasteboard.TransientType"])
        store.poll()
        #expect(store.items.map(\.text) == ["fresh transcript", "old clip"])
        #expect(store.items.first { $0.text == "old clip" }?.isTranscript == false)
        // Later, copying the old clip on purpose moves it up as usual.
        clock.advance(20)
        write("old clip")
        store.poll()
        #expect(store.items.map(\.text) == ["old clip", "fresh transcript"])
    }

    @Test("Restoring the pre-launch clipboard after the first transcript is not a new copy")
    func restoreOfPreLaunchClipboardIgnored() {
        store.stop()
        write("copied before launch")
        store = makeStore()
        workspace.frontmost = safari
        write("first transcript", source: "com.prakashjoshipax.VoiceInk")
        store.poll()
        clock.advance(0.3)
        write("copied before launch")
        store.poll()
        #expect(store.items.map(\.text) == ["first transcript"])
    }

    @Test("onTranscript fires for new transcripts only")
    func callback() {
        var seen: [String] = []
        store.onTranscript = { seen.append($0.text) }
        write("plain copy")
        store.poll()
        workspace.running = [running(SpeechApps.handy)]
        write("said aloud", extraTypes: ["org.nspasteboard.TransientType"])
        store.poll()
        #expect(seen == ["said aloud"])
    }

    @Test("Poll rate follows running dictation apps")
    func adaptive() {
        store.start()
        #expect(store.currentInterval == ClipboardStore.idleInterval)
        workspace.running = [running(SpeechApps.handy)]
        store.speechAppsChanged()
        #expect(store.currentInterval == ClipboardStore.fastInterval)
        #expect(store.isRunning)
        workspace.running = []
        store.speechAppsChanged()
        #expect(store.currentInterval == ClipboardStore.idleInterval)
        store.stop()
        #expect(!store.isRunning)
    }

    @Test("Dedupe across sources: a history transcript never duplicates a pasteboard capture")
    func dedupeAcrossSources() {
        workspace.running = [running(SpeechApps.handy)]
        write("same words", extraTypes: ["org.nspasteboard.TransientType"])
        store.poll()
        let handy = SourceApp(bundleID: "com.pais.handy", name: "Handy")
        #expect(!store.ingestTranscript("  same words \n", from: handy, at: clock.now))
        #expect(store.items.count == 1)

        // A plain clip with the same text is upgraded to a transcript in place.
        workspace.running = []
        write("typed then dictated")
        store.poll()
        let id = store.items[0].id
        #expect(!store.ingestTranscript("typed then dictated", from: handy, at: clock.now))
        #expect(store.items[0].id == id)
        #expect(store.items[0].isTranscript)
        #expect(store.items[0].source == handy)
    }

    @Test("History transcripts slot in by date; old ones don't announce")
    func ingestOrder() {
        var announced = 0
        store.onTranscript = { _ in announced += 1 }
        write("now")
        store.poll()
        let handy = SourceApp(bundleID: "com.pais.handy", name: "Handy")
        #expect(store.ingestTranscript("an hour ago", from: handy, at: clock.now.addingTimeInterval(-3600)))
        #expect(store.items.map(\.text) == ["now", "an hour ago"])
        #expect(announced == 0)
        clock.advance(5)
        #expect(store.ingestTranscript("brand new", from: handy, at: clock.now))
        #expect(store.items.first?.text == "brand new")
        #expect(announced == 1)
    }

    @Test("A refined transcript replaces its earlier text")
    func replacing() {
        let sw = SourceApp(bundleID: "com.superduper.superwhisper", name: "Superwhisper")
        store.ingestTranscript("um so hello", from: sw, at: clock.now)
        store.ingestTranscript("So, hello.", from: sw, at: clock.now, replacing: "um so hello")
        #expect(store.items.map(\.text) == ["So, hello."])
    }

    @Test("Latest transcript is the newest within the window")
    func latest() {
        let handy = SourceApp(bundleID: "com.pais.handy", name: "Handy")
        store.ingestTranscript("yesterday-ish", from: handy, at: clock.now.addingTimeInterval(-30 * 3600))
        #expect(store.latestTranscript() == nil)
        store.ingestTranscript("recent", from: handy, at: clock.now.addingTimeInterval(-60))
        write("not a transcript")
        store.poll()
        #expect(store.latestTranscript()?.text == "recent")
    }

    @Test("Source, transcript flag and paste target persist")
    func persistence() {
        workspace.running = [running(SpeechApps.handy)]
        write("persist me", extraTypes: ["org.nspasteboard.TransientType"])
        store.poll()
        let reloaded = makeStore()
        let item = reloaded.items.first
        #expect(item?.isTranscript == true)
        #expect(item?.source?.bundleID == "com.pais.handy")
        #expect(item?.pastedInto == safari)
    }
}

// MARK: - Handy history

/// Builds a Handy-shaped history.db in a temp folder.
func makeHandyDatabase(at url: URL, withPostColumn: Bool = true, rows: [(id: Int64, ts: Int64, text: String, post: String?)]) throws {
    var db: OpaquePointer?
    guard sqlite3_open(url.path, &db) == SQLITE_OK else { throw CocoaError(.fileWriteUnknown) }
    defer { sqlite3_close(db) }
    let extra = withPostColumn ? ", post_processed_text TEXT, post_process_prompt TEXT, post_process_requested BOOLEAN NOT NULL DEFAULT 0, source_name TEXT, language TEXT, language_source TEXT" : ""
    let schema = """
    CREATE TABLE transcription_history (id INTEGER PRIMARY KEY AUTOINCREMENT, file_name TEXT NOT NULL,
    timestamp INTEGER NOT NULL, saved BOOLEAN NOT NULL DEFAULT 0, title TEXT NOT NULL,
    transcription_text TEXT NOT NULL\(extra));
    """
    guard sqlite3_exec(db, schema, nil, nil, nil) == SQLITE_OK else { throw CocoaError(.fileWriteUnknown) }
    try insertHandyRows(db: db, withPostColumn: withPostColumn, rows: rows)
}

func appendHandyRows(at url: URL, rows: [(id: Int64, ts: Int64, text: String, post: String?)]) throws {
    var db: OpaquePointer?
    guard sqlite3_open(url.path, &db) == SQLITE_OK else { throw CocoaError(.fileWriteUnknown) }
    defer { sqlite3_close(db) }
    try insertHandyRows(db: db, withPostColumn: true, rows: rows)
}

private func insertHandyRows(db: OpaquePointer?, withPostColumn: Bool, rows: [(id: Int64, ts: Int64, text: String, post: String?)]) throws {
    let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    for row in rows {
        let sql = withPostColumn
            ? "INSERT INTO transcription_history (id, file_name, timestamp, title, transcription_text, post_processed_text) VALUES (?, 'f.wav', ?, 't', ?, ?)"
            : "INSERT INTO transcription_history (id, file_name, timestamp, title, transcription_text) VALUES (?, 'f.wav', ?, 't', ?)"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { throw CocoaError(.fileWriteUnknown) }
        sqlite3_bind_int64(stmt, 1, row.id)
        sqlite3_bind_int64(stmt, 2, row.ts)
        sqlite3_bind_text(stmt, 3, row.text, -1, transient)
        if withPostColumn {
            if let post = row.post { sqlite3_bind_text(stmt, 4, post, -1, transient) } else { sqlite3_bind_null(stmt, 4) }
        }
        let rc = sqlite3_step(stmt)
        sqlite3_finalize(stmt)
        guard rc == SQLITE_DONE else { throw CocoaError(.fileWriteUnknown) }
    }
}

@Suite("Transcript history", .serialized)
@MainActor
final class TranscriptHistoryTests {
    let scratch = ScratchDefaults()
    let pasteboard = makePrivatePasteboard()
    let dir: URL
    var store: ClipboardStore

    init() throws {
        dir = try makeTemporaryDirectory()
        store = ClipboardStore(pasteboard: pasteboard, defaults: scratch.defaults)
    }

    isolated deinit {
        pasteboard.releaseGlobally()
        scratch.tearDown()
        removeTemporaryDirectory(dir)
    }

    var nowSeconds: Int64 { Int64(Date().timeIntervalSince1970) }

    @Test("Handy reader: max id, rows after an id, post-processed text preferred")
    func handyReader() throws {
        let url = dir.appendingPathComponent("history.db")
        try makeHandyDatabase(at: url, rows: [
            (1, nowSeconds - 100, "first raw", nil),
            (2, nowSeconds - 50, "second raw", "Second, cleaned."),
            (3, nowSeconds - 10, "third raw", ""),
            (4, nowSeconds - 5, "   ", nil),
        ])
        let reader = HandyHistoryReader(url: url)
        #expect(reader.maxID() == 4)
        let all = reader.entries(after: 0)
        #expect(all.map(\.text) == ["first raw", "Second, cleaned.", "third raw"])
        #expect(abs(all[0].date.timeIntervalSince1970 - Double(nowSeconds - 100)) < 1)
        #expect(reader.entries(after: 2).map(\.text) == ["third raw"])
        #expect(reader.entries(after: 0, limit: 1).map(\.text) == [])  // newest row is blank
        #expect(reader.entries(after: 0, limit: 2).map(\.text) == ["third raw"])
    }

    @Test("Handy reader copes with an older schema and a missing file")
    func handyEdgeCases() throws {
        let url = dir.appendingPathComponent("old.db")
        try makeHandyDatabase(at: url, withPostColumn: false, rows: [(7, nowSeconds, "legacy", nil)])
        #expect(HandyHistoryReader(url: url).entries(after: 0).map(\.text) == ["legacy"])
        let missing = HandyHistoryReader(url: dir.appendingPathComponent("nope.db"))
        #expect(missing.maxID() == nil)
        #expect(missing.entries(after: 0).isEmpty)
        #expect(HandyHistoryReader.unixDate(1_700_000_000_000) == Date(timeIntervalSince1970: 1_700_000_000))
    }

    @Test("History feed: first sight takes only the newest fresh row, then everything new")
    func handyFeed() throws {
        let url = dir.appendingPathComponent("history.db")
        try makeHandyDatabase(at: url, rows: [
            (1, nowSeconds - 200, "older", nil),
            (2, nowSeconds - 100, "newest at launch", nil),
        ])
        var announced: [String] = []
        store.onTranscript = { announced.append($0.text) }
        let history = TranscriptHistory(store: store, defaults: scratch.defaults, handy: HandyHistoryReader(url: url),
                                        superwhisperFolders: [])
        history.checkHandy()
        #expect(store.items.map(\.text) == ["newest at launch"])
        #expect(store.items.first?.source?.name == "Handy")
        #expect(announced.isEmpty)

        try appendHandyRows(at: url, rows: [(3, nowSeconds, "just said", "Just said.")])
        history.checkHandy()
        history.checkHandy()
        #expect(store.items.map(\.text) == ["Just said.", "newest at launch"])
        #expect(announced == ["Just said."])
    }

    @Test("Handy polling runs only while Handy is running")
    func handyPolling() {
        let history = TranscriptHistory(store: store, defaults: scratch.defaults,
                                        handy: HandyHistoryReader(url: dir.appendingPathComponent("none.db")),
                                        superwhisperFolders: [])
        history.start(running: [])
        #expect(!history.isPollingHandy)
        #expect(!history.isWatchingSuperwhisper)
        history.speechAppsChanged([running(SpeechApps.handy)])
        #expect(history.isPollingHandy)
        history.speechAppsChanged([running(speechApp("wispr"))])
        #expect(!history.isPollingHandy)
        history.stop()
    }

    @Test("Superwhisper meta.json parsing", arguments: [
        (#"{"result": "plain result", "datetime": "2026-01-02T03:04:05Z"}"#, "plain result", true),
        (#"{"result": "raw", "llmResult": "Polished."}"#, "Polished.", false),
        (#"{"llmResult": "", "rawResult": "fallback"}"#, "fallback", false),
        (#"{"result": "   "}"#, nil, false),
        ("not json", nil, false),
    ] as [(String, String?, Bool)])
    func superwhisperParse(json: String, text: String?, hasDate: Bool) {
        let fallback = Date(timeIntervalSince1970: 1000)
        let entry = SuperwhisperReader.parse(Data(json.utf8), id: "x", fallbackDate: fallback)
        #expect(entry?.text == text)
        if text != nil {
            #expect((entry?.date != fallback) == hasDate)
        }
    }

    @Test("Superwhisper folder: newest recordings in order, and live events ingest with replacement")
    func superwhisperFolder() throws {
        let root = dir.appendingPathComponent("superwhisper/recordings")
        func record(_ name: String, _ json: String) throws -> URL {
            let folder = root.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let meta = folder.appendingPathComponent("meta.json")
            try json.write(to: meta, atomically: true, encoding: .utf8)
            return meta
        }
        let iso = ISO8601DateFormatter()
        let earlier = iso.string(from: Date().addingTimeInterval(-120))
        let later = iso.string(from: Date().addingTimeInterval(-60))
        _ = try record("100", #"{"result": "first", "datetime": "\#(earlier)"}"#)
        _ = try record("200", #"{"result": "second", "datetime": "\#(later)"}"#)

        let reader = try #require(SuperwhisperReader.locate(in: [dir.appendingPathComponent("missing"), root]))
        #expect(Set(reader.latest(limit: 5).map(\.text)) == ["first", "second"])
        #expect(reader.latest(limit: 5).map(\.text) == ["first", "second"])

        let history = TranscriptHistory(store: store, defaults: scratch.defaults,
                                        handy: HandyHistoryReader(url: dir.appendingPathComponent("none.db")),
                                        superwhisperFolders: [root])
        history.start(running: [])
        defer { history.stop() }
        #expect(history.isWatchingSuperwhisper)
        #expect(store.items.map(\.text) == ["second"]) // first sight: newest only

        let now = iso.string(from: Date())
        let meta = try record("300", #"{"result": "um new one", "datetime": "\#(now)"}"#)
        history.handleSuperwhisper([meta.path])
        #expect(store.items.first?.text == "um new one")
        try #"{"result": "um new one", "llmResult": "New one.", "datetime": "\#(now)"}"#
            .write(to: meta, atomically: true, encoding: .utf8)
        history.handleSuperwhisper([meta.path])
        #expect(store.items.map(\.text) == ["New one.", "second"])
        #expect(store.items.allSatisfy { $0.isTranscript })
    }
}
