import SwiftUI

struct HomeView: View {
    let model: NotchViewModel

    var body: some View {
        HStack(spacing: Theme.spacing) {
            NowPlayingWidget(nowPlaying: model.nowPlaying, accent: model.accent)
                .frame(maxWidth: .infinity)
                .flowIn(index: 1)
            GlanceWidget(calendar: model.calendar, accent: model.accent)
                .frame(width: 208)
                .flowIn(index: 2)
        }
    }
}
