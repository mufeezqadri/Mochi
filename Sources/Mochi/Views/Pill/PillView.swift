import AppKit
import SwiftUI

/// Window-side state the pill's view reacts to (set by `PillController`).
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
}

/// The AI pill: only text inside (the question, smaller and dimmer, then the
/// answer), white with a soft shadow on smoky glass, plus a slim row with
/// the brain label and a few small controls.
struct PillView: View {
    let model: PillModel
    let chrome: PillChrome
    let actions: PillActions

    @FocusState private var fieldFocused: Bool
    @State private var hovering = false
    @State private var answerHeight: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        content
            .padding(.leading, PillMetrics.leadingPadding)
            .padding(.trailing, PillMetrics.trailingPadding)
            .padding(.vertical, PillMetrics.verticalPadding)
            .frame(width: PillMetrics.width, alignment: .topLeading)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { chrome.size = $0 }
            .background { GlassSurface(cornerRadius: PillMetrics.cornerRadius(forHeight: chrome.size.height), dim: PillGlass.dim(forLuminance: chrome.backdropLuminance)) }
            .contentShape(RoundedRectangle(cornerRadius: PillMetrics.cornerRadius(forHeight: chrome.size.height), style: .continuous))
            // Dragging is handled by `PillPanel.sendEvent` (window level).
            .onHover {
                hovering = $0
                actions.hovered($0)
            }
            // Emerge from the notch: swell from a drop at the top, unblur.
            .scaleEffect(chrome.shown ? 1 : (reduceMotion ? 0.96 : 0.22), anchor: .top)
            .blur(radius: chrome.shown || reduceMotion ? 0 : 10)
            .opacity(chrome.shown ? 1 : 0)
            .animation(Theme.Motion.adaptive(chrome.shown ? Theme.Motion.flow : Theme.Motion.settle), value: chrome.shown)
            .animation(Theme.Motion.adaptive(Theme.Motion.gentle), value: model.phase)
            .animation(Theme.Motion.adaptive(Theme.Motion.hover), value: hovering)
            .onChange(of: chrome.focusRequests) { fieldFocused = true }
            .onKeyPress(.escape) {
                actions.close()
                return .handled
            }
            .environment(\.colorScheme, .dark)
    }

    private var glow: Double {
        switch model.phase {
        case .listening: 1
        case .thinking, .answering: 0.6
        default: fieldFocused ? 0.4 : 0
        }
    }

    @ViewBuilder private var content: some View {
        VStack(alignment: .leading, spacing: 7) {
            header
            if !model.question.isEmpty {
                Text(model.question)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(4)
                    .foregroundStyle(.white.opacity(0.8))
                    .shadow(color: .black.opacity(0.5), radius: 1, y: 0.5)
                    .shadow(color: .black.opacity(0.3), radius: 6, y: 1)
                    .transition(.opacity)
            }
            body(for: model.phase)
            if let attachment = model.attachment, showsField {
                AttachmentChip(attachment: attachment, remove: model.removeAttachment)
            }
            if showsField { field }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            BrainMenu(model: model, openSettings: actions.openSettings)
            if let note = model.note {
                Text(note)
                    .font(.system(size: 10.5, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .opacity(0.62)
                    .pillText(0.7)
                    // The note gives way first, so the chips never wrap.
                    .layoutPriority(-1)
                    .transition(.opacity)
            }
            Spacer(minLength: 4)
            if !model.handOffText.isEmpty, model.phase != .listening {
                ForEach(HandOff.allCases, id: \.self) { target in
                    Button { model.handOff(to: target) } label: {
                        Text(target.shortTitle + " ↗")
                    }
                    .buttonStyle(PillChipStyle(compact: true))
                    .fixedSize()
                    .help(target.title)
                    .accessibilityLabel(target.title)
                }
            }
            PillGlyph(systemName: "gearshape.fill", label: "AI Settings", action: actions.openSettings)
                .opacity(hovering ? 1 : 0.55)
            PillGlyph(systemName: "minus", label: "Minimize", action: actions.minimize)
            PillGlyph(systemName: "xmark", label: "Close", action: actions.close)
        }
    }

    // MARK: Body by phase

    @ViewBuilder private func body(for phase: PillModel.Phase) -> some View {
        switch phase {
        case .thinking:
            ThinkingDots(active: true)
                .frame(height: 20)
        case .setup(let help):
            SetupSteps(help: help, openSettings: actions.openSettings)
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
        case .failed(let message):
            Text(message)
                .font(.system(size: 13.5, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)
                .opacity(0.9)
                .pillText()
        case .listening:
            listening
        case .idle, .answering:
            if !model.answer.isEmpty {
                answer
                if model.canCopyAnswer {
                    Button { model.copyAnswer() } label: {
                        Label("Copy", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(PillChipStyle(compact: true))
                    .fixedSize()
                    .help("Copy the answer")
                    .accessibilityLabel("Copy answer")
                }
            }
        }
    }

    private var answer: some View {
        let overflowing = answerHeight > PillMetrics.answerMaxHeight
        return ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(Self.rendered(model.answer))
                        .font(.system(size: 15, weight: .medium))
                        .lineSpacing(2.5)
                        .tint(Color(red: 0.78, green: 0.92, blue: 0.95))
                        .pillText()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { answerHeight = $0 }
                    Color.clear.frame(height: 1).id("end")
                }
            }
            .frame(height: min(max(answerHeight, 1), PillMetrics.answerMaxHeight))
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
            .onChange(of: model.answer) {
                if model.isBusy, overflowing { proxy.scrollTo("end", anchor: .bottom) }
            }
        }
    }

    private var listening: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            ListeningDot()
            Text(model.draft.isEmpty ? "Listening…" : model.draft)
                .font(.system(size: 15, weight: .medium))
                .opacity(model.draft.isEmpty ? 0.6 : 1)
                .fixedSize(horizontal: false, vertical: true)
                .pillText()
                .contentTransition(.opacity)
        }
    }

    // MARK: Field

    private var showsField: Bool {
        switch model.phase {
        case .listening, .thinking: false
        default: true
        }
    }

    private var field: some View {
        HStack(spacing: 8) {
            TextField("", text: Binding(get: { model.draft }, set: { model.draft = $0 }), axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 15, weight: .medium))
                .lineLimit(1...4)
                .foregroundStyle(.white)
                .tint(.white)
                .shadow(color: .black.opacity(0.5), radius: 1, y: 0.5)
                .shadow(color: .black.opacity(0.3), radius: 6, y: 1)
                .focused($fieldFocused)
                // The system prompt can't carry the halo, so draw our own.
                .background(alignment: .leading) {
                    if model.draft.isEmpty {
                        Text(model.history.isEmpty ? "Ask anything…" : "Ask a follow-up…")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.white.opacity(0.7))
                            .shadow(color: .black.opacity(0.5), radius: 1, y: 0.5)
                            .shadow(color: .black.opacity(0.3), radius: 6, y: 1)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .onSubmit { model.submit() }
            if model.phase == .answering {
                PillGlyph(systemName: "stop.fill", label: "Stop", action: model.stop)
            } else if !model.draft.isEmpty {
                PillGlyph(systemName: "arrow.up", label: "Ask", action: model.submit)
            } else {
                Text(model.settings.shortcut.display)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .opacity(0.5)
                    .pillText(0.6)
                    .help("Hold \(model.settings.shortcut.display) to talk")
            }
        }
        .padding(.top, model.question.isEmpty ? 0 : 3)
    }

    /// Inline Markdown (bold, italics, code, links), whitespace kept.
    static func rendered(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}

// MARK: - Pieces

/// The brain label: the brain answering (or that would), with a menu to switch.
private struct BrainMenu: View {
    let model: PillModel
    let openSettings: () -> Void

    var body: some View {
        let offered = BrainChoice.offered(apple: model.apple)
        Menu {
            Picker("Answer with", selection: Binding(get: { model.settings.preference }, set: { model.choose($0) })) {
                Text("Automatic").tag(BrainPreference.automatic)
                ForEach(offered, id: \.self) { kind in
                    Text(kind == .gemini ? "Gemini (sent to Google)" : "Apple Intelligence (on this Mac)")
                        .tag(kind == .apple ? BrainPreference.apple : BrainPreference.gemini)
                }
            }
            .pickerStyle(.inline)
            Divider()
            Button("AI Settings…", action: openSettings)
        } label: {
            HStack(spacing: 4) {
                Text(model.labelBrain?.shortName ?? "Set up")
                Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold))
            }
            .buttonText()
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(Capsule().fill(.white.opacity(0.13)))
            .overlay(Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 0.75))
            .pillText(0.6)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Answering with \(model.labelBrain?.title ?? "nothing yet"). Change")
    }
}

/// The copied text attached to the question: a quoted first line, the
/// character count, and a button to take it off.
private struct AttachmentChip: View {
    let attachment: PillAttachment
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "text.quote").font(.system(size: 10, weight: .semibold))
            Text("\u{201C}\(attachment.firstLine)\u{201D}")
                .lineLimit(1)
                .truncationMode(.tail)
            Text("\(attachment.characterCount) characters")
                .opacity(0.6)
                .fixedSize()
            Button(action: remove) {
                Image(systemName: "xmark.circle.fill").font(.system(size: 11))
            }
            .buttonStyle(.plain)
            .help("Remove the attached text")
            .accessibilityLabel("Remove attached text")
        }
        .font(.system(size: 11, weight: .medium))
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(.white.opacity(0.12)))
        .overlay(Capsule().strokeBorder(.white.opacity(0.2), lineWidth: 0.75))
        .pillText(0.6)
    }
}

/// A small glyph button that reads on the smoky glass.
private struct PillGlyph: View {
    let systemName: String
    let label: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 10, weight: .bold))
                .frame(width: 20, height: 20)
                .background(Circle().fill(.white.opacity(hovering ? 0.2 : 0)))
                .pillText(0.7)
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
                .padding(.horizontal, compact ? 7 : 11)
                .padding(.vertical, compact ? 2.5 : 5)
                .background(Capsule().fill(.white.opacity(hovering ? 0.22 : 0.13)))
                .overlay(Capsule().strokeBorder(.white.opacity(0.24), lineWidth: 0.75))
                .pillText(0.6)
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
                    Text("\(index + 1).").monospacedDigit().opacity(0.7)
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

/// Three soft dots breathing while the brain thinks. Runs only while shown.
private struct ThinkingDots: View {
    var active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !active || reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 5) {
                ForEach(0..<3) { i in
                    Circle()
                        .fill(.white)
                        .frame(width: 6, height: 6)
                        .opacity(reduceMotion ? 0.7 : 0.35 + 0.55 * max(0, sin(t * 4.2 - Double(i) * 0.7)))
                }
            }
            .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
        }
        .accessibilityLabel("Thinking")
    }
}

/// A small pulsing dot while listening.
private struct ListeningDot: View {
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Circle()
            .fill(Color(red: 0.98, green: 0.62, blue: 0.62))
            .frame(width: 8, height: 8)
            .scaleEffect(pulse ? 1.25 : 0.85)
            .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) { pulse = true }
            }
            .accessibilityLabel("Listening")
    }
}
