import SwiftUI

private func clock(_ seconds: TimeInterval) -> String {
    let s = max(Int(seconds.rounded(.up)), 0)
    return s >= 3600
        ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
        : String(format: "%d:%02d", s / 60, s % 60)
}

/// Compact timer: a ring with the time left. Tap pauses or resumes; when idle
/// it starts the custom duration. Wide adds the two shortest presets.
struct TimerWidget: View {
    var service: TimerService
    let size: WidgetSize
    let accent: Accent

    var body: some View {
        HStack(spacing: 10) {
            ring
            if size == .wide {
                VStack(spacing: 8) {
                    ForEach(Array(TimerService.presets.prefix(2)), id: \.self) { d in
                        Button { Theme.Motion.animate { _ = service.start(d) } } label: {
                            Text("\(Int(d / 60))m")
                                .font(Theme.time(13))
                                .foregroundStyle(Theme.text)
                                .frame(maxWidth: .infinity, minHeight: 32)
                        }
                        .buttonStyle(SurfaceButtonStyle(accent: accent, radius: Theme.chipRadius, padding: .init()))
                        .accessibilityLabel("Start \(Int(d / 60)) minute timer")
                    }
                }
            }
        }
        .padding(Theme.cardPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .card(accent: accent)
        .liquidAnimation(Theme.Motion.gentle, value: service.primary?.id)
    }

    private var ring: some View {
        Button {
            Theme.Motion.animate(Theme.Motion.ripple) {
                if let t = service.primary { service.toggle(t.id) } else { _ = service.start(service.customDuration) }
            }
        } label: {
            TimelineView(.animation(minimumInterval: 0.25, paused: !service.isRunning)) { ctx in
                let t = service.primary
                ZStack {
                    LiquidRing(progress: t?.progress(at: ctx.date) ?? 0, accent: accent, lineWidth: 4, animatesWave: service.isRunning)
                    if let t {
                        Text(clock(t.remaining(at: ctx.date)))
                            .font(Theme.time(14))
                            .foregroundStyle(t.isPaused ? Theme.textTertiary : Theme.text)
                            .contentTransition(.numericText(countsDown: true))
                    } else {
                        Image(systemName: "play.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(accent.accentText)
                    }
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(service.primary == nil ? "Start \(clock(service.customDuration)) timer" : "Pause or resume timer")
    }
}
