import AppKit
import SwiftUI

struct TrackInfo: Equatable, Sendable {
    /// Changes whenever the track does. Opaque; only compare it.
    var id: String
    var title: String
    var artist: String
    var album: String
    /// Seconds. 0 when unknown (live streams, some web players).
    var duration: Double
}

/// What is playing on this Mac, from any app.
///
/// Primary path: the bundled MediaRemote adapter, a streaming helper that
/// reports whatever macOS itself considers "now playing" (browsers, YouTube,
/// Podcasts, any player) and needs no permission. If the adapter is missing,
/// fails to start, exits, or turns out to be blind after a macOS update, the
/// service quietly switches to the AppleScript path (Music and Spotify) for
/// the rest of the session. Both paths are event-driven: nothing polls.
@MainActor
@Observable
final class NowPlayingService {
    enum Backend: Sendable, Equatable {
        /// MediaRemote adapter: any app.
        case universal
        /// AppleScript fallback: Music and Spotify only.
        case appleScript
    }

    /// Why the universal path isn't in use. Reports use it, and the
    /// Diagnostics menu shows it.
    enum FallbackReason: Sendable, Equatable {
        /// No bundled adapter (or no Perl): this build can't use it.
        case adapterMissing
        /// The helper failed to start or exited with an error.
        case adapterFailed
        /// The helper started but stopped reporting while a player played;
        /// a macOS update has probably broken it.
        case adapterWentBlind

        var detail: String {
            switch self {
            case .adapterMissing: "The MediaRemote adapter isn't available in this build."
            case .adapterFailed: "The MediaRemote adapter failed to start or stopped."
            case .adapterWentBlind: "The MediaRemote adapter stopped reporting, so this macOS version may have broken it."
            }
        }
    }

    private(set) var source: MediaSource?
    private(set) var track: TrackInfo?
    private(set) var isPlaying = false {
        didSet { if isPlaying != oldValue { onPlayingChange?(isPlaying) } }
    }
    /// Called when playback starts or stops.
    @ObservationIgnored var onPlayingChange: ((Bool) -> Void)?
    private(set) var artwork: NSImage?
    private(set) var artworkAccent: Accent?
    /// Set when macOS refused Automation access (user must allow it in
    /// Settings). Only ever true on the AppleScript fallback.
    private(set) var automationDenied = false
    /// Which path is feeding the service right now. Settable inside the
    /// module only so tests can drive the universal path without a helper.
    var backend: Backend = .appleScript
    /// Set when Mochi had to fall back (or started) on the AppleScript path.
    private(set) var fallbackReason: FallbackReason?

    /// True when media from any app is shown (not just Music and Spotify).
    var isUniversal: Bool { backend == .universal }

    /// One line for diagnostics: the active backend and, on the fallback,
    /// why it is in use.
    var backendDiagnostic: String {
        switch backend {
        case .universal:
            return "MediaRemote adapter (any app)."
        case .appleScript:
            let coverage = "AppleScript fallback (Music and Spotify only)."
            guard let fallbackReason else { return coverage }
            return coverage + " " + fallbackReason.detail
        }
    }

    /// Called with the new `track.id` when a different track starts (not for
    /// what was already playing at launch, and not when playback just stops).
    /// Coalesced, so a burst of metadata updates yields one call.
    @ObservationIgnored var onTrackChange: ((String) -> Void)?

    @ObservationIgnored private var adapter: MediaRemoteAdapter?
    @ObservationIgnored private var remote = RemoteState()
    @ObservationIgnored private var anchorPosition: Double = 0
    @ObservationIgnored private var anchorDate = Date()
    @ObservationIgnored private var playbackRate: Double = 1
    @ObservationIgnored private var artworkTrackID: String?
    @ObservationIgnored private var scriptPlayer: AppleScriptPlayer?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var started = false
    @ObservationIgnored private var quietUntil = Date.distantPast
    @ObservationIgnored private var trackChangeTask: Task<Void, Never>?
    @ObservationIgnored private var reconcileTask: Task<Void, Never>?
    @ObservationIgnored private var blindCheckTask: Task<Void, Never>?

    // Injectable seams (tests). Defaults are the real system.
    @ObservationIgnored private let locateAdapter: @MainActor () -> MediaRemoteAdapter.Location?
    @ObservationIgnored private let players: [AppleScriptPlayer]
    @ObservationIgnored private let loadArtwork: @Sendable (AppleScriptPlayer) async -> Data?
    /// Coalescing window for `onTrackChange`.
    @ObservationIgnored var trackChangeDelay: Duration = .milliseconds(250)
    /// Launch quiet period during which track changes are not announced.
    @ObservationIgnored var launchQuietPeriod: TimeInterval = 2

    init(
        locateAdapter: @escaping @MainActor () -> MediaRemoteAdapter.Location? = { MediaRemoteAdapter.locate() },
        players: [AppleScriptPlayer] = AppleScriptPlayer.allCases,
        loadArtwork: @escaping @Sendable (AppleScriptPlayer) async -> Data? = { await $0.artworkData() }
    ) {
        self.locateAdapter = locateAdapter
        self.players = players
        self.loadArtwork = loadArtwork
    }

    // MARK: Lifecycle

    func start() {
        guard !started else { return }
        started = true
        // Whatever is already playing at launch is not a "track change".
        quietUntil = Date().addingTimeInterval(launchQuietPeriod)

        // Music and Spotify announce state changes for free. On the
        // AppleScript path these drive everything; on the universal path they
        // only serve as a cross-check that the adapter can still see.
        for player in players {
            let token = DistributedNotificationCenter.default().addObserver(
                forName: player.notificationName, object: nil, queue: .main
            ) { [weak self] note in
                let state = note.userInfo?["Player State"] as? String
                MainActor.assumeIsolated { self?.playerAnnounced(player, state: state) }
            }
            observers.append(token)
        }

        let terminated = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let bundleID = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated {
                guard let self, self.backend == .appleScript,
                      let bundleID, bundleID == self.scriptPlayer?.source.bundleID else { return }
                self.clear()
            }
        }
        observers.append(terminated)

        if let location = locateAdapter() {
            let adapter = MediaRemoteAdapter(location: location)
            adapter.onUpdate = { [weak self] in self?.apply($0) }
            adapter.onFailure = { [weak self] in self?.fallBackToAppleScript(.adapterFailed) }
            self.adapter = adapter
            backend = .universal
            fallbackReason = nil
            adapter.start()
        } else {
            fallbackReason = .adapterMissing
            refreshAll()
        }
    }

    /// Stops the helper process and all observation. Called automatically on
    /// quit; only needed when tearing the service down earlier.
    func stop() {
        adapter?.stop()
        adapter = nil
        observers.forEach {
            DistributedNotificationCenter.default().removeObserver($0)
            NSWorkspace.shared.notificationCenter.removeObserver($0)
        }
        observers.removeAll()
        [trackChangeTask, reconcileTask, blindCheckTask].forEach { $0?.cancel() }
        started = false
    }

    /// Re-reads the current state. A no-op on the universal path, where the
    /// stream is always current.
    func refreshAll() {
        guard backend == .appleScript else { return }
        for player in players where player.isRunning { refresh(player) }
    }

    /// Playback position in seconds at `date`, extrapolated from the last
    /// report, so no timer is needed to keep it moving.
    func position(at date: Date) -> Double {
        guard let track else { return 0 }
        let elapsed = isPlaying ? date.timeIntervalSince(anchorDate) * playbackRate : 0
        let position = max(anchorPosition + elapsed, 0)
        return track.duration > 0 ? min(position, track.duration) : position
    }

    // MARK: Controls

    func togglePlayPause() {
        anchor(position(at: .now))
        isPlaying.toggle()
        if let adapter, backend == .universal {
            adapter.send(.togglePlayPause)
            reconcileSoon()
        } else {
            sendScript("playpause")
        }
    }

    func next() {
        if let adapter, backend == .universal { adapter.send(.nextTrack) } else { sendScript("next track") }
    }

    func previous() {
        if let adapter, backend == .universal { adapter.send(.previousTrack) } else { sendScript("previous track") }
    }

    func seek(toFraction fraction: Double) {
        guard let track, track.duration > 0 else { return }
        let seconds = min(max(fraction, 0), 1) * track.duration
        anchor(seconds)
        if let adapter, backend == .universal {
            adapter.seek(to: seconds)
        } else {
            sendScript("set player position to \(seconds)")
        }
    }

    /// Brings the app that is playing to the front (Music when idle).
    func openSource() {
        (source ?? .music).open()
    }

    static func open(_ app: MediaSource) {
        app.open()
    }

    // MARK: Universal path (MediaRemote adapter)

    /// The adapter's view of the world, rebuilt from its diffs.
    private struct RemoteState {
        var bundleID: String?
        var parentBundleID: String?
        var title: String?
        var artist: String?
        var album: String?
        var playing: Bool?
        var duration: Double?
        var elapsed: Double?
        var timestamp: Date?
        var playbackRate: Double?

        var hasMedia: Bool { bundleID != nil && !(title ?? "").isEmpty }
    }

    func apply(_ update: MediaRemoteUpdate) {
        guard backend == .universal else { return }
        remote.bundleID = update.bundleID.applied(to: remote.bundleID)
        remote.parentBundleID = update.parentBundleID.applied(to: remote.parentBundleID)
        remote.title = update.title.applied(to: remote.title)
        remote.artist = update.artist.applied(to: remote.artist)
        remote.album = update.album.applied(to: remote.album)
        remote.playing = update.playing.applied(to: remote.playing)
        remote.duration = update.duration.applied(to: remote.duration)
        remote.elapsed = update.elapsed.applied(to: remote.elapsed)
        remote.timestamp = update.timestamp.applied(to: remote.timestamp)
        remote.playbackRate = update.playbackRate.applied(to: remote.playbackRate)

        let timeReported = !update.elapsed.isKeep || !update.timestamp.isKeep
        publishRemote(timeReported: timeReported)

        guard let id = track?.id else { return }
        switch update.artwork {
        case .keep:
            break // same picture as before (often: next track, same album)
        case .clear:
            setArtwork(nil, for: id)
        case .set(let data):
            setArtwork(NSImage(data: data), for: id)
        }
    }

    private func publishRemote(timeReported: Bool) {
        guard remote.hasMedia, let bundleID = remote.bundleID, let title = remote.title else {
            if track != nil || source != nil { clear() }
            return
        }
        if source?.bundleID != bundleID || source?.parentBundleID != remote.parentBundleID {
            source = MediaSource(bundleID: bundleID, parentBundleID: remote.parentBundleID)
        }

        let artist = remote.artist ?? ""
        let album = remote.album ?? ""
        let info = TrackInfo(
            id: [bundleID, title, artist, album].joined(separator: "\u{1F}"),
            title: title,
            artist: artist,
            album: album,
            duration: max(remote.duration ?? 0, 0)
        )
        let trackChanged = track?.id != info.id
        let playing = remote.playing ?? false

        if timeReported {
            anchorPosition = max(remote.elapsed ?? 0, 0)
            anchorDate = remote.timestamp ?? .now
        } else if trackChanged {
            anchor(0)
        } else if playing != isPlaying {
            anchor(position(at: .now)) // freeze or resume from where we are
        }
        let rate = remote.playbackRate ?? 1
        playbackRate = rate > 0 ? rate : 1

        if track != info { track = info }
        if isPlaying != playing { isPlaying = playing }
        if trackChanged { announceTrackChange(info.id) }
    }

    /// A control was sent optimistically. If the player ignored it, settle
    /// back on what the system actually reports.
    private func reconcileSoon() {
        reconcileTask?.cancel()
        reconcileTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled, let self, self.backend == .universal else { return }
            self.publishRemote(timeReported: false)
        }
    }

    /// Music or Spotify says it is playing. If the adapter still reports
    /// nothing a few seconds later, it has gone blind (a macOS update can do
    /// that without any error), so switch to the fallback.
    private func checkAdapterCanSee(_ player: AppleScriptPlayer) {
        guard !remote.hasMedia, blindCheckTask == nil else { return }
        blindCheckTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self else { return }
            self.blindCheckTask = nil
            guard !Task.isCancelled, self.backend == .universal, !self.remote.hasMedia, player.isRunning else { return }
            self.fallBackToAppleScript(.adapterWentBlind)
        }
    }

    func fallBackToAppleScript(_ reason: FallbackReason) {
        guard backend == .universal else { return }
        adapter?.stop()
        adapter = nil
        backend = .appleScript
        fallbackReason = reason
        remote = RemoteState()
        if track != nil || source != nil { clear() }
        refreshAll()
    }

    // MARK: AppleScript path (Music and Spotify)

    private func playerAnnounced(_ player: AppleScriptPlayer, state: String?) {
        switch backend {
        case .appleScript:
            refresh(player)
        case .universal:
            if state == "Playing" { checkAdapterCanSee(player) }
        }
    }

    private func refresh(_ player: AppleScriptPlayer) {
        guard player.isRunning else {
            if scriptPlayer == player { clear() }
            return
        }
        Task {
            let state = await player.state()
            guard backend == .appleScript else { return }
            apply(state, from: player)
        }
    }

    func apply(_ state: AppleScriptPlayer.State, from player: AppleScriptPlayer) {
        switch state {
        case .unavailable(let denied):
            automationDenied = denied
        case .stopped:
            automationDenied = false
            if scriptPlayer == player { clear() }
        case .playing(let snapshot):
            automationDenied = false
            // A paused player must not steal focus from one that is playing.
            if let scriptPlayer, scriptPlayer != player, isPlaying, !snapshot.isPlaying { return }

            let trackChanged = track?.id != snapshot.track.id
            scriptPlayer = player
            if source != player.source { source = player.source }
            if track != snapshot.track { track = snapshot.track }
            isPlaying = snapshot.isPlaying
            playbackRate = 1
            anchor(snapshot.position)
            if trackChanged { announceTrackChange(snapshot.track.id) }

            if artworkTrackID != snapshot.track.id {
                artworkTrackID = snapshot.track.id
                loadScriptArtwork(from: player, trackID: snapshot.track.id)
            }
        }
    }

    private func loadScriptArtwork(from player: AppleScriptPlayer, trackID: String) {
        Task {
            let image = await loadArtwork(player).flatMap(NSImage.init(data:))
            guard backend == .appleScript, artworkTrackID == trackID else { return } // track changed meanwhile
            setArtwork(image, for: trackID)
        }
    }

    private func sendScript(_ command: String) {
        guard let player = scriptPlayer ?? players.first(where: \.isRunning) else { return }
        Task {
            await player.send(command)
            try? await Task.sleep(for: .milliseconds(250))
            guard backend == .appleScript else { return }
            refresh(player)
        }
    }

    // MARK: Shared

    private func setArtwork(_ image: NSImage?, for trackID: String) {
        artworkTrackID = trackID
        let accent = image.flatMap { Accent(image: $0) }
        withAnimation(Theme.Motion.adaptive(Theme.Motion.gentle)) {
            artwork = image
            artworkAccent = accent
        }
    }

    private func clear() {
        trackChangeTask?.cancel()
        withAnimation(Theme.Motion.adaptive(Theme.Motion.settle)) {
            source = nil
            track = nil
            isPlaying = false
            artwork = nil
            artworkAccent = nil
        }
        artworkTrackID = nil
        scriptPlayer = nil
    }

    private func anchor(_ seconds: Double) {
        anchorPosition = seconds
        anchorDate = .now
    }

    private func announceTrackChange(_ id: String) {
        trackChangeTask?.cancel()
        guard Date() >= quietUntil, onTrackChange != nil else { return }
        // Title, artist and album can land in separate updates; wait for the
        // id to hold still so one new track is one announcement.
        let delay = trackChangeDelay
        trackChangeTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self, self.track?.id == id else { return }
            self.onTrackChange?(id)
        }
    }
}
