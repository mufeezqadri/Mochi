import SwiftUI

/// Compact wing content for system "peeks". Each peek has a `leading` glyph and a `trailing` readout,
/// sized for the ~40pt wings beside the hardware notch. Everything flows with Theme.Motion springs.
enum PeekViews {}

// MARK: Volume

struct VolumePeekGlyph: View {
    let symbolName: String
    let accent: Accent

    var body: some View {
        Image(systemName: symbolName)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(accent.accent)
            .contentTransition(.symbolEffect(.replace))
            .liquidAnimation(Theme.Motion.ripple, value: symbolName)
    }
}

/// A slim liquid bar that glides to the new level.
struct VolumePeekBar: View {
    let level: Double
    let muted: Bool
    let accent: Accent

    var body: some View {
        let shown = muted ? 0 : min(max(level, 0), 1)
        Capsule(style: .continuous)
            .fill(accent.hairline)
            .frame(width: 34, height: 4)
            .overlay(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(LinearGradient(colors: [accent.from, accent.to], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(4, 34 * shown))
                    .opacity(muted ? 0.3 : 1)
            }
            .liquidAnimation(Theme.Motion.ripple, value: shown)
            .accessibilityElement()
            .accessibilityLabel("Volume")
            .accessibilityValue(muted ? "Muted" : "\(Int(shown * 100)) percent")
    }
}

// MARK: Bluetooth

struct DevicePeekGlyph: View {
    let symbolName: String
    let connected: Bool
    let accent: Accent

    var body: some View {
        Image(systemName: symbolName)
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(connected ? accent.accent : Theme.textTertiary)
            .symbolEffect(.bounce, value: connected)
    }
}

struct DevicePeekName: View {
    let name: String
    let connected: Bool
    let accent: Accent

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            MarqueeText(text: name, font: Theme.label, speed: 26, gap: 24, isActive: true)
            Text(connected ? "Connected" : "Disconnected")
                .font(Theme.wingCaption)
                .foregroundStyle(connected ? accent.accentText : Theme.textTertiary)
        }
        .frame(maxWidth: 74, alignment: .trailing)
    }
}

// MARK: Downloads

struct DownloadPeekGlyph: View {
    let accent: Accent
    @State private var done = false

    var body: some View {
        Image(systemName: done ? "checkmark.circle.fill" : "arrow.down.circle")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(accent.accent)
            .contentTransition(.symbolEffect(.replace))
            .task {
                try? await Task.sleep(for: .milliseconds(120))
                Theme.Motion.animate(Theme.Motion.ripple) { done = true }
            }
    }
}

struct DownloadPeekName: View {
    let url: URL

    var body: some View {
        MarqueeText(text: url.deletingPathExtension().lastPathComponent, font: Theme.label, speed: 26, gap: 24, isActive: true)
            .frame(maxWidth: 74, alignment: .trailing)
            .accessibilityLabel("Downloaded \(url.lastPathComponent)")
    }
}

// MARK: Transcripts

/// The dictation app's icon, settling in with a soft ripple (a waveform when
/// the app has no icon to show).
struct TranscriptPeekGlyph: View {
    let source: SourceApp
    let accent: Accent
    @State private var landed = false

    var body: some View {
        Group {
            if let icon = AppIconCache.icon(for: source) {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 17, height: 17)
            } else {
                Image(systemName: "waveform")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(accent.accent)
                    .symbolEffect(.variableColor.iterative, options: .nonRepeating, value: landed)
            }
        }
        .scaleEffect(landed ? 1 : 0.8)
        .opacity(landed ? 1 : 0)
        .task { Theme.Motion.animate(Theme.Motion.ripple) { landed = true } }
        .accessibilityLabel("\(source.name) transcript")
    }
}

/// The opening words of a new transcript gliding past, "Transcript" beneath.
struct TranscriptPeekText: View {
    let app: String
    let text: String
    let accent: Accent

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            MarqueeText(text: text, font: Theme.label, color: Theme.text, speed: 30, gap: 24, isActive: true)
            Text("Transcript")
                .font(Theme.wingCaption)
                .foregroundStyle(accent.accentText)
                .lineLimit(1)
        }
        .frame(maxWidth: 80, alignment: .trailing)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("New transcript from \(app): \(text)")
    }
}
