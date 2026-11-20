import SwiftUI

private func digits(_ seconds: TimeInterval) -> String {
    let s = Int(seconds.rounded(.up))
    return s >= 3600
        ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
        : String(format: "%02d:%02d", s / 60, s % 60)
}

/// Liquid progress ring: a soft accent-wash disc whose surface level and wave drift with progress.
struct LiquidRing: View {
    let progress: Double
    var accent: Accent
    var lineWidth: CGFloat = 6
    var animatesWave = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().stroke(accent.hover, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, 1 - progress))
                .stroke(accent.gradient,
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: accent.glowColor, radius: lineWidth > 3 ? 6 : 2)
            if lineWidth > 3 {
                Circle()
                    .inset(by: lineWidth + 3)
                    .fill(accent.base)
                    .overlay(alignment: .bottom) {
                        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !animatesWave || reduceMotion)) { ctx in
                            WaveShape(level: 1 - progress,
                                      phase: ctx.date.timeIntervalSinceReferenceDate * 1.4)
                                .fill(accent.wash(0.22))
                        }
                        .clipShape(Circle().inset(by: lineWidth + 3))
                    }
            }
        }
    }
}

struct WaveShape: Shape {
    var level: Double
    var phase: Double
    var animatableData: Double {
        get { level }
        set { level = newValue }
    }
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let y = rect.maxY - rect.height * level
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: y))
        let amp: CGFloat = level > 0.02 && level < 0.98 ? 2.4 : 0
        var x = rect.minX
        while x <= rect.maxX {
            let r = (x - rect.minX) / rect.width
            p.addLine(to: CGPoint(x: x, y: y + sin(r * .pi * 2 + phase) * amp))
            x += 3
        }
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

/// The timer at Full size: the ring beside presets and controls (a page of
/// about 550 x 124).
struct TimerView: View {
    @Bindable var service: TimerService
    var accent: Accent = Theme.daylight(at: .now)

    @State private var dragBase: TimeInterval?

    var body: some View {
        HStack(spacing: 16) {
            hero
                .flowIn(index: 1)
            // 32 + 6 + 22 + 6 + 32: the presets, the other timers and the
            // controls fit the two-row card's 102 pt inside its inset.
            VStack(alignment: .leading, spacing: 6) {
                presets
                    .flowIn(index: 2)
                if service.timers.count > 1 {
                    others
                        .transition(.liquid(blur: 4, scale: 0.96, anchor: .leading, offsetY: 0))
                }
                Spacer(minLength: 0)
                controls
                    .flowIn(index: 3)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .padding(.horizontal, Theme.cardPadding)
        .padding(.vertical, Theme.cardPaddingCompact)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .card(accent: accent)
        .liquidAnimation(Theme.Motion.gentle, value: service.primary?.id)
        .liquidAnimation(Theme.Motion.ripple, value: service.timers.count)
    }

    // MARK: Hero ring + digits

    /// The ring fills the two-row card's height inside its compact inset.
    static let heroSide: CGFloat = 100

    private var hero: some View {
        TimelineView(.animation(minimumInterval: 0.25, paused: !service.isRunning)) { ctx in
            let t = service.primary
            let progress = t?.progress(at: ctx.date) ?? 0
            let shown = t?.remaining(at: ctx.date) ?? service.customDuration
            ZStack {
                LiquidRing(progress: t == nil ? 0 : progress, accent: accent, lineWidth: 5, animatesWave: service.isRunning)
                VStack(spacing: 0) {
                    Text(digits(shown))
                        .font(Theme.time(shown >= 3600 ? 17 : 22))
                        .foregroundStyle(t == nil ? Theme.textSecondary : Theme.text)
                        .contentTransition(.numericText(countsDown: true))
                    Text(t == nil ? "set" : (t!.isPaused ? "paused" : "left"))
                        .font(Theme.label).foregroundStyle(Theme.textTertiary)
                        .contentTransition(.opacity)
                }
            }
            .frame(width: Self.heroSide, height: Self.heroSide)
            .accentGlow(accent, intensity: service.isRunning ? 0.7 : 0.3, spread: 20, offsetY: 4)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 4).onChanged { v in
                guard service.primary == nil else { return }
                if dragBase == nil { dragBase = service.customDuration }
                let steps = (v.translation.width - v.translation.height) / 8
                service.customDuration = min(max(60, ((dragBase! / 60) + steps).rounded() * 60), TimerService.maxDuration)
            }.onEnded { _ in dragBase = nil })
            .accessibilityElement()
            .accessibilityLabel("Timer")
            .accessibilityValue(digits(shown))
        }
    }

    // MARK: Presets and custom

    private var presets: some View {
        HStack(spacing: 8) {
            ForEach(TimerService.presets, id: \.self) { d in
                Button { Theme.Motion.animate { _ = service.start(d) } } label: {
                    Text("\(Int(d / 60))m")
                        .buttonText()
                        .foregroundStyle(Theme.text)
                        .frame(width: 48, height: 32)
                }
                .buttonStyle(SurfaceButtonStyle(accent: accent, radius: Theme.chipRadius, padding: .init()))
                .accessibilityLabel("Start \(Int(d / 60)) minute timer")
            }
            Spacer(minLength: 8)
            HStack(spacing: 2) {
                GlyphButton(systemName: "minus", size: 12, label: "Less time") { service.adjustCustom(by: -60) }
                Text("\(Int(service.customDuration / 60))m")
                    .font(Theme.time(13))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 38)
                    .contentTransition(.numericText())
                GlyphButton(systemName: "plus", size: 12, label: "More time") { service.adjustCustom(by: 60) }
                Button { Theme.Motion.animate { _ = service.start(service.customDuration) } } label: {
                    Image(systemName: "play.fill").font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Theme.base)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(SurfaceButtonStyle(accent: accent, prominent: true, padding: .init()))
                .padding(.leading, 4)
                .accessibilityLabel("Start custom timer")
            }
            .liquidAnimation(Theme.Motion.press, value: service.customDuration)
        }
    }

    // MARK: Extra concurrent timers

    private var others: some View {
        HStack(spacing: 8) {
            ForEach(service.timers.filter { $0.id != service.primary?.id }) { t in
                Button { Theme.Motion.animate(Theme.Motion.settle) { service.cancel(t.id) } } label: {
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        Text(t.isFinished ? "done" : digits(t.remaining(at: ctx.date)))
                            .buttonText().monospacedDigit().foregroundStyle(Theme.textSecondary)
                    }
                }
                .buttonStyle(SurfaceButtonStyle(accent: accent, padding: EdgeInsets(top: 3, leading: 8, bottom: 3, trailing: 8)))
                .help("Cancel this timer")
                .accessibilityLabel("Cancel timer")
                .transition(.liquid(blur: 4, scale: 0.9, anchor: .center, offsetY: 0))
            }
        }
    }

    // MARK: Pause / cancel

    private var controls: some View {
        HStack(spacing: 8) {
            if let t = service.primary {
                GlyphButton(systemName: t.isRunning ? "pause.fill" : "play.fill", size: 15,
                            tint: accent.accent, label: t.isRunning ? "Pause" : "Resume") {
                    Theme.Motion.animate(Theme.Motion.ripple) { service.toggle(t.id) }
                }
                GlyphButton(systemName: "xmark", size: 14, tint: Theme.textSecondary, label: "Cancel timer") {
                    Theme.Motion.animate(Theme.Motion.settle) { service.cancel(t.id) }
                }
                .transition(.opacity.combined(with: .scale(scale: 0.8)))
            } else {
                Text("Pick a preset, or drag the dial to set minutes")
                    .font(Theme.caption).foregroundStyle(Theme.textTertiary)
            }
            Spacer()
        }
        .frame(height: 32)
    }
}

/// Compact wing content: tiny ring + mm:ss.
struct TimerWingView: View {
    var service: TimerService
    var accent: Accent = Theme.daylight(at: .now)

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            HStack(spacing: 5) {
                LiquidRing(progress: service.progress(at: ctx.date), accent: accent, lineWidth: 2.2)
                    .frame(width: 14, height: 14)
                Text(digits(service.remaining(at: ctx.date)))
                    .font(Theme.wing)
                    .foregroundStyle(service.primary?.isPaused == true ? Theme.textTertiary : accent.accentText)
                    .contentTransition(.numericText(countsDown: true))
            }
        }
    }
}
