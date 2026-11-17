import AppKit
import QuickLookThumbnailing

/// Files parked in the notch. Stores references (bookmarks), not copies, and
/// survives relaunches.
@MainActor
@Observable
final class ShelfStore {
    struct Item: Identifiable, Equatable {
        let url: URL
        var id: URL { url }
        var name: String { url.lastPathComponent }
    }

    private(set) var items: [Item] = []
    private(set) var thumbnails: [URL: NSImage] = [:]

    private static let defaultsKey = "shelf.bookmarks"
    private let defaults: UserDefaults
    private let makesThumbnails: Bool

    /// `defaults` is injectable for tests; `makesThumbnails: false` skips
    /// Quick Look so tests stay synchronous.
    init(defaults: UserDefaults = .standard, makesThumbnails: Bool = true) {
        self.defaults = defaults
        self.makesThumbnails = makesThumbnails
        load()
    }

    func add(_ urls: [URL]) {
        for url in urls where url.isFileURL && !items.contains(where: { $0.url == url }) {
            items.append(Item(url: url))
            makeThumbnail(for: url)
        }
        save()
    }

    func remove(_ item: Item) {
        items.removeAll { $0 == item }
        thumbnails[item.url] = nil
        save()
    }

    func clear() {
        items.removeAll()
        thumbnails.removeAll()
        save()
    }

    func open(_ item: Item) {
        NSWorkspace.shared.open(item.url)
    }

    func reveal(_ item: Item) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    func airDrop() {
        guard !items.isEmpty, let service = NSSharingService(named: .sendViaAirDrop) else { return }
        NSApp.activate()
        service.perform(withItems: items.map(\.url))
    }

    func image(for item: Item) -> NSImage {
        thumbnails[item.url] ?? NSWorkspace.shared.icon(forFile: item.url.path)
    }

    // MARK: Persistence

    private func save() {
        let bookmarks = items.compactMap { try? $0.url.bookmarkData() }
        defaults.set(bookmarks, forKey: Self.defaultsKey)
    }

    private func load() {
        let bookmarks = defaults.array(forKey: Self.defaultsKey) as? [Data] ?? []
        for data in bookmarks {
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale),
                  FileManager.default.fileExists(atPath: url.path) else { continue }
            items.append(Item(url: url))
            makeThumbnail(for: url)
        }
    }

    private func makeThumbnail(for url: URL) {
        guard makesThumbnails else { return }
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: 112, height: 112),
            scale: 2,
            representationTypes: .thumbnail
        )
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] representation, _ in
            guard let cgImage = representation?.cgImage else { return }
            Task { @MainActor in
                self?.thumbnails[url] = NSImage(cgImage: cgImage, size: .zero)
            }
        }
    }
}
