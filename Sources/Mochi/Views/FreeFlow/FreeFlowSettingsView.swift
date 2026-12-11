import AppKit
import SwiftUI

/// What FreeFlow Settings asks of the app.
struct FreeFlowSettingsActions {
    /// Saves the base URL and the model, and with them the API key: a key
    /// replaces the saved one, nil keeps it, "" removes it. Returns a problem
    /// to show, or nil.
    var saveProvider: (_ apiKey: String?, _ baseURL: String, _ model: String) -> String? = { _, _, _ in nil }
    var setCleanupProvider: (DictationCleanupProvider) -> Void = { _ in }
    var setContextCaptureEnabled: (Bool) -> Void = { _ in }
    var setLanguage: (String) -> Void = { _ in }
    /// Sets the hold (or tap) shortcut. Returns a problem to show, or nil.
    var setShortcut: (DictationShortcut, _ hold: Bool) -> String? = { _, _ in nil }
    var setVocabulary: (String) -> Void = { _ in }
    var clearHistory: () -> String? = { nil }
    var deleteHistoryEntry: (UUID) -> Void = { _ in }
    var requestAccessibility: () -> Void = {}
    var requestMicrophone: () -> Void = {}
    /// Re-reads permissions and shortcut state (e.g. after System Settings).
    var refreshAccess: () -> Void = {}
    var done: () -> Void = {}
}

/// FreeFlow Settings: access, the provider key, the shortcuts and the words
/// to keep. A small dark panel in the notch's design language, like AI
/// Settings. FreeFlow's other options keep their defaults.
struct FreeFlowSettingsView: View {
    let freeFlow: FreeFlowModel
    var actions: FreeFlowSettingsActions
    /// The active theme, injected by the caller so the panel matches the rest
    /// of Mochi (including Match Album Art). Daylight is only the preview
    /// fallback.
    var accent: Accent = Theme.daylight(at: .now)

    @State private var keyDraft = ""
    @State private var cleanupProvider: DictationCleanupProvider
    @State private var contextCaptureEnabled: Bool
    @State private var baseURL: String
    @State private var model: String
    @State private var language: String
    @State private var hold: DictationShortcut
    @State private var toggle: DictationShortcut
    @State private var vocabulary: String
    @State private var problem: String?
    @State private var savedFlash = false
    @State private var confirmingHistoryClear = false
    @State private var historyProblem: String?
    @State private var micTest = MicLevelTester()
    @FocusState private var keyFocused: Bool

    init(freeFlow: FreeFlowModel, actions: FreeFlowSettingsActions,
         accent: Accent = Theme.daylight(at: .now)) {
        self.freeFlow = freeFlow
        self.actions = actions
        self.accent = accent
        let settings = freeFlow.settings
        _cleanupProvider = State(initialValue: settings.cleanupProvider)
        _contextCaptureEnabled = State(initialValue: settings.contextCaptureEnabled)
        _baseURL = State(initialValue: settings.baseURL)
        _model = State(initialValue: settings.transcriptionModel)
        _language = State(initialValue: settings.language)
        _hold = State(initialValue: settings.hold)
        _toggle = State(initialValue: settings.toggle)
        _vocabulary = State(initialValue: settings.vocabulary)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                MicButtonFace(diameter: 18, accent: accent)
                Text("FreeFlow Settings")
                    .font(Theme.title)
                Spacer()
                Button("Done", action: done)
                    .buttonText()
                    .foregroundStyle(Theme.base)
                    .buttonStyle(SurfaceButtonStyle(accent: accent, prominent: true))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    accessCard
                    setupCard
                    providerCard
                    cleanupCard
                    shortcutCard
                    vocabularyCard
                    historyCard
                }
                .padding(.bottom, 2)
            }
            .scrollIndicators(.automatic)
        }
        .padding(14)
        .frame(width: 388, height: 620)
        .background {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Theme.base)
                .overlay(EdgeHighlight(cornerRadius: 22, intensity: 0.12))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
                .shadow(color: .black.opacity(0.35), radius: 18, y: 10)
        }
        .foregroundStyle(Theme.text)
        .environment(\.colorScheme, .dark)
        .onDisappear { micTest.stop() }
    }

    // MARK: Access

    private var accessCard: some View {
        section("Mochi needs") {
            accessRow("Accessibility", granted: freeFlow.hasAccessibility,
                      why: "To type what you say and to see the Fn key") {
                actions.requestAccessibility()
            }
            accessRow("Microphone", granted: freeFlow.hasMicrophone,
                      why: "To hear you") {
                actions.requestMicrophone()
            }
            if let issue = freeFlow.shortcutProblem {
                Text(issue)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.warning)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("Shortcut problem: \(issue)")
            }
            Button("Refresh status") {
                actions.refreshAccess()
            }
            .buttonText()
            .buttonStyle(SurfaceButtonStyle(accent: accent))
            .accessibilityHint("Re-checks Accessibility and Microphone after changing them in System Settings")
        }
    }

    private func accessRow(_ title: String, granted: Bool, why: String, allow: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(granted ? Theme.charging : Theme.warning)
                .frame(width: 6, height: 6)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(Theme.body)
                    .foregroundStyle(Theme.text)
                Text(granted ? "Allowed" : why)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.textTertiary)
            }
            Spacer(minLength: 8)
            if !granted {
                Button("Allow", action: allow)
                    .buttonText()
                    .buttonStyle(SurfaceButtonStyle(accent: accent))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title), \(granted ? "allowed" : "not allowed")")
        .accessibilityValue(granted ? "Allowed" : why)
        .accessibilityHint(granted ? "" : "Use the Allow button, or grant access in System Settings and refresh")
    }

    // MARK: Test setup

    private var setupCard: some View {
        section("Test setup") {
            HStack(spacing: 8) {
                DictationBars(level: micTest.level, tint: Theme.record, height: 12)
                    .frame(width: 34, alignment: .leading)
                Text(micTest.isTesting ? "Hearing you" : "Microphone input")
                    .font(Theme.body)
                    .foregroundStyle(Theme.text)
                Spacer(minLength: 8)
                if !freeFlow.hasMicrophone {
                    Button("Allow") { actions.requestMicrophone() }
                        .buttonText()
                        .buttonStyle(SurfaceButtonStyle(accent: accent))
                        .accessibilityHint("Asks macOS for microphone access")
                } else {
                    Button(micTest.isTesting ? "Stop" : "Test") {
                        micTest.isTesting ? micTest.stop() : micTest.start()
                    }
                    .buttonText()
                    .buttonStyle(SurfaceButtonStyle(accent: accent))
                    .accessibilityLabel(micTest.isTesting ? "Stop microphone test" : "Test microphone")
                }
            }
            if let problem = micTest.problem {
                Text(problem)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.warning)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("Microphone test failed: \(problem)")
            }
            setupRow("Provider", ok: freeFlow.hasAPIKey,
                     detail: freeFlow.hasAPIKey ? "Key saved" : "Add a provider key below")
            setupRow("Accessibility", ok: freeFlow.hasAccessibility,
                     detail: freeFlow.hasAccessibility ? "Allowed" : "Needed to type and see Fn")
            setupRow("Shortcuts", ok: freeFlow.shortcutProblem == nil,
                     detail: freeFlow.shortcutProblem ?? "Ready")
        }
    }

    private func setupRow(_ title: String, ok: Bool, detail: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(ok ? Theme.charging : Theme.warning)
            Text(title)
                .font(Theme.caption)
                .foregroundStyle(Theme.textSecondary)
            Spacer(minLength: 8)
            Text(detail)
                .font(Theme.caption)
                .foregroundStyle(ok ? Theme.textTertiary : Theme.warning)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title), \(ok ? "ready" : detail)")
    }

    // MARK: Provider

    private var providerCard: some View {
        section("Transcription") {
            if freeFlow.hasAPIKey {
                HStack(spacing: 8) {
                    Image(systemName: "key.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(accent.accentText)
                    Text("API key saved")
                        .font(Theme.body)
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                Button("Remove") { save("") }
                        .buttonText()
                        .buttonStyle(SurfaceButtonStyle(accent: accent))
                }
            } else {
                HStack(spacing: 8) {
                    SecureField("Groq API key", text: $keyDraft)
                        .textFieldStyle(.plain)
                        .font(Theme.body)
                        .focused($keyFocused)
                        .accessibilityLabel("API key")
                        .accessibilityHint("Stored locally by FreeFlow; the value is never read aloud")
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous).fill(Theme.raised))
                        .overlay(
                            RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous)
                                .strokeBorder(keyFocused ? accent.accent.opacity(0.7) : Theme.hairline, lineWidth: 1)
                        )
                        .onSubmit(saveKey)
                    Button("Save", action: saveKey)
                        .buttonText()
                        .buttonStyle(SurfaceButtonStyle(accent: accent, prominent: true))
                        .disabled(keyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                Button {
                    NSWorkspace.shared.open(URL(string: "https://console.groq.com/keys")!)
                } label: {
                    Label("Get a free key at console.groq.com", systemImage: "arrow.up.right.square")
                        .buttonText()
                        .foregroundStyle(accent.accentText)
                }
                .buttonStyle(.plain)
            }
            field("API URL", text: $baseURL, placeholder: DictationSettings.defaultBaseURL, onSubmit: saveDetails)
            field("Model", text: $model, placeholder: DictationSettings.defaultModel, onSubmit: saveDetails)
            HStack(spacing: 8) {
                Text("Language")
                    .font(Theme.body)
                    .foregroundStyle(Theme.textSecondary)
                Spacer(minLength: 8)
                Picker("Language", selection: $language) {
                    ForEach(DictationSettings.languages, id: \.code) { entry in
                        Text(entry.name).tag(entry.code)
                    }
                }
                .labelsHidden()
                .frame(width: 180)
                .accessibilityLabel("Spoken language")
                .accessibilityHint("Choose the language you dictate in, or detect it automatically")
                .onChange(of: language) { _, code in actions.setLanguage(code) }
            }
            Text("Audio goes to this provider for transcription. The key is stored by FreeFlow on this Mac. Cleanup and context choices are separate below.")
                .font(Theme.caption)
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Cleanup & context

    private var cleanupCard: some View {
        section("Cleanup & context") {
            HStack(spacing: 6) {
                ForEach(cleanupChoices, id: \.self) { choice in
                    let selected = cleanupProvider == choice
                    Button(choice.title) {
                        cleanupProvider = choice
                        actions.setCleanupProvider(choice)
                    }
                    .buttonText()
                    .foregroundStyle(selected ? Theme.base : Theme.textSecondary)
                    .buttonStyle(SurfaceButtonStyle(accent: accent, prominent: selected))
                }
            }
            Text(cleanupExplanation)
                .font(Theme.caption)
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            if freeFlow.appleStatus.isOffered || cleanupProvider == .appleIntelligence {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Circle()
                        .fill(freeFlow.appleStatus == .ready ? Theme.charging : Theme.warning)
                        .frame(width: 6, height: 6)
                    Text(freeFlow.appleStatus.explanation)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Toggle("Use app context for cleanup", isOn: $contextCaptureEnabled)
                .font(Theme.body)
                .foregroundStyle(Theme.textSecondary)
                .onChange(of: contextCaptureEnabled) { _, enabled in
                    actions.setContextCaptureEnabled(enabled)
                }
            if contextCaptureEnabled {
                Text(contextExplanation)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var cleanupChoices: [DictationCleanupProvider] {
        freeFlow.appleStatus.isOffered || cleanupProvider == .appleIntelligence ? DictationCleanupProvider.allCases : [.cloud]
    }

    private var cleanupExplanation: String {
        switch cleanupProvider {
        case .cloud:
            "Your transcription provider also cleans the text. If cleanup fails, Mochi uses the raw transcript instead of silently changing providers."
        case .appleIntelligence:
            "Apple Intelligence cleans the text on this Mac and never falls back to the cloud. Audio still goes to the transcription provider above."
        }
    }

    private var contextExplanation: String {
        switch cleanupProvider {
        case .cloud:
            "Cloud context can include the app and window name, selected text, and a screenshot. macOS may ask for Screen Recording access."
        case .appleIntelligence:
            "Only the app and window name and selected text are used, on this Mac. No screenshot is captured."
        }
    }

    private func field(_ title: String, text: Binding<String>, placeholder: String, onSubmit: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(Theme.body)
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 52, alignment: .leading)
            TextField(placeholder, text: text)
                .textFieldStyle(.plain)
                .font(Theme.mono)
                .accessibilityLabel(title)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous).fill(Theme.raised))
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous)
                        .strokeBorder(Theme.hairline, lineWidth: 1)
                )
                .onSubmit(onSubmit)
        }
    }

    private func saveKey() { save(keyDraft) }

    /// Saves the provider with the key typed (or the one already saved).
    @discardableResult
    private func save(_ typed: String?) -> Bool {
        let url = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let issue = actions.saveProvider(typed?.trimmingCharacters(in: .whitespacesAndNewlines), url, name)
        problem = issue
        guard issue == nil else { return false }
        keyDraft = ""
        baseURL = url.isEmpty ? DictationSettings.defaultBaseURL : url
        model = name.isEmpty ? DictationSettings.defaultModel : name
        flashSaved()
        return true
    }

    /// The URL and model were edited but no key typed: keep the saved key.
    private func saveDetails() {
        save(freeFlow.hasAPIKey ? nil : keyDraft)
    }

    @MainActor
    private func flashSaved() {
        savedFlash = true
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            savedFlash = false
        }
    }

    // MARK: Shortcuts

    private var shortcutCard: some View {
        section("Shortcuts") {
            Text("Hold to talk, let go to type. Or tap once to start and again to stop.")
                .font(Theme.caption)
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                shortcutPicker("Hold", selection: $hold, current: freeFlow.settings.hold, hold: true)
                shortcutPicker("Tap", selection: $toggle, current: freeFlow.settings.toggle, hold: false)
            }
            if let problem {
                Text(problem)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// The choices, plus the shortcut FreeFlow already has when it isn't one
    /// of them (recorded in FreeFlow itself).
    private func shortcutPicker(_ title: String, selection: Binding<DictationShortcut>,
                                current: DictationShortcut, hold: Bool) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(Theme.caption)
                .foregroundStyle(Theme.textTertiary)
            Picker(title, selection: selection) {
                ForEach(Self.choices(including: current), id: \.id) { choice in
                    Text(choice.title).tag(choice)
                }
            }
            .labelsHidden()
            .frame(maxWidth: 150)
            .accessibilityLabel("\(title) shortcut")
            .accessibilityValue(selection.wrappedValue.title)
            .accessibilityHint("Choose the key to \(hold ? "hold down" : "tap") to dictate")
            .onChange(of: selection.wrappedValue) { _, choice in
                let issue = actions.setShortcut(choice, hold)
                problem = issue
                if issue != nil { selection.wrappedValue = current }
            }
        }
    }

    static func choices(including current: DictationShortcut) -> [DictationShortcut] {
        DictationShortcut.choices.contains(current) ? DictationShortcut.choices : DictationShortcut.choices + [current]
    }

    // MARK: Vocabulary

    private var vocabularyCard: some View {
        section("Words to keep") {
            TextEditor(text: $vocabulary)
                .font(Theme.body)
                .foregroundStyle(Theme.text)
                .scrollContentBackground(.hidden)
                .frame(height: 64)
                .accessibilityLabel("Words to keep")
                .accessibilityHint("Names, jargon and project words, one per line")
                .padding(.horizontal, 6)
                .overlay(alignment: .topLeading) {
                    if vocabulary.isEmpty {
                        Text("Names, jargon and project words, one per line")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.textTertiary)
                            .padding(.horizontal, 11)
                            .padding(.top, 8)
                            .allowsHitTesting(false)
                    }
                }
                .background(RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous).fill(Theme.raised))
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous)
                        .strokeBorder(Theme.hairline, lineWidth: 1)
                )
            HStack {
                Text("FreeFlow keeps these as you said them when it cleans up.")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if savedFlash {
                    Text("Saved")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.charging)
                        .transition(.opacity)
                }
            }
        }
    }

    // MARK: Local history

    private var historyCard: some View {
        section("Local history") {
            HStack(alignment: .center, spacing: 8) {
                Text("FreeFlow keeps the latest 20 transcripts and their audio on this Mac.")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button("Clear…") { confirmingHistoryClear = true }
                    .buttonText()
                    .buttonStyle(SurfaceButtonStyle(accent: accent))
            }
            if freeFlow.history.isEmpty {
                Text("No dictations yet.")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.textTertiary)
            } else {
                ForEach(freeFlow.history.prefix(5)) { entry in
                    historyRow(entry)
                }
                if freeFlow.history.count > 5 {
                    Text("\(freeFlow.history.count - 5) more saved locally.")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            if let historyProblem {
                Text(historyProblem)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .confirmationDialog(
            "Delete all saved dictations and their audio?",
            isPresented: $confirmingHistoryClear,
            titleVisibility: .visible
        ) {
            Button("Delete History", role: .destructive) {
                historyProblem = actions.clearHistory()
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func historyRow(_ entry: DictationHistoryEntry) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.text)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.text)
                    .lineLimit(2)
                Text("\(entry.isEdit ? "Edit" : "Dictation") · \(entry.app ?? "Mochi") · \(entry.date.formatted(date: .abbreviated, time: .shortened))")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(entry.text, forType: .string)
            } label: {
                Image(systemName: "doc.on.doc")
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.textSecondary)
            .help("Copy transcript")
            .accessibilityLabel("Copy transcript")
            Button {
                actions.deleteHistoryEntry(entry.id)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.textSecondary)
            .help("Delete transcript and its audio")
            .accessibilityLabel("Delete this transcript and its audio")
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
    }

    // MARK: Done

    private func done() {
        // Return is not required to commit a text field: Done saves every
        // pending provider edit as well as vocabulary, and stays open on error.
        guard save(freeFlow.hasAPIKey ? nil : keyDraft) else { return }
        let words = vocabulary.trimmingCharacters(in: .whitespacesAndNewlines)
        if words != freeFlow.settings.vocabulary.trimmingCharacters(in: .whitespacesAndNewlines) {
            actions.setVocabulary(vocabulary)
        }
        actions.done()
    }

    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(Theme.label)
                .tracking(0.6)
                .foregroundStyle(Theme.textTertiary)
            content()
        }
        .padding(Theme.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(accent: accent)
    }
}
