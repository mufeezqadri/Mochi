import AppKit
import Foundation
import Testing
@testable import Mochi

// MARK: - Adapter stream parsing

@Suite("MediaRemote adapter stream parsing")
struct MediaRemoteParsingTests {
    static func line(_ json: String) -> Data { Data(json.utf8) }

    /// Recorded from `mediaremote-adapter.pl … stream --micros` (artwork shortened).
    static let fullPayload = line("""
    {"type":"data","diff":false,"payload":{"bundleIdentifier":"com.apple.WebKit.GPU","parentApplicationBundleIdentifier":"com.apple.Safari","title":"Lo-fi beats","artist":"Some Channel","album":"","playing":true,"durationMicros":215000000,"elapsedTimeMicros":12500000,"timestampEpochMicros":1763400000000000,"playbackRate":1,"artworkData":"iVBORw0KGgo="}}
    """)

    @Test("A full payload sets every field, converting micros")
    func full() throws {
        let u = try #require(MediaRemoteUpdate.parse(Self.fullPayload))
        #expect(u.bundleID.applied(to: nil) == "com.apple.WebKit.GPU")
        #expect(u.parentBundleID.applied(to: nil) == "com.apple.Safari")
        #expect(u.title.applied(to: nil) == "Lo-fi beats")
        #expect(u.artist.applied(to: nil) == "Some Channel")
        #expect(u.album.applied(to: nil) == "")
        #expect(u.playing.applied(to: nil) == true)
        #expect(u.duration.applied(to: nil) == 215)
        #expect(u.elapsed.applied(to: nil) == 12.5)
        #expect(u.timestamp.applied(to: nil) == Date(timeIntervalSince1970: 1_763_400_000))
        #expect(u.playbackRate.applied(to: nil) == 1)
        #expect(u.artwork.applied(to: nil) == Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]))
    }

    @Test("In a full payload, absent keys are cleared")
    func fullAbsentClears() throws {
        let u = try #require(MediaRemoteUpdate.parse(Self.line(#"{"type":"data","diff":false,"payload":{"title":"X"}}"#)))
        #expect(u.title.applied(to: "old") == "X")
        #expect(u.artist.applied(to: "old") == nil)
        #expect(!u.artist.isKeep)
        #expect(u.artwork.applied(to: Data([1])) == nil)
    }

    @Test("In a diff, absent keys are kept and null keys are cleared")
    func diff() throws {
        let u = try #require(MediaRemoteUpdate.parse(Self.line(#"{"type":"data","diff":true,"payload":{"playing":false,"artist":null}}"#)))
        #expect(u.playing.applied(to: true) == false)
        #expect(u.artist.applied(to: "old") == nil)
        #expect(u.title.isKeep)
        #expect(u.title.applied(to: "kept") == "kept")
        #expect(u.artwork.isKeep)
    }

    @Test("A missing diff flag means a full payload")
    func missingDiffFlag() throws {
        let u = try #require(MediaRemoteUpdate.parse(Self.line(#"{"type":"data","payload":{}}"#)))
        #expect(u.title.applied(to: "old") == nil)
    }

    @Test("Wrong value types clear the field rather than crash")
    func wrongTypes() throws {
        let u = try #require(MediaRemoteUpdate.parse(Self.line(#"{"type":"data","diff":true,"payload":{"title":5,"durationMicros":"long","playing":"yes"}}"#)))
        #expect(u.title.applied(to: "old") == nil)
        #expect(u.duration.applied(to: 3) == nil)
        #expect(u.playing.applied(to: true) == nil)
    }

    @Test("Non-data and malformed lines are rejected", arguments: [
        #"{"type":"error","message":"boom"}"#, #"{"type":"data"}"#, #"{"type":"data","payload":[]}"#,
        "not json", "", "[1,2,3]", #"{"type":"data","payload":null}"#,
    ])
    func rejects(json: String) {
        #expect(MediaRemoteUpdate.parse(Self.line(json)) == nil)
    }

    @Test("The initial empty payload clears everything")
    func initialEmpty() throws {
        let u = try #require(MediaRemoteUpdate.parse(Self.line(#"{"type":"data","diff":false,"payload":{}}"#)))
        #expect(u.bundleID.applied(to: "x") == nil)
        #expect(u.title.applied(to: "x") == nil)
    }

    @Test("MediaPatch applies keep / clear / set")
    func patch() {
        #expect(MediaPatch<Int>.keep.applied(to: 3) == 3)
        #expect(MediaPatch<Int>.keep.applied(to: nil) == nil)
        #expect(MediaPatch<Int>.clear.applied(to: 3) == nil)
        #expect(MediaPatch<Int>.set(7).applied(to: 3) == 7)
        #expect(MediaPatch<Int>.keep.isKeep)
        #expect(!MediaPatch<Int>.clear.isKeep)
    }
}

@Suite("Line splitter")
struct LineSplitterTests {
    @Test("Splits on newlines, buffers partial lines across chunks, drops empty lines")
    func splits() {
        let s = LineSplitter()
        #expect(s.append(Data("{\"a\":1}\n{\"b\"".utf8)) == [Data("{\"a\":1}".utf8)])
        #expect(s.append(Data(":2}\n\n\n".utf8)) == [Data("{\"b\":2}".utf8)])
        #expect(s.append(Data("x\ny\nz".utf8)) == [Data("x".utf8), Data("y".utf8)])
        #expect(s.append(Data("\n".utf8)) == [Data("z".utf8)])
        #expect(s.append(Data()).isEmpty)
    }
}

// MARK: - AppleScript fallback parsing

@Suite("AppleScript output parsing")
struct AppleScriptParsingTests {
    static func result(_ text: String?, denied: Bool = false) -> AppleScriptRunner.Result {
        AppleScriptRunner.Result(text: text, data: nil, denied: denied)
    }

    @Test("Music: seven lines become a snapshot (ms → s, id prefixed)")
    func music() throws {
        let output = ["playing", "Song", "Artist", "Album", "245000", "61500", "ABCDEF0123"].joined(separator: "\n")
        guard case .playing(let s) = AppleScriptPlayer.music.parseState(Self.result(output)) else {
            Issue.record("expected .playing"); return
        }
        #expect(s.isPlaying)
        #expect(s.track == TrackInfo(id: "com.apple.Music:ABCDEF0123", title: "Song", artist: "Artist",
                                     album: "Album", duration: 245))
        #expect(s.position == 61.5)
    }

    @Test("Spotify: paused state and its own id prefix")
    func spotifyPaused() {
        let output = ["paused", "T", "A", "B", "1000", "0", "spotify:track:xyz"].joined(separator: "\n")
        guard case .playing(let s) = AppleScriptPlayer.spotify.parseState(Self.result(output)) else {
            Issue.record("expected .playing"); return
        }
        #expect(!s.isPlaying)
        #expect(s.track.id == "com.spotify.client:spotify:track:xyz")
        #expect(s.track.duration == 1)
    }

    @Test("Unparseable numbers fall back to 0")
    func badNumbers() {
        let output = ["playing", "T", "A", "B", "missing value", "", "id"].joined(separator: "\n")
        guard case .playing(let s) = AppleScriptPlayer.music.parseState(Self.result(output)) else {
            Issue.record("expected .playing"); return
        }
        #expect(s.track.duration == 0)
        #expect(s.position == 0)
    }

    @Test("\"stopped\" and short output read as stopped", arguments: ["stopped", "playing\nonly two", ""])
    func stopped(output: String) {
        guard case .stopped = AppleScriptPlayer.music.parseState(Self.result(output)) else {
            Issue.record("expected .stopped"); return
        }
    }

    @Test("No output is unavailable, carrying the Automation denial")
    func unavailable() {
        guard case .unavailable(let denied) = AppleScriptPlayer.music.parseState(Self.result(nil, denied: true)), denied else {
            Issue.record("expected .unavailable(denied: true)"); return
        }
        guard case .unavailable(let notDenied) = AppleScriptPlayer.spotify.parseState(Self.result(nil)), !notDenied else {
            Issue.record("expected .unavailable(denied: false)"); return
        }
    }

    @Test("Players map to their sources and notifications")
    func players() {
        #expect(AppleScriptPlayer.music.source == .music)
        #expect(AppleScriptPlayer.spotify.source == .spotify)
        #expect(AppleScriptPlayer.music.notificationName.rawValue == "com.apple.Music.playerInfo")
        #expect(AppleScriptPlayer.spotify.notificationName.rawValue == "com.spotify.client.PlaybackStateChanged")
    }
}

// MARK: - MediaSource

@Suite("MediaSource")
struct MediaSourceTests {
    @Test("A parent equal to the bundle id is dropped")
    func parentSameAsBundle() {
        let s = MediaSource(bundleID: "com.example.player", parentBundleID: "com.example.player", name: "P")
        #expect(s.parentBundleID == nil)
        #expect(s.appBundleID == "com.example.player")
    }

    @Test("Helper processes resolve to their parent app")
    func helper() {
        let s = MediaSource(bundleID: "com.apple.WebKit.GPU", parentBundleID: "com.apple.Safari", name: "Safari")
        #expect(s.appBundleID == "com.apple.Safari")
        #expect(s.id == "com.apple.WebKit.GPU")
        #expect(s.rawValue == "com.apple.WebKit.GPU")
    }

    @Test("Unknown apps are named after the last bundle id component")
    func unknownName() {
        let s = MediaSource(bundleID: "org.notch-tests.nonexistent.CoolPlayer")
        #expect(s.name == "CoolPlayer")
        #expect(s.scriptName == "CoolPlayer")
    }

    @Test("Well-known players and compatibility shims")
    func wellKnown() {
        #expect(MediaSource.music.name == "Music")
        #expect(MediaSource.spotify.bundleID == "com.spotify.client")
        #expect(MediaSource.launchable == [.music, .spotify])
        #expect(MediaSource.allCases == MediaSource.launchable)
    }
}

// MARK: - NowPlayingService

/// Builds a full (non-diff) adapter update.
func remoteUpdate(
    bundle: String? = "com.example.player", parent: String? = nil, title: String? = "Song",
    artist: String? = "Artist", album: String? = "Album", playing: Bool? = true,
    duration: Double? = 200, elapsed: Double? = nil, timestamp: Date? = nil, rate: Double? = nil
) -> MediaRemoteUpdate {
    func p<T>(_ v: T?) -> MediaPatch<T> { v.map { .set($0) } ?? .clear }
    return MediaRemoteUpdate(
        bundleID: p(bundle), parentBundleID: p(parent), title: p(title), artist: p(artist), album: p(album),
        playing: p(playing), duration: p(duration), elapsed: p(elapsed), timestamp: p(timestamp),
        playbackRate: p(rate), artwork: .keep
    )
}

/// A diff that only touches the given fields.
func remoteDiff(playing: Bool? = nil, elapsed: Double? = nil, timestamp: Date? = nil, title: String? = nil) -> MediaRemoteUpdate {
    MediaRemoteUpdate(
        bundleID: .keep, parentBundleID: .keep, title: title.map { .set($0) } ?? .keep, artist: .keep, album: .keep,
        playing: playing.map { .set($0) } ?? .keep, duration: .keep,
        elapsed: elapsed.map { .set($0) } ?? .keep, timestamp: timestamp.map { .set($0) } ?? .keep,
        playbackRate: .keep, artwork: .keep
    )
}

@MainActor
func makeHermeticNowPlaying(locate: @escaping @MainActor () -> MediaRemoteAdapter.Location? = { nil }) -> NowPlayingService {
    // No AppleScript players: nothing here can ever talk to Music or Spotify.
    NowPlayingService(locateAdapter: locate, players: [], loadArtwork: { _ in nil })
}

@Suite("NowPlayingService · universal path")
@MainActor
struct NowPlayingUniversalTests {
    let service: NowPlayingService
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    init() {
        service = makeHermeticNowPlaying()
        service.backend = .universal
        service.trackChangeDelay = .milliseconds(20)
    }

    @Test("A full update publishes source, track and play state")
    func publishes() {
        service.apply(remoteUpdate(bundle: "com.apple.WebKit.GPU", parent: "com.apple.Safari", title: "Video"))
        #expect(service.track?.title == "Video")
        #expect(service.track?.artist == "Artist")
        #expect(service.track?.duration == 200)
        #expect(service.source?.bundleID == "com.apple.WebKit.GPU")
        #expect(service.source?.appBundleID == "com.apple.Safari")
        #expect(service.isPlaying)
        #expect(service.isUniversal)
    }

    @Test("Diffs keep unmentioned fields")
    func diffsKeep() {
        service.apply(remoteUpdate(title: "Keep me"))
        service.apply(remoteDiff(playing: false))
        #expect(service.track?.title == "Keep me")
        #expect(!service.isPlaying)
    }

    @Test("No bundle or an empty title clears the state", arguments: [
        remoteUpdate(bundle: nil), remoteUpdate(title: ""), remoteUpdate(title: nil),
    ])
    func clears(update: MediaRemoteUpdate) {
        service.apply(remoteUpdate())
        #expect(service.track != nil)
        service.apply(update)
        #expect(service.track == nil)
        #expect(service.source == nil)
        #expect(!service.isPlaying)
    }

    @Test("Updates are ignored on the AppleScript backend")
    func ignoredOnFallback() {
        service.backend = .appleScript
        service.apply(remoteUpdate())
        #expect(service.track == nil)
    }

    @Test("Negative durations read as unknown (0)")
    func negativeDuration() {
        service.apply(remoteUpdate(duration: -5))
        #expect(service.track?.duration == 0)
    }

    @Test("position(at:) extrapolates from the reported anchor while playing")
    func extrapolates() {
        service.apply(remoteUpdate(elapsed: 30, timestamp: t0))
        #expect(service.position(at: t0) == 30)
        #expect(service.position(at: t0.addingTimeInterval(10)) == 40)
        // Clamped to the duration.
        #expect(service.position(at: t0.addingTimeInterval(1_000)) == 200)
    }

    @Test("position(at:) honours the playback rate")
    func rate() {
        service.apply(remoteUpdate(elapsed: 10, timestamp: t0, rate: 2))
        #expect(service.position(at: t0.addingTimeInterval(5)) == 20)
        // A zero/negative rate falls back to 1.
        service.apply(remoteUpdate(elapsed: 10, timestamp: t0, rate: 0))
        #expect(service.position(at: t0.addingTimeInterval(5)) == 15)
    }

    @Test("position(at:) is frozen while paused")
    func paused() {
        service.apply(remoteUpdate(playing: false, elapsed: 42, timestamp: t0))
        #expect(service.position(at: t0.addingTimeInterval(100)) == 42)
    }

    @Test("Unknown duration (live) is not clamped; no track is 0")
    func live() {
        #expect(service.position(at: t0) == 0)
        service.apply(remoteUpdate(duration: 0, elapsed: 500, timestamp: t0))
        #expect(service.position(at: t0.addingTimeInterval(10)) == 510)
    }

    @Test("Never negative")
    func neverNegative() {
        service.apply(remoteUpdate(elapsed: 5, timestamp: t0))
        #expect(service.position(at: t0.addingTimeInterval(-60)) == 0)
    }

    @Test("A new track without timing restarts at 0")
    func newTrackRestarts() {
        service.apply(remoteUpdate(title: "A", elapsed: 90, timestamp: t0))
        service.apply(remoteDiff(title: "B"))
        #expect(service.position(at: .now) < 1)
    }

    @Test("seek ignores tracks without a duration, clamps fractions")
    func seek() {
        service.apply(remoteUpdate(duration: 0, elapsed: 7, timestamp: t0))
        service.seek(toFraction: 0.5)
        #expect(service.position(at: t0) == 7)
    }

    @Test("onTrackChange fires once per new track, with its id")
    func trackChange() async {
        var ids: [String] = []
        service.onTrackChange = { ids.append($0) }
        service.apply(remoteUpdate(title: "One"))
        #expect(await waitUntil { ids.count == 1 })
        let first = service.track!.id
        #expect(ids == [first])

        // Same track: position/play-state updates are not changes.
        service.apply(remoteDiff(playing: false))
        service.apply(remoteDiff(playing: true, elapsed: 20, timestamp: t0))
        try? await Task.sleep(for: .milliseconds(80))
        #expect(ids.count == 1)

        service.apply(remoteUpdate(title: "Two"))
        #expect(await waitUntil { ids.count == 2 })
        #expect(ids.last == service.track?.id)
        #expect(ids[0] != ids[1])
    }

    @Test("A burst of metadata is one announcement for the final track")
    func coalesces() async {
        var ids: [String] = []
        service.onTrackChange = { ids.append($0) }
        service.apply(remoteUpdate(title: "Partial", artist: nil, album: nil))
        service.apply(remoteDiff(title: "Final"))
        #expect(await waitUntil { !ids.isEmpty })
        try? await Task.sleep(for: .milliseconds(80))
        #expect(ids == [service.track!.id])
        #expect(service.track?.title == "Final")
    }

    @Test("Stopping playback (media gone) is not a track change")
    func stopIsSilent() async {
        var ids: [String] = []
        service.apply(remoteUpdate())
        service.onTrackChange = { ids.append($0) }
        service.apply(remoteUpdate(bundle: nil, title: nil))
        try? await Task.sleep(for: .milliseconds(80))
        #expect(ids.isEmpty)
    }

    @Test("Tracks already playing at launch are not announced")
    func launchQuiet() async {
        let service = makeHermeticNowPlaying()
        service.trackChangeDelay = .milliseconds(10)
        service.start() // no adapter → AppleScript backend, no players
        defer { service.stop() }
        service.backend = .universal
        var ids: [String] = []
        service.onTrackChange = { ids.append($0) }
        service.apply(remoteUpdate())
        try? await Task.sleep(for: .milliseconds(80))
        #expect(ids.isEmpty)
    }

    @Test("Artwork patches set and clear the picture and its accent")
    func artwork() throws {
        let image = solidImage(0xC04040)
        let tiff = try #require(image.tiffRepresentation)
        var update = remoteUpdate()
        update.artwork = .set(tiff)
        service.apply(update)
        #expect(service.artwork != nil)
        #expect(service.artworkAccent != nil)

        var keep = remoteDiff(playing: false)
        keep.artwork = .keep
        service.apply(keep)
        #expect(service.artwork != nil)

        var clear = remoteDiff()
        clear.artwork = .clear
        service.apply(clear)
        #expect(service.artwork == nil)
        #expect(service.artworkAccent == nil)
    }
}

@Suite("NowPlayingService · AppleScript fallback")
@MainActor
struct NowPlayingAppleScriptTests {
    let service = makeHermeticNowPlaying()

    static func snapshot(_ title: String, playing: Bool, position: Double = 0, id: String? = nil) -> AppleScriptPlayer.State {
        .playing(.init(isPlaying: playing,
                       track: TrackInfo(id: id ?? title, title: title, artist: "A", album: "B", duration: 100),
                       position: position))
    }

    @Test("A playing snapshot is published")
    func publishes() {
        service.apply(Self.snapshot("Song", playing: true, position: 12), from: .spotify)
        #expect(service.source == .spotify)
        #expect(service.track?.title == "Song")
        #expect(service.isPlaying)
        #expect(!service.isUniversal)
        #expect(abs(service.position(at: .now) - 12) < 0.5)
    }

    @Test("A paused player does not steal focus from one that is playing")
    func pausedDoesNotSteal() {
        service.apply(Self.snapshot("Playing on Spotify", playing: true), from: .spotify)
        service.apply(Self.snapshot("Paused in Music", playing: false), from: .music)
        #expect(service.source == .spotify)
        #expect(service.track?.title == "Playing on Spotify")
        #expect(service.isPlaying)
    }

    @Test("A player that starts playing does take over")
    func playingTakesOver() {
        service.apply(Self.snapshot("Spotify", playing: true), from: .spotify)
        service.apply(Self.snapshot("Music", playing: true), from: .music)
        #expect(service.source == .music)
        #expect(service.track?.title == "Music")
    }

    @Test("A paused player can take over when nothing is playing")
    func pausedTakesOverWhenIdle() {
        service.apply(Self.snapshot("Spotify", playing: false), from: .spotify)
        service.apply(Self.snapshot("Music", playing: false), from: .music)
        #expect(service.source == .music)
    }

    @Test("The current player pausing updates in place")
    func samePlayerPauses() {
        service.apply(Self.snapshot("Song", playing: true), from: .spotify)
        service.apply(Self.snapshot("Song", playing: false, position: 30), from: .spotify)
        #expect(!service.isPlaying)
        #expect(service.position(at: .now.addingTimeInterval(100)) == 30)
    }

    @Test("Stopped clears only when it comes from the current player")
    func stopped() {
        service.apply(Self.snapshot("Song", playing: true), from: .spotify)
        service.apply(.stopped, from: .music)
        #expect(service.track != nil)
        service.apply(.stopped, from: .spotify)
        #expect(service.track == nil)
        #expect(service.source == nil)
    }

    @Test("Automation denial is surfaced and cleared by the next good read")
    func denied() {
        service.apply(.unavailable(denied: true), from: .music)
        #expect(service.automationDenied)
        service.apply(Self.snapshot("Song", playing: true), from: .music)
        #expect(!service.automationDenied)
    }

    @Test("Track changes are announced on the fallback too")
    func trackChange() async {
        service.trackChangeDelay = .milliseconds(10)
        var ids: [String] = []
        service.onTrackChange = { ids.append($0) }
        service.apply(Self.snapshot("One", playing: true, id: "1"), from: .music)
        service.apply(Self.snapshot("One", playing: true, position: 5, id: "1"), from: .music)
        #expect(await waitUntil { ids == ["1"] })
        service.apply(Self.snapshot("Two", playing: true, id: "2"), from: .music)
        #expect(await waitUntil { ids == ["1", "2"] })
    }

    @Test("refreshAll is a no-op on the universal path")
    func refreshUniversal() {
        service.backend = .universal
        service.refreshAll()
        #expect(service.track == nil)
    }
}

@Suite("NowPlayingService · backend selection", .serialized)
@MainActor
struct NowPlayingBackendTests {
    @Test("Without an adapter the service uses the AppleScript fallback")
    func noAdapter() {
        let service = makeHermeticNowPlaying()
        service.start()
        defer { service.stop() }
        #expect(service.backend == .appleScript)
        #expect(!service.isUniversal)
    }

    /// A stand-in adapter: perl runs our script instead of the real one.
    static func fakeAdapter(_ perl: String) throws -> (MediaRemoteAdapter.Location, URL) {
        let dir = try makeTemporaryDirectory()
        let script = dir.appendingPathComponent("fake-adapter.pl")
        try perl.write(to: script, atomically: true, encoding: .utf8)
        return (MediaRemoteAdapter.Location(script: script, framework: dir), dir)
    }

    @Test("A helper that exits with an error falls back to AppleScript")
    func failingAdapter() async throws {
        let (location, dir) = try Self.fakeAdapter("exit 3;\n")
        defer { removeTemporaryDirectory(dir) }
        let service = makeHermeticNowPlaying(locate: { location })
        service.start()
        defer { service.stop() }
        #expect(service.backend == .universal)
        #expect(await waitUntil(timeout: 3) { service.backend == .appleScript })
        #expect(service.track == nil)
    }

    @Test("A streaming helper's lines reach the service end to end")
    func streamEndToEnd() async throws {
        let (location, dir) = try Self.fakeAdapter(#"""
        $| = 1;
        print '{"type":"data","diff":false,"payload":{}}' . "\n";
        print '{"type":"data","diff":true,"payload":{"bundleIdentifier":"com.example.player","title":"Streamed","artist":"Perl","playing":true,"durationMicros":60000000}}' . "\n";
        sleep 5;
        """#)
        defer { removeTemporaryDirectory(dir) }
        let service = makeHermeticNowPlaying(locate: { location })
        service.start()
        defer { service.stop() }
        #expect(await waitUntil(timeout: 3) { service.track?.title == "Streamed" })
        #expect(service.track?.artist == "Perl")
        #expect(service.track?.duration == 60)
        #expect(service.isPlaying)
        #expect(service.backend == .universal)
    }
}

@Suite("NowPlayingService · backend diagnostics")
@MainActor
struct NowPlayingDiagnosticsTests {
    @Test("A missing adapter records why the fallback is active")
    func missingAdapter() {
        let service = makeHermeticNowPlaying()
        service.start()
        defer { service.stop() }
        #expect(service.backend == .appleScript)
        #expect(service.fallbackReason == .adapterMissing)
        #expect(service.backendDiagnostic.contains("Music and Spotify only"))
        #expect(service.backendDiagnostic.contains("isn't available"))
    }

    @Test("A failure and a blind adapter keep distinct reasons")
    func reasons() {
        let service = makeHermeticNowPlaying()
        service.backend = .universal
        service.fallBackToAppleScript(.adapterWentBlind)
        #expect(service.fallbackReason == .adapterWentBlind)
        #expect(service.backendDiagnostic.contains("stopped reporting"))

        service.backend = .universal
        service.fallBackToAppleScript(.adapterFailed)
        #expect(service.fallbackReason == .adapterFailed)
        #expect(service.backendDiagnostic.contains("failed to start"))
    }

    @Test("The universal path reads as healthy")
    func universal() {
        let service = makeHermeticNowPlaying()
        service.backend = .universal
        #expect(service.backendDiagnostic == "MediaRemote adapter (any app).")
    }
}
