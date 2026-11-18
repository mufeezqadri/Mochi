import CoreServices
import Foundation
import SQLite3

/// One dictation read from an app's own history.
struct TranscriptEntry: Equatable, Sendable {
    var id: String
    var text: String
    var date: Date
}

// MARK: - Handy

/// Reads Handy's history database (`history.db`, table `transcription_history`)
/// read-only. Lives in Application Support, so no Full Disk Access is needed.
struct HandyHistoryReader: Sendable {
    let url: URL

    static let defaultURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/com.pais.handy/history.db")

    init(url: URL = HandyHistoryReader.defaultURL) {
        self.url = url
    }

    var exists: Bool { FileManager.default.fileExists(atPath: url.path) }

    /// The newest row id, or nil when the database can't be read.
    func maxID() -> Int64? {
        withDatabase { db in
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, "SELECT MAX(id) FROM transcription_history", -1, &stmt, nil) == SQLITE_OK else {
                return nil
            }
            defer { sqlite3_finalize(stmt) }
            guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
            return sqlite3_column_type(stmt, 0) == SQLITE_NULL ? 0 : sqlite3_column_int64(stmt, 0)
        } ?? nil
    }

    /// Rows with `id > after`, oldest first, at most `limit` (the newest ones).
    /// Prefers `post_processed_text` when Handy has one.
    func entries(after: Int64, limit: Int = 20) -> [TranscriptEntry] {
        withDatabase { db in
            let withPost = "SELECT id, timestamp, transcription_text, post_processed_text FROM transcription_history WHERE id > ? ORDER BY id DESC LIMIT ?"
            let plain = "SELECT id, timestamp, transcription_text, NULL FROM transcription_history WHERE id > ? ORDER BY id DESC LIMIT ?"
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, withPost, -1, &stmt, nil) != SQLITE_OK {
                // Older schema without the post-processing columns.
                sqlite3_finalize(stmt)
                stmt = nil
                guard sqlite3_prepare_v2(db, plain, -1, &stmt, nil) == SQLITE_OK else { return [] }
            }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_int64(stmt, 1, after)
            sqlite3_bind_int(stmt, 2, Int32(max(1, limit)))
            var out: [TranscriptEntry] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                let id = sqlite3_column_int64(stmt, 0)
                let date = Self.date(stmt, column: 1)
                let raw = Self.string(stmt, column: 2) ?? ""
                let post = Self.string(stmt, column: 3)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let text = post.isEmpty ? raw.trimmingCharacters(in: .whitespacesAndNewlines) : post
                guard !text.isEmpty else { continue }
                out.append(TranscriptEntry(id: "handy:\(id)", text: text, date: date))
            }
            return out.reversed()
        } ?? []
    }

    private func withDatabase<T>(_ body: (OpaquePointer) -> T) -> T? {
        guard exists else { return nil }
        var db: OpaquePointer?
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
            sqlite3_close(db)
            return nil
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 50)
        return body(db)
    }

    private static func string(_ stmt: OpaquePointer?, column: Int32) -> String? {
        guard sqlite3_column_type(stmt, column) != SQLITE_NULL, let c = sqlite3_column_text(stmt, column) else { return nil }
        return String(cString: c)
    }

    /// Unix seconds (milliseconds tolerated), or an ISO 8601 string.
    private static func date(_ stmt: OpaquePointer?, column: Int32) -> Date {
        switch sqlite3_column_type(stmt, column) {
        case SQLITE_INTEGER, SQLITE_FLOAT:
            return unixDate(sqlite3_column_double(stmt, column))
        case SQLITE_TEXT:
            let s = string(stmt, column: column) ?? ""
            if let n = Double(s) { return unixDate(n) }
            return SuperwhisperReader.parseDate(s) ?? Date()
        default:
            return Date()
        }
    }

    static func unixDate(_ n: Double) -> Date {
        Date(timeIntervalSince1970: n > 1e12 ? n / 1000 : n)
    }
}

// MARK: - Superwhisper

/// Reads Superwhisper's per-recording `meta.json` files
/// (`~/superwhisper/recordings/<folder>/meta.json`; older installs use ~/Documents).
struct SuperwhisperReader: Sendable {
    let folder: URL

    static var defaultFolders: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            home.appendingPathComponent("superwhisper/recordings"),
            home.appendingPathComponent("Documents/superwhisper/recordings"),
        ]
    }

    /// The first default folder that exists.
    static func locate(in candidates: [URL] = defaultFolders) -> SuperwhisperReader? {
        var isDir: ObjCBool = false
        return candidates.first { FileManager.default.fileExists(atPath: $0.path, isDirectory: &isDir) && isDir.boolValue }
            .map(SuperwhisperReader.init(folder:))
    }

    /// Text keys in order of preference: the AI-processed result, then the transcript.
    static let textKeys = ["llmResult", "result", "text", "transcript", "rawResult"]
    static let dateKeys = ["datetime", "date", "createdAt", "timestamp"]

    static func parse(_ data: Data, id: String, fallbackDate: Date) -> TranscriptEntry? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let text = textKeys.lazy
            .compactMap { (json[$0] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
        guard let text else { return nil }
        var date = fallbackDate
        for key in dateKeys {
            if let s = json[key] as? String, let d = parseDate(s) { date = d; break }
            if let n = json[key] as? Double { date = HandyHistoryReader.unixDate(n); break }
        }
        return TranscriptEntry(id: id, text: text, date: date)
    }

    static func parseDate(_ s: String) -> Date? {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: s) { return d }
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: s) { return d }
        let local = DateFormatter()
        local.locale = Locale(identifier: "en_US_POSIX")
        for format in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm:ss"] {
            local.dateFormat = format
            if let d = local.date(from: s) { return d }
        }
        return nil
    }

    func entry(at metaURL: URL) -> TranscriptEntry? {
        guard let data = try? Data(contentsOf: metaURL) else { return nil }
        let modified = (try? metaURL.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        return Self.parse(data, id: "superwhisper:" + metaURL.deletingLastPathComponent().lastPathComponent,
                          fallbackDate: modified ?? Date())
    }

    /// The newest recordings (by folder modification date), oldest first.
    func latest(limit: Int) -> [TranscriptEntry] {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isDirectoryKey]
        let folders = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)) ?? []
        let dated = folders.compactMap { url -> (URL, Date)? in
            let values = try? url.resourceValues(forKeys: Set(keys))
            guard values?.isDirectory == true else { return nil }
            return (url, values?.contentModificationDate ?? .distantPast)
        }
        return dated.sorted { $0.1 > $1.1 }.prefix(limit)
            .compactMap { entry(at: $0.0.appendingPathComponent("meta.json")) }
            .sorted { $0.date < $1.date }
    }
}

// MARK: - Feeding the clipboard

/// Feeds transcripts from dictation apps' own history into the clipboard,
/// catching dictations whose pasteboard moment was too short to see.
///
/// - Handy: polls `MAX(id)` once a second only while Handy runs, and on panel open.
/// - Superwhisper: FSEvents on its recordings folder, only if that folder exists.
@MainActor
final class TranscriptHistory {
    private let store: ClipboardStore
    private let defaults: UserDefaults
    private let handy: HandyHistoryReader
    private let superwhisperFolders: [URL]
    private var handyTimer: Timer?
    private var stream: FSEventStreamRef?
    private var superwhisper: SuperwhisperReader?
    /// Recording id → the text last ingested for it.
    private var superwhisperTexts: [String: String] = [:]

    static let handyKey = "speech.handy.lastID"
    static let superwhisperKey = "speech.superwhisper.lastDate"
    /// History older than this is not pulled in on first sight.
    static let freshness: TimeInterval = 24 * 3600

    init(store: ClipboardStore, defaults: UserDefaults = .standard,
         handy: HandyHistoryReader = HandyHistoryReader(),
         superwhisperFolders: [URL] = SuperwhisperReader.defaultFolders) {
        self.store = store
        self.defaults = defaults
        self.handy = handy
        self.superwhisperFolders = superwhisperFolders
    }

    var isPollingHandy: Bool { handyTimer != nil }
    var isWatchingSuperwhisper: Bool { stream != nil }

    func start(running: [RunningSpeechApp]) {
        if superwhisper == nil, let reader = SuperwhisperReader.locate(in: superwhisperFolders) {
            superwhisper = reader
            checkSuperwhisper()
            watch(reader.folder)
        }
        speechAppsChanged(running)
        checkHandy()
    }

    func stop() {
        setHandyPolling(false)
        if let s = stream {
            FSEventStreamStop(s)
            FSEventStreamInvalidate(s)
            FSEventStreamRelease(s)
            stream = nil
        }
        superwhisper = nil
    }

    /// Polls Handy's history only while Handy is running.
    func speechAppsChanged(_ running: [RunningSpeechApp]) {
        setHandyPolling(running.contains { $0.app == SpeechApps.handy })
    }

    /// Panel opened: catch up on anything missed.
    func refresh() {
        checkHandy()
        if superwhisper != nil { checkSuperwhisper() }
    }

    private func setHandyPolling(_ on: Bool) {
        if on, handyTimer == nil {
            let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.checkHandy() }
            }
            t.tolerance = 0.3
            RunLoop.main.add(t, forMode: .common)
            handyTimer = t
        } else if !on, let t = handyTimer {
            t.invalidate()
            handyTimer = nil
            checkHandy() // one last look for a dictation finished just before quitting
        }
    }

    /// Reads new Handy rows. The first time ever, only the newest fresh one.
    func checkHandy() {
        guard handy.exists, let max = handy.maxID() else { return }
        let source = SourceApp(bundleID: SpeechApps.handy.bundleIDs.first, name: SpeechApps.handy.name)
        guard let last = (defaults.object(forKey: Self.handyKey) as? NSNumber)?.int64Value else {
            if let newest = handy.entries(after: 0, limit: 1).last, Date().timeIntervalSince(newest.date) < Self.freshness {
                store.ingestTranscript(newest.text, from: source, at: newest.date, announce: false)
            }
            defaults.set(NSNumber(value: max), forKey: Self.handyKey)
            return
        }
        if max < last { defaults.set(NSNumber(value: max), forKey: Self.handyKey); return } // history was cleared
        guard max > last else { return }
        for entry in handy.entries(after: last, limit: 20) {
            store.ingestTranscript(entry.text, from: source, at: entry.date)
        }
        defaults.set(NSNumber(value: max), forKey: Self.handyKey)
    }

    func checkSuperwhisper() {
        guard let reader = superwhisper else { return }
        let lastSeen = defaults.object(forKey: Self.superwhisperKey) as? Date
        let entries = reader.latest(limit: lastSeen == nil ? 1 : 10)
        ingestSuperwhisper(entries, after: lastSeen ?? Date().addingTimeInterval(-Self.freshness), announce: lastSeen != nil)
    }

    private func ingestSuperwhisper(_ entries: [TranscriptEntry], after: Date, announce: Bool) {
        let source = SourceApp(bundleID: SpeechApps.superwhisper.bundleIDs.first, name: SpeechApps.superwhisper.name)
        var newest = defaults.object(forKey: Self.superwhisperKey) as? Date ?? .distantPast
        for entry in entries where entry.date > after {
            // Superwhisper rewrites meta.json as processing finishes: replace
            // the earlier text of the same recording instead of adding a second.
            let previous = superwhisperTexts[entry.id]
            superwhisperTexts[entry.id] = entry.text
            if previous == entry.text { continue }
            store.ingestTranscript(entry.text, from: source, at: entry.date, announce: announce && previous == nil,
                                   replacing: previous)
            newest = max(newest, entry.date)
        }
        if newest > .distantPast || defaults.object(forKey: Self.superwhisperKey) == nil {
            defaults.set(newest > .distantPast ? newest : Date(), forKey: Self.superwhisperKey)
        }
    }

    /// FSEvents batch from the recordings folder (internal for tests).
    func handleSuperwhisper(_ paths: [String]) {
        guard let reader = superwhisper else { return }
        let metas = Set(paths.filter { $0.hasSuffix("/meta.json") })
        let entries = metas.compactMap { reader.entry(at: URL(fileURLWithPath: $0)) }.sorted { $0.date < $1.date }
        let lastSeen = defaults.object(forKey: Self.superwhisperKey) as? Date ?? .distantPast
        ingestSuperwhisper(entries, after: lastSeen.addingTimeInterval(-1), announce: true)
    }

    private func watch(_ folder: URL) {
        guard stream == nil else { return }
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, _, _ in
            guard let info else { return }
            let list = unsafeBitCast(paths, to: NSArray.self) as? [String] ?? []
            MainActor.assumeIsolated {
                Unmanaged<TranscriptHistory>.fromOpaque(info).takeUnretainedValue()
                    .handleSuperwhisper(Array(list.prefix(count)))
            }
        }
        let flags = UInt32(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes)
        guard let s = FSEventStreamCreate(nil, callback, &context, [folder.path] as CFArray,
                                          FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.8, flags) else { return }
        FSEventStreamSetDispatchQueue(s, .main)
        FSEventStreamStart(s)
        stream = s
    }
}
