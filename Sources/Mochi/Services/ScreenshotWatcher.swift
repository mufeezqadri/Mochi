import CoreServices
import Foundation

/// Reports new screenshots and screen recordings made with the system tools.
///
/// The folder comes from the `com.apple.screencapture` domain's `location`
/// key (read only; Desktop when unset). New files are found two ways: a
/// Spotlight query on `kMDItemIsScreenCapture` (the reliable one, language
/// independent), and FSEvents as a fallback for when Spotlight is slow or
/// off, which recognises the system's naming pattern. Either way a file is
/// reported once, after its size has stopped changing.
@MainActor
final class ScreenshotWatcher {
    var onScreenshot: ((URL) -> Void)?

    private let folder: URL
    private let resolvedFolder: URL
    private let now: @MainActor () -> Date
    /// How long a file's size must stay put before it counts as complete.
    private let stableFor: TimeInterval

    private var stream: FSEventStreamRef?
    private var query: NSMetadataQuery?
    private var queryObservers: [NSObjectProtocol] = []
    private var timer: Timer?

    private struct Pending {
        var size: Int
        var changed: Date
    }
    private var pending: [String: Pending] = [:]
    private var reported: [String: Date] = [:]

    init(folder: URL = ScreenshotWatcher.systemFolder(), stableFor: TimeInterval = 0.8,
         now: @escaping @MainActor () -> Date = { Date() }) {
        self.folder = folder
        resolvedFolder = folder.resolvingSymlinksInPath()
        self.stableFor = stableFor
        self.now = now
    }

    // MARK: Folder

    /// Where the system saves screenshots: `location` in the screencapture
    /// domain (with `~` expanded), else the Desktop. Reads only.
    static func systemFolder(defaults: UserDefaults? = UserDefaults(suiteName: "com.apple.screencapture")) -> URL {
        if let location = defaults?.string(forKey: "location")?.trimmingCharacters(in: .whitespaces), !location.isEmpty {
            return URL(fileURLWithPath: (location as NSString).expandingTildeInPath, isDirectory: true)
        }
        return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Desktop", isDirectory: true)
    }

    // MARK: Recognition

    private static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff", "tif", "gif", "pdf"]
    private static let movieExtensions: Set<String> = ["mov", "mp4", "m4v"]

    /// Prefixes the system gives screenshots and recordings (localized).
    private static let namePrefixes: [String] = [
        "Screenshot", "Screen Shot", "Screen Recording", "Screen Capture",
        "Bildschirmfoto", "Bildschirmaufnahme", "Capture d’écran", "Capture d'écran", "Capture vidéo",
        "Captura de pantalla", "Grabación de pantalla", "Captura de ecrã", "Captura de tela", "Gravação de tela",
        "Schermafbeelding", "Schermopname", "Istantanea schermo", "Schermata", "Registrazione schermo",
        "Skärmavbild", "Skærmbillede", "Skjermbilde", "Näytön kuva", "Zrzut ekranu", "Snímek obrazovky",
        "Снимок экрана", "Запись экрана", "スクリーンショット", "画面収録", "截屏", "屏幕快照", "螢幕截圖",
        "스크린샷", "화면 기록",
    ]

    /// Language-independent: a date followed by a time (`2026-11-20 at 10.32.11`).
    private static let stampPattern = /\d{4}-\d{2}-\d{2}\D{1,12}\d{1,2}[.:]\d{2}[.:]\d{2}/

    static func isRecording(_ url: URL) -> Bool { movieExtensions.contains(url.pathExtension.lowercased()) }

    /// Whether a file named `name` is a finished screenshot or recording.
    /// `metadataFlag` is Spotlight's `kMDItemIsScreenCapture` when known: a
    /// true flag vouches for any image or movie; otherwise the name decides.
    static func isScreenshot(name: String, metadataFlag: Bool = false) -> Bool {
        // macOS writes `.Screenshot…` first and renames it when done.
        guard !name.hasPrefix(".") else { return false }
        let ext = (name as NSString).pathExtension.lowercased()
        guard imageExtensions.contains(ext) || movieExtensions.contains(ext) else { return false }
        if metadataFlag { return true }
        let base = (name as NSString).deletingPathExtension
        if namePrefixes.contains(where: { base.hasPrefix($0) }) { return true }
        return base.firstMatch(of: stampPattern) != nil
    }

    // MARK: Lifecycle

    func start() {
        guard stream == nil else { return }
        // The stream owns a weak box, not the watcher: an event already
        // queued when the watcher goes away finds nil instead of freed memory.
        var context = FSEventStreamContext(
            version: 0, info: Unmanaged.passRetained(WeakWatcher(self)).toOpaque(),
            retain: nil, release: { info in
                if let info { Unmanaged<WeakWatcher>.fromOpaque(info).release() }
            }, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, _, _ in
            guard let info else { return }
            let list = unsafeBitCast(paths, to: NSArray.self) as? [String] ?? []
            MainActor.assumeIsolated {
                Unmanaged<WeakWatcher>.fromOpaque(info).takeUnretainedValue().watcher?.handle(Array(list.prefix(count)))
            }
        }
        let flags = UInt32(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer)
        if let s = FSEventStreamCreate(nil, callback, &context, [folder.path] as CFArray,
                                       FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.3, flags) {
            FSEventStreamSetDispatchQueue(s, .main)
            FSEventStreamStart(s)
            stream = s
        }
        startQuery()
    }

    isolated deinit { stop() }

    private final class WeakWatcher {
        weak var watcher: ScreenshotWatcher?
        init(_ watcher: ScreenshotWatcher) { self.watcher = watcher }
    }

    func stop() {
        if let s = stream {
            FSEventStreamStop(s)
            FSEventStreamInvalidate(s)
            FSEventStreamRelease(s)
            stream = nil
        }
        query?.stop()
        query = nil
        queryObservers.forEach(NotificationCenter.default.removeObserver)
        queryObservers = []
        timer?.invalidate()
        timer = nil
        pending = [:]
        reported = [:]
    }

    private func startQuery() {
        let q = NSMetadataQuery()
        q.predicate = NSPredicate(format: "kMDItemIsScreenCapture == 1")
        q.searchScopes = [folder.path]
        let handler: @Sendable (Notification) -> Void = { [weak self] note in
            // The first gather reports what is already there: only updates count.
            guard let items = note.userInfo?[NSMetadataQueryUpdateAddedItemsKey] as? [NSMetadataItem] else { return }
            let paths = items.compactMap { $0.value(forAttribute: kMDItemPath as String) as? String }
            MainActor.assumeIsolated { self?.handle(paths, flagged: true) }
        }
        queryObservers = [NotificationCenter.default.addObserver(
            forName: .NSMetadataQueryDidUpdate, object: q, queue: .main, using: handler)]
        query = q
        q.start()
    }

    // MARK: Event handling

    /// Processes paths from FSEvents or Spotlight (internal so tests can feed them).
    func handle(_ paths: [String], flagged: Bool = false) {
        let fm = FileManager.default
        let current = now()
        reported = reported.filter { current.timeIntervalSince($0.value) < 60 }
        for raw in paths {
            let url = URL(fileURLWithPath: raw)
            guard url.deletingLastPathComponent().resolvingSymlinksInPath() == resolvedFolder,
                  Self.isScreenshot(name: url.lastPathComponent, metadataFlag: flagged),
                  reported[raw] == nil, pending[raw] == nil, fm.fileExists(atPath: raw) else { continue }
            // Only new files: a rename or touch of an old screenshot is not one.
            guard Self.isFresh(url, within: 10, now: current) else { continue }
            pending[raw] = Pending(size: Self.size(of: url), changed: current)
        }
        checkPending()
        scheduleTimer()
    }

    /// Reports files whose size has stayed put for `stableFor`.
    func checkPending() {
        let current = now()
        for (path, p) in pending {
            guard FileManager.default.fileExists(atPath: path) else { pending[path] = nil; continue }
            let url = URL(fileURLWithPath: path)
            let size = Self.size(of: url)
            if size != p.size {
                pending[path] = Pending(size: size, changed: current)
            } else if size > 0, current.timeIntervalSince(p.changed) >= stableFor {
                pending[path] = nil
                reported[path] = current
                onScreenshot?(url)
            }
        }
        if pending.isEmpty { timer?.invalidate(); timer = nil }
    }

    private func scheduleTimer() {
        guard timer == nil, !pending.isEmpty, stream != nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkPending() }
        }
    }

    private static func size(of url: URL) -> Int {
        (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
    }

    private static func isFresh(_ url: URL, within seconds: TimeInterval, now: Date) -> Bool {
        let v = try? url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
        let date = [v?.creationDate, v?.contentModificationDate].compactMap { $0 }.max() ?? .distantPast
        return now.timeIntervalSince(date) < seconds
    }
}
