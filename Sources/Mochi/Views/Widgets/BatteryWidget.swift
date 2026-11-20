import SwiftUI

struct BatteryWidget: View {
    let battery: BatteryService
    var size: WidgetSize = .small
    /// Connected Bluetooth devices' last levels (Wide and Tall list them).
    var devices: [DeviceBattery] = []
    let accent: Accent

    var body: some View {
        BatteryFace(
            level: battery.level,
            symbolName: battery.symbolName,
            tint: battery.isPluggedIn ? Theme.charging : (battery.isLow ? Theme.low : accent.accentText),
            isPluggedIn: battery.isPluggedIn,
            accent: accent,
            size: size,
            hasBattery: battery.hasBattery,
            devices: devices
        )
    }
}

/// The battery card for one reading. Small is the glyph beside the level,
/// so it fits a 58 pt row; Wide adds what the Mac is doing and a level bar,
/// or the connected devices' levels; Tall is a ring around the level over
/// the state and the devices. A Mac without a battery says it runs on
/// power. Pure, so it can be measured without a real battery.
struct BatteryFace: View {
    let level: Int
    let symbolName: String
    let tint: Color
    var isPluggedIn = false
    let accent: Accent
    var size: WidgetSize = .small
    var hasBattery = true
    var devices: [DeviceBattery] = []

    /// What the Mac's power is doing, in two words.
    private var status: String {
        guard hasBattery else { return "On power" }
        if isPluggedIn { return level >= 100 ? "Charged" : "Charging" }
        return BatteryService.isLow(level: level, pluggedIn: false) ? "Low battery" : "On battery"
    }

    var body: some View {
        Group {
            switch size {
            case .wide: wide
            case .tall, .large, .extraLarge, .full: tall
            case .small: small
            }
        }
        .animation(Theme.Motion.drift, value: tint)
        .batteryCard(accent: accent, compact: size.rows == 1)
    }

    // MARK: Sizes

    @ViewBuilder private var small: some View {
        if hasBattery {
            HStack(spacing: 8) {
                glyph(22)
                percent(Theme.time(18))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(macLabel)
        } else {
            Text("No battery")
                .font(Theme.caption)
                .foregroundStyle(Theme.textTertiary)
        }
    }

    private var wide: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                glyph(22)
                VStack(alignment: .leading, spacing: 0) {
                    if hasBattery { percent(Theme.time(18)) }
                    Text(status)
                        .font(hasBattery ? Theme.caption : Theme.title)
                        .foregroundStyle(hasBattery ? Theme.textSecondary : Theme.text)
                        .lineLimit(1)
                }
            }
            .fixedSize()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(macLabel)
            if devices.isEmpty {
                if hasBattery {
                    LevelBar(level: level, tint: tint)
                        .frame(height: 6)
                } else {
                    Spacer(minLength: 0)
                }
            } else {
                Rectangle().fill(accent.hairline).frame(width: 1).padding(.vertical, 4)
                // The devices share what is left, evenly.
                HStack(spacing: 6) {
                    ForEach(devices.prefix(2)) { device in
                        deviceLevel(device, vertical: true)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var tall: some View {
        let ring: CGFloat = devices.isEmpty ? 64 : 54
        return VStack(spacing: 5) {
            ZStack {
                Circle().stroke(Theme.hairline, lineWidth: 5)
                if hasBattery {
                    Circle()
                        .trim(from: 0, to: max(0.001, Double(level) / 100))
                        .stroke(tint, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .shadow(color: tint.opacity(0.35), radius: 4)
                    VStack(spacing: -1) {
                        if isPluggedIn {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(tint)
                        }
                        percent(Theme.time(devices.isEmpty ? 17 : 15))
                            .minimumScaleFactor(0.8)
                    }
                } else {
                    glyph(20)
                }
            }
            .frame(width: ring, height: ring)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(macLabel)
            Text(status)
                .font(Theme.caption)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
            if !devices.isEmpty {
                HStack(spacing: 8) {
                    ForEach(devices.prefix(2)) { device in
                        deviceLevel(device, vertical: false)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Pieces

    private func glyph(_ size: CGFloat) -> some View {
        Image(systemName: hasBattery ? symbolName : "powerplug.fill")
            .font(.system(size: size, weight: .regular))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(hasBattery ? tint : accent.accentText)
    }

    private func percent(_ font: Font) -> some View {
        Text("\(level)%")
            .font(font)
            .lineLimit(1)
            .contentTransition(.numericText(value: Double(level)))
    }

    /// A device's glyph and its weakest level; its name in the tooltip.
    private func deviceLevel(_ device: DeviceBattery, vertical: Bool) -> some View {
        let layout = vertical ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 3))
        return layout {
            Image(systemName: device.symbolName)
                .font(.system(size: vertical ? 14 : 11, weight: .medium))
                .foregroundStyle(accent.accentText)
                .frame(height: vertical ? 16 : 12)
            Text(device.levelText ?? "–")
                .font(Theme.mono)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
        }
        .fixedSize()
        .help("\(device.name): \(device.battery.summaryText ?? "unknown")")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(device.name), \(device.battery.summaryText ?? "battery unknown")")
    }

    private var macLabel: String {
        hasBattery ? "Battery \(level) percent\(isPluggedIn ? ", charging" : "")" : "No battery, on power"
    }
}

/// A capsule filled to the level.
private struct LevelBar: View {
    let level: Int
    let tint: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.hairline)
                Capsule()
                    .fill(tint)
                    .frame(width: max(geo.size.height, geo.size.width * CGFloat(level) / 100))
            }
        }
        .accessibilityHidden(true)
    }
}

private extension View {
    func batteryCard(accent: Accent, compact: Bool) -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, Theme.cardPadding)
            .padding(.vertical, compact ? Theme.cardPaddingCompact : Theme.cardPadding)
            .card(accent: accent)
    }
}
