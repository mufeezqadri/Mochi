import CryptoKit
import Foundation
import Observation

/// Synced lyrics from LRCLIB (https://lrclib.net), cached on disk.
/// Adapted from Glance for Mac's Lyrics service (MIT), reshaped for Mochi.
@MainActor
@Observable
final class LyricsService {
    struct Line: Equatable, Sendable {
        let time: Double
        let text: String
    }

    private(set) var lines: [Line] = []
    private(set) var isLoading = false

    @ObservationIgnored private var currentKey = ""
    @ObservationIgnored private var task: Task<Void, Never>?

    private var cacheDir: URL? {
        guard let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let url = base.appendingPathComponent("Mochi/Lyrics", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// One cache entry per release: the same-title tracks on different albums
    /// have different lyrics.
    static func cacheKey(artist: String, title: String, album: String) -> String {
        SHA256.hash(data: Data("\(artist.lowercased())|\(title.lowercased())|\(album.lowercased())".utf8))
            .map { String(format: "%02x", $0) }.joined()
    }

    func clear() {
        task?.cancel()
        task = nil
        currentKey = ""
        lines = []
        isLoading = false
    }

    func trackChanged(title: String, artist: String, album: String, duration: Double, enabled: Bool) {
        guard enabled, !title.isEmpty, !artist.isEmpty else {
            if !lines.isEmpty || isLoading { clear() }
            else { currentKey = "" }
            return
        }
        let key = "\(artist)\u{1f}\(title)\u{1f}\(album)"
        guard key != currentKey else { return }
        currentKey = key
        lines = []
        task?.cancel()
        isLoading = true
        task = Task { [weak self] in
            // Duration can arrive slightly after metadata; wait briefly.
            try? await Task.sleep(for: .milliseconds(600))
            guard let self, !Task.isCancelled, self.currentKey == key else { return }
            let result = await self.fetch(artist: artist, title: title, album: album, duration: duration)
            guard !Task.isCancelled, self.currentKey == key else { return }
            self.lines = result
            self.isLoading = false
        }
    }

    /// Index of the line active at time `t` (seconds). Returns nil before first line.
    func index(at t: Double) -> Int? {
        guard !lines.isEmpty, t >= lines[0].time - 0.3 else { return nil }
        var lo = 0, hi = lines.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if lines[mid].time <= t + 0.3 { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }

    func currentLine(at t: Double) -> String? {
        guard let i = index(at: t) else { return nil }
        return lines[i].text
    }

    func nextLine(after t: Double) -> String? {
        guard let i = index(at: t) else { return lines.first?.text }
        let next = i + 1
        return next < lines.count ? lines[next].text : nil
    }

    private func fetch(artist: String, title: String, album: String, duration: Double) async -> [Line] {
        let hash = Self.cacheKey(artist: artist, title: title, album: album)
        if let cacheDir, let cached = try? String(contentsOf: cacheDir.appendingPathComponent(hash + ".lrc"), encoding: .utf8) {
            return Self.parse(cached)
        }

        var comps = URLComponents(string: "https://lrclib.net/api/get")!
        var items = [
            URLQueryItem(name: "artist_name", value: artist),
            URLQueryItem(name: "track_name", value: title),
        ]
        if !album.isEmpty { items.append(URLQueryItem(name: "album_name", value: album)) }
        if duration > 0 { items.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded())))) }
        comps.queryItems = items
        guard let url = comps.url else { return [] }

        var req = URLRequest(url: url, timeoutInterval: 10)
        req.setValue("Mochi/1.0 (macOS notch app; https://github.com/mufeezqadri/mochi)", forHTTPHeaderField: "User-Agent")
        let synced: String
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if status == 200, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                synced = obj["syncedLyrics"] as? String ?? ""
            } else if status == 404 {
                synced = ""
            } else {
                return []
            }
            // A 404 (or a track with no synced lyrics) must not poison every
            // later lookup for this song.
            if !synced.isEmpty, let cacheDir {
                try? synced.write(to: cacheDir.appendingPathComponent(hash + ".lrc"), atomically: true, encoding: .utf8)
            }
        } catch {
            return []
        }
        return Self.parse(synced)
    }

    static func parse(_ lrc: String) -> [Line] {
        var out: [Line] = []
        for raw in lrc.split(whereSeparator: \.isNewline) {
            var rest = Substring(raw)
            var stamps: [Double] = []
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                let parts = tag.split(separator: ":")
                if parts.count == 2, let m = Double(parts[0]), let s = Double(parts[1]) {
                    stamps.append(m * 60 + s)
                }
                rest = rest[rest.index(after: close)...]
            }
            let text = rest.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { continue }
            for t in stamps { out.append(Line(time: t, text: text)) }
        }
        return out.sorted { $0.time < $1.time }
    }
}
