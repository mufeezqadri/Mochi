import AppKit
import SwiftUI
import Testing
@testable import Mochi

/// Long names glide but always rest at their start, so the beginning is read.
@Suite struct MarqueeOffsetTests {
    @Test func restsAtTheStartOfEveryPass() {
        let w: CGFloat = 200, gap: CGFloat = 24, speed = 30.0
        #expect(MarqueeText.offset(elapsed: 0, textWidth: w, gap: gap, speed: speed) == 0)
        #expect(MarqueeText.offset(elapsed: MarqueeText.hold - 0.01, textWidth: w, gap: gap, speed: speed) == 0)
        #expect(MarqueeText.offset(elapsed: MarqueeText.hold + 1, textWidth: w, gap: gap, speed: speed) > 29)
        // One pass = hold + (text + gap) / speed; then it rests at 0 again.
        let pass = MarqueeText.hold + Double(w + gap) / speed
        #expect(MarqueeText.offset(elapsed: pass + 0.5, textWidth: w, gap: gap, speed: speed) == 0)
        #expect(MarqueeText.offset(elapsed: 5, textWidth: 0, gap: 0, speed: speed) == 0)
    }
}

/// The closed notch names the playing song when the setting allows.
@MainActor
@Suite struct SongNameInNotchTests {
    private func model(_ scratch: ScratchDefaults) -> NotchViewModel {
        let m = NotchViewModel(defaults: scratch.defaults, pasteboard: makePrivatePasteboard(), calendarAccess: .denied)
        m.notchSize = CGSize(width: 185, height: 32)
        return m
    }

    @Test func wideWingsWithASongAndTheSettingOn() {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let m = model(scratch)
        #expect(!m.showsSongName)                                   // small by default
        m.nowPlaying.backend = .universal
        m.nowPlaying.apply(remoteUpdate(title: "Chalo", playing: true))
        #expect(m.wingWidth(for: .media) == m.wingWidth)          // playing, still small
        m.showsSongName = true
        m.nowPlaying.apply(remoteUpdate(title: "Other", playing: true))
        m.nowPlaying.backend = .universal
        m.nowPlaying.apply(remoteUpdate(title: "Samar Jafri | All Trending Songs | Chalo Na", playing: true))
        #expect(m.wingWidth(for: .media) == NotchViewModel.songWingWidth)
        m.showsSongName = false
        #expect(m.wingWidth(for: .media) == m.wingWidth)
    }

    @Test func settingPersists() {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        model(scratch).showsSongName = true
        #expect(model(scratch).showsSongName == true)
    }

    @Test func songNameIsDrawnInTheClosedNotch() throws {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let m = model(scratch)
        m.showsSongName = true
        m.nowPlaying.backend = .universal
        m.nowPlaying.apply(remoteUpdate(title: "Chalo", playing: true))
        let lit = { () throws -> Int in
            let size = m.collapsedSize
            let r = ImageRenderer(content: NotchView(model: m).frame(width: size.width, height: size.height))
            r.scale = 2
            let bmp = NSBitmapImageRep(cgImage: try #require(r.cgImage))
            var n = 0
            // The right wing only (the artwork lives on the left).
            for x in stride(from: bmp.pixelsWide / 2 + 200, to: bmp.pixelsWide, by: 2) {
                for y in stride(from: 0, to: bmp.pixelsHigh, by: 2) {
                    if let c = bmp.colorAt(x: x, y: y), c.alphaComponent > 0.5, c.brightnessComponent > 0.6 { n += 1 }
                }
            }
            return n
        }
        let withName = try lit()
        m.showsSongName = false
        let without = try lit()
        #expect(withName > without + 15)
    }
}

/// When a song starts, its whole name shows across the notch, then fades.
@MainActor
@Suite struct SongStartBannerTests {
    private func model(_ scratch: ScratchDefaults, island: Bool, title: String, artist: String = "Audivo Studio") -> NotchViewModel {
        let m = NotchViewModel(defaults: scratch.defaults, pasteboard: makePrivatePasteboard(), calendarAccess: .denied)
        m.notchSize = island ? CGSize(width: 150, height: 16) : CGSize(width: 185, height: 32)
        m.hasHardwareNotch = !island
        m.nowPlaying.backend = .universal
        m.nowPlaying.apply(remoteUpdate(title: title, artist: artist, playing: true))
        return m
    }

    @Test func theNotchKeepsItsPlayingSize() {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        for title in ["Chalo Na", String(repeating: "Samar Jafri | All Trending Songs | ", count: 4)] {
            let m = model(scratch, island: true, title: title)
            #expect(m.wingWidth(for: .trackChange("x")) == m.wingWidth(for: .media))
            #expect(m.trackBannerText.hasPrefix(title))
        }
    }

    @Test func theNameReplacesTheArtworkWhileItShows() {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let m = model(scratch, island: true, title: "Chalo Na")
        #expect(!m.showsTrackBanner)
        m.pulse(.trackChange("id"))
        #expect(m.showsTrackBanner)
        #expect(m.trackBannerText == "Chalo Na · Audivo Studio")
    }

    @Test func besideAHardwareNotchTheNameStaysInTheRightWing() {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let m = model(scratch, island: false, title: "Chalo", artist: "")
        m.pulse(.trackChange("id"))
        #expect(!m.showsTrackBanner)
        #expect(m.wingWidth(for: .trackChange("x")) == NotchViewModel.textWingWidth)
    }

    @Test func holdsLongEnoughToRead() {
        #expect(NotchViewModel.Activity.trackChange("x").duration == 3.5)
    }

    @Test func bannerDrawsTheNameAcrossTheIslandMiddle() throws {
        let scratch = ScratchDefaults(); defer { scratch.tearDown() }
        let m = model(scratch, island: true, title: "Chalo Na")
        m.pulse(.trackChange("id"))
        let size = m.collapsedSize
        let r = ImageRenderer(content: NotchView(model: m).frame(width: size.width, height: size.height))
        r.scale = 2
        let bmp = NSBitmapImageRep(cgImage: try #require(r.cgImage))
        // Lit text in the middle third (where a hardware notch would be).
        var lit = 0
        for x in stride(from: bmp.pixelsWide / 3, to: 2 * bmp.pixelsWide / 3, by: 2) {
            for y in stride(from: 0, to: bmp.pixelsHigh, by: 2) {
                if let c = bmp.colorAt(x: x, y: y), c.alphaComponent > 0.5, c.brightnessComponent > 0.6 { lit += 1 }
            }
        }
        #expect(lit > 20)
    }
}
