import SwiftUI

/// Where the Now Playing card puts its artwork at each size. The widget
/// leaves exactly this slot, the root's travelling artwork rests in it and
/// the gallery's still copy is drawn there, so the three can't drift apart.
enum NowPlayingLayout {
    /// The card's content inset. One-row cards keep the artwork 11 pt from
    /// three edges so the square sits evenly in the 58 pt card.
    static func insets(for size: WidgetSize) -> EdgeInsets {
        switch size {
        case .small, .wide: EdgeInsets(top: 11, leading: 11, bottom: 11, trailing: 9)
        case .tall: EdgeInsets(top: 12, leading: 13, bottom: 8, trailing: 11)
        case .large, .extraLarge, .full:
            EdgeInsets(top: Theme.cardPadding, leading: Theme.cardPadding, bottom: Theme.cardPadding, trailing: Theme.cardPadding)
        }
    }

    /// The artwork's side: the one-row cards' full inner height, a tile on
    /// Tall, 88 pt on Large and Extra Large, the whole inner height on Full.
    static func artworkSide(for size: WidgetSize) -> CGFloat {
        switch size {
        case .small, .wide: 36
        case .tall: 44
        case .large, .extraLarge: NotchLayout.artworkSide
        case .full: 98
        }
    }

    /// The artwork's frame on a card `card` big: at the leading inset, at
    /// the top on Tall (the title and controls sit below it) and centred in
    /// the content's height elsewhere.
    static func artworkRect(for size: WidgetSize, in card: CGSize) -> CGRect {
        let insets = insets(for: size)
        let side = artworkSide(for: size)
        let inner = card.height - insets.top - insets.bottom
        let y = size == .tall ? insets.top : insets.top + (inner - side) / 2
        return CGRect(x: insets.leading, y: y, width: side, height: side)
    }

    /// Corner radius for an artwork `side` across: `Theme.artworkRadius` on
    /// the big cards, smaller on the small ones so the sleeve keeps its shape.
    static func artworkRadius(side: CGFloat) -> CGFloat {
        side >= 80 ? Theme.artworkRadius : (side >= 44 ? 10 : 8)
    }

    /// The player's icon on the artwork's corner: 20 pt on the big cards,
    /// 14 on Tall, none on the one-row cards (it would cover the cover).
    static func badgeSide(artwork side: CGFloat) -> CGFloat {
        side >= 80 ? 20 : (side >= 44 ? 14 : 0)
    }
}

/// The player at six sizes. Small is the artwork and play/pause; Wide adds
/// the title; Tall stacks the artwork over the title and the controls;
/// Large and Extra Large add the progress; Full spreads it all out beside a
/// big artwork, with the player's name. The artwork itself is the root's
/// travelling artwork: the card only keeps its slot (`NowPlayingLayout`).
struct NowPlayingWidget: View {
    let nowPlaying: NowPlayingService
    let size: WidgetSize
    let accent: Accent
    var lyrics: LyricsService? = nil
    var lyricsEnabled = false

    var body: some View {
        Group {
            if let track = nowPlaying.track {
                player(track)
                    .transition(.liquid(blur: 6, scale: 0.98, anchor: .center, offsetY: 0))
            } else {
                NowPlayingEmptyFace(
                    size: size, accent: accent, universal: nowPlaying.isUniversal,
                    automationDenied: nowPlaying.automationDenied,
                    apps: MediaSource.launchable.filter { $0.appURL != nil }
                )
                .transition(.liquid(blur: 6, scale: 0.98, anchor: .center, offsetY: 0))
            }
        }
        .padding(NowPlayingLayout.insets(for: size))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .card(accent: accent)
        .liquidAnimation(Theme.Motion.gentle, value: nowPlaying.track == nil)
    }

    @ViewBuilder private func player(_ track: TrackInfo) -> some View {
        Group {
            switch size {
            case .small: small
            case .wide: wide(track)
            case .tall: tall(track)
            case .full: full(track)
            case .large, .extraLarge: large(track)
            }
        }
        .liquidAnimation(Theme.Motion.gentle, value: track.id)
    }

    /// Where the travelling artwork rests (it flows here from the wing).
    private var slot: some View {
        let side = NowPlayingLayout.artworkSide(for: size)
        return Color.clear.frame(width: side, height: side)
    }

    // MARK: Sizes

    /// The artwork, then play/pause and next.
    private var small: some View {
        HStack(spacing: 0) {
            slot
            Spacer(minLength: 4)
            playPause(17)
            skip(forward: true, 12)
        }
        .frame(maxHeight: .infinity)
    }

    /// The artwork, the title over the artist, play/pause and next.
    private func wide(_ track: TrackInfo) -> some View {
        HStack(spacing: 10) {
            slot
            titles(track, title: .system(size: 13, weight: .semibold), artist: Theme.caption, spacing: 1)
            HStack(spacing: 0) {
                playPause(16)
                skip(forward: true, 12)
            }
        }
        .frame(maxHeight: .infinity)
    }

    /// The artwork over the title, the artist and the three controls.
    private func tall(_ track: TrackInfo) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 4) {
                slot
                Spacer(minLength: 0)
                SpectrumView(isPlaying: nowPlaying.isPlaying, accent: accent, fps: 24)
                    .frame(width: 14, height: 14)
            }
            Spacer(minLength: 4)
            titles(track, title: .system(size: 12, weight: .semibold), artist: Theme.caption, spacing: 0)
            HStack(spacing: 0) {
                skip(forward: false, 10)
                Spacer(minLength: 0)
                playPause(14)
                Spacer(minLength: 0)
                skip(forward: true, 10)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// The artwork beside the title, the progress and the controls.
    private func large(_ track: TrackInfo) -> some View {
        HStack(spacing: 16) {
            slot
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 8) {
                    titles(track, title: Theme.title, artist: Theme.body, spacing: 2)
                    SpectrumView(isPlaying: nowPlaying.isPlaying, accent: accent, fps: 24)
                        .frame(width: 16, height: 16)
                }
                if lyricsEnabled, lyrics != nil {
                    lyricsBlock(font: .system(size: 11, weight: .medium), secondary: .system(size: 10))
                        .padding(.top, 4)
                }
                Spacer(minLength: 4)
                progress(track)
                // 30 + 36 + 30 pt of buttons: with 20 pt gaps they fit the
                // Large card's column (about 142 pt) with room to spare.
                HStack(spacing: 20) {
                    skip(forward: false, 14)
                    playPause(20)
                    skip(forward: true, 14)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    /// The big artwork beside a bigger title, the player it comes from, and
    /// the controls and the progress on one line.
    private func full(_ track: TrackInfo) -> some View {
        HStack(spacing: 18) {
            slot
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 12) {
                    titles(track, title: .system(size: 17, weight: .semibold), artist: .system(size: 13), spacing: 3)
                    sourceTag
                }
                if lyricsEnabled, lyrics != nil {
                    lyricsBlock(font: .system(size: 12, weight: .medium), secondary: .system(size: 11))
                        .padding(.top, 6)
                }
                Spacer(minLength: 6)
                HStack(spacing: 14) {
                    HStack(spacing: 6) {
                        skip(forward: false, 14)
                        playPause(20)
                        skip(forward: true, 14)
                    }
                    progress(track)
                }
            }
        }
    }

    // MARK: Pieces

    private func titles(_ track: TrackInfo, title: Font, artist: Font, spacing: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: spacing) {
            // Always glides when too long, so the whole name gets read (it
            // rests at the start between passes).
            MarqueeText(text: track.title, font: title, isActive: true)
            Text(track.artist.isEmpty ? (nowPlaying.source?.name ?? " ") : track.artist)
                .font(artist)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .id(track.id)
        .transition(.liquid(blur: 4, scale: 0.98, anchor: .leading, offsetY: 4))
    }

    /// The player's icon and name, and the playing bars.
    private var sourceTag: some View {
        HStack(spacing: 6) {
            if let source = nowPlaying.source {
                if let icon = source.icon {
                    Image(nsImage: icon).resizable().frame(width: 14, height: 14)
                }
                Text(source.name)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
            }
            SpectrumView(isPlaying: nowPlaying.isPlaying, accent: accent, fps: 24)
                .frame(width: 16, height: 16)
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func lyricsBlock(font: Font, secondary: Font) -> some View {
        if let lyrics {
            TimelineView(.animation(minimumInterval: 0.25, paused: !nowPlaying.isPlaying)) { context in
                let t = nowPlaying.position(at: context.date)
                let current = lyrics.currentLine(at: t)
                let next = lyrics.nextLine(after: t)
                VStack(alignment: .leading, spacing: 1) {
                    if let current {
                        Text(current)
                            .font(font)
                            .foregroundStyle(Theme.text)
                            .lineLimit(1)
                            .transition(.opacity)
                    } else if lyrics.isLoading {
                        Text("Loading lyrics…")
                            .font(font)
                            .foregroundStyle(Theme.textTertiary)
                            .lineLimit(1)
                    }
                    if let next, current != nil {
                        Text(next)
                            .font(secondary)
                            .foregroundStyle(Theme.textTertiary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func progress(_ track: TrackInfo) -> some View {
        TimelineView(.animation(minimumInterval: 0.5, paused: !nowPlaying.isPlaying)) { context in
            let position = nowPlaying.position(at: context.date)
            // Live streams and some web players report no duration: show
            // elapsed time over a still, dimmed bar.
            let known = track.duration > 0
            let duration = max(track.duration, 1)
            HStack(spacing: 8) {
                Text(TimeFormat.clock(position))
                    .frame(minWidth: 28, alignment: .leading)
                ScrubBar(progress: known ? min(position / duration, 1) : 0, accent: accent) {
                    if known { nowPlaying.seek(toFraction: $0) }
                }
                .opacity(known ? 1 : 0.35)
                .allowsHitTesting(known)
                Text(known ? "-" + TimeFormat.clock(max(duration - position, 0)) : "Live")
                    .frame(minWidth: 28, alignment: .trailing)
            }
            .font(Theme.mono)
            .foregroundStyle(Theme.textTertiary)
        }
    }

    private func playPause(_ glyph: CGFloat) -> some View {
        GlyphButton(
            systemName: nowPlaying.isPlaying ? "pause.fill" : "play.fill", size: glyph,
            label: nowPlaying.isPlaying ? "Pause" : "Play"
        ) {
            nowPlaying.togglePlayPause()
        }
    }

    private func skip(forward: Bool, _ glyph: CGFloat) -> some View {
        GlyphButton(systemName: forward ? "forward.fill" : "backward.fill", size: glyph,
                    label: forward ? "Next" : "Previous") {
            forward ? nowPlaying.next() : nowPlaying.previous()
        }
    }
}

/// Nothing playing, at each size: the music orb where the artwork would
/// be, what to do, and (where there is room) buttons that open Music or
/// Spotify. Pure, so every size and state can be measured.
struct NowPlayingEmptyFace: View {
    let size: WidgetSize
    let accent: Accent
    var universal = true
    var automationDenied = false
    /// The players that can be opened from here (installed ones).
    var apps: [MediaSource] = []

    static let title = "Nothing playing"
    static let deniedHelp = "Allow Mochi to control your player in System Settings › Privacy & Security › Automation."

    /// What to do, short enough for a one-row card.
    private var hint: String {
        if automationDenied { return "Allow Automation access" }
        return universal ? "Play something in any app." : "Play in Music or Spotify."
    }

    /// The same, with room for a second line.
    private var longHint: String {
        if automationDenied { return "Allow Mochi in Privacy & Security › Automation." }
        return universal ? "Play something in any app." : "Start something in Music or Spotify."
    }

    var body: some View {
        Group {
            switch size {
            case .small: small
            case .wide: wide
            case .tall: tall
            case .large, .extraLarge, .full: large
            }
        }
        .help(automationDenied ? Self.deniedHelp : "")
    }

    private func orb(_ side: CGFloat, halo: Bool = false) -> some View {
        DriftingOrb(systemName: "music.note", accent: accent, size: side, halo: halo)
    }

    private var small: some View {
        HStack(spacing: 8) {
            orb(36)
            Text(automationDenied ? "Allow access" : Self.title)
                .font(Theme.caption)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(2)
                .minimumScaleFactor(0.9)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity)
    }

    private var wide: some View {
        HStack(spacing: 10) {
            orb(36)
            VStack(alignment: .leading, spacing: 1) {
                Text(Self.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text(hint)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            appButtons(iconOnly: true)
        }
        .frame(maxHeight: .infinity)
    }

    private var tall: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The players sit beside the orb, where the playing bars go.
            HStack(alignment: .top, spacing: 4) {
                orb(NowPlayingLayout.artworkSide(for: .tall))
                Spacer(minLength: 0)
                appButtons(iconOnly: true)
            }
            Spacer(minLength: 4)
            Text(Self.title)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
            Text(longHint)
                .font(Theme.caption)
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var large: some View {
        let side = NowPlayingLayout.artworkSide(for: size)
        return HStack(spacing: size == .full ? 18 : 16) {
            orb(56, halo: true)
                .frame(width: side, height: side)
            VStack(alignment: .leading, spacing: 4) {
                Text(Self.title)
                    .font(Theme.title)
                Text(longHint)
                    .font(automationDenied ? Theme.caption : Theme.body)
                    .foregroundStyle(automationDenied ? Theme.textTertiary : Theme.textSecondary)
                    .lineLimit(2)
                // Large's column holds one named button, not two: then
                // the icons alone.
                ViewThatFits(in: .horizontal) {
                    appButtons(iconOnly: false)
                    appButtons(iconOnly: true)
                }
                .padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder private func appButtons(iconOnly: Bool) -> some View {
        if iconOnly {
            // Just the app icons: a tap opens the player.
            HStack(spacing: 4) {
                ForEach(apps) { app in
                    Button { NowPlayingService.open(app) } label: {
                        Group {
                            if let icon = app.icon {
                                Image(nsImage: icon).resizable()
                            } else {
                                Image(systemName: "music.note").font(.system(size: 11, weight: .semibold))
                            }
                        }
                        .frame(width: 22, height: 22)
                    }
                    .buttonStyle(PressableStyle())
                    .help("Open \(app.name)")
                    .accessibilityLabel("Open \(app.name)")
                }
            }
        } else {
            HStack(spacing: 8) {
                ForEach(apps) { app in
                    Button { NowPlayingService.open(app) } label: {
                        HStack(spacing: 6) {
                            if let icon = app.icon {
                                Image(nsImage: icon).resizable().frame(width: 14, height: 14)
                            }
                            Text(app.name).buttonText()
                        }
                    }
                    .buttonStyle(SurfaceButtonStyle(accent: accent))
                    .accessibilityLabel("Open \(app.name)")
                }
            }
        }
    }
}
