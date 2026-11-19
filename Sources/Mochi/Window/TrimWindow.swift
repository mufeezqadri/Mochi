import AppKit
import AVFoundation
import AVKit

/// A small window with the system's trim bar over the movie. Resolves with
/// what to keep, or nil when it is cancelled or closed.
@MainActor
final class TrimWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private var playerView: AVPlayerView?
    private var continuation: CheckedContinuation<CMTimeRange?, Never>?

    func choose(from url: URL) async -> CMTimeRange? {
        finish(nil)
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            let view = AVPlayerView(frame: NSRect(x: 0, y: 0, width: 640, height: 400))
            view.controlsStyle = .inline
            view.player = AVPlayer(url: url)
            playerView = view
            let window = NSWindow(contentRect: view.frame, styleMask: [.titled, .closable, .resizable],
                                  backing: .buffered, defer: false)
            window.title = "Trim \(url.deletingPathExtension().lastPathComponent)"
            window.contentView = view
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.level = .floating
            window.center()
            self.window = window
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            Task { await self.beginTrimming(view) }
        }
    }

    private func beginTrimming(_ view: AVPlayerView) async {
        // The trim bar is ready once the movie has loaded.
        for _ in 0..<50 where !view.canBeginTrimming {
            try? await Task.sleep(for: .milliseconds(100))
            if playerView !== view { return }
        }
        guard playerView === view, view.canBeginTrimming else { return finish(nil) }
        let result = await view.beginTrimming()
        // The window may have been closed while the bar was up.
        guard playerView === view, let item = view.player?.currentItem else { return }
        guard result == .okButton else { return finish(nil) }
        let duration = item.duration.seconds
        let start = item.reversePlaybackEndTime.isValid ? item.reversePlaybackEndTime.seconds : 0
        let end = item.forwardPlaybackEndTime.isValid ? item.forwardPlaybackEndTime.seconds : duration
        finish(TrimRange.validated(start: start, end: end, duration: duration))
    }

    func windowWillClose(_ notification: Notification) {
        finish(nil, closeWindow: false)
    }

    private func finish(_ range: CMTimeRange?, closeWindow: Bool = true) {
        playerView?.player?.pause()
        playerView?.player = nil
        playerView = nil
        let window = self.window
        self.window = nil
        window?.delegate = nil
        if closeWindow { window?.close() }
        continuation?.resume(returning: range)
        continuation = nil
    }
}
