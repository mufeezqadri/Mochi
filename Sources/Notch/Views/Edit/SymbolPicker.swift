import SwiftUI

/// A small grid of page symbols, shown in a popover from the page list.
struct SymbolPicker: View {
    static let choices: [String] = [
        "sparkles", "square.grid.2x2.fill", "briefcase.fill", "house.fill",
        "star.fill", "heart.fill", "bolt.fill", "book.fill",
        "gamecontroller.fill", "music.note", "paintbrush.fill", "leaf.fill",
    ]

    let selected: String
    let accent: Accent
    let choose: (String) -> Void

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(32), spacing: 6), count: 4), spacing: 6) {
            ForEach(Self.choices, id: \.self) { symbol in
                let on = symbol == selected
                Button { choose(symbol) } label: {
                    Image(systemName: symbol)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(on ? accent.accentText : Theme.textSecondary)
                        .frame(width: 32, height: 28)
                }
                .buttonStyle(SurfaceButtonStyle(accent: on ? accent : nil, radius: Theme.chipRadius, padding: .init()))
                .help(symbol)
                .accessibilityLabel(symbol)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(10)
        .background(Theme.base)
        .environment(\.colorScheme, .dark)
    }
}
