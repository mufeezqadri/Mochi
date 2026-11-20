import QuickLookThumbnailing
import SwiftUI

/// Compact wing content for system "peeks". Each peek has a `leading` glyph and a `trailing` readout,
/// sized for the ~40pt wings beside the hardware notch. Everything flows with Theme.Motion springs.
enum PeekViews {
    /// Below this island height (design points) the wings hold one line, not
    /// a name over a caption: Macs without a notch draw a 16pt island, too
    /// short for two lines, so the caption would spill out of it.
    static let twoLineMinHeight: CGFloat = 24

    static func isCompact(notchHeight: CGFloat) -> Bool { notchHeight < twoLineMinHeight }

    /// An icon side that fits the island with 2pt to spare above and below.
    static func iconSide(_ preferred: CGFloat, notchHeight: CGFloat) -> CGFloat {
        max(8, min(preferred, notchHeight - 4))
    }
}

extension EnvironmentValues {
    /// The island's height (design points), for wing content that must fit it.
    @Entry var wingHeight: CGFloat = 32
    /// Draws Mochi's peek face at rest, without its bounce or bob (renders).
    @Entry var mochiFaceSettled = false
}

// MARK: Mochi

/// Mochi's face in the wing: bounces in, then rests (a groovy face keeps
/// bobbing to the music). Sized to fit the island. Reduce Motion keeps it still.
struct MochiPeekFace: View {
    let mood: MochiMood
    let accent: Accent
    @Environment(\.wingHeight) private var wingHeight
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.mochiFaceSettled) private var fixed
    @State private var settled = false
    @State private var bobbing = false

    private var reduceMotion: Bool { systemReduceMotion || fixed }

    var body: some View {
        let side = PeekViews.iconSide(18, notchHeight: wingHeight)
        let bob = mood == .groovy && !reduceMotion
        ZStack {
            // A body of its own on the black notch (the pill's smoky glass
            // vanishes here): the theme colour, deepened so the white face
            // reads, with a soft rim.
            Circle().fill(LinearGradient(colors: [accent.from, accent.to], startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle().fill(Color.black.opacity(0.34))
            Circle().strokeBorder(accent.from.opacity(0.9), lineWidth: 0.8)
            Face(mood: mood.face, gaze: .zero, blinking: false, accent: accent.accentText)
                .frame(width: 40, height: 40)
                .scaleEffect(side / 26)
                .offset(y: bob && bobbing ? side * 0.07 : 0)
                .rotationEffect(.degrees(bob ? (bobbing ? 4 : -4) : 0))
                .animation(bob ? .easeInOut(duration: 0.42).repeatForever(autoreverses: true) : nil, value: bobbing)
        }
        .frame(width: side, height: side)
        .clipShape(Circle())
        .scaleEffect(reduceMotion || settled ? 1 : 0.55)
        .offset(y: reduceMotion || settled ? 0 : 2)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.spring(duration: 0.45, bounce: 0.5)) { settled = true }
            bobbing = true
        }
        .accessibilityElement()
        .accessibilityLabel(Self.label(mood))
    }
}

extension MochiPeekFace {
    static func label(_ mood: MochiMood) -> String {
        switch mood {
        case .celebrating, .happy, .sleepy: "Mochi"
        case .curious: "Mochi, curious"
        case .worried: "Mochi, worried"
        case .focused: "Mochi, focused"
        case .groovy: "Mochi, grooving"
        case .proud: "Mochi, proud"
        case .shy: "Mochi, shy"
        }
    }
}

/// One line beside Mochi's face.
struct MochiPeekText: View {
    let text: String
    let accent: Accent

    var body: some View {
        Text(text)
            .font(Theme.wing)
            .foregroundStyle(accent.accentText)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: NotchViewModel.wideTextWingWidth - NotchLayout.wideWingInset, alignment: .trailing)
    }
}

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
struct LevelPeekBar: View {
    let level: Double
    let accent: Accent
    var dimmed = false
    let label: String

    var body: some View {
        let shown = min(max(level, 0), 1)
        Capsule(style: .continuous)
            .fill(accent.hairline)
            .frame(width: 34, height: 4)
            .overlay(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(LinearGradient(colors: [accent.from, accent.to], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(4, 34 * shown))
                    .opacity(dimmed ? 0.3 : 1)
            }
            .liquidAnimation(Theme.Motion.ripple, value: shown)
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityValue(dimmed ? "Muted" : "\(Int(shown * 100)) percent")
    }
}

/// The volume bar: empty and dimmed while muted.
struct VolumePeekBar: View {
    let level: Double
    let muted: Bool
    let accent: Accent

    var body: some View {
        LevelPeekBar(level: muted ? 0 : level, accent: accent, dimmed: muted, label: "Volume")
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
    var battery: BluetoothBattery?
    let accent: Accent
    @Environment(\.wingHeight) private var wingHeight

    private var summary: String? { connected && battery?.isEmpty == false ? battery?.summaryText : nil }

    private var batteryTint: Color {
        (battery?.lowest ?? 100) <= 20 ? Theme.low : accent.accentText
    }

    var body: some View {
        if let summary, PeekViews.isCompact(notchHeight: wingHeight) {
            // One line: the level says more than the name.
            Text(summary)
                .font(Theme.wingCaption)
                .foregroundStyle(batteryTint)
                .lineLimit(1)
                .frame(maxWidth: 74, alignment: .trailing)
        } else {
            VStack(alignment: .trailing, spacing: 0) {
                MarqueeText(text: name, font: Theme.label, speed: 26, gap: 24, isActive: true)
                if !PeekViews.isCompact(notchHeight: wingHeight) {
                    if let summary {
                        Text(summary)
                            .font(Theme.wingCaption)
                            .foregroundStyle(batteryTint)
                            .lineLimit(1)
                    } else {
                        Text(connected ? "Connected" : "Disconnected")
                            .font(Theme.wingCaption)
                            .foregroundStyle(connected ? accent.accentText : Theme.textTertiary)
                    }
                }
            }
            .frame(maxWidth: 74, alignment: .trailing)
        }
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

// MARK: Screenshots

/// The new screenshot's thumbnail (a recording's first frame), as a small
/// rounded square sized to fit the island.
struct ScreenshotPeekGlyph: View {
    let url: URL
    let accent: Accent
    @Environment(\.wingHeight) private var wingHeight
    @State private var thumbnail: NSImage?

    var body: some View {
        let side = PeekViews.iconSide(20, notchHeight: wingHeight)
        let shape = RoundedRectangle(cornerRadius: side * 0.24, style: .continuous)
        ZStack {
            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: ScreenshotWatcher.isRecording(url) ? "record.circle" : "camera.viewfinder")
                    .font(.system(size: side * 0.7, weight: .semibold))
                    .foregroundStyle(accent.accent)
            }
        }
        .frame(width: side, height: side)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.25), lineWidth: 0.5))
        .task(id: url) { thumbnail = await Self.thumbnail(for: url, side: side) }
    }

    private static func thumbnail(for url: URL, side: CGFloat) async -> NSImage? {
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: side, height: side),
                                                   scale: 3, representationTypes: .thumbnail)
        guard let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) else { return nil }
        return NSImage(cgImage: rep.cgImage, size: NSSize(width: side, height: side))
    }
}

struct ScreenshotPeekName: View {
    let url: URL
    let accent: Accent
    @Environment(\.wingHeight) private var wingHeight

    private var label: String { ScreenshotWatcher.isRecording(url) ? "Recording" : "Screenshot" }

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            MarqueeText(text: label, font: Theme.label, speed: 26, gap: 24, isActive: true)
            if !PeekViews.isCompact(notchHeight: wingHeight) {
                Text("Click to open Shelf")
                    .font(Theme.wingCaption)
                    .foregroundStyle(accent.accentText)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: 80, alignment: .trailing)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) saved. Click to open Shelf.")
    }
}

// MARK: Transcripts

/// An app icon cropped to its coloured face. macOS draws every app icon with
/// a transparent margin (about 9% a side) and a bright glass rim along its
/// top edge; at wing size those read as white gaps above and to the left of
/// the icon. The icon is drawn `bleed` times larger and clipped to its
/// squircle, so only the face shows, edge to edge.
struct AppIconFace: View {
    let image: NSImage
    let side: CGFloat

    /// Covers the margin and the rim (11% a side of the full icon).
    static let bleed: CGFloat = 1.28

    var body: some View {
        Image(nsImage: image)
            .resizable()
            .interpolation(.high)
            .frame(width: side * Self.bleed, height: side * Self.bleed)
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: side * 0.24, style: .continuous))
    }
}

/// The dictation app's icon, settling in with a soft ripple (a waveform when
/// the app has no icon to show).
struct TranscriptPeekGlyph: View {
    let source: SourceApp
    let accent: Accent
    @State private var landed = false
    @Environment(\.wingHeight) private var wingHeight

    var body: some View {
        Group {
            if let icon = AppIconCache.icon(for: source) {
                AppIconFace(image: icon, side: PeekViews.iconSide(17, notchHeight: wingHeight))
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
    @Environment(\.wingHeight) private var wingHeight

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            MarqueeText(text: text, font: Theme.label, color: Theme.text, speed: 30, gap: 24, isActive: true)
            if !PeekViews.isCompact(notchHeight: wingHeight) {
                Text("Transcript")
                    .font(Theme.wingCaption)
                    .foregroundStyle(accent.accentText)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: 80, alignment: .trailing)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("New transcript from \(app): \(text)")
    }
}

// MARK: Meetings

struct MeetingPeekGlyph: View {
    let accent: Accent
    @State private var landed = false

    var body: some View {
        Image(systemName: "video.fill")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(accent.accent)
            .symbolEffect(.bounce, options: .nonRepeating, value: landed)
            .task { landed = true }
            .accessibilityLabel("Meeting")
    }
}

/// The meeting's name over "in 5 min" and a Join capsule. A 16pt island has
/// one line: "in 5 min" beside the capsule. The wing never takes clicks (the
/// island's panel ignores the mouse while collapsed); a click on the island
/// joins, see `NotchController`, so the capsule is the cue, not the target.
struct MeetingPeekText: View {
    let title: String
    let minutes: Int
    let accent: Accent
    @Environment(\.wingHeight) private var wingHeight

    private var compact: Bool { PeekViews.isCompact(notchHeight: wingHeight) }

    /// All the room its wing has beside the edge inset.
    static let maxWidth = NotchViewModel.textWingWidth - NotchLayout.wideWingInset

    private var capsule: some View {
        Text("Join")
            .font(.system(size: compact ? 8.5 : 9.5, weight: .bold, design: .rounded))
            .foregroundStyle(Color.black.opacity(0.85))
            .padding(.horizontal, 6)
            .frame(height: compact ? min(12, wingHeight - 4) : 15)
            .background(Capsule().fill(accent.accent))
    }

    var body: some View {
        HStack(spacing: 4) {
            if compact {
                Text(MeetingReminder.caption(minutes: minutes))
                    .font(Theme.wingCaption)
                    .foregroundStyle(accent.accentText)
                    .lineLimit(1)
            } else {
                VStack(alignment: .trailing, spacing: 0) {
                    MarqueeText(text: title, font: Theme.label, speed: 26, gap: 24, isActive: true)
                    Text(MeetingReminder.caption(minutes: minutes))
                        .font(Theme.wingCaption)
                        .foregroundStyle(accent.accentText)
                        .lineLimit(1)
                }
                .frame(maxWidth: 41, alignment: .trailing)
            }
            capsule
        }
        .frame(maxWidth: Self.maxWidth, alignment: .trailing)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(MeetingReminder.caption(minutes: minutes)). Click to join.")
    }
}
