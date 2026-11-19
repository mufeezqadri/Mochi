import SwiftUI

struct NowPlayingWidget: View {
    let nowPlaying: NowPlayingService
    let accent: Accent

    @State private var hovering = false

    var body: some View {
        Group {
            if let track = nowPlaying.track {
                player(track)
                    .transition(.liquid(blur: 6, scale: 0.98, anchor: .center, offsetY: 0))
            } else {
                emptyState
                    .transition(.liquid(blur: 6, scale: 0.98, anchor: .center, offsetY: 0))
            }
        }
        .padding(Theme.cardPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .card(accent: accent)
        .onHover { hovering = $0 }
        .liquidAnimation(Theme.Motion.gentle, value: nowPlaying.track == nil)
    }

    private func player(_ track: TrackInfo) -> some View {
        HStack(spacing: 16) {
            // The artwork itself is the root's travelling artwork (it flows
            // here from the wing); this keeps its place in the layout.
            Color.clear
                .frame(width: NotchLayout.artworkSide, height: NotchLayout.artworkSide)

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        // Always glides when too long, so the whole name gets read
                        // (it rests at the start between passes).
                        MarqueeText(text: track.title, isActive: true)
                        Text(track.artist.isEmpty ? (nowPlaying.source?.name ?? " ") : track.artist)
                            .font(Theme.body)
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .id(track.id)
                    .transition(.liquid(blur: 4, scale: 0.98, anchor: .leading, offsetY: 4))
                    SpectrumView(isPlaying: nowPlaying.isPlaying, accent: accent, fps: 24)
                        .frame(width: 16, height: 16)
                }

                Spacer(minLength: 4)

                TimelineView(.animation(minimumInterval: 0.5, paused: !nowPlaying.isPlaying)) { context in
                    let position = nowPlaying.position(at: context.date)
                    // Live streams and some web players report no duration:
                    // show elapsed time over a still, dimmed bar.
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

                // 30 + 36 + 30 pt of buttons: with 20 pt gaps they fit the
                // Large card's column (about 142 pt) with room to spare.
                HStack(spacing: 20) {
                    GlyphButton(systemName: "backward.fill", size: 14, label: "Previous") { nowPlaying.previous() }
                    GlyphButton(
                        systemName: nowPlaying.isPlaying ? "pause.fill" : "play.fill", size: 20,
                        label: nowPlaying.isPlaying ? "Pause" : "Play"
                    ) {
                        nowPlaying.togglePlayPause()
                    }
                    GlyphButton(systemName: "forward.fill", size: 14, label: "Next") { nowPlaying.next() }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .liquidAnimation(Theme.Motion.gentle, value: track.id)
    }

    private var emptyState: some View {
        HStack(spacing: 16) {
            DriftingOrb(systemName: "music.note", accent: accent, size: 56, halo: true)
                .frame(width: NotchLayout.artworkSide, height: NotchLayout.artworkSide)

            VStack(alignment: .leading, spacing: 4) {
                Text("Nothing playing")
                    .font(Theme.title)
                if nowPlaying.automationDenied {
                    Text("Allow Mochi to control your player in System Settings › Privacy & Security › Automation.")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(nowPlaying.isUniversal ? "Play something in any app." : "Start something in Music or Spotify.")
                        .font(Theme.body)
                        .foregroundStyle(Theme.textSecondary)
                }
                HStack(spacing: 8) {
                    ForEach(MediaSource.launchable.filter { $0.appURL != nil }) { app in
                        Button {
                            NowPlayingService.open(app)
                        } label: {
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
                .padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
    }
}
