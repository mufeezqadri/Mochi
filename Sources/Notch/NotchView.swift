import SwiftUI

struct NotchView: View {
    let model: NotchViewModel

    var body: some View {
        let size = model.currentSize

        ZStack(alignment: .top) {
            NotchShape(topRadius: model.topRadius, bottomRadius: model.bottomRadius)
                .fill(.black)

            if model.isExpanded {
                ExpandedContent(notchHeight: model.notchSize.height)
                    .padding(.horizontal, model.topRadius)
                    .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .top)))
            }
        }
        .frame(width: size.width, height: size.height)
        .shadow(color: .black.opacity(model.isExpanded ? 0.45 : 0), radius: 14, y: 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

private struct ExpandedContent: View {
    let notchHeight: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Nothing can be drawn under the physical notch.
            Color.clear.frame(height: notchHeight)

            HStack(alignment: .center) {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.date, format: .dateTime.hour().minute())
                            .font(.system(size: 36, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                        Text(context.date, format: .dateTime.weekday(.wide).month(.wide).day())
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
                Spacer()
                Image(systemName: "sparkles")
                    .font(.system(size: 22))
                    .foregroundStyle(.white.opacity(0.6))
            }
            .frame(maxHeight: .infinity)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 24)
        .padding(.bottom, 14)
    }
}
