import SwiftUI

struct BatteryWidget: View {
    let battery: BatteryService
    let accent: Accent

    var body: some View {
        if battery.hasBattery {
            BatteryFace(
                level: battery.level,
                symbolName: battery.symbolName,
                tint: battery.isPluggedIn ? Theme.charging : (battery.isLow ? Theme.low : accent.accentText),
                isPluggedIn: battery.isPluggedIn,
                accent: accent
            )
        } else {
            Text("No battery")
                .font(Theme.caption)
                .foregroundStyle(Theme.textTertiary)
                .batteryCard(accent: accent)
        }
    }
}

/// The battery card for one reading: the glyph beside the level, so it fits
/// a 60 pt row. Pure, so it can be measured without a real battery.
struct BatteryFace: View {
    let level: Int
    let symbolName: String
    let tint: Color
    var isPluggedIn = false
    let accent: Accent

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbolName)
                .font(.system(size: 22, weight: .regular))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(tint)
            Text("\(level)%")
                .font(Theme.time(18))
                .lineLimit(1)
                .contentTransition(.numericText(value: Double(level)))
        }
        .animation(Theme.Motion.drift, value: tint)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Battery \(level) percent\(isPluggedIn ? ", charging" : "")")
        .batteryCard(accent: accent)
    }
}

private extension View {
    func batteryCard(accent: Accent) -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(Theme.cardPadding)
            .card(accent: accent)
    }
}
