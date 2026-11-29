import AppKit
import Foundation
import Observation
import SwiftUI

/// One Claude Code subagent, shown as a small floating Mochi "shadow clone".
/// Adapted from Glance for Mac's SubagentStart/SubagentStop hook model (MIT).
@MainActor
@Observable
final class CharacterCloneService {
    struct Clone: Identifiable, Equatable {
        enum Phase: String { case working, needsYou, done }

        let id: String
        var label: String
        var phase: Phase
        var started = Date()

        init(id: String, label: String, phase: Phase = .working) {
            self.id = id
            self.label = label
            self.phase = phase
        }
    }

    private(set) var enabled = false
    private(set) var clones: [Clone] = []

    @ObservationIgnored private var server: LocalSocketServer?
    @ObservationIgnored private var overlay: CloneOverlay?

    static var socketPath: String {
        LocalSocketServer.socketDirectory.appendingPathComponent("clones.sock").path
    }

    func onSettingChanged(enabled: Bool) {
        self.enabled = enabled
        if enabled { startIfEnabled() } else { stop() }
    }

    func startIfEnabled() {
        guard enabled else { return }
        if server == nil {
            let server = LocalSocketServer(path: Self.socketPath) { [weak self] message in
                Task { @MainActor in self?.receive(message.raw) }
            } onDisconnect: {}
            server.start()
            self.server = server
        }
        if overlay == nil { overlay = CloneOverlay() }
        overlay?.update(clones)
    }

    func stop() {
        server?.stop()
        server = nil
        clones = []
        overlay?.update([])
        overlay = nil
    }

    func receive(_ msg: [String: Any]) {
        guard enabled, let event = msg["hook_event_name"] as? String else { return }
        switch event {
        case "SubagentStart":
            let id = (msg["agent_id"] as? String ?? UUID().uuidString)
            let type = msg["agent_type"] as? String ?? "Helper"
            if clones.contains(where: { $0.id == id }) { return }
            clones.append(Clone(id: id, label: type))
        case "SubagentStop":
            guard let id = msg["agent_id"] as? String else { return }
            clones.removeAll { $0.id == id }
        case "PermissionRequest":
            let id = msg["agent_id"] as? String ?? ""
            guard !id.isEmpty, let idx = clones.firstIndex(where: { $0.id == id }) else { return }
            clones[idx].phase = .needsYou
        case "Stop", "SessionEnd", "StopFailure":
            clones.removeAll()
        default:
            return
        }
        overlay?.update(clones)
    }
}

/// A click-through floating panel with one small ghost face per running clone.
@MainActor
private final class CloneOverlay {
    private let panel = NSPanel(
        contentRect: .zero,
        styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered,
        defer: false
    )
    private let host = NSHostingController(rootView: CloneStrip(clones: []))

    init() {
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.contentView = host.view
        host.view.frame = .zero
        position()
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.position() } }
    }

    func update(_ clones: [CharacterCloneService.Clone]) {
        host.rootView = CloneStrip(clones: clones)
        if clones.isEmpty { panel.orderOut(nil) } else { position(); panel.orderFrontRegardless() }
    }

    private func position() {
        guard let screen = NSScreen.main else { return }
        let height: CGFloat = 44
        let frame = NSRect(
            x: screen.frame.midX - 180,
            y: screen.frame.maxY - height - 6,
            width: 360,
            height: height
        )
        panel.setFrame(frame, display: true)
    }
}

private struct CloneStrip: View {
    let clones: [CharacterCloneService.Clone]

    var body: some View {
        HStack(spacing: 10) {
            ForEach(clones) { clone in
                HStack(spacing: 5) {
                    Circle()
                        .fill(color(for: clone.phase).opacity(0.45))
                        .frame(width: 16, height: 16)
                        .overlay(
                            Circle().stroke(color(for: clone.phase).opacity(0.9), lineWidth: 1)
                        )
                    Text(clone.label)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(clone.phase.rawValue)
                        .font(.system(size: 9))
                        .foregroundStyle(color(for: clone.phase))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(.black.opacity(0.85), in: Capsule())
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .animation(.spring(duration: 0.35, bounce: 0.3), value: clones.map(\.id))
    }

    private func color(for phase: CharacterCloneService.Clone.Phase) -> Color {
        switch phase {
        case .working: .blue
        case .needsYou: .orange
        case .done: .green
        }
    }
}
