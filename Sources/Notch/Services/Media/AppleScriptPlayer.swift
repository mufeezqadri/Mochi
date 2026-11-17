import AppKit

/// Fallback path for when the MediaRemote adapter is unavailable: the two
/// players that can be read and driven through public mechanisms, their
/// distributed notifications (state changes) and AppleScript (details and
/// controls). Event-driven; nothing here polls.
enum AppleScriptPlayer: CaseIterable, Sendable {
    case music
    case spotify

    var source: MediaSource { self == .music ? .music : .spotify }

    var scriptName: String { self == .music ? "Music" : "Spotify" }

    var notificationName: Notification.Name {
        Notification.Name(self == .music ? "com.apple.Music.playerInfo" : "com.spotify.client.PlaybackStateChanged")
    }

    var isRunning: Bool { source.isRunning }

    private var trackIDProperty: String { self == .music ? "persistent ID" : "id" }

    /// Music reports duration in seconds, Spotify in milliseconds.
    private var durationToMillis: String { self == .music ? "* 1000" : "" }

    struct Snapshot: Sendable {
        var isPlaying: Bool
        var track: TrackInfo
        var position: Double
    }

    enum State: Sendable {
        case playing(Snapshot)
        case stopped
        /// The script did not run (app quit meanwhile, or Automation refused).
        case unavailable(denied: Bool)
    }

    func state() async -> State {
        let result = await AppleScriptRunner.run("""
        tell application "\(scriptName)"
            if player state is stopped then return "stopped"
            set t to current track
            return (player state as text) & linefeed & (name of t) & linefeed & (artist of t) & linefeed & (album of t) & linefeed & (((duration of t) \(durationToMillis)) as integer) & linefeed & ((player position * 1000) as integer) & linefeed & (\(trackIDProperty) of t)
        end tell
        """)
        return parseState(result)
    }

    /// Turns the state script's output into a `State`: seven lines (state,
    /// title, artist, album, duration ms, position ms, track id), or
    /// "stopped". Pure, so it can be tested with recorded output.
    func parseState(_ result: AppleScriptRunner.Result) -> State {
        guard let output = result.text else { return .unavailable(denied: result.denied) }
        let parts = output.components(separatedBy: "\n")
        guard parts.count >= 7, parts[0] != "stopped" else { return .stopped }
        return .playing(Snapshot(
            isPlaying: parts[0] == "playing",
            track: TrackInfo(
                id: source.bundleID + ":" + parts[6],
                title: parts[1],
                artist: parts[2],
                album: parts[3],
                duration: (Double(parts[4]) ?? 0) / 1000
            ),
            position: (Double(parts[5]) ?? 0) / 1000
        ))
    }

    func artworkData() async -> Data? {
        switch self {
        case .music:
            return await AppleScriptRunner.run("tell application \"Music\" to get data of artwork 1 of current track").data
        case .spotify:
            let result = await AppleScriptRunner.run("tell application \"Spotify\" to get artwork url of current track")
            guard let text = result.text, let url = URL(string: text) else { return nil }
            return try? await URLSession.shared.data(from: url).0
        }
    }

    func send(_ command: String) async {
        _ = await AppleScriptRunner.run("tell application \"\(scriptName)\" to \(command)")
    }
}

enum AppleScriptRunner {
    struct Result: Sendable {
        var text: String?
        var data: Data?
        /// macOS refused Automation access (error -1743).
        var denied = false
    }

    private static let queue = DispatchQueue(label: "notch.applescript", qos: .userInitiated)

    static func run(_ source: String) async -> Result {
        await withCheckedContinuation { continuation in
            queue.async {
                var error: NSDictionary?
                let descriptor = NSAppleScript(source: source)?.executeAndReturnError(&error)
                let code = error?[NSAppleScript.errorNumber] as? Int
                continuation.resume(returning: Result(
                    text: descriptor?.stringValue,
                    data: descriptor?.data,
                    denied: code == -1743
                ))
            }
        }
    }
}
