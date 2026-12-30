import AppKit
import Observation

@MainActor
@Observable
final class ClipboardStore {
    enum Kind: String, Codable, Sendable { case text, link, image, file }

    /// The clipboard's quick filters. `app` keeps one source's clips.
    enum Filter: Hashable, Sendable {
        case all, pinned, text, links, images, files, transcripts, app(String)

        /// Whether a clip belongs in the filtered list (search is separate).
        nonisolated func includes(_ item: Item) -> Bool {
            switch self {
            case .all: true
            case .pinned: item.pinned
            case .text: item.kind == .text && !item.isTranscript
            case .links: item.kind == .link && !item.isTranscript
            case .images: item.kind == .image
            case .files: item.kind == .file
            case .transcripts: item.isTranscript
            case .app(let key): item.source?.key == key
            }
        }
    }

    struct Item: Identifiable, Equatable {
        let id: UUID
        var kind: Kind
        var text: String          // text/link content, or file path(s) joined by newline
        var thumbnail: NSImage?   // images only (not persisted)
        var imageData: Data?      // full image data for re-copy (not persisted)
        var pinned: Bool
        var date: Date
        var key: String           // dedupe key
        /// The app the clip came from (nil for clips recorded before sources existed).
        var source: SourceApp? = nil
        /// Dictated by a speech-to-text app.
        var isTranscript: Bool = false
        /// For transcripts: the app that was frontmost when it landed (where it was pasted).
        var pastedInto: SourceApp? = nil
        /// Images only: text Vision found in the picture (nil when none or not yet read).
        var ocrText: String? = nil

        static func == (a: Item, b: Item) -> Bool {
            a.id == b.id && a.pinned == b.pinned && a.date == b.date && a.key == b.key
                && a.source == b.source && a.isTranscript == b.isTranscript && a.ocrText == b.ocrText
        }
    }

    /// Who wrote a pasteboard change, and whether it is a transcript.
    struct Attribution: Equatable, Sendable {
        var source: SourceApp?
        var isTranscript: Bool
        var pastedInto: SourceApp? = nil
    }

    enum PasteOutcome: Equatable { case pasted, copiedOnly }

    /// Persisted shape. Fields added later are optional so older JSON still decodes.
    private struct Stored: Codable {
        var id: UUID; var kind: Kind; var text: String; var pinned: Bool; var date: Date
        var source: SourceApp?
        var transcript: Bool?
        var pastedInto: SourceApp?
        // Added with Pin/Search/OCR: only images that are pinned or have text are saved.
        var key: String?
        var ocrText: String?
        var thumbnail: Data?
    }

    private(set) var items: [Item] = []

    static let maxItems = 50
    /// Limits offered in the menu, smallest first.
    static let historyCapChoices = [25, 50, 100, 200]
    static let historyCapKey = "clipboard.historyLimit"
    private static let defaultsKey = "clipboard.history.v1"
    /// Bundle IDs whose copies are never recorded (`selection` stays put).
    static let excludedDefaultsKey = "clipboard.excluded.bundleIDs"

    /// How many clips are kept in total. Pinned clips are never evicted, so
    /// they displace the oldest unpinned ones instead.
    private(set) var historyCap: Int

    /// Apps the user asked Mochi to ignore (lowercased bundle IDs). Built-in
    /// pasteboard markers and 1Password are always skipped as well.
    private(set) var excludedBundleIDs: [String]

    /// Poll rates: fast while a dictation app is running (they restore the
    /// previous clipboard as soon as ~250ms after pasting), relaxed otherwise.
    nonisolated static let fastInterval: TimeInterval = 0.04
    nonisolated static let idleInterval: TimeInterval = 0.5
    nonisolated static func pollInterval(speechAppRunning: Bool) -> TimeInterval {
        speechAppRunning ? fastInterval : idleInterval
    }

    /// Fires for a transcript that just arrived (pasteboard or history file).
    @ObservationIgnored var onTranscript: ((Item) -> Void)?
    /// Asks the panel to close (before a paste lands in the target app).
    @ObservationIgnored var onRequestCollapse: (() -> Void)?
    /// An item was pinned (not unpinned).
    @ObservationIgnored var onPin: (() -> Void)?
    /// The app a "Paste" should land in.
    @ObservationIgnored var pasteTarget: @MainActor () -> NSRunningApplication? = { nil }

    /// Reads the text in an image (off the main thread). Injectable for tests.
    @ObservationIgnored private let recognizeText: @Sendable (Data) -> String?
    @ObservationIgnored private var ocrQueue: [(key: String, data: Data)] = []
    @ObservationIgnored private var ocrRunning = false

    @ObservationIgnored private var timer: Timer?
    private(set) var currentInterval: TimeInterval = ClipboardStore.idleInterval
    private let pasteboard: NSPasteboard
    private let defaults: UserDefaults
    private let runningSpeechApps: @MainActor () -> [RunningSpeechApp]
    private let frontmostApp: @MainActor () -> SourceApp?
    private let now: @MainActor () -> Date
    private var lastChange: Int
    private var ignoreChange: Int?
    /// Key of the last pasteboard content captured from anyone.
    private var lastPasteboardKey: String?
    /// After a dictated paste, the app restores what was on the clipboard before.
    /// That restore must not jump an old clip back to the top.
    private var pendingRestore: (key: String, until: Date)?

    nonisolated static let transientMarkers: Set<String> = [
        "org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "org.nspasteboard.AutoGeneratedType",
    ]
    /// Always skipped, whoever wrote it.
    nonisolated static let secretMarkers: Set<String> = ["com.agilebits.onepassword"]
    nonisolated static let sourceMarker = "org.nspasteboard.source"

    /// `pasteboard` and `defaults` are injectable so tests can use a private
    /// pasteboard and a scratch suite instead of the user's. The app providers
    /// default to "none" so a store with no wiring attributes nothing.
    init(pasteboard: NSPasteboard = .general, defaults: UserDefaults = .standard,
         runningSpeechApps: @escaping @MainActor () -> [RunningSpeechApp] = { [] },
         frontmostApp: @escaping @MainActor () -> SourceApp? = { nil },
         now: @escaping @MainActor () -> Date = { Date() },
         recognizeText: @escaping @Sendable (Data) -> String? = { ImageTextRecognizer.recognize(imageData: $0) }) {
        self.recognizeText = recognizeText
        self.pasteboard = pasteboard
        self.defaults = defaults
        self.runningSpeechApps = runningSpeechApps
        self.frontmostApp = frontmostApp
        self.now = now
        self.historyCap = Self.clampedHistoryCap(
            defaults.object(forKey: Self.historyCapKey) as? Int ?? Self.maxItems
        )
        self.excludedBundleIDs = Self.normalizedIDs(defaults.stringArray(forKey: Self.excludedDefaultsKey) ?? [])
        self.lastChange = pasteboard.changeCount
        // Remember what was on the pasteboard before launch (without capturing
        // it), so a dictation app restoring it after the first transcript is
        // recognised as a restore rather than a new copy.
        self.lastPasteboardKey = Self.contentKey(of: pasteboard)
        load()
    }

    var pinnedItems: [Item] { items.filter(\.pinned) }
    var transcripts: [Item] { items.filter(\.isTranscript) }

    /// The newest transcript no older than `window`.
    func latestTranscript(within window: TimeInterval = 24 * 3600) -> Item? {
        let cutoff = now().addingTimeInterval(-window)
        return items.filter { $0.isTranscript && $0.date >= cutoff }.max { $0.date < $1.date }
    }

    /// Distinct source apps in history order (for filter chips).
    var sources: [SourceApp] {
        var seen = Set<String>()
        return items.compactMap(\.source).filter { seen.insert($0.key).inserted }
    }

    // MARK: Exclusions

    /// Whether copies from `bundleID` are skipped.
    func isExcluded(_ bundleID: String?) -> Bool {
        guard let id = bundleID?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !id.isEmpty else { return false }
        return excludedBundleIDs.contains(id)
    }

    /// Replaces the ignored apps. Duplicates, blanks and the built-in
    /// markers are dropped; the list is persisted and applies to the next
    /// copy (already-recorded clips stay).
    func setExcludedBundleIDs(_ ids: [String]) {
        let normalized = Self.normalizedIDs(ids)
        guard normalized != excludedBundleIDs else { return }
        excludedBundleIDs = normalized
        defaults.set(normalized, forKey: Self.excludedDefaultsKey)
    }

    nonisolated static func normalizedIDs(_ ids: [String]) -> [String] {
        var seen = Set<String>()
        return ids
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty && !secretMarkers.contains($0) && seen.insert($0).inserted }
            .sorted()
    }

    // MARK: History limit

    /// Changes how many unpinned clips are kept, trimming right away.
    func setHistoryCap(_ count: Int) {
        let clamped = Self.clampedHistoryCap(count)
        guard clamped != historyCap else { return }
        historyCap = clamped
        defaults.set(clamped, forKey: Self.historyCapKey)
        trim()
        save()
    }

    nonisolated static func clampedHistoryCap(_ count: Int) -> Int {
        min(max(count, 10), 500)
    }

    // MARK: Polling

    /// Start polling. Idempotent. The rate follows `speechAppsChanged()`.
    func start() {
        guard timer == nil else { return }
        if lastChange != pasteboard.changeCount {
            lastChange = pasteboard.changeCount
            lastPasteboardKey = Self.contentKey(of: pasteboard)
        }
        schedule(Self.pollInterval(speechAppRunning: !runningSpeechApps().isEmpty))
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    var isRunning: Bool { timer != nil }

    /// Call when dictation apps launch or quit: switches the poll rate.
    func speechAppsChanged() {
        let next = Self.pollInterval(speechAppRunning: !runningSpeechApps().isEmpty)
        guard next != currentInterval else { return }
        currentInterval = next
        if timer != nil {
            timer?.invalidate()
            timer = nil
            schedule(next)
        }
    }

    private func schedule(_ interval: TimeInterval) {
        currentInterval = interval
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        t.tolerance = interval < 0.1 ? 0.01 : 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// One poll tick: captures the pasteboard if it changed since last time.
    func poll() {
        let pb = pasteboard
        let count = pb.changeCount
        guard count != lastChange else { return }
        let jump = count - lastChange
        lastChange = count
        if let ignore = ignoreChange, ignore == count { ignoreChange = nil; return }
        capture(pb, jump: jump)
    }

    // MARK: Attribution

    /// Decides who wrote a pasteboard change. Pure, so tests can drive every rule.
    ///
    /// 1. `org.nspasteboard.source` names the writer.
    /// 2. A dictation app's private pasteboard type.
    /// 3. A dictation app is running, isn't in front, and the change looks
    ///    machine-made (transient/auto-generated marker, or the change count
    ///    jumped by 2+ between polls): the dictation app.
    /// 4. Otherwise the frontmost app.
    nonisolated static func attribute(
        types: Set<String>, declaredSource: String?, running: [RunningSpeechApp],
        frontmost: SourceApp?, changeJump: Int,
        nameForBundleID: (String) -> String = { $0 }
    ) -> Attribution {
        let pastedInto = SpeechApps.isSpeechApp(frontmost) ? nil : frontmost
        if let id = declaredSource?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty {
            if let speech = SpeechApps.match(bundleID: id, name: nil) {
                let name = running.first { $0.app == speech }?.source.name ?? speech.name
                return Attribution(source: SourceApp(bundleID: id, name: name), isTranscript: true, pastedInto: pastedInto)
            }
            return Attribution(source: SourceApp(bundleID: id, name: nameForBundleID(id)), isTranscript: false)
        }
        if let speech = SpeechApps.match(pasteboardTypes: types) {
            let source = running.first { $0.app == speech }?.source
                ?? SourceApp(bundleID: speech.bundleIDs.first, name: speech.name)
            return Attribution(source: source, isTranscript: true, pastedInto: pastedInto)
        }
        if let dictating = running.first, !SpeechApps.isSpeechApp(frontmost),
           !types.isDisjoint(with: transientMarkers) || (changeJump >= 2 && isPlainTextOnly(types)) {
            return Attribution(source: dictating.source, isTranscript: true, pastedInto: frontmost)
        }
        return Attribution(source: frontmost, isTranscript: SpeechApps.isSpeechApp(frontmost))
    }

    /// Dictation apps write bare text. Editors that also bump the change count
    /// twice (clear + declare) write rich types too, so they don't qualify.
    nonisolated static func isPlainTextOnly(_ types: Set<String>) -> Bool {
        let plain: Set<String> = [
            NSPasteboard.PasteboardType.string.rawValue, "NSStringPboardType", "public.utf16-plain-text",
            "public.utf16-external-plain-text", "public.plain-text",
        ]
        return types.contains(NSPasteboard.PasteboardType.string.rawValue)
            && types.allSatisfy { plain.contains($0) || $0.hasPrefix("org.nspasteboard.") || $0.hasPrefix("dyn.") }
    }

    // MARK: Capture

    /// The history key the pasteboard's current contents would get (`f:`, `t:`
    /// or `i:`, matching `capture`), or nil when there's nothing capturable.
    static func contentKey(of pb: NSPasteboard) -> String? {
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            return "f:" + urls.map(\.path).joined(separator: "\n")
        }
        if let s = pb.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
            return "t:" + s
        }
        if let data = pb.data(forType: .png) ?? pb.data(forType: .tiff) {
            return imageKey(data)
        }
        return nil
    }

    private static func imageKey(_ data: Data) -> String { "i:\(data.count):\(data.prefix(64).hashValue)" }

    private func capture(_ pb: NSPasteboard, jump: Int) {
        let types = Set((pb.types ?? []).map(\.rawValue))
        guard types.isDisjoint(with: Self.secretMarkers) else { return }
        let declared = types.contains(Self.sourceMarker)
            ? pb.string(forType: NSPasteboard.PasteboardType(Self.sourceMarker)) : nil
        let who = Self.attribute(
            types: types, declaredSource: declared, running: runningSpeechApps(),
            frontmost: frontmostApp(), changeJump: jump,
            nameForBundleID: SpeechAppMonitor.displayName(forBundleID:)
        )
        // A user-ignored app: nothing it copies reaches the history.
        guard !isExcluded(who.source?.bundleID) else { return }
        var new: Item?
        let now = now()
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            let paths = urls.map(\.path)
            new = Item(id: UUID(), kind: .file, text: paths.joined(separator: "\n"), thumbnail: nil,
                       imageData: nil, pinned: false, date: now, key: "f:" + paths.joined(separator: "\n"))
        } else if let s = pb.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
            let isLink = Self.isLink(s)
            new = Item(id: UUID(), kind: isLink ? .link : .text, text: String(s.prefix(10_000)), thumbnail: nil,
                       imageData: nil, pinned: false, date: now, key: "t:" + s)
        } else if let data = pb.data(forType: .png) ?? pb.data(forType: .tiff),
                  let img = NSImage(data: data) {
            new = Item(id: UUID(), kind: .image, text: "", thumbnail: Self.thumbnail(img, maxSide: 160),
                       imageData: data, pinned: false, date: now, key: Self.imageKey(data))
        }
        guard var item = new else { return }
        let previousKey = lastPasteboardKey
        lastPasteboardKey = item.key

        if let restore = pendingRestore, now <= restore.until, restore.key == item.key {
            // The dictation app put the old clipboard back: not a new copy
            // (and never a transcript, even if the restore is marked transient).
            pendingRestore = nil
            return
        }
        // Concealed/transient/auto-generated copies are private or throwaway,
        // except when a dictation app wrote them: that is the transcript.
        if !types.isDisjoint(with: Self.transientMarkers), !who.isTranscript { return }

        let transcript = who.isTranscript && item.kind != .image && item.kind != .file
        item.source = who.source
        item.isTranscript = transcript
        item.pastedInto = transcript ? who.pastedInto : nil

        var isNewImage = item.kind == .image
        var insertAt = pinnedCount
        if let idx = items.firstIndex(where: { $0.key == item.key }) {
            item.pinned = items[idx].pinned
            item.ocrText = items[idx].ocrText
            if items[idx].kind == .image, items[idx].ocrText != nil { isNewImage = false }
            // A pinned item keeps its place in the pinned block.
            if item.pinned { insertAt = idx }
            if items[idx].isTranscript, !item.isTranscript {
                // Copying a transcript again keeps it a transcript.
                item.isTranscript = true
                item.source = items[idx].source ?? item.source
                item.pastedInto = items[idx].pastedInto
            }
            items.remove(at: idx)
        }
        items.insert(item, at: insertAt)
        trim()
        save()
        if isNewImage, let data = item.imageData, item.ocrText == nil { enqueueOCR(key: item.key, data: data) }
        if transcript {
            pendingRestore = previousKey.map { ($0, now.addingTimeInterval(8)) }
            onTranscript?(item)
        }
    }

    /// Adds a transcript read from a dictation app's own history.
    ///
    /// Dedupes by text against everything already captured (the same dictation
    /// usually also passed through the pasteboard): an existing clip is only
    /// marked as a transcript, never duplicated or moved. Returns true when new.
    @discardableResult
    func ingestTranscript(_ raw: String, from source: SourceApp, at date: Date, announce: Bool = true,
                          replacing previous: String? = nil, pastedInto destination: SourceApp? = nil) -> Bool {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return false }
        let key = "t:" + text
        if let previous, !items.contains(where: { $0.key == key }),
           let idx = items.firstIndex(where: { $0.key == "t:" + previous && $0.isTranscript }) {
            // A refined version of a transcript already shown (e.g. AI clean-up).
            items[idx].text = String(text.prefix(10_000))
            items[idx].key = key
            items[idx].kind = Self.isLink(text) ? .link : .text
            save()
            return false
        }
        if let idx = items.firstIndex(where: { $0.key == key }) {
            var changed = false
            if !items[idx].isTranscript {
                items[idx].isTranscript = true
                items[idx].source = source
                changed = true
            }
            if let destination, items[idx].pastedInto != destination {
                items[idx].pastedInto = destination
                changed = true
            }
            if changed { save() }
            return false
        }
        let item = Item(id: UUID(), kind: Self.isLink(text) ? .link : .text, text: String(text.prefix(10_000)),
                        thumbnail: nil, imageData: nil, pinned: false, date: date, key: key,
                        source: source, isTranscript: true, pastedInto: destination)
        let index = items.indices.first { !items[$0].pinned && items[$0].date < date } ?? items.count
        items.insert(item, at: index)
        trim()
        guard items.contains(where: { $0.id == item.id }) else { save(); return false }
        save()
        if announce, abs(now().timeIntervalSince(date)) < 120 { onTranscript?(item) }
        return true
    }

    private func trim() {
        while items.count > historyCap, let i = items.lastIndex(where: { !$0.pinned }) {
            items.remove(at: i)
        }
    }

    // MARK: Actions

    /// Put the item back on the pasteboard without re-adding it as a new entry.
    func copy(_ item: Item) {
        let pb = pasteboard
        pb.clearContents()
        switch item.kind {
        case .text, .link:
            pb.setString(item.text, forType: .string)
        case .file:
            let urls = item.text.split(separator: "\n").map { URL(fileURLWithPath: String($0)) as NSURL }
            pb.writeObjects(urls)
        case .image:
            if let d = item.imageData { pb.setData(d, forType: Self.isPNG(d) ? .png : .tiff) }
            else if let t = item.thumbnail { pb.writeObjects([t]) }
        }
        ignoreChange = pb.changeCount
        lastChange = pb.changeCount
        lastPasteboardKey = item.key
    }

    /// Puts plain text on the pasteboard (an AI answer) without recording it
    /// as a new history entry: Mochi's own copy is skipped, like `copy(_:)`.
    func copyText(_ text: String) {
        let pb = pasteboard
        pb.clearContents()
        pb.setString(text, forType: .string)
        ignoreChange = pb.changeCount
        lastChange = pb.changeCount
        lastPasteboardKey = Self.contentKey(of: pb)
    }

    /// The text on the pasteboard now, trimmed, or nil when there is none.
    var currentText: String? {
        guard let s = pasteboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !s.isEmpty else { return nil }
        return s
    }

    /// Asks the app to open the AI pill about some copied text: with the
    /// action to run at once, or nil to just type a question.
    @ObservationIgnored var onAskAI: ((String, ClipboardAIAction?) -> Void)?

    /// Copies the item and pastes it into the app that was in front (⌘V).
    /// Without Accessibility access it only copies (and asks once for access).
    func paste(_ item: Item) -> PasteOutcome {
        copy(item)
        guard PasteAction.ensureTrusted(defaults: defaults) else { return .copiedOnly }
        onRequestCollapse?()
        PasteAction.sendCommandV(to: pasteTarget())
        return .pasted
    }

    /// Pinned items sit first, in the order they were pinned. Unpinning drops
    /// the item back among the others by date.
    func togglePin(_ item: Item) {
        guard let i = items.firstIndex(where: { $0.id == item.id }) else { return }
        var moved = items.remove(at: i)
        moved.pinned.toggle()
        if moved.pinned {
            items.insert(moved, at: pinnedCount)
        } else {
            let at = items.indices.first { !items[$0].pinned && items[$0].date < moved.date } ?? items.count
            items.insert(moved, at: at)
        }
        save()
        if moved.pinned { onPin?() }
    }

    private var pinnedCount: Int { items.prefix { $0.pinned }.count }

    // MARK: Text from images

    private func enqueueOCR(key: String, data: Data) {
        ocrQueue.append((key, data))
        runNextOCR()
    }

    /// One image at a time, off the main thread, so the poll never waits on Vision.
    private func runNextOCR() {
        guard !ocrRunning, !ocrQueue.isEmpty else { return }
        ocrRunning = true
        let job = ocrQueue.removeFirst()
        let recognize = recognizeText
        Task { [weak self] in
            let text = await Task.detached(priority: .utility) { recognize(job.data) }.value
            guard let self else { return }
            self.ocrRunning = false
            let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let trimmed, !trimmed.isEmpty, let i = self.items.firstIndex(where: { $0.key == job.key }) {
                self.items[i].ocrText = trimmed
                self.save()
            }
            self.runNextOCR()
        }
    }

    /// Copies the text found in an image (not a new history item).
    func copyRecognizedText(_ item: Item) {
        guard let text = item.ocrText, !text.isEmpty else { return }
        let pb = pasteboard
        pb.clearContents()
        pb.setString(text, forType: .string)
        ignoreChange = pb.changeCount
        lastChange = pb.changeCount
        lastPasteboardKey = "t:" + text
    }

    // MARK: Search

    /// Lowercased with diacritics folded, for forgiving matching.
    nonisolated static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// Every word of `query` must appear (case- and diacritic-insensitive) in
    /// the item's text or file names, its source app, or its recognized text.
    nonisolated static func matches(_ item: Item, query: String) -> Bool {
        let words = fold(query).split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return true }
        let haystack = fold([item.text, item.source?.name, item.pastedInto?.name, item.ocrText]
            .compactMap { $0 }.joined(separator: "\n"))
        return words.allSatisfy { haystack.contains($0) }
    }

    func delete(_ item: Item) {
        items.removeAll { $0.id == item.id }
        save()
    }

    /// Clear keeps pins.
    func clearUnpinned() {
        items.removeAll { !$0.pinned }
        save()
    }

    // MARK: Helpers

    /// Captured image data keeps its original encoding (PNG or TIFF), so it
    /// must go back out under the matching type.
    private static func isPNG(_ data: Data) -> Bool {
        data.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    }

    private static func isLink(_ s: String) -> Bool {
        guard !s.contains(where: \.isNewline), !s.contains(" "),
              let u = URL(string: s), let scheme = u.scheme?.lowercased() else { return false }
        return (scheme == "http" || scheme == "https") && u.host != nil
    }

    private static func thumbnail(_ img: NSImage, maxSide: CGFloat) -> NSImage {
        let s = img.size
        guard s.width > 0, s.height > 0 else { return img }
        let k = min(1, maxSide / max(s.width, s.height))
        let size = NSSize(width: s.width * k, height: s.height * k)
        return NSImage(size: size, flipped: false) { rect in
            img.draw(in: rect)
            return true
        }
    }

    // MARK: Persistence (text, links, files)

    private func save() {
        // Images are kept only when pinned or read for text; their picture is
        // a small thumbnail (the full data is never saved).
        let stored = items.filter { $0.kind != .image || $0.pinned || $0.ocrText != nil }.map {
            Stored(id: $0.id, kind: $0.kind, text: $0.text, pinned: $0.pinned, date: $0.date,
                   source: $0.source, transcript: $0.isTranscript ? true : nil, pastedInto: $0.pastedInto,
                   key: $0.kind == .image ? $0.key : nil, ocrText: $0.ocrText,
                   thumbnail: $0.kind == .image ? $0.thumbnail.flatMap(Self.pngData) : nil)
        }
        if let data = try? JSONEncoder().encode(stored) {
            defaults.set(data, forKey: Self.defaultsKey)
        }
    }

    private func load() {
        guard let data = defaults.data(forKey: Self.defaultsKey),
              let stored = try? JSONDecoder().decode([Stored].self, from: data) else { return }
        let loaded = stored.map {
            let prefix = $0.kind == .file ? "f:" : "t:"
            return Item(id: $0.id, kind: $0.kind, text: $0.text, thumbnail: $0.thumbnail.flatMap { NSImage(data: $0) },
                        imageData: nil, pinned: $0.pinned, date: $0.date, key: $0.key ?? (prefix + $0.text),
                        source: $0.source, isTranscript: $0.transcript ?? false, pastedInto: $0.pastedInto,
                        ocrText: $0.ocrText)
        }
        // Pinned first (stable), whatever order an older save had.
        items = loaded.filter(\.pinned) + loaded.filter { !$0.pinned }
    }

    private static func pngData(_ image: NSImage) -> Data? {
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }
}
