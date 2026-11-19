import AppKit
import SwiftUI
import Testing
@testable import Mochi

/// The closed notch stays small: wings as wide as what they hold, a little
/// tighter than they were, and never so tight that their content is cut.
@MainActor
@Suite("Closed notch size")
struct ClosedNotchSizeTests {
    let scratch = ScratchDefaults()

    /// A model on a drawn 16 pt notch (Macs without one) or beside a 32 pt
    /// camera housing.
    private func model(hardwareNotch: Bool) -> NotchViewModel {
        let model = NotchViewModel(defaults: scratch.defaults, pasteboard: makePrivatePasteboard(), calendarAccess: .denied)
        model.notchSize = hardwareNotch ? CGSize(width: 185, height: 32) : CGSize(width: 150, height: 16)
        model.hasHardwareNotch = hardwareNotch
        model.nowPlaying.backend = .universal
        return model
    }

    @Test func playingOnADrawnNotchIsAboutTwoHundredPointsWide() {
        defer { scratch.tearDown() }
        let m = model(hardwareNotch: false)
        m.nowPlaying.apply(remoteUpdate(title: "Chalo Na", playing: true))
        #expect(m.activity == .media)
        #expect((196...204).contains(m.collapsedSize.width), "playing notch is \(m.collapsedSize.width) pt wide")
        // The song-start banner keeps that size.
        m.pulse(.trackChange("next"), seconds: 1000)
        #expect(m.showsTrackBanner)
        #expect(m.collapsedSize.width == m.wingWidth(for: .media) * 2 + m.notchSize.width + 2 * m.wingEdgeInset)
        #expect((196...204).contains(m.collapsedSize.width))
    }

    @Test func besideACameraHousingTheNotchKeepsItsWidthAndTrimsTheWings() {
        defer { scratch.tearDown() }
        let m = model(hardwareNotch: true)
        m.nowPlaying.apply(remoteUpdate(title: "Chalo Na", playing: true))
        let wing = m.wingWidth(for: .media)
        #expect(m.collapsedSize.width == m.notchSize.width + 2 * wing + 2 * m.wingEdgeInset)
        // The 20 pt artwork keeps room around it, less than before (42).
        #expect(wing >= NotchLayout.wingArtworkSide(notchHeight: 32) + 2 * 6)
        #expect(wing < 42)
    }

    @Test(arguments: [false, true])
    func theArtworkKeepsClearOfTheIslandsCorners(hardwareNotch: Bool) {
        defer { scratch.tearDown() }
        let m = model(hardwareNotch: hardwareNotch)
        let slot = m.wingArtworkFrame(for: .media)
        // Its side margin is at least its margin above and below.
        #expect(slot.minX - m.wingEdgeInset >= slot.minY)
        #expect(slot.maxY <= m.notchSize.height - 2)
    }

    /// Every peek's content measured at its widest (longest names, times
    /// and levels) fits its wing, beside the inset a wide wing keeps.
    @Test(arguments: [false, true])
    func everyWingHoldsItsContent(hardwareNotch: Bool) throws {
        defer { scratch.tearDown() }
        let m = model(hardwareNotch: hardwareNotch)
        let height = m.notchSize.height
        let url = URL(fileURLWithPath: "/tmp/A very long downloaded file name.zip")
        let battery = BluetoothBattery(left: 100, right: 100, case: 100)
        let link = try #require(MeetingLink.find(in: ["https://meet.google.com/abc-defg-hij"]))
        m.nowPlaying.apply(remoteUpdate(title: "Samar Jafri | All Trending Songs | Chalo Na", artist: "Audivo Studio", playing: true))
        _ = m.timers.start(TimerService.maxDuration)
        defer { m.timers.cancelAll() }
        let activities: [NotchViewModel.Activity] = [
            .media, .timer, .recording, .trackChange("x"), .charging(100), .lowBattery(100), .timerDone,
            .mochi(mood: .happy, text: "Fully charged"), .mochi(mood: .sleepy, text: "Good morning"),
            .volume(level: 1, muted: false), .brightness(level: 1), .keyboardBacklight(level: 1),
            .device(name: "AirPods Pro of Somebody Long", symbol: "airpodspro", connected: true),
            .device(name: "AirPods Pro", symbol: "airpodspro", connected: true, battery: battery),
            .device(name: "AirPods Pro", symbol: "airpodspro", connected: false),
            .download(url), .screenshot(URL(fileURLWithPath: "/tmp/Screen Recording.mov")),
            .screenshot(URL(fileURLWithPath: "/tmp/Screenshot.png")),
            .transcript(app: "Zoom", bundleID: nil, text: "the LinkedIn post and the launch plan for next week"),
            .meeting(title: "Quarterly planning with the whole team", minutes: 10, link: link, id: "e"),
        ]
        for activity in activities {
            // The song-start banner on a drawn notch has its own test.
            if case .trackChange = activity, !hardwareNotch { continue }
            let wing = m.wingWidth(for: activity)
            let room = wing - (m.hasWideWings(activity) ? NotchLayout.wideWingInset : 0)
            let view = CollapsedView(model: m, activity: activity)
            for (side, content) in [("leading", AnyView(view.leading)), ("trailing", AnyView(view.trailing))] {
                let size = NSHostingView(rootView: content.environment(\.wingHeight, height)).fittingSize
                #expect(size.width <= room + 0.5, "\(activity.kindID) \(side) needs \(size.width) pt in a \(wing) pt wing at \(height) pt")
            }
        }
        // The longest times the wings show.
        let longestTimer = NSHostingView(rootView: Text("1:39:00").font(Theme.wing)).fittingSize.width
        #expect(longestTimer + NotchLayout.wideWingInset <= m.wingWidth(for: .timer))
        let longestRecording = NSHostingView(rootView: Text(RecordingTime.format(36_000)).font(Theme.wing)).fittingSize.width
        #expect(longestRecording + NotchLayout.wideWingInset <= m.wingWidth(for: .recording))
    }
}
