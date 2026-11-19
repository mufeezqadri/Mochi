import SwiftUI

/// The Welcome Tour: a few calm steps in the notch's own dark, warm look.
/// Each step is an illustration, a heading, a sentence or two and, where
/// there is a shortcut, its keycaps.
struct OnboardingView: View {
    var model: OnboardingModel
    /// Called when the tour is finished (the last step's button).
    var onFinish: () -> Void
    /// Closes the tour early (Esc); the window counts that as finished too.
    var onClose: () -> Void
    /// Renders the illustrations in their final pose (screenshots, tests).
    var showcase = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var forward: CGFloat = 1
    private let accent = Theme.daylight(at: .now)

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                content
                    .id(model.step)
                    .transition(.liquidPage(direction: forward, reduceMotion: reduceMotion))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            footer
        }
        .frame(width: 560, height: 440)
        .background {
            ZStack {
                accent.base
                AccentGlow(accent: accent, intensity: 0.8, center: .top, radius: 340)
            }
        }
        .grain(Theme.grain)
        .environment(\.colorScheme, .dark)
        .background {
            // Esc closes the tour from anywhere in it.
            Button("", action: onClose).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true)
        }
    }

    // MARK: Steps

    @ViewBuilder private var content: some View {
        switch model.step {
        case .welcome:
            page(title: "Meet Mochi", text: "Mochi lives in your notch. Move the pointer up to it and it opens: music, calendar, timers, a clipboard and more.") {
                NotchIllustration(accent: accent, showcase: showcase)
            } extra: {
                keycapRow(label: "Open or close from anywhere", keys: model.toggleShortcut)
            }
        case .askAI:
            page(title: "Ask anything", text: "Tap the shortcut to type a question, or hold it and just say it. The answer drops out of the notch and tucks back when you are done.") {
                AskIllustration(accent: accent, showcase: showcase)
            } extra: {
                keycapRow(label: "Tap to type, hold to talk", keys: model.askShortcut)
            }
        case .record:
            page(title: "Record your screen", text: "Start a recording with one shortcut: your whole display or one window, with your voice and a camera bubble if you like.") {
                RecordIllustration(accent: accent, showcase: showcase)
            } extra: {
                keycapRow(label: "Start and stop", keys: model.recordShortcut)
            }
        case .permissions:
            permissionsPage
        case .done:
            page(title: "You are all set", text: "Mochi is waiting in your notch. You can come back to this tour any time from the Mochi menu in the menu bar.") {
                DoneIllustration(accent: accent, showcase: showcase)
            } extra: {
                EmptyView()
            }
        }
    }

    private func page<Art: View, Extra: View>(
        title: String, text: String,
        @ViewBuilder art: () -> Art, @ViewBuilder extra: () -> Extra
    ) -> some View {
        VStack(spacing: 0) {
            art()
                .frame(height: 168)
                .padding(.top, 28)
            Text(title)
                .font(Theme.display(26))
                .foregroundStyle(Theme.text)
                .padding(.top, 18)
            Text(text)
                .font(.system(size: 13.5))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .frame(maxWidth: 420)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
            extra()
                .padding(.top, 16)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 40)
    }

    private func keycapRow(label: String, keys: String) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(Theme.caption)
                .foregroundStyle(Theme.textTertiary)
            Keycaps(shortcut: keys)
        }
    }

    private var permissionsPage: some View {
        VStack(spacing: 0) {
            Text("A few permissions")
                .font(Theme.display(26))
                .foregroundStyle(Theme.text)
                .padding(.top, 30)
            Text("All optional. Turn on only what you want; each is asked for when you first use it anyway.")
                .font(.system(size: 13.5))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
            VStack(spacing: 0) {
                ForEach(Array(model.rows.enumerated()), id: \.element.id) { index, row in
                    if index > 0 { Divider().overlay(Theme.cream.opacity(0.06)) }
                    PermissionRowView(row: row, accent: accent) {
                        Task { await model.request(row.permission) }
                    }
                }
            }
            .card(radius: 16)
            .padding(.top, 16)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 40)
    }

    // MARK: Footer

    private var footer: some View {
        HStack {
            Button("Back") { go(-1) }
                .buttonText()
                .foregroundStyle(Theme.textSecondary)
                .buttonStyle(SurfaceButtonStyle(accent: accent, padding: .init(top: 6, leading: 14, bottom: 6, trailing: 14)))
                .opacity(model.canGoBack ? 1 : 0)
                .disabled(!model.canGoBack)
            Spacer()
            HStack(spacing: 7) {
                ForEach(OnboardingModel.Step.allCases, id: \.rawValue) { step in
                    Capsule()
                        .fill(step == model.step ? accent.accent : Theme.cream.opacity(0.18))
                        .frame(width: step == model.step ? 18 : 6, height: 6)
                }
            }
            .liquidAnimation(Theme.Motion.ripple, value: model.step)
            .accessibilityElement()
            .accessibilityLabel("Step \(model.step.rawValue + 1) of \(OnboardingModel.Step.allCases.count)")
            Spacer()
            Button(model.isLast ? "Start using Mochi" : "Continue") {
                if model.isLast { onFinish() } else { go(1) }
            }
            .buttonText()
            .foregroundStyle(Theme.base)
            .buttonStyle(SurfaceButtonStyle(accent: accent, prominent: true, padding: .init(top: 6, leading: 16, bottom: 6, trailing: 16)))
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 18)
    }

    private func go(_ direction: CGFloat) {
        forward = direction
        Theme.Motion.animate(Theme.Motion.gentle) {
            if direction > 0 { model.next() } else { model.back() }
        }
    }
}

// MARK: - Keycaps

/// A shortcut written as keys: each modifier its own cap, the key last.
struct Keycaps: View {
    var shortcut: String

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(Self.keys(of: shortcut).enumerated()), id: \.offset) { _, key in
                Text(key)
                    .font(.system(size: key.count > 1 ? 11 : 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.text)
                    .frame(minWidth: 26, minHeight: 26)
                    .padding(.horizontal, key.count > 1 ? 6 : 0)
                    .background {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(LinearGradient(colors: [Theme.cream.opacity(0.16), Theme.cream.opacity(0.08)], startPoint: .top, endPoint: .bottom))
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Theme.cream.opacity(0.16), lineWidth: 1)
                    }
                    .shadow(color: .black.opacity(0.4), radius: 0, y: 2)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(shortcut)
    }

    /// "⌥⌘N" becomes ["⌥", "⌘", "N"]; "⌥Space" becomes ["⌥", "Space"].
    static func keys(of shortcut: String) -> [String] {
        let modifiers: Set<Character> = ["⌃", "⌥", "⇧", "⌘"]
        var keys: [String] = []
        var rest = Substring(shortcut)
        while let first = rest.first, modifiers.contains(first) {
            keys.append(String(first))
            rest = rest.dropFirst()
        }
        if !rest.isEmpty { keys.append(String(rest)) }
        return keys
    }
}

// MARK: - Permission rows

private struct PermissionRowView: View {
    var row: OnboardingModel.Row
    var accent: Accent
    var action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: row.permission.symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(accent.accentText)
                .frame(width: 28, height: 28)
                .background(Circle().fill(accent.wash(0.14)))
            VStack(alignment: .leading, spacing: 1) {
                Text(row.permission.title).font(Theme.title).foregroundStyle(Theme.text)
                Text(row.permission.reason).font(Theme.caption).foregroundStyle(Theme.textTertiary)
            }
            Spacer(minLength: 8)
            switch row.status {
            case .granted:
                Label("On", systemImage: "checkmark.circle.fill")
                    .buttonText()
                    .foregroundStyle(Theme.charging)
            case .notDetermined:
                Button("Allow", action: action)
                    .buttonText()
                    .foregroundStyle(Theme.base)
                    .buttonStyle(SurfaceButtonStyle(accent: accent, prominent: true))
            case .denied:
                Button("Open Settings", action: action)
                    .buttonText()
                    .foregroundStyle(Theme.text)
                    .buttonStyle(SurfaceButtonStyle(accent: accent))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }
}

// MARK: - Illustrations

/// A menu bar with the notch in it, swelling open as the pointer arrives.
private struct NotchIllustration: View {
    var accent: Accent
    var showcase: Bool
    @State private var open = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isOpen = open || showcase
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Theme.cream.opacity(0.05))
                .frame(width: 320, height: 150)
                .overlay(alignment: .top) {
                    Rectangle().fill(Theme.cream.opacity(0.06)).frame(height: 14)
                        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 14, topTrailingRadius: 14))
                }
            NotchShape(topRadius: 8, bottomRadius: isOpen ? 20 : 8, phase: isOpen ? 1 : 0)
                .fill(Color.black)
                .overlay(alignment: .bottom) { if isOpen { openContents.transition(.opacity) } }
                .frame(width: isOpen ? 210 : 74, height: isOpen ? 112 : 22)
                .shadow(color: accent.glowColor, radius: isOpen ? 22 : 0, y: 6)
            Image(systemName: "cursorarrow")
                .font(.system(size: 17))
                .foregroundStyle(Theme.text)
                .shadow(color: .black.opacity(0.5), radius: 2, y: 1)
                .offset(x: isOpen ? 42 : 90, y: isOpen ? 44 : 96)
        }
        .frame(height: 150)
        .task {
            guard !showcase, !reduceMotion else { open = !showcase; return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.1))
                Theme.Motion.animate(Theme.Motion.flow) { open = true }
                try? await Task.sleep(for: .seconds(2.4))
                Theme.Motion.animate(Theme.Motion.settle) { open = false }
            }
        }
    }

    private var openContents: some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 7, style: .continuous).fill(accent.diagonalGradient).frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 5) {
                Capsule().fill(Theme.cream.opacity(0.7)).frame(width: 70, height: 5)
                Capsule().fill(Theme.cream.opacity(0.25)).frame(width: 46, height: 4)
                Capsule().fill(accent.accent).frame(width: 90, height: 3)
            }
        }
        .padding(.bottom, 20)
    }
}

/// A question bar with a sparkle, and an answer card forming below it.
private struct AskIllustration: View {
    var accent: Accent
    var showcase: Bool
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let on = shown || showcase
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles").font(.system(size: 13, weight: .semibold)).foregroundStyle(accent.accentText)
                Capsule().fill(Theme.cream.opacity(0.55)).frame(width: on ? 150 : 40, height: 5)
                Spacer(minLength: 0)
                Image(systemName: "mic.fill").font(.system(size: 11)).foregroundStyle(Theme.textTertiary)
            }
            .padding(.horizontal, 16)
            .frame(width: 280, height: 40)
            .background(Capsule().fill(Color.black))
            .overlay(Capsule().strokeBorder(accent.wash(0.5), lineWidth: 1))
            .shadow(color: accent.glowColor, radius: 18, y: 4)

            VStack(alignment: .leading, spacing: 7) {
                Capsule().fill(Theme.cream.opacity(0.6)).frame(width: 190, height: 5)
                Capsule().fill(Theme.cream.opacity(0.3)).frame(width: 230, height: 5)
                Capsule().fill(Theme.cream.opacity(0.3)).frame(width: 120, height: 5)
            }
            .padding(16)
            .frame(width: 262, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.black))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.cream.opacity(0.08), lineWidth: 1))
            .opacity(on ? 1 : 0)
            .offset(y: on ? 0 : -14)
        }
        .task {
            guard !showcase else { return }
            guard !reduceMotion else { shown = true; return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(0.8))
                Theme.Motion.animate(Theme.Motion.flow) { shown = true }
                try? await Task.sleep(for: .seconds(2.8))
                Theme.Motion.animate(Theme.Motion.settle) { shown = false }
            }
        }
    }
}

/// A little screen with a selection frame and the red record dot.
private struct RecordIllustration: View {
    var accent: Accent
    var showcase: Bool
    @State private var blink = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Theme.cream.opacity(0.06))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.cream.opacity(0.14), lineWidth: 1))
                .frame(width: 250, height: 150)
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(accent.accent, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                .frame(width: 150, height: 84)
                .offset(x: -20, y: 6)
            HStack(spacing: 6) {
                Circle().fill(Theme.record).frame(width: 8, height: 8).opacity(blink || showcase ? 1 : 0.25)
                Text("REC").font(.system(size: 9, weight: .bold, design: .rounded)).foregroundStyle(Theme.text)
            }
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(Capsule().fill(Color.black))
            .offset(x: 70, y: -54)
            Circle()
                .fill(accent.diagonalGradient)
                .frame(width: 44, height: 44)
                .overlay(Image(systemName: "person.fill").font(.system(size: 18)).foregroundStyle(Theme.base.opacity(0.7)))
                .overlay(Circle().strokeBorder(Theme.text.opacity(0.8), lineWidth: 2))
                .shadow(color: .black.opacity(0.4), radius: 6, y: 3)
                .offset(x: 70, y: 40)
        }
        .task {
            guard !showcase, !reduceMotion else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(0.7))
                Theme.Motion.animate(Theme.Motion.hover) { blink.toggle() }
            }
        }
    }
}

/// A check in a soft glow, with the notch above it.
private struct DoneIllustration: View {
    var accent: Accent
    var showcase: Bool

    var body: some View {
        ZStack {
            AccentGlow(accent: accent, intensity: 1.4, radius: 110).frame(width: 240, height: 240)
            Circle()
                .fill(accent.diagonalGradient)
                .frame(width: 76, height: 76)
                .overlay(Image(systemName: "checkmark").font(.system(size: 30, weight: .bold)).foregroundStyle(Theme.base))
                .shadow(color: accent.glowColor, radius: 20, y: 6)
        }
    }
}
