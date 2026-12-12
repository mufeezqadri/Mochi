import SwiftUI

// FreeFlow dictation in the notch: the live bars and the time in the wings
// while listening, and the FreeFlow widget.

/// Five bars that rise and fall with the microphone: the notch's sign that
/// dictation is listening.
struct DictationBars: View {
    var level: Double
    var tint: Color = Theme.text
    var height: CGFloat = 14
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shown = min(max(level, 0), 1)
        HStack(alignment: .center, spacing: 2) {
            ForEach(Array(Self.weights.enumerated()), id: \.offset) { _, weight in
                Capsule(style: .continuous)
                    .fill(tint)
                    .frame(width: 2, height: Self.barHeight(weight: weight, level: shown, max: height))
            }
        }
        .frame(height: height)
        // Reduce Motion: the bars still follow the level, but jump between
        // readings instead of continuously springing.
        .animation(reduceMotion ? nil : Theme.Motion.ripple, value: shown)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Listening")
    }

    /// Each bar follows the level with its own reach, so together they read
    /// as a waveform.
    private static let weights: [Double] = [0.45, 0.8, 1, 0.7, 0.4]

    /// A quiet mic keeps a low pulse, so the bars are never flat while live.
    static func barHeight(weight: Double, level: Double, max maximum: CGFloat) -> CGFloat {
        let floor: CGFloat = 3
        return max(floor, (maximum * (0.22 + 0.78 * level) * weight).rounded())
    }
}

/// Elapsed dictation time ("0:12"), ticking once a second while listening.
struct DictationTimeText: View {
    let freeFlow: FreeFlowModel
    var font: Font = Theme.wing
    var color: Color = Theme.text

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let seconds = freeFlow.elapsed
            Text(RecordingTime.format(seconds))
                .font(font)
                .foregroundStyle(color)
                .contentTransition(.numericText(value: seconds))
                // No elapsed time in the label: VoiceOver must not re-announce
                // this wing every second.
                .accessibilityLabel("Dictating")
        }
    }
}

/// A microphone disc in a soft halo: the FreeFlow widget's button.
struct MicButtonFace: View {
    var diameter: CGFloat = 36
    var lit = false
    /// Dimmed until FreeFlow is set up.
    var available = true
    var accent: Accent
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle()
                .fill(accent.accent.opacity(lit ? 0.26 : 0.16))
            Circle()
                .strokeBorder(accent.accent.opacity(0.45), lineWidth: 1)
            Circle()
                .fill(
                    RadialGradient(
                        colors: [accent.accent.opacity(1), accent.accent.opacity(0.82)],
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
                .shadow(color: accent.accent.opacity(lit ? 0.6 : 0.35), radius: lit ? 8 : 5)
            Image(systemName: "waveform")
                .font(.system(size: diameter * 0.26, weight: .bold))
                .foregroundStyle(.white)
        }
        .frame(width: diameter, height: diameter)
        .scaleEffect(reduceMotion ? 1 : (lit ? 1.05 : 1))
        .opacity(available ? 1 : 0.55)
        .accessibilityHidden(true)
    }
}

// MARK: - Widget

/// What the FreeFlow widget shows.
enum FreeFlowFaceState: Equatable {
    /// No key yet: the button opens FreeFlow's settings.
    case needsSetup
    /// Ready to dictate; `blocked` says why the shortcuts are off, if they are.
    case ready(blocked: String?)
    /// Listening. `canStop`: tap to toggle (there's a Stop to press).
    case listening(elapsed: TimeInterval, canStop: Bool)
    case typing
    /// Cleanup was unavailable, but the raw transcript was inserted.
    case warning(String)
    /// Dictation failed and nothing was inserted.
    case failed(String)
}

/// The FreeFlow widget: dictate into whatever you're writing. A press starts
/// (tap to toggle) or stops; the hold and tap shortcuts work from any app.
struct FreeFlowWidget: View {
    let freeFlow: FreeFlowModel
    let size: WidgetSize
    let accent: Accent
    var editing = false
    /// The notch closes so the words land in the app you're writing in.
    var onOpen: () -> Void = {}

    var body: some View {
        Group {
            if freeFlow.phase == .listening {
                // Once a second, for the time; the bars follow the level.
                TimelineView(.periodic(from: .now, by: 1)) { _ in face }
            } else {
                face
            }
        }
    }

    private var face: some View {
        FreeFlowWidgetFace(
            state: state, level: freeFlow.level, size: size, accent: accent, hint: hint,
            compactHint: freeFlow.compactReadinessProblem
                ?? (freeFlow.isSetUp ? freeFlow.compactShortcutHint : nil),
            commandMode: freeFlow.isCommandMode,
            editing: editing, actions: actions
        )
    }

    private var state: FreeFlowFaceState {
        switch freeFlow.phase {
        case .initializing, .listening:
            .listening(elapsed: freeFlow.elapsed, canStop: freeFlow.isToggle)
        case .transcribing:
            .typing
        case .warning:
            .warning(freeFlow.failureText)
        case .failed:
            .failed(freeFlow.failureText)
        case .idle:
            freeFlow.isSetUp ? .ready(blocked: freeFlow.readinessProblem) : .needsSetup
        }
    }

    private var hint: String {
        freeFlow.isSetUp ? freeFlow.shortcutHint : "Set up to dictate"
    }

    private var actions: FreeFlowWidgetFace.Actions {
        .init(
            start: {
                freeFlow.toggle()
                onOpen()
            },
            settings: {
                onOpen()
                freeFlow.openSettings()
            },
            stop: {
                onOpen()
                freeFlow.finish()
            }
        )
    }
}

/// The FreeFlow widget's face for one state, separate from the model so
/// every state can be measured against its cells.
struct FreeFlowWidgetFace: View {
    struct Actions {
        var start: () -> Void = {}
        var settings: () -> Void = {}
        var stop: () -> Void = {}
    }

    let state: FreeFlowFaceState
    /// How loud the microphone is (0…1), for the bars while listening.
    var level: Double = 0
    let size: WidgetSize
    let accent: Accent
    let hint: String
    /// A shorter hint for one-column sizes, where the full one is cut off.
    var compactHint: String?
    /// Edit Mode: the words are an instruction for the selected text.
    var commandMode = false
    var editing = false
    var actions = Actions()

    @State private var hovering = false

    var body: some View {
        Group {
            switch state {
            case .needsSetup:
                if size == .tall {
                    tallReady(title: "FreeFlow", detail: hint, available: false, action: actions.settings)
                } else {
                    ready(title: size == .small ? "Set up" : "FreeFlow",
                          detail: hint, compactDetail: "Tap to begin",
                          available: false, action: actions.settings)
                }
            case .ready(let blocked):
                let detail = blocked ?? hint
                if size == .tall {
                    tallReady(title: "Dictate", detail: detail, available: true, action: actions.start)
                } else {
                    ready(title: "Dictate", detail: detail, compactDetail: compactHint ?? blocked,
                          available: true, action: actions.start)
                }
            case .listening(let elapsed, let canStop):
                if size == .tall {
                    tallLive(elapsed: elapsed, canStop: canStop)
                } else {
                    live(elapsed: elapsed, canStop: canStop)
                }
            case .typing:
                typing
            case .warning(let message):
                if size == .tall {
                    tallReady(title: "Raw text used", detail: "Cleanup unavailable",
                              spoken: message, available: true, action: actions.start)
                } else {
                    ready(title: size == .small ? "Raw text" : "Raw transcript used",
                          detail: "Cleanup unavailable", compactDetail: "No cleanup",
                          spoken: message, available: true, action: actions.start)
                }
            case .failed(let message):
                if size == .tall {
                    tallReady(title: "Try again", detail: message, detailLines: 2,
                              available: true, action: actions.start)
                } else {
                    ready(title: size == .small ? "Failed" : "Try again",
                          detail: message, compactDetail: "Tap to retry",
                          detailLines: size == .wide ? 2 : 1,
                          available: true, action: actions.start)
                }
            }
        }
        .padding(.horizontal, Theme.cardPadding)
        .padding(.vertical, size == .tall ? Theme.cardPadding : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .card(highlighted: hovering && !editing && isClickable, accent: accent)
        .onHover { hovering = $0 }
        .liquidAnimation(Theme.Motion.hover, value: hovering)
    }

    private var isClickable: Bool {
        switch state {
        case .needsSetup, .ready, .warning, .failed: true
        case .listening(_, let canStop): canStop
        case .typing: false
        }
    }

    private var isBlocked: Bool {
        switch state {
        case .ready(let blocked): blocked != nil
        case .warning, .failed: true
        default: false
        }
    }

    // MARK: Ready

    private func ready(
        title: String, detail: String, compactDetail: String? = nil, detailLines: Int = 1,
        spoken: String? = nil, available: Bool, action: @escaping () -> Void
    ) -> some View {
        let shown = size == .small ? (compactDetail ?? detail) : detail
        return Button(action: action) {
            HStack(spacing: size == .wide ? 12 : 9) {
                MicButtonFace(diameter: size == .wide ? 40 : 36, lit: hovering && !editing,
                              available: available, accent: accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(Theme.title)
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    Text(shown)
                        .font(Theme.mono)
                        .foregroundStyle(isBlocked ? Theme.warning : Theme.textTertiary)
                        .lineLimit(detailLines)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.97))
        .disabled(editing)
        .help(available ? "Dictate with FreeFlow" : "Set up FreeFlow")
        .accessibilityLabel(title)
        .accessibilityHint(spoken ?? detail)
    }

    /// Tall: the button over the title and the hint.
    private func tallReady(
        title: String, detail: String, detailLines: Int = 1, spoken: String? = nil,
        available: Bool, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                MicButtonFace(diameter: 48, lit: hovering && !editing, available: available, accent: accent)
                Spacer(minLength: 6)
                Text(title)
                    .font(Theme.title)
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Text(detail)
                    .font(Theme.mono)
                    .foregroundStyle(isBlocked ? Theme.warning : Theme.textTertiary)
                    .lineLimit(detailLines)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.97))
        .disabled(editing)
        .help(available ? "Dictate with FreeFlow" : "Set up FreeFlow")
        .accessibilityLabel(title)
        .accessibilityHint(spoken ?? detail)
    }

    // MARK: Live

    private func live(elapsed: TimeInterval, canStop: Bool) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    DictationBars(level: level, tint: Theme.record, height: 10)
                    Text(commandMode ? "Edit" : (canStop ? (size == .small ? "Live" : "Listening") : "Hold"))
                        .font(Theme.label)
                        .foregroundStyle(Theme.record)
                        .lineLimit(1)
                }
                Text(RecordingTime.format(elapsed))
                    .font(Theme.time(size == .wide ? 20 : 17))
                    .foregroundStyle(Theme.text)
                    .contentTransition(.numericText(value: elapsed))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Spacer(minLength: 2)
            if canStop {
                StopButton(diameter: size == .wide ? 32 : 30, action: actions.stop)
                    .disabled(editing)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(commandMode
            ? "Editing the selection, \(RecordingTime.format(elapsed))"
            : "Dictating, \(RecordingTime.format(elapsed))")
    }

    /// Tall while listening: the state over a big time, Stop below.
    private func tallLive(elapsed: TimeInterval, canStop: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                DictationBars(level: level, tint: Theme.record, height: 10)
                Text(commandMode ? "Editing" : (canStop ? "Listening" : "Hold"))
                    .font(Theme.label)
                    .foregroundStyle(Theme.record)
                    .lineLimit(1)
            }
            Text(RecordingTime.format(elapsed))
                .font(Theme.time(24))
                .foregroundStyle(Theme.text)
                .contentTransition(.numericText(value: elapsed))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Spacer(minLength: 4)
            HStack {
                if !canStop {
                    Text("Release to type")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if canStop {
                    StopButton(diameter: 36, action: actions.stop)
                        .disabled(editing)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(commandMode
            ? "Editing the selection, \(RecordingTime.format(elapsed))"
            : "Dictating, \(RecordingTime.format(elapsed))")
    }

    private var typing: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(size == .wide ? (commandMode ? "Applying edit…" : "Transcribing…") : "Typing")
                .font(Theme.title)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(commandMode ? "Applying the edit" : "Transcribing")
    }
}
