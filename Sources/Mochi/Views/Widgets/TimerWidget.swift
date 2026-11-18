import SwiftUI

private func clock(_ seconds: TimeInterval) -> String {
    let s = max(Int(seconds.rounded(.up)), 0)
    return s >= 3600
        ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
        : String(format: "%d:%02d", s / 60, s % 60)
}

/// Compact timer: a ring with the time left beside it. Tap the ring to pause
/// or resume; when idle it starts the custom duration, shown dimmed. Wide adds
/// the two shortest presets, side by side so they fit a 60 pt row. The time
/// sits beside the ring because a one-row ring is only 36 pt across.
struct TimerWidget: View {
    var service: TimerService
    let size: WidgetSize
    let accent: Accent

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.25, paused: !service.isRunning)) { ctx in
            HStack(spacing: 10) {
                ring(at: ctx.date)
                time(at: ctx.date)
                if size == .wide {
                    HStack(spacing: 8) {
                        ForEach(Array(TimerService.presets.prefix(2)), id: \.self) { d in
                            Button { Theme.Motion.animate { _ = service.start(d) } } label: {
                                Text("\(Int(d / 60))m")
                                    .buttonText()
                                    .foregroundStyle(Theme.text)
                                    .frame(maxWidth: .infinity, minHeight: 32)
                            }
                            .buttonStyle(SurfaceButtonStyle(accent: accent, radius: Theme.chipRadius, padding: .init()))
                            .accessibilityLabel("Start \(Int(d / 60)) minute timer")
                        }
                    }
                }
            }
        }
        .padding(.horizontal, Theme.cardPadding)
        .padding(.vertical, Theme.cardPaddingCompact)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .card(accent: accent)
        .liquidAnimation(Theme.Motion.gentle, value: service.primary?.id)
    }

    private func time(at date: Date) -> some View {
        let t = service.primary
        return Text(clock(t?.remaining(at: date) ?? service.customDuration))
            .font(Theme.time(18))
            .foregroundStyle(t == nil || t?.isPaused == true ? Theme.textTertiary : Theme.text)
            .lineLimit(1)
            .fixedSize()
            .contentTransition(.numericText(countsDown: true))
            .accessibilityHidden(true)
    }

    private func ring(at date: Date) -> some View {
        let t = service.primary
        return Button {
            Theme.Motion.animate(Theme.Motion.ripple) {
                if let t { service.toggle(t.id) } else { _ = service.start(service.customDuration) }
            }
        } label: {
            ZStack {
                LiquidRing(progress: t?.progress(at: date) ?? 0, accent: accent, lineWidth: 4, animatesWave: service.isRunning)
                Image(systemName: t?.isRunning == true ? "pause.fill" : "play.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(accent.accentText)
                    .contentTransition(.symbolEffect(.replace))
            }
            .aspectRatio(1, contentMode: .fit)
            .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(t.map { "\($0.isPaused ? "Resume" : "Pause") timer, \(clock($0.remaining(at: date))) left" } ?? "Start \(clock(service.customDuration)) timer")
    }
}
