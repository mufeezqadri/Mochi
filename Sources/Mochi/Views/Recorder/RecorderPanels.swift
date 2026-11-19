import AppKit
import AVFoundation
import SwiftUI

/// What the recorder's panels ask of the app.
struct RecorderPanelActions {
    var openSettings: (RecorderPermission) -> Void = { _ in }
    var relaunch: () -> Void = {}
    /// Applies a new shortcut; returns a problem to show, or nil.
    var applyShortcut: (Shortcut) -> String? = { _ in nil }
    var shortcutRecording: (Bool) -> Void = { _ in }
    var revealInFinder: (URL) -> Void = { _ in }
    var copyFile: (URL) -> Void = { _ in }
    /// Opens the AI pill with a transcript attached and summarizes it.
    var summarize: (String) -> Void = { _ in }
    /// The panel's content changed size.
    var resized: (CGSize) -> Void = { _ in }
}

/// The dark rounded sheet every recorder panel sits on.
private struct RecorderSheet: ViewModifier {
    var radius: CGFloat = 22

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Theme.base)
                    .overlay(EdgeHighlight(cornerRadius: radius, intensity: 0.12))
                    .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
                    .shadow(color: .black.opacity(0.35), radius: 18, y: 10)
            }
            .foregroundStyle(Theme.text)
            .environment(\.colorScheme, .dark)
            // Room for the shadow inside the window.
            .padding(EdgeInsets(top: 4, leading: 24, bottom: 34, trailing: 24))
    }
}

/// Reports the content's size so the window can follow it (top edge fixed).
private struct ReportsSize: ViewModifier {
    let report: (CGSize) -> Void

    func body(content: Content) -> some View {
        content
            .fixedSize()
            .onGeometryChange(for: CGSize.self) { $0.size } action: { report($0) }
    }
}

// MARK: - Setup

/// The setup panel: what to record, sound, camera, then Start.
struct RecorderSetupView: View {
    let recorder: RecorderModel
    let accent: Accent
    let actions: RecorderPanelActions

    @State private var microphones: [CaptureDeviceChoice] = []
    @State private var cameras: [CaptureDeviceChoice] = []
    @State private var startHovering = false

    private var settings: RecorderSettings { recorder.settings }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            modePicker
            sourceDetail
            soundAndCamera
            if let help = recorder.help {
                PermissionHelpCard(permission: help, accent: accent, actions: actions)
                    .transition(.liquid(blur: 4, scale: 0.97, anchor: .top, offsetY: -4))
            }
            if let message = recorder.message {
                Label(message, systemImage: "exclamationmark.circle")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.warning)
            }
            startButton
            shortcutRow
        }
        .padding(14)
        .frame(width: 330)
        .modifier(RecorderSheet())
        .liquidAnimation(Theme.Motion.ripple, value: recorder.help)
        .liquidAnimation(Theme.Motion.ripple, value: settings.mode)
        .modifier(ReportsSize(report: actions.resized))
        .onAppear {
            microphones = CaptureDevices.microphones()
            cameras = CaptureDevices.cameras()
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            RecordButtonFace(diameter: 18)
            Text("Record")
                .font(Theme.title)
            Spacer()
            GlyphButton(systemName: "xmark", size: 10, tint: Theme.textSecondary, label: "Close") {
                recorder.cancel()
            }
            .help("Close (Esc)")
        }
    }

    private var modePicker: some View {
        HStack(spacing: 6) {
            ForEach(CaptureMode.allCases, id: \.self) { mode in
                let selected = settings.mode == mode
                Button {
                    recorder.setMode(mode)
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: mode.symbol)
                            .font(.system(size: 15, weight: .medium))
                        Text(mode.title)
                            .buttonText()
                    }
                    .foregroundStyle(selected ? Theme.text : Theme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background {
                        RoundedRectangle(cornerRadius: Theme.chipRadius + 2, style: .continuous)
                            .fill(selected ? accent.hover : accent.card)
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: Theme.chipRadius + 2, style: .continuous)
                            .strokeBorder(selected ? accent.accent.opacity(0.7) : accent.hairline, lineWidth: 1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    @ViewBuilder private var sourceDetail: some View {
        switch settings.mode {
        case .display:
            if NSScreen.screens.count > 1 {
                pickerRow(symbol: "display") {
                    Menu {
                        Button("The screen with the pointer") { recorder.displayID = nil }
                        ForEach(NSScreen.screens, id: \.self) { screen in
                            if let id = screen.displayID {
                                Button(screen.localizedName) { recorder.displayID = id }
                            }
                        }
                    } label: {
                        Text(displayName)
                    }
                }
            } else {
                note("Records the whole screen. Mochi itself stays out of the picture.")
            }
        case .window:
            pickerRow(symbol: "macwindow") {
                if recorder.isLoadingWindows && recorder.windows.isEmpty {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini)
                        Text("Finding windows…").font(Theme.body).foregroundStyle(Theme.textSecondary)
                    }
                } else {
                    Menu {
                        ForEach(recorder.windows) { window in
                            Button(window.shortLabel()) { recorder.chooseWindow(window) }
                        }
                        if recorder.windows.isEmpty {
                            Text("No windows to record")
                        }
                        Divider()
                        Button("Refresh") { Task { await recorder.loadWindows() } }
                    } label: {
                        Text(recorder.window?.shortLabel(limit: 34) ?? "Choose a window…")
                    }
                }
            }
        case .area:
            note("After Start, drag across the part of the screen you want to record.")
        }
    }

    private var displayName: String {
        guard let id = recorder.displayID,
              let screen = NSScreen.screens.first(where: { $0.displayID == id }) else {
            return "The screen with the pointer"
        }
        return screen.localizedName
    }

    private var soundAndCamera: some View {
        VStack(spacing: 0) {
            toggleRow(symbol: settings.microphoneOn ? "mic.fill" : "mic.slash.fill", title: "Microphone",
                      isOn: Binding(get: { settings.microphoneOn }, set: { recorder.setMicrophone($0) })) {
                if settings.microphoneOn {
                    deviceMenu(devices: microphones, selected: settings.microphoneID,
                               fallback: CaptureDevices.defaultMicrophoneName ?? "Default") { settings.microphoneID = $0 }
                }
            }
            Divider().overlay(accent.hairline).padding(.leading, Self.iconColumn + Self.iconGap)
            toggleRow(symbol: settings.systemAudioOn ? "speaker.wave.2.fill" : "speaker.slash.fill", title: "System audio",
                      isOn: Binding(get: { settings.systemAudioOn }, set: { recorder.setSystemAudio($0) })) {
                if settings.systemAudioOn {
                    Text("Sound from your Mac")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            Divider().overlay(accent.hairline).padding(.leading, Self.iconColumn + Self.iconGap)
            toggleRow(symbol: settings.cameraOn ? "video.fill" : "video.slash.fill", title: "Camera bubble",
                      isOn: Binding(get: { settings.cameraOn }, set: { recorder.setCamera($0) })) {
                if settings.cameraOn {
                    deviceMenu(devices: cameras, selected: settings.cameraID,
                               fallback: CaptureDevices.defaultCameraName ?? "Default") { settings.cameraID = $0 }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity)
        .card(accent: accent, radius: 14)
    }

    /// One row of the grid: icon column, title (with the device on a second
    /// line), then the switch. Every row starts and ends at the same place.
    private func toggleRow<Detail: View>(symbol: String, title: String, isOn: Binding<Bool>,
                                         @ViewBuilder detail: () -> Detail) -> some View {
        HStack(alignment: .center, spacing: Self.iconGap) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isOn.wrappedValue ? accent.accentText : Theme.textTertiary)
                .frame(width: Self.iconColumn, height: 20)
                .contentTransition(.symbolEffect(.replace))
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(Theme.body)
                    .lineLimit(1)
                detail()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Toggle(title, isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .tint(Theme.record)
        }
        .padding(.vertical, 8)
    }

    /// The chosen device in small grey text; a menu when there is a choice.
    @ViewBuilder
    private func deviceMenu(devices: [CaptureDeviceChoice], selected: String?, fallback: String,
                            choose: @escaping (String?) -> Void) -> some View {
        let name = devices.first { $0.id == selected }?.name ?? fallback
        if devices.count > 1 {
            Menu {
                Button("System default (\(fallback))") { choose(nil) }
                Divider()
                ForEach(devices) { device in
                    Button(device.name) { choose(device.id) }
                }
            } label: {
                HStack(spacing: 3) {
                    Text(name)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 7, weight: .bold))
                }
                .font(Theme.caption)
                .foregroundStyle(Theme.textSecondary)
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .help("Choose the device")
        } else {
            Text(name)
                .font(Theme.caption)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }

    /// Width of the icon column and the gap after it, shared by every row so
    /// titles line up (and the dividers start where the titles do).
    private static let iconColumn: CGFloat = 20
    private static let iconGap: CGFloat = 10

    private func pickerRow<Content: View>(symbol: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: Self.iconGap) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(accent.accentText)
                .frame(width: Self.iconColumn)
            content()
                .menuStyle(.borderlessButton)
                .font(Theme.body)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .card(accent: accent, radius: 14)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(Theme.caption)
            .foregroundStyle(Theme.textTertiary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var startButton: some View {
        Button {
            recorder.begin()
        } label: {
            HStack(spacing: 7) {
                Circle().fill(.white).frame(width: 9, height: 9)
                Text("Start Recording")
                    .buttonText()
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(RecordFilledStyle(padding: EdgeInsets(top: 9, leading: 14, bottom: 9, trailing: 14)))
        .keyboardShortcut(.defaultAction)
        .help("Start after a 3-second countdown")
    }

    private var shortcutRow: some View {
        HStack(alignment: .center, spacing: 8) {
            Text("Start and stop with")
                .font(Theme.caption)
                .foregroundStyle(Theme.textTertiary)
            Spacer(minLength: 4)
            ShortcutRecorder(shortcut: settings.shortcut, accent: accent, defaultShortcut: .recordScreen,
                             apply: actions.applyShortcut, onRecording: actions.shortcutRecording)
        }
    }
}

/// Plain words when a permission was refused, and the way to fix it.
private struct PermissionHelpCard: View {
    let permission: RecorderPermission
    let accent: Accent
    let actions: RecorderPanelActions

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(permission.title, systemImage: "lock.fill")
                .font(Theme.label)
                .foregroundStyle(Theme.warning)
            Text(permission.explanation)
                .font(Theme.caption)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                Button("Open System Settings") { actions.openSettings(permission) }
                    .buttonText()
                    .buttonStyle(SurfaceButtonStyle(accent: accent))
                if permission == .screen {
                    Button("Quit & Reopen") { actions.relaunch() }
                        .buttonText()
                        .buttonStyle(SurfaceButtonStyle(accent: accent))
                }
            }
        }
        .padding(Theme.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(accent: accent, radius: 14)
    }
}

// MARK: - Countdown

/// 3, 2, 1 in the middle of what is about to be recorded.
struct RecorderCountdownView: View {
    let recorder: RecorderModel

    var body: some View {
        let n: Int = if case .countdown(let n) = recorder.phase { n } else { 1 }
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(Theme.base.opacity(0.94))
                Circle()
                    .strokeBorder(Theme.record.opacity(0.7), lineWidth: 3)
                Text("\(n)")
                    .font(Theme.display(64))
                    .foregroundStyle(Theme.text)
                    .contentTransition(.numericText(countsDown: true))
            }
            .frame(width: 132, height: 132)
            .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
            Button("Cancel") { recorder.cancel() }
                .buttonText()
                .foregroundStyle(Theme.textSecondary)
                .buttonStyle(SurfaceButtonStyle())
                .help("Cancel (Esc)")
        }
        .padding(20)
        .liquidAnimation(Theme.Motion.ripple, value: n)
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Recording starts in \(n)")
    }
}

// MARK: - Finished

/// The finished peek: where the movie went, Show in Finder and Copy. The
/// thumbnail drags out like the file itself.
struct RecorderResultView: View {
    let recorder: RecorderModel
    let accent: Accent
    let actions: RecorderPanelActions
    var tools: RecordingToolsModel
    var hovering: (Bool) -> Void = { _ in }

    @State private var thumbnail: NSImage?
    @State private var copied = false

    var body: some View {
        Group {
            switch recorder.phase {
            case .done(let result): done(result)
            case .failed(let failure): failed(failure)
            default: EmptyView()
            }
        }
        .padding(14)
        .frame(width: 340)
        .modifier(RecorderSheet())
        .onHover(perform: hovering)
        .modifier(ReportsSize(report: actions.resized))
    }

    private func done(_ result: RecordingResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                preview(result.url)
                VStack(alignment: .leading, spacing: 3) {
                    Label("Recording saved", systemImage: "checkmark.circle.fill")
                        .font(Theme.title)
                        .foregroundStyle(Theme.text)
                        .labelStyle(TintedIconLabel(tint: Theme.charging))
                    Text(result.url.deletingPathExtension().lastPathComponent)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(details(result))
                        .font(Theme.mono)
                        .foregroundStyle(Theme.textTertiary)
                }
                Spacer(minLength: 0)
                GlyphButton(systemName: "xmark", size: 10, tint: Theme.textSecondary, label: "Close") {
                    recorder.dismissResult()
                }
            }
            if let note = result.note {
                Text(note)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 6) {
                Button {
                    actions.revealInFinder(result.url)
                } label: {
                    Label("Show in Finder", systemImage: "folder").buttonText()
                }
                .buttonStyle(SurfaceButtonStyle(accent: accent))
                Button {
                    actions.copyFile(result.url)
                    Theme.Motion.animate(Theme.Motion.ripple) { copied = true }
                } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .buttonText()
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(SurfaceButtonStyle(accent: accent, prominent: copied))
                .help("Copy the movie, then paste it into Slack, Mail or Messages")
                Spacer(minLength: 0)
            }
            .lineLimit(1)
            .fixedSize(horizontal: false, vertical: true)
            extras(result)
        }
        .task(id: result.url) { thumbnail = await Self.thumbnail(of: result.url) }
    }

    // MARK: Trim, GIF, Transcript

    private func extras(_ result: RecordingResult) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(RecordingToolAction.allCases, id: \.self) { action in
                    Button {
                        tools.start(action, for: result.url)
                    } label: {
                        Label(action.title, systemImage: action.symbol).buttonText()
                    }
                    .buttonStyle(SurfaceButtonStyle(accent: accent))
                    .disabled(tools.state(action).isRunning)
                    .help(Self.help(for: action, duration: result.duration))
                }
                Spacer(minLength: 0)
            }
            .lineLimit(1)
            .fixedSize(horizontal: false, vertical: true)
            if GIFPlan.isCapped(duration: result.duration) {
                Text("A GIF covers the first \(Int(GIFPlan.maxSeconds)) seconds.")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.textTertiary)
            }
            ForEach(RecordingToolAction.allCases, id: \.self) { action in
                toolStatus(action, duration: result.duration)
            }
        }
    }

    private static func help(for action: RecordingToolAction, duration: TimeInterval) -> String {
        switch action {
        case .trim: "Keep part of the recording, as a new file"
        case .gif:
            GIFPlan.isCapped(duration: duration)
                ? "Make a GIF of the first \(Int(GIFPlan.maxSeconds)) seconds"
                : "Make a GIF of the recording"
        case .transcript: "Write down what was said, on this Mac"
        }
    }

    @ViewBuilder
    private func toolStatus(_ action: RecordingToolAction, duration: TimeInterval) -> some View {
        switch tools.state(action) {
        case .idle:
            EmptyView()
        case .running(let progress):
            HStack(spacing: 8) {
                Text(action.working)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                ProgressView(value: progress)
                    .progressViewStyle(.linear)
                    .tint(accent.accentText)
                Button("Cancel") { tools.cancel(action) }
                    .buttonText()
                    .buttonStyle(SurfaceButtonStyle(accent: accent, padding: EdgeInsets(top: 3, leading: 9, bottom: 3, trailing: 9)))
            }
        case .done(let url):
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.charging)
                    Text(url.lastPathComponent)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                    GlyphButton(systemName: "xmark", size: 8, tint: Theme.textTertiary, label: "Dismiss") {
                        tools.clear(action)
                    }
                }
                HStack(spacing: 6) {
                    Button {
                        actions.revealInFinder(url)
                    } label: {
                        Label("Show in Finder", systemImage: "folder").buttonText()
                    }
                    .buttonStyle(SurfaceButtonStyle(accent: accent))
                    if action == .transcript, let text = tools.transcript {
                        Button {
                            actions.summarize(text)
                        } label: {
                            Label("Summarize", systemImage: "sparkles").buttonText()
                        }
                        .buttonStyle(SurfaceButtonStyle(accent: accent, prominent: true))
                    }
                    Spacer(minLength: 0)
                }
                .lineLimit(1)
                .fixedSize(horizontal: false, vertical: true)
            }
        case .failed(let message):
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.warning)
                Text(message)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                GlyphButton(systemName: "xmark", size: 8, tint: Theme.textTertiary, label: "Dismiss") {
                    tools.clear(action)
                }
            }
        }
    }

    private func preview(_ url: URL) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(accent.card)
            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "film")
                    .foregroundStyle(Theme.textTertiary)
            }
            Image(systemName: "play.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white.opacity(0.9))
                .shadow(color: .black.opacity(0.5), radius: 3)
        }
        .frame(width: 104, height: 64)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(accent.hairline, lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture { NSWorkspace.shared.open(url) }
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .help("Click to play, or drag it anywhere")
    }

    private func failed(_ failure: RecordingFailure) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.warning)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Couldn't record")
                        .font(Theme.title)
                    Text(failure.message)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                GlyphButton(systemName: "xmark", size: 10, tint: Theme.textSecondary, label: "Close") {
                    recorder.dismissResult()
                }
            }
            HStack {
                Spacer()
                Button("Try Again") { recorder.openSetup() }
                    .buttonText()
                    .buttonStyle(SurfaceButtonStyle(accent: accent))
            }
        }
    }

    private func details(_ result: RecordingResult) -> String {
        var parts = [RecordingTime.format(result.duration)]
        if let bytes = try? result.url.resourceValues(forKeys: [.fileSizeKey]).fileSize {
            parts.append(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))
        }
        parts.append("on your Shelf")
        return parts.joined(separator: " · ")
    }

    /// A frame from the start of the movie.
    static func thumbnail(of url: URL) async -> NSImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 416, height: 256)
        guard let (image, _) = try? await generator.image(at: CMTime(value: 1, timescale: 2)) else { return nil }
        return NSImage(cgImage: image, size: .zero)
    }
}

/// A label whose icon has its own tint.
private struct TintedIconLabel: LabelStyle {
    let tint: Color

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon.foregroundStyle(tint)
            configuration.title
        }
    }
}

// MARK: - Area picker

/// Covers one screen: drag out the area to record. Esc cancels.
struct AreaPickerView: View {
    let finish: (CGRect?) -> Void

    @State private var start: CGPoint?
    @State private var current: CGPoint?

    private var selection: CGRect? {
        guard let start, let current else { return nil }
        return CGRect(x: min(start.x, current.x), y: min(start.y, current.y),
                      width: abs(current.x - start.x), height: abs(current.y - start.y))
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                // Dim everything but the selection.
                Path { path in
                    path.addRect(CGRect(origin: .zero, size: proxy.size))
                    if let selection { path.addRect(selection) }
                }
                .fill(Color.black.opacity(0.38), style: FillStyle(eoFill: true))

                if let selection {
                    Rectangle()
                        .strokeBorder(Theme.record, lineWidth: 2)
                        .frame(width: selection.width, height: selection.height)
                        .offset(x: selection.minX, y: selection.minY)
                    Text("\(Int(selection.width)) × \(Int(selection.height))")
                        .font(Theme.mono)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Theme.base.opacity(0.9)))
                        .offset(x: selection.minX, y: max(4, selection.minY - 24))
                } else {
                    Text("Drag across what you want to record  ·  Esc to cancel")
                        .font(Theme.title)
                        .foregroundStyle(Theme.text)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Theme.base.opacity(0.92)))
                        .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 1))
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .local)
                    .onChanged { value in
                        if start == nil { start = value.startLocation }
                        current = value.location
                    }
                    .onEnded { _ in
                        let rect = selection
                        start = nil
                        current = nil
                        if let rect, rect.width >= 40, rect.height >= 40 { finish(rect) }
                    }
            )
        }
        .environment(\.colorScheme, .dark)
        .onAppear { NSCursor.crosshair.push() }
        .onDisappear { NSCursor.pop() }
    }
}
