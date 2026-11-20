import SwiftUI

private func clock(_ seconds: TimeInterval) -> String {
    let s = max(Int(seconds.rounded(.up)), 0)
    return s >= 3600
        ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
        : String(format: "%d:%02d", s / 60, s % 60)
}

/// The timer below Full. Small is a ring with the time left beside it; Wide
/// adds the two shortest presets (side by side so they fit a 58 pt row; the
/// time sits beside the ring because a one-row ring is only 36 pt across).
/// Tall sets the time inside a bigger ring over two presets or the
/// controls; Large puts a big ring beside all four presets and the custom
/// time (or, while running, the controls and the other timers). Tap a ring
/// to pause or resume; idle, it starts the custom duration, shown dimmed.
struct TimerWidget: View {
    var service: TimerService
    let size: WidgetSize
    let accent: Accent

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.25, paused: !service.isRunning)) { ctx in
            Group {
                switch size {
                case .tall: tall(at: ctx.date)
                case .large, .extraLarge, .full: large(at: ctx.date)
                case .small, .wide: row(at: ctx.date)
                }
            }
        }
        .padding(.horizontal, Theme.cardPadding)
        .padding(.vertical, Theme.cardPaddingCompact)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .card(accent: accent)
        .liquidAnimation(Theme.Motion.gentle, value: service.primary?.id)
        .liquidAnimation(Theme.Motion.ripple, value: service.timers.count)
    }

    // MARK: Sizes

    private func row(at date: Date) -> some View {
        HStack(spacing: 10) {
            ring(at: date, lineWidth: 4, glyph: 14)
            time(at: date, font: Theme.time(18))
            if size == .wide {
                presets(Array(TimerService.presets.prefix(2)), height: 32)
            }
        }
    }

    private func tall(at date: Date) -> some View {
        VStack(spacing: 8) {
            dial(at: date, side: 66, font: Theme.time(15))
            if service.primary != nil {
                controls
            } else {
                presets(Array(TimerService.presets.dropFirst().prefix(2)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func large(at date: Date) -> some View {
        HStack(spacing: 14) {
            dial(at: date, side: 98, font: Theme.time(20))
            VStack(alignment: .leading, spacing: 6) {
                let all = TimerService.presets
                presets(Array(all.prefix(2)))
                presets(Array(all.dropFirst(2).prefix(2)))
                Spacer(minLength: 0)
                if service.primary != nil {
                    HStack(spacing: 6) {
                        controls
                        others
                    }
                } else {
                    custom
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    // MARK: Pieces

    private func time(at date: Date, font: Font) -> some View {
        let t = service.primary
        return Text(clock(t?.remaining(at: date) ?? service.customDuration))
            .font(font)
            .foregroundStyle(t == nil || t?.isPaused == true ? Theme.textTertiary : Theme.text)
            .lineLimit(1)
            .fixedSize()
            .contentTransition(.numericText(countsDown: true))
            .accessibilityHidden(true)
    }

    /// The ring as a button: pause or resume, or start the custom time.
    private func ring(at date: Date, lineWidth: CGFloat, glyph: CGFloat) -> some View {
        let t = service.primary
        return Button(action: toggleOrStart) {
            ZStack {
                LiquidRing(progress: t?.progress(at: date) ?? 0, accent: accent, lineWidth: lineWidth, animatesWave: service.isRunning)
                Image(systemName: t?.isRunning == true ? "pause.fill" : "play.fill")
                    .font(.system(size: glyph, weight: .bold))
                    .foregroundStyle(accent.accentText)
                    .contentTransition(.symbolEffect(.replace))
            }
            .aspectRatio(1, contentMode: .fit)
            .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(label(at: date))
    }

    /// A bigger ring with the time inside it, and what the time means.
    private func dial(at date: Date, side: CGFloat, font: Font) -> some View {
        let t = service.primary
        return Button(action: toggleOrStart) {
            ZStack {
                LiquidRing(progress: t?.progress(at: date) ?? 0, accent: accent, lineWidth: 5, animatesWave: service.isRunning)
                VStack(spacing: 0) {
                    time(at: date, font: font)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: side - 22)
                    Text(t == nil ? "start" : (t!.isPaused ? "paused" : "left"))
                        .font(Theme.label)
                        .foregroundStyle(Theme.textTertiary)
                        .contentTransition(.opacity)
                }
            }
            .frame(width: side, height: side)
            .contentShape(Circle())
        }
        .buttonStyle(PressableStyle(scale: 0.96))
        .accentGlow(accent, intensity: service.isRunning ? 0.6 : 0.25, spread: 14, offsetY: 3)
        .accessibilityLabel(label(at: date))
    }

    private func presets(_ durations: [TimeInterval], height: CGFloat = 28) -> some View {
        HStack(spacing: height > 30 ? 8 : 6) {
            ForEach(durations, id: \.self) { d in
                Button { Theme.Motion.animate { _ = service.start(d) } } label: {
                    Text("\(Int(d / 60))m")
                        .buttonText()
                        .foregroundStyle(Theme.text)
                        .frame(maxWidth: .infinity, minHeight: height)
                }
                .buttonStyle(SurfaceButtonStyle(accent: accent, radius: Theme.chipRadius, padding: .init()))
                .accessibilityLabel("Start \(Int(d / 60)) minute timer")
            }
        }
    }

    /// Pause or resume, and cancel, for the timer shown.
    @ViewBuilder private var controls: some View {
        if let t = service.primary {
            HStack(spacing: 4) {
                GlyphButton(systemName: t.isRunning ? "pause.fill" : "play.fill", size: 13,
                            tint: accent.accentText, label: t.isRunning ? "Pause" : "Resume") {
                    Theme.Motion.animate(Theme.Motion.ripple) { service.toggle(t.id) }
                }
                GlyphButton(systemName: "xmark", size: 12, tint: Theme.textSecondary, label: "Cancel timer") {
                    Theme.Motion.animate(Theme.Motion.settle) { service.cancel(t.id) }
                }
            }
        }
    }

    /// How many other timers run, beside the controls.
    @ViewBuilder private var others: some View {
        let count = service.timers.count - 1
        if count > 0 {
            Text("+\(count) more")
                .font(Theme.caption)
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(1)
                .help("Open the Full timer to see every timer")
        }
    }

    /// − 15m + ▶: the custom time, and start it.
    private var custom: some View {
        HStack(spacing: 2) {
            GlyphButton(systemName: "minus", size: 11, label: "Less time") { service.adjustCustom(by: -60) }
            Text("\(Int(service.customDuration / 60))m")
                .font(Theme.time(13))
                .foregroundStyle(Theme.textSecondary)
                .frame(minWidth: 34)
                .contentTransition(.numericText())
            GlyphButton(systemName: "plus", size: 11, label: "More time") { service.adjustCustom(by: 60) }
            Spacer(minLength: 0)
            Button { Theme.Motion.animate { _ = service.start(service.customDuration) } } label: {
                Image(systemName: "play.fill").font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.base)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(SurfaceButtonStyle(accent: accent, prominent: true, padding: .init()))
            .accessibilityLabel("Start custom timer")
        }
        .liquidAnimation(Theme.Motion.press, value: service.customDuration)
    }

    private func toggleOrStart() {
        Theme.Motion.animate(Theme.Motion.ripple) {
            if let t = service.primary { service.toggle(t.id) } else { _ = service.start(service.customDuration) }
        }
    }

    private func label(at date: Date) -> String {
        service.primary.map { "\($0.isPaused ? "Resume" : "Pause") timer, \(clock($0.remaining(at: date))) left" }
            ?? "Start \(clock(service.customDuration)) timer"
    }
}
