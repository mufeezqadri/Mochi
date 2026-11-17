import SwiftUI

struct HomeView: View {
    let model: NotchViewModel

    var body: some View {
        HStack(spacing: Theme.spacing) {
            MediaCard(nowPlaying: model.nowPlaying, accent: model.accent)
                .frame(maxWidth: .infinity)
                .flowIn(index: 1)
            GlanceCard(calendar: model.calendar, accent: model.accent)
                .frame(width: 208)
                .flowIn(index: 2)
        }
    }
}

// MARK: - Media

private struct MediaCard: View {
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
                        MarqueeText(text: track.title, isActive: hovering)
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

                HStack(spacing: 24) {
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
            DriftingOrb(systemName: "music.note", accent: accent, size: 72)
                .frame(width: NotchLayout.artworkSide, height: NotchLayout.artworkSide)

            VStack(alignment: .leading, spacing: 4) {
                Text("Nothing playing")
                    .font(Theme.title)
                if nowPlaying.automationDenied {
                    Text("Allow Notch to control your player in System Settings › Privacy & Security › Automation.")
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
                                Text(app.name).font(Theme.caption)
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

// MARK: - Clock & calendar

private struct GlanceCard: View {
    let calendar: CalendarService
    let accent: Accent

    var body: some View {
        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 0) {
                Text(context.date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()).uppercased())
                    .font(Theme.label)
                    .tracking(0.7)
                    .foregroundStyle(accent.accentText)
                    .lineLimit(1)
                Text(context.date, format: .dateTime.hour().minute())
                    .font(Theme.time(32))
                    .contentTransition(.numericText())
                    .liquidAnimation(Theme.Motion.gentle, value: Int(context.date.timeIntervalSinceReferenceDate / 60))

                Spacer(minLength: 8)

                eventRow(now: context.date)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(Theme.cardPadding)
        .card(accent: accent)
    }

    @ViewBuilder
    private func eventRow(now: Date) -> some View {
        switch calendar.access {
        case .notDetermined:
            Button { calendar.requestAccess() } label: {
                Label("Connect Calendar", systemImage: "calendar.badge.plus")
                    .font(Theme.caption)
            }
            .buttonStyle(SurfaceButtonStyle(accent: accent))
        case .denied:
            Button { CalendarService.openPrivacySettings() } label: {
                Label("Calendar access off", systemImage: "calendar")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.textTertiary)
            }
            .buttonStyle(PressableStyle())
        case .granted:
            if let event = calendar.nextEvent {
                HStack(spacing: 8) {
                    Capsule()
                        .fill(event.color)
                        .frame(width: 3, height: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        MarqueeText(text: event.title, font: .system(size: 12, weight: .semibold), speed: 26, gap: 28)
                        Text(CalendarService.describe(event, now: now))
                            .font(Theme.caption)
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                    }
                }
            } else {
                Label("Nothing else today", systemImage: "checkmark.circle")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.textTertiary)
            }
        }
    }
}
