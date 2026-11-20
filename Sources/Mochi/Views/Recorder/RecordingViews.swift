import SwiftUI

// The recorder in the notch: the live dot and time in the wings, the
// controls in the open panel's header, and the Record widget.

/// A red dot with a slow ripple while recording; a still grey dot when paused.
struct RecordingDot: View {
    var paused = false
    var size: CGFloat = 8
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var ripple = false

    var body: some View {
        Circle()
            .fill(paused ? Theme.textTertiary : Theme.record)
            .frame(width: size, height: size)
            .background {
                if !paused && !reduceMotion {
                    Circle()
                        .fill(Theme.record.opacity(0.55))
                        .scaleEffect(ripple ? 2.4 : 1)
                        .opacity(ripple ? 0 : 0.9)
                }
            }
            .onAppear { startRipple() }
            .onChange(of: paused) { _, _ in startRipple() }
            .accessibilityHidden(true)
    }

    private func startRipple() {
        ripple = false
        guard !paused, !reduceMotion else { return }
        withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) { ripple = true }
    }
}

/// Elapsed time ("0:42"), ticking once a second while recording.
struct RecordingTimeText: View {
    let recorder: RecorderModel
    var font: Font = Theme.wing
    var color: Color = Theme.text

    var body: some View {
        if recorder.phase == .recording {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                label(recorder.elapsed(at: context.date))
            }
        } else {
            label(recorder.elapsed(at: .now))
        }
    }

    private func label(_ seconds: TimeInterval) -> some View {
        Text(RecordingTime.format(seconds))
            .font(font)
            .foregroundStyle(recorder.phase == .paused ? Theme.textTertiary : color)
            .contentTransition(.numericText(value: seconds))
            .accessibilityLabel("Recording, \(RecordingTime.format(seconds))")
    }
}

/// The stop control: a red disc holding a rounded square.
struct StopButton: View {
    var diameter: CGFloat = 24
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(Theme.record)
                RoundedRectangle(cornerRadius: diameter * 0.1, style: .continuous)
                    .fill(.white)
                    .frame(width: diameter * 0.36, height: diameter * 0.36)
            }
            .frame(width: diameter, height: diameter)
            .overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 1))
            .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .help("Stop and save")
        .accessibilityLabel("Stop recording")
    }
}

/// The big friendly record button: a red disc in a soft halo.
struct RecordButtonFace: View {
    var diameter: CGFloat = 36
    var lit = false

    var body: some View {
        ZStack {
            Circle()
                .fill(Theme.record.opacity(lit ? 0.26 : 0.16))
            Circle()
                .strokeBorder(Theme.record.opacity(0.45), lineWidth: 1)
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Theme.record.opacity(1), Theme.record.opacity(0.82)],
                        center: UnitPoint(x: 0.4, y: 0.32), startRadius: 0, endRadius: diameter * 0.4
                    )
                )
                .overlay(
                    Circle().strokeBorder(
                        LinearGradient(colors: [.white.opacity(0.35), .clear], startPoint: .top, endPoint: .center),
                        lineWidth: 1
                    )
                )
                .padding(diameter * 0.2)
                .shadow(color: Theme.record.opacity(lit ? 0.6 : 0.35), radius: lit ? 8 : 5)
        }
        .frame(width: diameter, height: diameter)
        .scaleEffect(lit ? 1.05 : 1)
        .accessibilityHidden(true)
    }
}

// MARK: - Header controls

/// Pause/Resume, Stop and Discard, in the open panel's header while recording.
/// Discard asks first.
struct RecordingControls: View {
    let recorder: RecorderModel
    let accent: Accent
    /// Stop was pressed: the notch gets out of the way of the finished peek.
    var onStop: () -> Void = {}
    @State private var confirmingDiscard = false

    /// Room the controls need on the island's header.
    static let reserve: CGFloat = 190

    var body: some View {
        HStack(spacing: 4) {
            if recorder.phase == .finishing {
                ProgressView().controlSize(.mini)
                Text("Saving…")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.textSecondary)
            } else if confirmingDiscard {
                Text("Discard?")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.trailing, 2)
                Button("Discard") {
                    confirmingDiscard = false
                    Task { await recorder.discard() }
                }
                .buttonText()
                .foregroundStyle(.white)
                .buttonStyle(RecordFilledStyle(padding: EdgeInsets(top: 3, leading: 9, bottom: 3, trailing: 9)))
                Button("Keep") { confirmingDiscard = false }
                    .buttonText()
                    .buttonStyle(SurfaceButtonStyle(accent: accent, padding: EdgeInsets(top: 3, leading: 9, bottom: 3, trailing: 9)))
            } else {
                RecordingDot(paused: recorder.phase == .paused, size: 7)
                    .padding(.leading, 4)
                RecordingTimeText(recorder: recorder, font: Theme.time(11.5))
                    .frame(minWidth: 34, alignment: .leading)
                GlyphButton(systemName: recorder.phase == .paused ? "play.fill" : "pause.fill", size: 10,
                            tint: Theme.text, label: recorder.phase == .paused ? "Resume" : "Pause") {
                    recorder.togglePause()
                }
                .help(recorder.phase == .paused ? "Resume" : "Pause")
                StopButton(diameter: 22) {
                    onStop()
                    Task { await recorder.stop() }
                }
                GlyphButton(systemName: "trash", size: 10, tint: Theme.textTertiary, label: "Discard recording") {
                    confirmingDiscard = true
                }
                .help("Discard")
            }
        }
        .padding(.horizontal, 4)
        .frame(height: 26)
        .background(Capsule().fill(accent.raised))
        .overlay(Capsule().strokeBorder(accent.hairline, lineWidth: 1))
        .liquidAnimation(Theme.Motion.ripple, value: confirmingDiscard)
        .onChange(of: recorder.phase) { _, phase in
            if !phase.isCapturing { confirmingDiscard = false }
        }
    }
}

/// A red capsule button (Start Recording, Discard).
struct RecordFilledStyle: ButtonStyle {
    var padding = EdgeInsets(top: 7, leading: 14, bottom: 7, trailing: 14)

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(padding)
            .background(Capsule().fill(Theme.record).brightness(configuration.isPressed ? -0.06 : 0))
            .overlay(
                Capsule().strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.3), .clear], startPoint: .top, endPoint: .center),
                    lineWidth: 1
                )
            )
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(Theme.Motion.press, value: configuration.isPressed)
    }
}

// MARK: - Record widget

/// What the Record widget shows.
enum RecordFaceState: Equatable, Sendable {
    /// Ready to record; `preparing` while the setup panel or countdown is up.
    case ready(preparing: Bool)
    case live(elapsed: TimeInterval, paused: Bool)
    case saving
}

/// The Record widget: a big record button that opens the setup panel;
/// while recording, the time, Pause and Stop.
struct RecordWidget: View {
    let recorder: RecorderModel
    let size: WidgetSize
    let accent: Accent
    var editing = false
    /// The notch closes so the setup panel (or the finished peek) is in view.
    var onOpen: () -> Void = {}

    var body: some View {
        if recorder.phase == .recording {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                face(at: context.date)
            }
        } else {
            face(at: .now)
        }
    }

    private func face(at date: Date) -> some View {
        RecordWidgetFace(
            state: Self.state(for: recorder.phase, elapsed: recorder.elapsed(at: date)),
            size: size, accent: accent, shortcut: recorder.settings.shortcut.display,
            microphone: recorder.settings.microphoneOn, systemAudio: recorder.settings.systemAudioOn,
            camera: recorder.settings.cameraOn, editing: editing,
            actions: .init(
                record: {
                    recorder.openSetup()
                    onOpen()
                },
                togglePause: { recorder.togglePause() },
                stop: {
                    onOpen()
                    Task { await recorder.stop() }
                }
            )
        )
    }

    static func state(for phase: RecorderPhase, elapsed: TimeInterval) -> RecordFaceState {
        switch phase {
        case .idle, .done, .failed: .ready(preparing: false)
        case .setup, .countdown: .ready(preparing: true)
        case .recording: .live(elapsed: elapsed, paused: false)
        case .paused: .live(elapsed: elapsed, paused: true)
        case .finishing: .saving
        }
    }
}

/// The Record widget's face for one state, separate from the recorder so
/// every state can be measured against its cells.
struct RecordWidgetFace: View {
    struct Actions {
        var record: () -> Void = {}
        var togglePause: () -> Void = {}
        var stop: () -> Void = {}
    }

    let state: RecordFaceState
    let size: WidgetSize
    let accent: Accent
    let shortcut: String
    var microphone = true
    var systemAudio = true
    var camera = false
    var editing = false
    var actions = Actions()

    @State private var hovering = false

    var body: some View {
        Group {
            switch state {
            case .ready(let preparing):
                if size == .tall { tallReady(preparing: preparing) } else { ready(preparing: preparing) }
            case .live(let elapsed, let paused):
                if size == .tall { tallLive(elapsed: elapsed, paused: paused) } else { live(elapsed: elapsed, paused: paused) }
            case .saving: saving
            }
        }
        .padding(.horizontal, Theme.cardPadding)
        .padding(.vertical, size == .tall ? Theme.cardPadding : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .card(highlighted: hovering && !editing && state == .ready(preparing: false), accent: accent)
        .onHover { hovering = $0 }
        .liquidAnimation(Theme.Motion.hover, value: hovering)
    }

    // MARK: Ready

    private func ready(preparing: Bool) -> some View {
        Button(action: actions.record) {
            HStack(spacing: size == .wide ? 12 : 9) {
                RecordButtonFace(diameter: size == .wide ? 40 : 36, lit: (hovering && !editing) || preparing)
                VStack(alignment: .leading, spacing: 2) {
                    Text(size == .wide ? "Record screen" : "Record")
                        .font(Theme.title)
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    if size == .wide {
                        sources
                    } else {
                        Text(preparing ? "Getting ready…" : shortcut)
                            .font(Theme.mono)
                            .foregroundStyle(Theme.textTertiary)
                            .lineLimit(1)
                    }
                }
                if size == .wide {
                    Spacer(minLength: 4)
                    Text(shortcut)
                        .font(Theme.mono)
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(accent.raised))
                        .overlay(Capsule().strokeBorder(accent.hairline, lineWidth: 1))
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.97))
        .disabled(editing || preparing)
        .help("Record your screen (\(shortcut))")
        .accessibilityLabel("Record screen")
    }

    /// Tall: the record button with the sources beside it, over the title
    /// and the shortcut.
    private func tallReady(preparing: Bool) -> some View {
        Button(action: actions.record) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    RecordButtonFace(diameter: 48, lit: (hovering && !editing) || preparing)
                    Spacer(minLength: 4)
                    sourceStack(vertical: true)
                }
                Spacer(minLength: 6)
                Text("Record")
                    .font(Theme.title)
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Text(preparing ? "Getting ready…" : shortcut)
                    .font(Theme.mono)
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.97))
        .disabled(editing || preparing)
        .help("Record your screen (\(shortcut))")
        .accessibilityLabel("Record screen")
    }

    /// Tall while recording: the state over a big time, Pause and Stop below.
    private func tallLive(elapsed: TimeInterval, paused: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                RecordingDot(paused: paused, size: 7)
                Text(paused ? "Paused" : "Recording")
                    .font(Theme.label)
                    .foregroundStyle(paused ? Theme.textTertiary : Theme.record)
                    .lineLimit(1)
            }
            Text(RecordingTime.format(elapsed))
                .font(Theme.time(24))
                .foregroundStyle(paused ? Theme.textSecondary : Theme.text)
                .contentTransition(.numericText(value: elapsed))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Spacer(minLength: 4)
            HStack {
                GlyphButton(systemName: paused ? "play.fill" : "pause.fill", size: 14, tint: Theme.text,
                            label: paused ? "Resume" : "Pause", action: actions.togglePause)
                    .disabled(editing)
                Spacer(minLength: 4)
                StopButton(diameter: 36, action: actions.stop)
                    .disabled(editing)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Which sound and the camera are on, as small glyphs.
    private var sources: some View { sourceStack(vertical: false) }

    private func sourceStack(vertical: Bool) -> some View {
        let layout = vertical ? AnyLayout(VStackLayout(spacing: 5)) : AnyLayout(HStackLayout(spacing: 7))
        return layout {
            glyph(microphone ? "mic.fill" : "mic.slash.fill", on: microphone)
            glyph(systemAudio ? "speaker.wave.2.fill" : "speaker.slash.fill", on: systemAudio)
            glyph(camera ? "video.fill" : "video.slash.fill", on: camera)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Microphone \(microphone ? "on" : "off"), system audio \(systemAudio ? "on" : "off"), camera \(camera ? "on" : "off")")
    }

    private func glyph(_ name: String, on: Bool) -> some View {
        Image(systemName: name)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(on ? accent.accentText : Theme.textQuaternary)
            .frame(width: 14)
    }

    // MARK: Live

    private func live(elapsed: TimeInterval, paused: Bool) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    RecordingDot(paused: paused, size: 7)
                    Text(paused ? "Paused" : "Recording")
                        .font(Theme.label)
                        .foregroundStyle(paused ? Theme.textTertiary : Theme.record)
                        .lineLimit(1)
                }
                Text(RecordingTime.format(elapsed))
                    .font(Theme.time(size == .wide ? 20 : 17))
                    .foregroundStyle(paused ? Theme.textSecondary : Theme.text)
                    .contentTransition(.numericText(value: elapsed))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Spacer(minLength: 2)
            if size == .wide {
                GlyphButton(systemName: paused ? "play.fill" : "pause.fill", size: 12, tint: Theme.text,
                            label: paused ? "Resume" : "Pause", action: actions.togglePause)
                    .disabled(editing)
            }
            StopButton(diameter: size == .wide ? 32 : 30, action: actions.stop)
                .disabled(editing)
        }
    }

    private var saving: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text("Saving…")
                .font(Theme.title)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
        }
    }
}
