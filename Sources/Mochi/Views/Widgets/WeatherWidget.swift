import AppKit
import SwiftUI

/// The live Weather widget: wires the service to the face. A miniature in
/// the gallery (`live` false) never starts the service.
struct WeatherWidget: View {
    let weather: WeatherService
    let model: NotchViewModel
    let size: WidgetSize
    let accent: Accent
    var live = true

    var body: some View {
        WeatherFace(
            state: weather.state, unit: weather.unit, size: size, accent: accent,
            twelveHour: GlanceWidget.dayPeriod(.now) != nil,
            onUseLocation: { weather.useMyLocation() },
            onSetCity: { model.runModal { WeatherCityPrompt.present(weather: weather) } },
            onRetry: { weather.retry() }
        )
        .onAppear { if live { weather.activate() } }
    }
}

/// The widget's drawing for one state; pure, so every state can be measured.
struct WeatherFace: View {
    let state: WeatherService.State
    let unit: WeatherService.Unit
    let size: WidgetSize
    let accent: Accent
    var twelveHour = false
    var onUseLocation: () -> Void = {}
    var onSetCity: () -> Void = {}
    var onRetry: () -> Void = {}

    /// A row's worth of width (Wide and Large).
    private var wide: Bool { size.columns >= 2 }
    /// Two rows of height (Tall and Large).
    private var tall: Bool { size.rows >= 2 }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.cardPadding)
            .padding(.vertical, 9)
            .card(accent: accent)
    }

    @ViewBuilder private var content: some View {
        switch state {
        case .ready(let report): ready(report)
        case .idle, .loading: placeholder
        case .needsLocation: needsLocation
        case .failed(let message): failed(message)
        }
    }

    private func degrees(_ celsius: Double) -> String { "\(WeatherService.degrees(celsius, in: unit))°" }

    // MARK: Ready

    @ViewBuilder private func ready(_ r: WeatherReport) -> some View {
        switch size {
        case .tall: readyTall(r)
        case .large, .extraLarge, .full: readyLarge(r)
        default: readyRow(r)
        }
    }

    private func label(_ r: WeatherReport, _ condition: WeatherCondition) -> String {
        "\(r.place.map { "\($0), " } ?? "")\(condition.label), \(degrees(r.temperature)). High \(degrees(r.high)), low \(degrees(r.low))."
            + (r.tomorrow.map { " Tomorrow \(WeatherCondition.forCode($0.code, isDay: true).label), \(degrees($0.high)) and \(degrees($0.low))." } ?? "")
    }

    /// Tall: now over the next three hours, one per line.
    private func readyTall(_ r: WeatherReport) -> some View {
        let condition = WeatherCondition.forCode(r.code, isDay: r.isDay)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                glyph(condition.symbol, size: 22)
                Text(degrees(r.temperature))
                    .font(Theme.time(22))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .contentTransition(.numericText())
            }
            Text(r.place ?? condition.label)
                .font(Theme.caption)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .padding(.top, 1)
            Spacer(minLength: 6)
            VStack(spacing: 3) {
                ForEach(Array(r.hourly.prefix(3).enumerated()), id: \.offset) { _, hour in
                    HStack(spacing: 6) {
                        Text(Self.hourLabel(hour.localHour, twelveHour: twelveHour))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.textTertiary)
                            .frame(width: 24, alignment: .leading)
                        glyph(WeatherCondition.forCode(hour.code, isDay: hour.isDay).symbol, size: 11)
                            .frame(width: 16, height: 13)
                        Spacer(minLength: 2)
                        Text(degrees(hour.temperature))
                            .font(Theme.time(11, weight: .medium))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label(r, condition))
    }

    /// Large: now, today's range and tomorrow over a row of the next hours.
    private func readyLarge(_ r: WeatherReport) -> some View {
        let condition = WeatherCondition.forCode(r.code, isDay: r.isDay)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 9) {
                glyph(condition.symbol, size: 28)
                VStack(alignment: .leading, spacing: 0) {
                    Text(degrees(r.temperature))
                        .font(Theme.time(24))
                        .lineLimit(1)
                        .contentTransition(.numericText())
                    Text(r.place ?? condition.label)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                .layoutPriority(1)
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("H \(degrees(r.high))  L \(degrees(r.low))")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.textSecondary)
                    if let day = r.tomorrow {
                        HStack(spacing: 4) {
                            Text("Tomorrow")
                                .foregroundStyle(Theme.textTertiary)
                            glyph(WeatherCondition.forCode(day.code, isDay: true).symbol, size: 10)
                            Text("\(degrees(day.high)) / \(degrees(day.low))")
                                .foregroundStyle(Theme.textSecondary)
                        }
                        .font(Theme.caption)
                    }
                }
                .lineLimit(1)
                .fixedSize()
            }
            Spacer(minLength: 6)
            Rectangle().fill(accent.hairline).frame(height: 1)
            Spacer(minLength: 6)
            HStack(spacing: 0) {
                ForEach(Array(r.hourly.prefix(6).enumerated()), id: \.offset) { _, hour in
                    VStack(spacing: 2) {
                        Text(Self.hourLabel(hour.localHour, twelveHour: twelveHour))
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(Theme.textTertiary)
                        glyph(WeatherCondition.forCode(hour.code, isDay: hour.isDay).symbol, size: 12)
                            .frame(height: 14)
                        Text(degrees(hour.temperature))
                            .font(Theme.time(11, weight: .medium))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label(r, condition))
    }

    /// Small and Wide: now, with the next five hours beside it on Wide.
    private func readyRow(_ r: WeatherReport) -> some View {
        let condition = WeatherCondition.forCode(r.code, isDay: r.isDay)
        return HStack(spacing: 12) {
            HStack(spacing: 8) {
                glyph(condition.symbol, size: 22)
                VStack(alignment: .leading, spacing: 0) {
                    Text(degrees(r.temperature))
                        .font(Theme.time(wide ? 20 : 19))
                        .lineLimit(1)
                        .contentTransition(.numericText())
                    Group {
                        if wide {
                            // The hours leave little room: the range shortens before it cuts.
                            ViewThatFits(in: .horizontal) {
                                Text("H \(degrees(r.high))  L \(degrees(r.low))")
                                Text("\(degrees(r.high)) / \(degrees(r.low))")
                            }
                        } else {
                            Text(r.place ?? condition.label)
                        }
                    }
                    .font(Theme.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                }
            }
            if wide {
                Spacer(minLength: 0)
                HStack(spacing: 2) {
                    ForEach(Array(r.hourly.prefix(5).enumerated()), id: \.offset) { _, hour in
                        VStack(spacing: 0) {
                            Text(Self.hourLabel(hour.localHour, twelveHour: twelveHour))
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(Theme.textTertiary)
                            glyph(WeatherCondition.forCode(hour.code, isDay: hour.isDay).symbol, size: 11)
                                .frame(height: 12)
                            Text(degrees(hour.temperature))
                                .font(Theme.time(10, weight: .medium))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        .lineLimit(1)
                        .frame(width: 26)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label(r, condition))
    }

    private func glyph(_ symbol: String, size: CGFloat) -> some View {
        Image(systemName: symbol)
            .font(.system(size: size))
            .symbolRenderingMode(.multicolor)
            .frame(minWidth: size)
    }

    /// "3p" on a 12-hour clock, "15" on a 24-hour one.
    nonisolated static func hourLabel(_ hour: Int, twelveHour: Bool) -> String {
        guard twelveHour else { return String(format: "%02d", hour) }
        return "\((hour + 11) % 12 + 1)\(hour < 12 ? "a" : "p")"
    }

    // MARK: Other states

    private var placeholder: some View {
        HStack(spacing: 8) {
            Image(systemName: "cloud.sun.fill")
                .font(.system(size: 22))
                .foregroundStyle(Theme.textTertiary.opacity(0.6))
            Text("--°")
                .font(Theme.time(wide || tall ? 22 : 20))
                .foregroundStyle(Theme.textTertiary)
        }
        .frame(maxWidth: tall ? .infinity : nil, maxHeight: tall ? .infinity : nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading weather")
    }

    private var needsLocation: some View {
        let layout = tall ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            if tall {
                Text("See the weather where you are.")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(action: onUseLocation) {
                ViewThatFits(in: .horizontal) {
                    Label("Use my location", systemImage: "location.fill").buttonText()
                    Label("Location", systemImage: "location.fill").buttonText()
                }
            }
            .buttonStyle(SurfaceButtonStyle(accent: accent, prominent: true))
            .help("Show the weather where you are. Approximate only.")
            .accessibilityLabel("Use my location")
            if wide || tall {
                Button(action: onSetCity) {
                    Text("or set a city")
                        .font(Theme.caption)
                        .foregroundStyle(accent.accentText)
                        .lineLimit(1)
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("Set a city")
            }
        }
        .contextMenu { Button("Set City…", action: onSetCity) }
    }

    private func failed(_ message: String) -> some View {
        let layout = tall ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            if wide || tall {
                Text(message)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(tall ? 3 : 1)
                    .fixedSize(horizontal: false, vertical: tall)
            }
            Button(action: onRetry) {
                Label("Retry", systemImage: "arrow.clockwise").buttonText()
            }
            .buttonStyle(SurfaceButtonStyle(accent: accent))
            .help(message)
            .accessibilityLabel("Retry loading the weather")
        }
    }
}

/// "Set City…": a small alert with a text field, then a lookup of the first match.
@MainActor
enum WeatherCityPrompt {
    static func present(weather: WeatherService) {
        let alert = NSAlert()
        alert.messageText = "Set a city"
        alert.informativeText = "Mochi will show the weather there, without using your location."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.placeholderString = "City name"
        alert.accessoryView = field
        alert.addButton(withTitle: "Set City")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue
        Task {
            do {
                if let city = try await weather.lookUp(name) {
                    weather.setCity(city)
                } else if !name.trimmingCharacters(in: .whitespaces).isEmpty {
                    fail("No city called “\(name)” was found.")
                }
            } catch {
                fail("Couldn't look that city up. Check your connection and try again.")
            }
        }
    }

    private static func fail(_ text: String) {
        let alert = NSAlert()
        alert.messageText = "Couldn't set the city"
        alert.informativeText = text
        alert.runModal()
    }
}
