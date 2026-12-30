import AppKit
import SwiftUI

/// What AI Settings asks of the app.
struct AISettingsActions {
    /// The key was saved or removed (the pill re-checks a waiting question).
    var keyChanged: () -> Void = {}
    /// The brain choice changed.
    var preferenceChanged: (BrainPreference) -> Void = { _ in }
    /// Applies a new shortcut; returns a problem to show, or nil.
    var applyShortcut: (Shortcut) -> String? = { _ in nil }
    var recording: (Bool) -> Void = { _ in }
    var done: () -> Void = {}
}

/// AI Settings: which brain answers, the Gemini key, and the shortcut. A
/// small dark panel in the notch's design language.
struct AISettingsView: View {
    @Bindable var settings: PillSettings
    let appleStatus: AppleModelStatus
    /// Set when the shortcut couldn't be registered at launch.
    var shortcutProblem: String?
    var actions: AISettingsActions

    @State private var keyDraft = ""
    @State private var keyMessage: String?
    @State private var localKeyDraft = ""
    @State private var localKeyMessage: String?
    @FocusState private var keyFocused: Bool
    @FocusState private var localKeyFocused: Bool

    private var accent: Accent { Theme.daylight(at: .now) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(accent.accentText)
                Text("AI Settings")
                    .font(Theme.title)
                Spacer()
                Button("Done", action: actions.done)
                    .buttonText()
                    .foregroundStyle(Theme.base)
                    .buttonStyle(SurfaceButtonStyle(accent: accent, prominent: true))
            }
            brainCard
            geminiCard
            localCard
            shortcutCard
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

    // MARK: Brain

    private var brainCard: some View {
        section("Answers come from") {
            HStack(spacing: 6) {
                ForEach(choices, id: \.self) { choice in
                    let selected = settings.preference == choice
                    Button {
                        settings.preference = choice
                        actions.preferenceChanged(choice)
                    } label: {
                        Text(choice.title)
                            .buttonText()
                            .foregroundStyle(selected ? Theme.base : Theme.textSecondary)
                    }
                    .buttonStyle(SurfaceButtonStyle(accent: accent, prominent: selected))
                }
            }
            Text(choiceExplanation)
                .font(Theme.caption)
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            if appleStatus.isOffered {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Circle()
                        .fill(appleStatus == .ready ? Theme.charging : Theme.warning)
                        .frame(width: 6, height: 6)
                    Text(appleStatus.explanation)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var choices: [BrainPreference] {
        appleStatus.isOffered ? BrainPreference.allCases : [.automatic, .gemini, .local]
    }

    private var choiceExplanation: String {
        switch settings.preference {
        case .automatic:
            appleStatus.isOffered
                ? "Apple's on-device model when it's ready, otherwise your local server if you set one up, otherwise Gemini if you add a key."
                : "Your local server if you set one up below, otherwise Gemini once you add a free key."
        case .apple: "Only Apple's on-device model. Nothing leaves this Mac."
        case .gemini: "Only Gemini, with your own free key."
        case .local: "Only your local server (Ollama, LM Studio, …), with the model you name below."
        }
    }

    // MARK: Gemini

    private var geminiCard: some View {
        section("Gemini key") {
            if let masked = settings.maskedKey {
                HStack(spacing: 8) {
                    Image(systemName: "key.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(accent.accentText)
                    Text("Saved in your Keychain  \(masked)")
                        .font(Theme.body)
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Button("Remove") {
                        settings.setGeminiKey(nil)
                        keyMessage = nil
                        actions.keyChanged()
                    }
                    .buttonText()
                    .buttonStyle(SurfaceButtonStyle(accent: accent))
                }
            } else {
                HStack(spacing: 8) {
                    SecureField("Paste your key", text: $keyDraft)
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
                        .buttonStyle(SurfaceButtonStyle(accent: accent))
                        .disabled(keyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                Button {
                    NSWorkspace.shared.open(GeminiBrain.keyPage)
                } label: {
                    Label("Get a free key at aistudio.google.com", systemImage: "arrow.up.right.square")
                        .buttonText()
                        .foregroundStyle(accent.accentText)
                }
                .buttonStyle(.plain)
            }
            if let keyMessage {
                Text(keyMessage)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.warning)
            }
            Text("Questions you send to Gemini go to Google. On the free tier Google may use them to improve its products. The key stays in your Keychain.")
                .font(Theme.caption)
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func saveKey() {
        let key = keyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        if settings.setGeminiKey(key) {
            keyDraft = ""
            keyMessage = nil
            actions.keyChanged()
        } else {
            keyMessage = "Couldn't save the key to the Keychain."
        }
    }

    // MARK: Local LLM

    private var localCard: some View {
        section("Local LLM") {
            field("Server address", text: $settings.localBaseURL,
                  placeholder: LocalBrain.defaultBaseURL)
            field("Model", text: $settings.localModel,
                  placeholder: "llama3.2")
            if let masked = settings.maskedLocalKey {
                HStack(spacing: 8) {
                    Image(systemName: "key.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(accent.accentText)
                    Text("Key saved in your Keychain  \(masked)")
                        .font(Theme.body)
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Button("Remove") {
                        settings.setLocalKey(nil)
                        localKeyMessage = nil
                        actions.keyChanged()
                    }
                    .buttonText()
                    .buttonStyle(SurfaceButtonStyle(accent: accent))
                }
            } else {
                HStack(spacing: 8) {
                    SecureField("API key (only if your server needs one)", text: $localKeyDraft)
                        .textFieldStyle(.plain)
                        .font(Theme.body)
                        .focused($localKeyFocused)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous).fill(Theme.raised))
                        .overlay(
                            RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous)
                                .strokeBorder(localKeyFocused ? accent.accent.opacity(0.7) : Theme.hairline, lineWidth: 1)
                        )
                        .onSubmit(saveLocalKey)
                    Button("Save", action: saveLocalKey)
                        .buttonText()
                        .buttonStyle(SurfaceButtonStyle(accent: accent))
                        .disabled(localKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            if let localKeyMessage {
                Text(localKeyMessage)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.warning)
            }
            Text("Any OpenAI-compatible server: Ollama at http://localhost:11434/v1, LM Studio at http://localhost:1234/v1. Questions go only to the address above — a server on this Mac keeps everything here. Most need no key.")
                .font(Theme.caption)
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func saveLocalKey() {
        let key = localKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        if settings.setLocalKey(key) {
            localKeyDraft = ""
            localKeyMessage = nil
            actions.keyChanged()
        } else {
            localKeyMessage = "Couldn't save the key to the Keychain."
        }
    }

    /// One labelled text field in the settings style.
    private func field(_ title: String, text: Binding<String>, placeholder: String) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(Theme.caption)
                .foregroundStyle(Theme.textTertiary)
                .frame(width: 92, alignment: .leading)
            TextField(placeholder, text: text)
                .textFieldStyle(.plain)
                .font(Theme.mono)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous).fill(Theme.raised))
                .accessibilityLabel(title)
        }
    }

    // MARK: Shortcut

    private var shortcutCard: some View {
        section("Shortcut") {
            HStack(alignment: .top) {
                Text("Tap to type. Hold to talk, let go to send.")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                ShortcutRecorder(shortcut: settings.shortcut, accent: accent,
                                 apply: actions.applyShortcut, onRecording: actions.recording)
            }
            if let shortcutProblem {
                Text(shortcutProblem)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.warning)
            }
        }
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
