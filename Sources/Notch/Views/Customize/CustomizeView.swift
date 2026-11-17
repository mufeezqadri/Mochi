import SwiftUI

/// The Customize Notch window: the widget gallery and page list on the left,
/// the live preview and the inspector on the right.
struct CustomizeView: View {
    @Bindable var model: CustomizeModel
    let notch: NotchViewModel

    var body: some View {
        let accent = notch.accent
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    WidgetGalleryView(model: model, accent: accent)
                    PageListView(model: model, accent: accent)
                }
                .padding(16)
            }
            .frame(width: 196)
            .background(Theme.raised)

            Rectangle().fill(Theme.hairline).frame(width: 1)

            VStack(alignment: .leading, spacing: 12) {
                PagePreviewView(model: model, notch: notch)
                WidgetInspectorView(model: model, accent: accent)
                // Below the inspector, so a reason appearing never moves the
                // size control or Add App… out from under the pointer.
                messageCaption
                Spacer(minLength: 0)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(width: 860, height: 520)
        .background(Theme.base)
        .foregroundStyle(Theme.text)
        .environment(\.colorScheme, .dark)
        .animation(Theme.Motion.gentle, value: model.message)
        .animation(Theme.Motion.gentle, value: model.note)
    }

    @ViewBuilder private var messageCaption: some View {
        if let message = model.message {
            Label(message, systemImage: "exclamationmark.circle.fill")
                .font(Theme.caption)
                .foregroundStyle(Theme.warning)
                .transition(.opacity)
                .accessibilityAddTraits(.updatesFrequently)
        }
    }
}
