import SwiftUI

struct BatteryWidget: View {
    let battery: BatteryService
    let accent: Accent

    var body: some View {
        Group {
            if battery.hasBattery {
                let tint: Color = battery.isPluggedIn ? Theme.charging : (battery.isLow ? Theme.low : accent.accentText)
                VStack(spacing: 6) {
                    Image(systemName: battery.symbolName)
                        .font(.system(size: 26, weight: .regular))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(tint)
                    Text("\(battery.level)%")
                        .font(Theme.time(18))
                        .contentTransition(.numericText(value: Double(battery.level)))
                }
                .animation(Theme.Motion.drift, value: tint)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Battery \(battery.level) percent\(battery.isPluggedIn ? ", charging" : "")")
            } else {
                Text("No battery")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.textTertiary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(Theme.cardPadding)
        .card(accent: accent)
    }
}
