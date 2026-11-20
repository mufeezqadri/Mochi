import AppKit
import SwiftUI

/// Window-side state the pill's view reacts to (set by `PillController`,
/// and by the view for what only it knows: its size, the pointer).
@MainActor
@Observable
final class PillChrome {
    /// False while the pill is still inside the notch (or drifting back).
    var shown = false
    /// Bumped to put the cursor in the text field.
    var focusRequests = 0
    /// The pill's laid-out size, reported by the view.
    var size = CGSize(width: PillMetrics.width, height: PillMetrics.restingHeight)
    /// The pointer is on the pill.
    var hovering = false
    /// Picked up and being dragged.
    var lifted = false
    /// How bright the backdrop probably is (0…1), for the adaptive dim.
    var backdropLuminance = PillGlass.estimatedLuminance(dark: true)
    /// The notch's accent, for the state glow.
    var accent = Theme.daylight(at: .now)
    /// The brain chip, in the window's content view (top-left origin): its menu hangs from here.
    var brainChipFrame = CGRect.zero

    /// Settings, minimize and close: only while the pointer is on the pill
    /// (the keyboard reaches them with ⌘, ⌘M and ⌘W).
    var showsWindowControls: Bool { hovering }
}

/// What the pill asks of its window.
struct PillActions {
    var close: () -> Void = {}
    /// Shrink into the ball, keeping the conversation.
    var minimize: () -> Void = {}
    var openSettings: () -> Void = {}
    /// The pointer came onto (true) or left (false) the pill.
    var hovered: (Bool) -> Void = { _ in }
    /// The brain chip was clicked: show its menu (⌘K does the same).
    var openBrainMenu: () -> Void = {}
}

/// The AI pill. At rest a single row: Mochi's face, the field and the brain
/// chip (settings, minimize and close join it on hover). Asking grows it
/// downward: the question, the answer appearing word by word, then an action
/// bar. Cream text on warm, dimmed glass; colour only for state, as a glow.
struct PillView: View {
    let model: PillModel
    let chrome: PillChrome
    let actions: PillActions

    @FocusState private var fieldFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let radius = PillMetrics.cornerRadius(forHeight: chrome.size.height)
        let lift = PillLift.look(lifted: chrome.lifted, reduceMotion: reduceMotion)
        let glow = model.glow
        content
            .padding(.leading, PillMetrics.leadingPadding)
            .padding(.trailing, PillMetrics.trailingPadding)
            .padding(.vertical, PillMetrics.verticalPadding)
            .frame(width: PillMetrics.width, alignment: .topLeading)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { chrome.size = $0 }
            .background {
                ZStack {
                    StateGlow(glow: glow, accent: chrome.accent, cornerRadius: radius)
                    GlassSurface(cornerRadius: radius, dim: PillGlass.dim(forLuminance: chrome.backdropLuminance), lift: lift)
                        .animation(Theme.Motion.drift, value: chrome.backdropLuminance)
                    RimLight(glow: glow, accent: chrome.accent, cornerRadius: radius)
                }
            }
            .contentShape(PillMetrics.shape(cornerRadius: radius))
            // Dragging is handled by `PillPanel.sendEvent` (window level).
            .onHover {
                chrome.hovering = $0
                actions.hovered($0)
            }
            // Picked up: a touch bigger, settling back on release.
            .scaleEffect(lift.scale)
            .animation(Theme.Motion.adaptive(chrome.lifted ? Theme.Motion.ripple : Theme.Motion.settle), value: lift)
            // Emerge from the notch: swell from a drop at the top, unblur.
            .scaleEffect(chrome.shown ? 1 : (reduceMotion ? 0.96 : 0.22), anchor: .top)
            .blur(radius: chrome.shown || reduceMotion ? 0 : 10)
            .opacity(chrome.shown ? 1 : 0)
            .animation(Theme.Motion.adaptive(chrome.shown ? Theme.Motion.flow : Theme.Motion.settle), value: chrome.shown)
            .animation(Theme.Motion.adaptive(Theme.Motion.gentle), value: model.phase)
            .animation(Theme.Motion.adaptive(Theme.Motion.hover), value: chrome.showsWindowControls)
            .onChange(of: chrome.focusRequests) { fieldFocused = true }
            .accessibilityAction(named: "AI Settings", actions.openSettings)
            .accessibilityAction(named: "Minimize", actions.minimize)
            .accessibilityAction(named: "Close", actions.close)
            .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            inputRow
            Group {
                if let note = model.note, !model.showsActionBar {
                    Text(note)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(2)
                        .pillText(PillGlass.secondaryOpacity)
                        .padding(.top, 2)
                        .transition(.opacity)
                }
                if let attachment = model.attachment, model.phase != .listening {
                    AttachmentBlock(attachment: attachment, showsActions: !model.isBusy,
                                    run: model.run, remove: model.removeAttachment)
                        .padding(.top, 10)
                }
                if !model.question.isEmpty, model.phase != .listening {
                    QuestionEcho(text: model.question, shimmers: model.glow.look(reduceMotion: reduceMotion).shimmers,
                                 accent: chrome.accent)
                        .padding(.top, 12)
                        .transition(.opacity)
                }
                phaseBody
                if model.showsActionBar {
                    ActionBar(model: model)
                        .padding(.top, 14)
                        .transition(.opacity)
                }
            }
            .padding(.leading, PillMetrics.textInset)
        }
    }

    // MARK: Input row

    private var inputRow: some View {
        HStack(alignment: .top, spacing: PillMetrics.rowSpacing) {
            MochiMark(mood: mood)
                .frame(width: PillMetrics.faceSide, height: PillMetrics.faceSide)
            Group {
                if model.phase == .listening { listeningWords } else { field }
            }
            .frame(maxWidth: .infinity, minHeight: PillMetrics.hitArea, alignment: .leading)
            BrainChip(model: model, open: actions.openBrainMenu)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { chrome.brainChipFrame = $0 }
            if chrome.showsWindowControls {
                HStack(spacing: 0) {
                    PillGlyph(systemName: "gearshape.fill", label: "AI Settings (⌘,)", action: actions.openSettings)
                    PillGlyph(systemName: "minus", label: "Minimize (⌘M)", action: actions.minimize)
                    PillGlyph(systemName: "xmark", label: "Close (⌘W)", action: actions.close)
                }
                .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .trailing)))
            }
        }
    }

    private var mood: BallFace.Mood {
        switch model.phase {
        case .listening: .delighted
        case .thinking, .answering: .thinking
        default: .content
        }
    }

    private var placeholder: String {
        if model.attachment != nil { return "Ask about the copied text…" }
        let conversing = !model.history.isEmpty || !model.answer.isEmpty || model.isBusy
        return conversing ? "Ask a follow-up…" : "Ask anything…"
    }

    private var field: some View {
        TextField("", text: Binding(get: { model.draft }, set: { model.draft = $0 }), axis: .vertical)
            .textFieldStyle(.plain)
            .font(.system(size: PillMetrics.fieldFontSize, weight: .medium, design: .rounded))
            .lineLimit(1...4)
            .foregroundStyle(PillGlass.inkColor)
            .tint(PillGlass.inkColor)
            .focused($fieldFocused)
            // The system placeholder is too faint on dark glass: draw our own.
            .background(alignment: .leading) {
                if model.draft.isEmpty {
                    Text(placeholder)
                        .font(.system(size: PillMetrics.fieldFontSize, weight: .medium, design: .rounded))
                        .lineLimit(1)
                        .pillText(PillGlass.secondaryOpacity)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            // Return is the window's (see `PillKey`); this is a fallback.
            .onSubmit { model.submit() }
            .padding(.vertical, 2)
            .accessibilityLabel("Ask")
    }

    private var listeningWords: some View {
        Text(model.draft.isEmpty ? "Listening…" : model.draft)
            .font(.system(size: PillMetrics.fieldFontSize, weight: .medium, design: .rounded))
            .lineLimit(4)
            .fixedSize(horizontal: false, vertical: true)
            .pillText(model.draft.isEmpty ? PillGlass.secondaryOpacity : PillGlass.primaryOpacity)
            .padding(.vertical, 2)
            .contentTransition(.opacity)
            .accessibilityLabel(model.draft.isEmpty ? "Listening" : model.draft)
    }

    // MARK: Body by phase

    @ViewBuilder private var phaseBody: some View {
        switch model.phase {
        case .setup(let help):
            SetupSteps(help: help, openSettings: actions.openSettings)
                .padding(.top, 8)
        case .needsPermission:
            VStack(alignment: .leading, spacing: 8) {
                Text("To talk to the pill, allow Microphone and Speech Recognition for Mochi in System Settings › Privacy & Security.")
                    .font(.system(size: 13.5, weight: .medium))
                    .fixedSize(horizontal: false, vertical: true)
                    .pillText()
                Button("Open Privacy Settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
                }
                .buttonStyle(PillChipStyle())
            }
            .padding(.top, 10)
        case .failed(let message):
            Text(message)
                .font(.system(size: 13.5, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)
                .pillText()
                .padding(.top, 8)
        case .idle, .answering:
            if !model.answer.isEmpty {
                AnswerView(model: model, link: chrome.accent.accentText)
                    .padding(.top, 6)
            }
        case .listening, .thinking:
            // The live words and the shimmering question say it.
            EmptyView()
        }
    }

    /// Inline Markdown (bold, italics, code, links), whitespace kept.
    static func rendered(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}

// MARK: - Glow

/// The accent halo outside the rim: breathing with the voice, steady while
/// answering, fading out slowly when it's done. Never inside the glass, so
/// it can't cost the text any contrast.
private struct StateGlow: View {
    var glow: PillGlow
    var accent: Accent
    var cornerRadius: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let look = glow.look(reduceMotion: reduceMotion)
        let shape = PillMetrics.shape(cornerRadius: cornerRadius)
        // A coloured shadow, not a blur: it spreads past the shape the same
        // way everywhere (a blur may be clipped to the view's frame).
        shape.fill(accent.from)
            .shadow(color: accent.from, radius: look.radius)
            .shadow(color: accent.from.opacity(0.7), radius: look.radius * 0.4)
            .mask { OutsideOf(cornerRadius: cornerRadius).fill(style: FillStyle(eoFill: true)) }
            .opacity(look.opacity)
            .animation(glow == .none ? .easeOut(duration: 1.5) : Theme.Motion.adaptive(Theme.Motion.ripple), value: look)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A thin accent rim while anything is happening, and, while thinking, a
/// highlight travelling round it (one lap every 2.4s, frames only then).
private struct RimLight: View {
    var glow: PillGlow
    var accent: Accent
    var cornerRadius: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let look = glow.look(reduceMotion: reduceMotion)
        let shape = PillMetrics.shape(cornerRadius: cornerRadius)
        ZStack {
            shape.strokeBorder(accent.from, lineWidth: 1)
                .opacity(min(1, look.opacity * 1.2))
            if look.travels {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
                    let lap = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.4) / 2.4
                    // Fade through the accent itself: `.clear` is black at
                    // zero alpha and would smudge the gradient dark.
                    let sweep = AngularGradient(
                        stops: [
                            .init(color: accent.from.opacity(0), location: 0),
                            .init(color: accent.from, location: 0.07),
                            .init(color: .white, location: 0.11),
                            .init(color: accent.to, location: 0.15),
                            .init(color: accent.to.opacity(0), location: 0.24),
                            .init(color: accent.to.opacity(0), location: 1),
                        ],
                        center: .center, angle: .degrees(lap * 360)
                    )
                    shape.strokeBorder(sweep, lineWidth: 1.5)
                        .shadow(color: accent.from.opacity(0.9), radius: 5)
                }
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: glow == .none ? 1.5 : 0.3), value: look)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Pieces

/// Mochi's face (the ball's), small, as the input row's prompt mark.
private struct MochiMark: View {
    var mood: BallFace.Mood

    var body: some View {
        ZStack {
            Circle().fill(.white.opacity(0.08))
            Circle().strokeBorder(.white.opacity(0.14), lineWidth: 0.5)
            Face(mood: mood, gaze: .zero, blinking: false)
                .scaleEffect(0.68)
        }
        .animation(Theme.Motion.adaptive(Theme.Motion.ripple), value: mood)
        .accessibilityHidden(true)
    }
}

/// The question, quieter than the answer. While thinking, a band of the
/// accent's light sweeps across it.
private struct QuestionEcho: View {
    let text: String
    let shimmers: Bool
    let accent: Accent

    var body: some View {
        let words = Text(text)
            .font(.system(size: PillMetrics.questionFontSize, weight: .semibold))
        words
            .lineLimit(3)
            .fixedSize(horizontal: false, vertical: true)
            .pillText(PillGlass.secondaryOpacity)
            .overlay(alignment: .topLeading) {
                if shimmers {
                    TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
                        let pass = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
                        let centre = -0.4 + pass * 1.8
                        words
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                            .foregroundStyle(accent.accentText)
                            .mask(
                                LinearGradient(colors: [.clear, .black, .clear],
                                               startPoint: UnitPoint(x: centre - 0.3, y: 0.5),
                                               endPoint: UnitPoint(x: centre + 0.3, y: 0.5))
                            )
                    }
                    .accessibilityHidden(true)
                    .transition(.opacity)
                }
            }
            .accessibilityLabel(shimmers ? "\(text). Thinking" : text)
    }
}

/// The answer, revealed word by word as it streams (all at once under
/// Reduce Motion). Grows the pill until it's tall, then scrolls, pinned to
/// the newest words while they arrive.
private struct AnswerView: View {
    let model: PillModel
    let link: Color
    @State private var height: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let reveal = model.reveal
        let overflowing = height > PillMetrics.answerMaxHeight
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    TimelineView(RevealSchedule(finish: reduceMotion ? .distantPast : reveal.finish)) { context in
                        Text(PillView.rendered(reduceMotion ? model.answer : reveal.visibleText(at: context.date)))
                            .font(.system(size: PillMetrics.answerFontSize, weight: .regular))
                            .lineSpacing(3.5)
                            .tint(link)
                            .pillText()
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                    Color.clear.frame(height: 1).id("end")
                }
            }
            .frame(height: min(max(height, 1), PillMetrics.answerMaxHeight))
            .mask {
                // Fade the edges once it scrolls, so cut-off lines read as more.
                LinearGradient(
                    stops: overflowing
                        ? [.init(color: .clear, location: 0), .init(color: .black, location: 0.06),
                           .init(color: .black, location: 0.92), .init(color: .clear, location: 1)]
                        : [.init(color: .black, location: 0), .init(color: .black, location: 1)],
                    startPoint: .top, endPoint: .bottom
                )
            }
            .onChange(of: height) {
                if overflowing, model.isBusy || !model.reveal.isComplete(at: Date()) {
                    proxy.scrollTo("end", anchor: .bottom)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.answer)
    }
}

/// Frames at 30 per second until the reveal catches up, then none.
private struct RevealSchedule: TimelineSchedule {
    var finish: Date

    func entries(from start: Date, mode: TimelineScheduleMode) -> [Date] {
        guard finish > start else { return [start] }
        var dates: [Date] = []
        var date = start
        while date < finish {
            dates.append(date)
            date = date.addingTimeInterval(1.0 / 30)
        }
        dates.append(finish)
        return dates
    }
}

/// Copy and the hand-offs once there's an answer (Stop while it streams),
/// each with its key; a note or the ↑ hint at the end.
private struct ActionBar: View {
    let model: PillModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Rectangle()
                .fill(PillGlass.inkColor.opacity(0.12))
                .frame(height: 0.5)
            HStack(spacing: 6) {
                if model.phase == .answering {
                    Button(action: model.stop) {
                        KeyedLabel(symbol: "stop.fill", title: "Stop", keys: "⌘.")
                    }
                    .help("Stop the answer")
                } else {
                    Button(action: model.copyAnswer) {
                        KeyedLabel(symbol: "doc.on.doc", title: "Copy", keys: "⌘C")
                    }
                    .help("Copy the answer")
                    .accessibilityLabel("Copy answer")
                    ForEach(HandOff.allCases, id: \.self) { target in
                        Button { model.handOff(to: target) } label: {
                            KeyedLabel(title: target.shortTitle, trailingSymbol: "arrow.up.right")
                        }
                        .help(target.title)
                        .accessibilityLabel(target.title)
                    }
                }
                Spacer(minLength: 8)
                if let note = model.note {
                    Text(note)
                        .font(.system(size: 11.5, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .pillText(PillGlass.secondaryOpacity)
                        .layoutPriority(-1)
                        .transition(.opacity)
                } else if model.draft.isEmpty, model.lastQuestion != nil, !model.isBusy {
                    KeyedLabel(title: "Edit", keys: "↑")
                        .pillText(PillGlass.secondaryOpacity)
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(PillChipStyle(compact: true))
        }
    }
}

/// A label with an optional glyph and its shortcut, the key quieter.
private struct KeyedLabel: View {
    var symbol: String?
    var title: String
    var keys: String?
    var trailingSymbol: String?

    var body: some View {
        HStack(spacing: 5) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 10, weight: .semibold))
            }
            Text(title)
            if let trailingSymbol {
                Image(systemName: trailingSymbol).font(.system(size: 8.5, weight: .bold))
            }
            if let keys {
                Text(keys)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded).monospacedDigit())
                    .opacity(PillGlass.hintOpacity / PillGlass.primaryOpacity)
            }
        }
        .font(Theme.button)
        .lineLimit(1)
    }
}

/// The brain answering (or that would), with a menu to switch. Trailing:
/// it's a mode, not a title.
private struct BrainChip: View {
    let model: PillModel
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 4) {
                Text(model.labelBrain?.shortName ?? "Set up")
                Image(systemName: "chevron.down").font(.system(size: 7.5, weight: .bold))
            }
            .font(Theme.button)
            .lineLimit(1)
            .padding(.horizontal, 9)
            .frame(height: 22)
            .background(Capsule().fill(PillGlass.inkColor.opacity(hovering ? 0.16 : 0.09)))
            .overlay(Capsule().strokeBorder(PillGlass.inkColor.opacity(0.16), lineWidth: 0.5))
            .pillText(0.92)
            .frame(height: PillMetrics.hitArea)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .fixedSize()
        .onHover { hovering = $0 }
        .liquidAnimation(Theme.Motion.hover, value: hovering)
        .help("Answer with… (⌘K)")
        .accessibilityLabel("Answering with \(model.labelBrain?.title ?? "nothing yet"). Change")
    }
}

/// The copied text attached to the question: a quoted first line, the
/// character count and a button to take it off; under it, what ⌘1–4 do.
private struct AttachmentBlock: View {
    let attachment: PillAttachment
    let showsActions: Bool
    let run: (ClipboardAIAction) -> Void
    let remove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "text.quote").font(.system(size: 10, weight: .semibold))
                Text("\u{201C}\(attachment.firstLine)\u{201D}")
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text("\(attachment.characterCount) characters")
                    .opacity(PillGlass.secondaryOpacity)
                    .fixedSize()
                Button(action: remove) {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .help("Remove the attached text")
                .accessibilityLabel("Remove attached text")
            }
            .font(.system(size: 11.5, weight: .medium))
            .pillText()
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Capsule().fill(PillGlass.inkColor.opacity(0.09)))
            .overlay(Capsule().strokeBorder(PillGlass.inkColor.opacity(0.16), lineWidth: 0.5))
            if showsActions {
                HStack(spacing: 6) {
                    ForEach(Array(ClipboardAIAction.menuActions.enumerated()), id: \.offset) { index, action in
                        Button { run(action) } label: {
                            KeyedLabel(title: action == .fixGrammar ? "Fix" : action.title, keys: "⌘\(index + 1)")
                        }
                        .help(action.title)
                        .accessibilityLabel(action.title)
                    }
                }
                .buttonStyle(PillChipStyle(compact: true))
            }
        }
    }
}

/// A window control: a 12pt glyph in a 26pt hit area.
private struct PillGlyph: View {
    let systemName: String
    let label: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: PillMetrics.glyphSize, weight: .semibold))
                .frame(width: PillMetrics.hitArea, height: PillMetrics.hitArea)
                .background(Circle().fill(PillGlass.inkColor.opacity(hovering ? 0.14 : 0)))
                .pillText(0.9)
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering = $0 }
        .liquidAnimation(Theme.Motion.hover, value: hovering)
        .help(label)
        .accessibilityLabel(label)
    }
}

/// A glassy chip button for inside the pill.
struct PillChipStyle: ButtonStyle {
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        Chip(configuration: configuration, compact: compact)
    }

    private struct Chip: View {
        let configuration: Configuration
        let compact: Bool
        @State private var hovering = false

        var body: some View {
            configuration.label
                .buttonText()
                .padding(.horizontal, compact ? 8 : 11)
                .padding(.vertical, compact ? 4 : 5.5)
                .background(Capsule().fill(PillGlass.inkColor.opacity(hovering ? 0.17 : 0.09)))
                .overlay(Capsule().strokeBorder(PillGlass.inkColor.opacity(0.16), lineWidth: 0.5))
                .pillText()
                .scaleEffect(configuration.isPressed ? 0.95 : 1)
                .onHover { hovering = $0 }
                .liquidAnimation(Theme.Motion.hover, value: hovering)
                .animation(Theme.Motion.press, value: configuration.isPressed)
        }
    }
}

/// How to get a brain working, in a few plain steps.
private struct SetupSteps: View {
    let help: SetupHelp
    let openSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(help.title)
                .font(.system(size: 15, weight: .semibold))
                .pillText()
            if let lead = help.lead {
                Text(lead)
                    .font(.system(size: 12.5, weight: .medium))
                    .fixedSize(horizontal: false, vertical: true)
                    .pillText()
            }
            ForEach(Array(help.steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(index + 1).").monospacedDigit().opacity(PillGlass.secondaryOpacity)
                    Text(step).fixedSize(horizontal: false, vertical: true)
                }
                .font(.system(size: 12.5, weight: .medium))
                .pillText()
            }
            HStack(spacing: 8) {
                if !help.steps.isEmpty {
                    Button("Get a free key") { NSWorkspace.shared.open(GeminiBrain.keyPage) }
                        .buttonStyle(PillChipStyle())
                }
                Button("AI Settings", action: openSettings)
                    .buttonStyle(PillChipStyle())
            }
            .padding(.top, 2)
        }
    }
}
