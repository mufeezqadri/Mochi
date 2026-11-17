import CoreServices
import Foundation

/// Watches ~/Downloads with FSEvents and reports when a browser download completes.
/// Handles Safari (`.download` bundle), Chrome/Edge/Brave (`.crdownload`, renamed on finish),
/// Firefox (`.part`) and generic `.partial`/`.opdownload`.
///
/// Note: reading ~/Downloads triggers the Files & Folders prompt on first use. Call `start()`
/// lazily (e.g. when the user enables the peek), not at launch.
@MainActor
final class DownloadsWatcher {
    var onFinished: ((URL) -> Void)?

    private var stream: FSEventStreamRef?
    private let folder: URL
    private static let partialExtensions: Set<String> = ["download", "crdownload", "part", "partial", "opdownload"]

    /// Partial files currently seen: partial path -> expected final name (if derivable).
    private var partials: [String: String] = [:]
    private var lastPartialGone: Date = .distantPast
    private var reported: [String: Date] = [:]

    /// The clock event handling reads (tests move it forward).
    private let now: @MainActor () -> Date

    init(folder: URL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
         ?? URL(fileURLWithPath: NSHomeDirectory() + "/Downloads"),
         now: @escaping @MainActor () -> Date = { Date() }) {
        self.folder = folder
        // FSEvents reports real paths, so compare against the resolved folder
        // (a symlinked ~/Downloads, or /var vs /private/var).
        self.resolvedFolder = folder.resolvingSymlinksInPath()
        self.now = now
    }

    private let resolvedFolder: URL

    func start() {
        guard stream == nil else { return }
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, _, _ in
            guard let info else { return }
            let list = unsafeBitCast(paths, to: NSArray.self) as? [String] ?? []
            MainActor.assumeIsolated {
                Unmanaged<DownloadsWatcher>.fromOpaque(info).takeUnretainedValue().handle(Array(list.prefix(count)))
            }
        }
        let flags = UInt32(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer)
        guard let s = FSEventStreamCreate(nil, callback, &context, [folder.path] as CFArray,
                                          FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.4, flags) else { return }
        FSEventStreamSetDispatchQueue(s, .main)
        FSEventStreamStart(s)
        stream = s
    }

    func stop() {
        guard let s = stream else { return }
        FSEventStreamStop(s)
        FSEventStreamInvalidate(s)
        FSEventStreamRelease(s)
        stream = nil
        partials = [:]
        reported = [:]
        partialNames = [:]
    }

    // MARK: Event handling

    /// Processes one batch of FSEvents paths (internal so tests can feed batches).
    func handle(_ paths: [String]) {
        let fm = FileManager.default
        let now = now()
        reported = reported.filter { now.timeIntervalSince($0.value) < 30 }
        partialNames = partialNames.filter { now.timeIntervalSince($0.value) < 30 }

        // Pass 1: register / retire partials (including ones nested inside a Safari .download bundle).
        for raw in paths {
            guard let partial = Self.partialRoot(of: raw) else { continue }
            if fm.fileExists(atPath: partial) {
                let base = ((partial as NSString).lastPathComponent as NSString).deletingPathExtension
                partials[partial] = base
            } else if partials.removeValue(forKey: partial) != nil {
                lastPartialGone = now
            } else {
                // Created and finished within one event batch (a small download):
                // never seen alive, but its final name is still expected.
                let base = ((partial as NSString).lastPathComponent as NSString).deletingPathExtension
                partialNames[base] = now
            }
        }
        // Retire partials that vanished without an event of their own.
        for (p, _) in partials where !fm.fileExists(atPath: p) {
            partials.removeValue(forKey: p)
            lastPartialGone = now
        }

        // Pass 2: a finished file appearing.
        for raw in paths {
            if Self.partialRoot(of: raw) != nil { continue }
            let url = URL(fileURLWithPath: raw)
            let name = url.lastPathComponent
            guard !name.hasPrefix("."), url.deletingLastPathComponent().resolvingSymlinksInPath() == resolvedFolder,
                  fm.fileExists(atPath: raw), reported[raw] == nil else { continue }

            let matchesPartial = partialNames[name] != nil
            let followsRename = now.timeIntervalSince(lastPartialGone) < 4 && Self.isFresh(url, within: 12, now: now)
            if matchesPartial || followsRename {
                reported[raw] = now
                if followsRename { lastPartialGone = .distantPast }
                // Expected once: a later file with this name is a new download.
                partialNames[name] = nil
                onFinished?(url)
            }
        }
        // Names we expect to see finish: refreshed while their partial exists,
        // then kept for 30s (to match the rename) or until reported.
        for (_, base) in partials { partialNames[base] = now }
    }

    /// Final names of recently seen partials -> when last seen. Survives the
    /// partial's removal (briefly) so the rename can be matched.
    private var partialNames: [String: Date] = [:]

    private static func partialRoot(of path: String) -> String? {
        // Find the first component with a partial extension (Safari's bundle holds inner files).
        var parts: [String] = []
        for comp in (path as NSString).pathComponents {
            parts.append(comp)
            if partialExtensions.contains((comp as NSString).pathExtension.lowercased()) {
                return NSString.path(withComponents: parts)
            }
        }
        return nil
    }

    private static func isFresh(_ url: URL, within seconds: TimeInterval, now: Date) -> Bool {
        let v = try? url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
        let date = [v?.creationDate, v?.contentModificationDate].compactMap { $0 }.max() ?? .distantPast
        return now.timeIntervalSince(date) < seconds
    }
}
