import AppKit
import SwiftUI

/// What FreeFlow Settings asks of the app.
struct FreeFlowSettingsActions {
    /// Saves the base URL and the model, and with them the API key: a key
    /// replaces the saved one, nil keeps it, "" removes it. Returns a problem
    /// to show, or nil.
    var saveProvider: (_ apiKey: String?, _ baseURL: String, _ model: String) -> String? = { _, _, _ in nil }
    var setLanguage: (String) -> Void = { _ in }
    /// Sets the hold (or tap) shortcut. Returns a problem to show, or nil.
    var setShortcut: (DictationShortcut, _ hold: Bool) -> String? = { _, _ in nil }
    var setVocabulary: (String) -> Void = { _ in }
    var requestAccessibility: () -> Void = {}
    var requestMicrophone: () -> Void = {}
    var done: () -> Void = {}
}

/// FreeFlow Settings: access, the provider key, the shortcuts and the words
/// to keep. A small dark panel in the notch's design language, like AI
/// Settings. FreeFlow's other options keep their defaults.
struct FreeFlowSettingsView: View {
    let freeFlow: FreeFlowModel
    var actions: FreeFlowSettingsActions

    @State private var keyDraft = ""
    @State private var baseURL: String
    @State private var model: String
    @State private var language: String
    @State private var hold: DictationShortcut
    @State private var toggle: DictationShortcut
    @State private var vocabulary: String
    @State private var problem: String?
    @State private var savedFlash = false
    @FocusState private var keyFocused: Bool

    private var accent: Accent { Theme.daylight(at: .now) }

    init(freeFlow: FreeFlowModel, actions: FreeFlowSettingsActions) {
        self.freeFlow = freeFlow
        self.actions = actions
        let settings = freeFlow.settings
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
            accessCard
            providerCard
            shortcutCard
            vocabularyCard
        }
        .padding(14)
        .frame(width: 388)
        .background {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Theme.base)
                .overlay(EdgeHighlight(cornerRadius: 22, intensity: 0.12))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
                .shadow(color: .black.opacity(0.35), radius: 18, y: 10)
        }
        .foregroundStyle(Theme.text)
        .environment(\.colorScheme, .dark)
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
            }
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
                .onChange(of: language) { _, code in actions.setLanguage(code) }
            }
            Text("Audio of what you say goes to this provider to be transcribed. The key is stored by FreeFlow on this Mac.")
                .font(Theme.caption)
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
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
    private func save(_ typed: String?) {
        let url = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let issue = actions.saveProvider(typed?.trimmingCharacters(in: .whitespacesAndNewlines), url, name)
        problem = issue
        if issue == nil {
            keyDraft = ""
            baseURL = url.isEmpty ? "" : url
            model = name.isEmpty ? DictationSettings.defaultModel : name
            flashSaved()
        }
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
            .onChange(of: selection.wrappedValue) { _, choice in
                problem = actions.setShortcut(choice, hold)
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

    // MARK: Done

    private func done() {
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
