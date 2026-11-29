import Testing
@testable import Mochi

/// The Glance-inspired Features are on by default but can be turned off:
/// nothing edits Claude Code settings until the user runs the opt-in installer.
@Suite("Optional features")
@MainActor
final class OptionalFeaturesTests {
    let scratch = ScratchDefaults()
    let pasteboard = makePrivatePasteboard()
    let model: NotchViewModel

    init() {
        model = NotchViewModel(defaults: scratch.defaults, pasteboard: pasteboard, calendarAccess: .denied)
    }

    isolated deinit {
        model.timers.cancelAll()
        pasteboard.releaseGlobally()
        scratch.tearDown()
    }

    @Test("Both visual features are on by default")
    func defaultsOn() {
        #expect(model.lyricsEnabled)
        #expect(model.characterClonesEnabled)
    }

    @Test("Different albums get different lyric cache entries")
    func lyricsCacheIncludesTheAlbum() {
        #expect(LyricsService.cacheKey(artist: "Band", title: "Song", album: "One")
                != LyricsService.cacheKey(artist: "Band", title: "Song", album: "Two"))
    }

    @Test("Synced Lyrics setting persists and can be turned back off")
    func lyricsSettingPersists() {
        model.lyricsEnabled = true
        let reloaded = NotchViewModel(defaults: scratch.defaults, pasteboard: pasteboard, calendarAccess: .denied)
        #expect(reloaded.lyricsEnabled)
        model.lyricsEnabled = false
        let afterOff = NotchViewModel(defaults: scratch.defaults, pasteboard: pasteboard, calendarAccess: .denied)
        #expect(!afterOff.lyricsEnabled)
    }
}
