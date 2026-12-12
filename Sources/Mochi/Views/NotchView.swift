import AppKit
import SwiftUI

// MARK: - Layout

/// The open panel's grid, shared by the root (which places the travelling
/// artwork) and the pages (which leave room for it).
enum NotchLayout {
    /// Inset of the pages from the silhouette's inner edge.
    static let pageInset: CGFloat = 14
    /// Gap between the header row and the page.
    static let headerGap: CGFloat = 6
    static let bottomInset: CGFloat = 14
    /// Home card artwork (11 grid units).
    static let artworkSide: CGFloat = 88
    static let wingArtworkSide: CGFloat = 20
    static let wingArtworkRadius: CGFloat = 6

    /// The wing artwork, kept inside the island with 2pt to spare above and
    /// below: 20pt beside a hardware notch, smaller on a short drawn island
    /// (16pt on Macs without a notch), where a 20pt cover would spill out.
    static func wingArtworkSide(notchHeight: CGFloat) -> CGFloat {
        max(8, min(wingArtworkSide, notchHeight - 4))
    }

    /// Corner radius for a wing artwork of `side`, in proportion to 6 at 20.
    static func wingArtworkRadius(side: CGFloat) -> CGFloat {
        wingArtworkRadius * side / wingArtworkSide
    }
    /// In a wing wider than its square slot, content hugs the island's outer
    /// edge, this far in from the corner.
    static let wideWingInset: CGFloat = 6

    /// The playing bars opposite the artwork: no wider than the artwork (the
    /// base wing is sized to it), 16 x 12 beside a camera housing.
    static func wingBarsSize(notchHeight: CGFloat) -> CGSize {
        let side = wingArtworkSide(notchHeight: notchHeight)
        return CGSize(width: min(16, side), height: min(12, side - 2))
    }
    /// How far pages (and the artwork riding with them) drift on a page change.
    static let pageDrift: CGFloat = 28
    /// Extra height of the open panel in edit mode: the tray (gallery or
    /// inspector) below the page, with the gap above it.
    static let trayHeight: CGFloat = 140
    static let trayGap: CGFloat = 10
}

/// Where the one travelling artwork currently rests (its identity under
/// Reduce Motion, where it cross-fades between the two).
private enum ArtworkSlot: String {
    case wing = "wing.artwork"
    case card = "card.artwork"
}

// MARK: - Root

/// Root view: the animated notch silhouette plus whichever content fits its state.
struct NotchView: View {
    let model: NotchViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    /// The page on screen. Trails `model.currentPage` by one runloop turn so
    /// the outgoing page learns which way to leave before it is swapped out.
    @State private var page: Page.ID
    @State private var pageDirection: CGFloat = 1
    /// Sideways offset of the artwork while its page is off screen.
    @State private var artworkDrift: CGFloat = -NotchLayout.pageDrift

    init(model: NotchViewModel) {
        self.model = model
        _page = State(initialValue: model.currentPage.id)
    }

    var body: some View {
        let size = model.currentSize
        let island = model.isFloatingIsland
        let open = model.isExpanded
        let shape = NotchShape(
            topRadius: model.topRadius,
            bottomRadius: model.bottomRadius,
            island: island,
            phase: open ? 1 : 0,
            surge: reduceMotion ? 0 : 10
        )
        let accent = model.accent
        let inset = island ? 12 : model.topRadius

        ZStack(alignment: .top) {
            // Pure black so the collapsed state merges with the hardware notch;
            // ink, grain and drifting accent light rise only when open.
            shape.fill(.black)
            ZStack {
                // Warm brown-black rising from the notch's pure black.
                LinearGradient(
                    stops: [
                        .init(color: .black, location: 0),
                        .init(color: .black, location: 0.18),
                        .init(color: accent.panelMid, location: 0.55),
                        .init(color: accent.panelBottom, location: 1),
                    ],
                    startPoint: .top, endPoint: .bottom
                )
                GrainOverlay(opacity: Theme.grain)
                    .mask(LinearGradient(colors: [.clear, .clear, .black], startPoint: .top, endPoint: .bottom))
                UnderwaterGlow(accent: accent, active: open)
                    .mask(LinearGradient(
                        stops: [.init(color: .clear, location: 0.18), .init(color: .black, location: 0.85)],
                        startPoint: .top, endPoint: .bottom
                    ))
                // A faint top-down sheen over the cards' zone, below the notch black.
                // An overlay, so its fixed height never sizes the silhouette (the
                // collapsed island is only ~32pt tall; a taller stack would be
                // centred in it and push the wings' content out of the clip).
                Color.clear.overlay(alignment: .top) {
                    LinearGradient(
                        colors: [Theme.cream.opacity(0.035), .clear],
                        startPoint: .top, endPoint: .bottom
                    )
                    .frame(height: 70)
                    .padding(.top, 34)
                }
                // A meniscus of light along the lower rim, so the panel has an
                // edge on dark wallpapers without a border at the black top.
                shape.stroke(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.55),
                            .init(color: (contrast == .increased ? Theme.hairline : Theme.cream.opacity(0.14)), location: 1),
                        ],
                        startPoint: .top, endPoint: .bottom
                    ),
                    lineWidth: contrast == .increased ? 3 : 1.5
                )
            }
            .opacity(open ? 1 : 0)
            .animation(Theme.Motion.drift, value: accent)
            .allowsHitTesting(false)

            if open {
                ExpandedView(model: model, page: visiblePage, direction: pageDirection)
                    .padding(.horizontal, inset)
                    .transition(.liquidPresence(reduceMotion: reduceMotion))
                    .zIndex(1)
            } else if let activity = model.activity {
                CollapsedView(model: model, activity: activity)
                    .padding(.horizontal, model.wingEdgeInset)
                    .transition(.asymmetric(
                        insertion: reduceMotion ? .opacity : .liquid(blur: 4, scale: 0.96, anchor: .top, offsetY: 0),
                        removal: .liquidExit(reduceMotion: reduceMotion)
                    ))
                    .zIndex(1)
            }
        }
        // Signature move: one artwork, two resting places, the left wing and
        // the Home card. It is laid out in the island's own frame from the
        // same numbers as its resting place, so it rides inside the notch on
        // every frame of a resize and flows between the two on the
        // silhouette's spring. Under Reduce Motion it cross-fades instead.
        .overlay(alignment: .topLeading) {
            let frame = artworkFrame
            ZStack {
                if let slot = artworkSlot {
                    let onArtworkPage = open && page == artworkPage?.id
                    let onHome = !open || onArtworkPage
                    TravellingArtwork(nowPlaying: model.nowPlaying, accent: accent, expanded: open,
                                      wingRadius: NotchLayout.wingArtworkRadius(side: NotchLayout.wingArtworkSide(notchHeight: model.notchSize.height)),
                                      cardSide: frame.width)
                        .modifier(LiquidEffect(
                            progress: onHome ? 1 : 0, blur: 6, scale: 0.985, anchor: .center,
                            offsetX: reduceMotion ? 0 : artworkDrift
                        ))
                        .id(reduceMotion ? slot.rawValue : "artwork")
                        .transition(reduceMotion ? .opacity : .liquid(blur: 6, scale: 0.7, anchor: .center, offsetY: 0))
                        .allowsHitTesting(onArtworkPage)
                        .accessibilityHidden(!onArtworkPage)
                }
            }
            .frame(width: frame.width, height: frame.height)
            // The resting place is always laid out, and its frame animates
            // as one piece with the silhouette; an artwork arriving mid-resize
            // (music starting) lands in it, not at the end state's spot
            // (which the growing island's ear would sweep across).
            .geometryGroup()
            .padding(.leading, frame.minX)
            .padding(.top, frame.minY)
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .clipShape(shape)
        // Over hardware the collapsed island must vanish into the notch; a
        // floating island is its own droplet and always casts a soft shadow.
        .shadow(
            color: Theme.shadowInk.opacity(Theme.PanelShadow.style(open: open, island: island).opacity),
            radius: Theme.PanelShadow.style(open: open, island: island).radius,
            y: Theme.PanelShadow.style(open: open, island: island).y
        )
        .shadow(
            color: .black.opacity(open ? Theme.PanelShadow.contact.opacity : 0),
            radius: Theme.PanelShadow.contact.radius,
            y: Theme.PanelShadow.contact.y
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
        // Reduce Motion: whatever spring asked for this change, answer with a
        // short fade instead.
        .transaction { transaction in
            if reduceMotion, transaction.animation != nil {
                transaction.animation = Theme.Motion.reduced
            }
        }
        .onChange(of: model.currentPage.id) { old, new in turnPage(from: old, to: new) }
    }

    /// The page being drawn: the trailing `page`, or the model's current page
    /// if that one has just been removed.
    private var visiblePage: Page {
        model.visiblePages.first { $0.id == page } ?? model.currentPage
    }

    /// The artwork rests on the first page's Now Playing widget, if it has one.
    private var artworkPage: (id: Page.ID, widget: WidgetItem)? {
        model.artworkWidget.map { ($0.page, $0.widget) }
    }

    private var artworkSlot: ArtworkSlot? {
        // In edit mode widgets move under the pointer, so the Now Playing
        // widget draws a still copy of the artwork itself.
        if model.isEditing { return nil }
        if model.isExpanded {
            return model.nowPlaying.track != nil ? .card : nil
        }
        switch model.activity {
        case .media: return .wing
        // The song-start name fills the whole notch; the artwork steps aside.
        case .trackChange: return model.showsTrackBanner ? nil : .wing
        default: return nil
        }
    }

    /// Where the artwork is laid out (island coordinates): on the Home card
    /// while open, else in the left wing. While a peek has the wings, it
    /// stays (fading) where the music's wing keeps it.
    private var artworkFrame: CGRect {
        if model.isExpanded { return model.cardArtworkFrame }
        if let activity = model.activity, case .trackChange = activity, !model.showsTrackBanner {
            return model.wingArtworkFrame(for: activity)
        }
        return model.wingArtworkFrame(for: .media)
    }

    /// Swaps the visible page with a sense of direction.
    private func turnPage(from old: Page.ID, to new: Page.ID) {
        var still = Transaction()
        still.disablesAnimations = true
        let artworkID = artworkPage?.id

        // Closed (the controller resets to the first page after closing): just follow.
        guard model.isExpanded else {
            withTransaction(still) {
                page = new
                artworkDrift = -NotchLayout.pageDrift
            }
            return
        }

        let pages = model.visiblePages
        let count = pages.count
        var direction: CGFloat = 1
        if let from = pages.firstIndex(where: { $0.id == old }),
           let to = pages.firstIndex(where: { $0.id == new }) {
            var step = to - from
            if count > 2, abs(step) == count - 1 { step = -step }   // a swipe that wrapped around
            direction = step >= 0 ? 1 : -1
        }

        // First pass: tell the outgoing page which way to go, and park the
        // (invisible) artwork on the side its page will arrive from.
        withTransaction(still) {
            pageDirection = direction
            if new == artworkID { artworkDrift = direction * NotchLayout.pageDrift }
        }
        // Next turn: swap, now that the direction has landed.
        Task { @MainActor in
            Theme.Motion.animate(Theme.Motion.gentle) {
                let current = model.currentPage.id
                if page == artworkID, current != artworkID {
                    artworkDrift = -direction * NotchLayout.pageDrift
                }
                page = current
            }
        }
    }
}

// MARK: - Travelling artwork

/// The now-playing artwork. One instance lives at the root and is sized by
/// the resting place the root lays it out in (12–20pt in the wing, 36–98pt
/// on the Now Playing card, by its size).
private struct TravellingArtwork: View {
    let nowPlaying: NowPlayingService
    let accent: Accent
    let expanded: Bool
    /// Corner radius while resting in the wing (scaled to the island).
    var wingRadius: CGFloat = NotchLayout.wingArtworkRadius
    /// The side of its resting place on the card, which sets the corner
    /// radius and the player badge there.
    var cardSide: CGFloat = NotchLayout.artworkSide

    @State private var hovering = false

    var body: some View {
        let radius = expanded ? NowPlayingLayout.artworkRadius(side: cardSide) : wingRadius
        let badge = NowPlayingLayout.badgeSide(artwork: cardSide)
        let image = nowPlaying.artwork
        let key = (nowPlaying.track?.id ?? "none") + (image == nil ? ".placeholder" : "")

        ArtworkFace(image: image, accent: accent, radius: radius, expanded: expanded, contentID: key)
            .overlay(alignment: .bottomTrailing) {
                if expanded, badge > 0, let icon = nowPlaying.source?.icon {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: badge, height: badge)
                        .shadow(color: .black.opacity(0.45), radius: 3, y: 1)
                        .offset(x: badge * 0.3, y: badge * 0.3)
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                }
            }
            .scaleEffect(hovering && expanded ? 1.025 : 1)
            .accentGlow(accent, intensity: expanded ? 1 : 0, spread: 24, offsetY: 8)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .onTapGesture { nowPlaying.openSource() }
            .liquidAnimation(Theme.Motion.gentle, value: key)
            .liquidAnimation(Theme.Motion.hover, value: hovering)
            .help("Open \(nowPlaying.source?.name ?? "player")")
            .accessibilityElement()
            .accessibilityLabel("Open \(nowPlaying.source?.name ?? "player")")
            .accessibilityAddTraits(.isButton)
    }
}

/// The artwork itself: the image (or an accent placeholder) clipped to its
/// sleeve, with light catching the top edge. Shared by the travelling artwork
/// and the Customize preview's still copy so the two can't drift apart.
struct ArtworkFace: View {
    let image: NSImage?
    let accent: Accent
    var radius: CGFloat = Theme.artworkRadius
    var expanded = true
    /// Changes cross-fade the face (a new track or artwork arriving).
    var contentID = ""

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            Group {
                if let image {
                    Color.clear.overlay {
                        Image(nsImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    }
                } else {
                    GeometryReader { geo in
                        ZStack {
                            accent.card
                            accent.diagonalGradient.opacity(0.22)
                            Image(systemName: "music.note")
                                .font(.system(size: geo.size.width * 0.34, weight: .semibold))
                                .foregroundStyle(accent.accentText)
                        }
                    }
                }
            }
            .id(contentID)
            .transition(.opacity)
        }
        .clipShape(shape)
        // Light catching the top edge of the sleeve.
        .overlay {
            shape.strokeBorder(
                LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom),
                lineWidth: 1
            )
            .opacity(expanded ? 1 : 0.6)
        }
    }
}

// MARK: - Collapsed wings

/// Live-activity wings beside the hardware notch. Each side breathes to the
/// width its activity needs; content of a new kind flows in, payload changes
/// (volume level, battery percent) ripple in place.
struct CollapsedView: View {
    let model: NotchViewModel
    let activity: NotchViewModel.Activity
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let width = model.wingWidth(for: activity)
        let wide = model.hasWideWings(activity)
        let inset = wide ? NotchLayout.wideWingInset : 0
        Group {
            if case .trackChange = activity, !model.hasHardwareNotch {
                trackBanner
            } else {
                HStack(spacing: 0) {
                    leading
                        .padding(.leading, inset)
                        .frame(width: width, height: model.notchSize.height, alignment: wide ? .leading : .center)
                    Spacer(minLength: 0)
                    trailing
                        .padding(.trailing, inset)
                        .frame(width: width, height: model.notchSize.height, alignment: wide ? .trailing : .center)
                }
            }
        }
        .id(activity.kindID)
        .environment(\.wingHeight, model.notchSize.height)
        .transition(.asymmetric(
            insertion: reduceMotion ? .opacity : .liquid(blur: 6, scale: 0.9, anchor: .center, offsetY: 0),
            removal: .liquidExit(reduceMotion: reduceMotion)
        ))
    }

    /// A new song on a drawn notch: its name fills the notch at its usual
    /// size, gliding through when it's longer than the notch, then the peek
    /// fades back to the artwork and bars.
    private var trackBanner: some View {
        MarqueeText(text: model.trackBannerText,
                    font: .system(size: NotchViewModel.trackBannerFontSize, weight: .semibold, design: .rounded),
                    color: Theme.text, speed: 30, gap: 32, isActive: true)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 4)
            .frame(height: model.notchSize.height)
            .accessibilityLabel("Now playing: \(model.trackBannerText)")
    }

    // MARK: Leading

    /// The leading wing's content (internal so tests can measure it).
    @ViewBuilder var leading: some View {
        if let face = model.peekFace(for: activity) {
            // Mochi's own peeks, and the ones its face takes over with
            // reactions on (a finished timer, low battery, a call in a minute).
            MochiPeekFace(mood: face, accent: model.accent)
        } else {
            glyph
        }
    }

    @ViewBuilder private var glyph: some View {
        switch activity {
        case .media, .trackChange:
            // Room for the artwork, which the root lays out at the same
            // place (`NotchViewModel.wingArtworkFrame(for:)`).
            let side = NotchLayout.wingArtworkSide(notchHeight: model.notchSize.height)
            Color.clear.frame(width: side, height: side)
        case .timer:
            TimelineView(.periodic(from: .now, by: 1)) { context in
                LiquidRing(
                    progress: model.timers.progress(at: context.date),
                    accent: model.accent,
                    lineWidth: 2.2,
                    animatesWave: false
                )
            }
            .frame(width: 15, height: 15)
        case .recording:
            if model.recorder.phase == .finishing {
                ProgressView().controlSize(.mini)
            } else {
                RecordingDot(paused: model.recorder.phase.isPaused, size: 8)
            }
        case .dictation:
            if model.freeFlow.phase == .listening {
                DictationBars(level: model.freeFlow.level)
            } else {
                ProgressView().controlSize(.mini)
            }
        case .dictationFailed:
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.low)
        case .timerDone:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(model.accent.accent)
                .symbolEffect(.bounce, options: .nonRepeating, value: activity)
        case .mochi(let mood, _):
            MochiPeekFace(mood: mood, accent: model.accent)
        case .charging:
            Image(systemName: "bolt.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Theme.charging)
                .symbolEffect(.pulse, options: .repeating)
        case .lowBattery:
            Image(systemName: "battery.25percent")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.low)
        case .volume(let level, let muted):
            VolumePeekGlyph(symbolName: Self.volumeSymbol(level: level, muted: muted), accent: model.accent)
        case .brightness(let level):
            VolumePeekGlyph(symbolName: BrightnessService.displaySymbol(level: level), accent: model.accent)
        case .keyboardBacklight(let level):
            VolumePeekGlyph(symbolName: BrightnessService.keyboardSymbol(level: level), accent: model.accent)
        case .device(_, let symbol, let connected, _):
            DevicePeekGlyph(symbolName: symbol, connected: connected, accent: model.accent)
        case .download:
            DownloadPeekGlyph(accent: model.accent)
        case .screenshot(let url):
            ScreenshotPeekGlyph(url: url, accent: model.accent)
        case .transcript(let app, let bundleID, _):
            TranscriptPeekGlyph(source: SourceApp(bundleID: bundleID, name: app), accent: model.accent)
        case .meeting:
            MeetingPeekGlyph(accent: model.accent)
        }
    }

    // MARK: Trailing

    /// The trailing wing's content (internal so tests can measure it).
    @ViewBuilder var trailing: some View {
        switch activity {
        case .media:
            if model.showsSongName, let title = model.nowPlaying.track?.title, !title.isEmpty {
                HStack(spacing: 6) {
                    MarqueeText(text: title, font: .system(size: 10.5, weight: .semibold, design: .rounded),
                                color: Theme.text, speed: 24, gap: 24, isActive: true)
                    SpectrumView(isPlaying: model.nowPlaying.isPlaying, accent: model.accent)
                        .frame(width: 14, height: 10)
                }
            } else {
                let bars = NotchLayout.wingBarsSize(notchHeight: model.notchSize.height)
                SpectrumView(isPlaying: model.nowPlaying.isPlaying, accent: model.accent)
                    .frame(width: bars.width, height: bars.height)
            }
        case .trackChange:
            TrackPeekTitle(track: model.nowPlaying.track, accent: model.accent)
        case .timer:
            TimerWingDigits(service: model.timers, accent: model.accent)
        case .recording:
            if model.recorder.phase == .finishing {
                Text("Saving")
                    .font(Theme.wingCaption)
                    .foregroundStyle(Theme.textSecondary)
            } else {
                RecordingTimeText(recorder: model.recorder, font: Theme.wing)
            }
        case .timerDone:
            Text("Done")
                .font(Theme.wing)
                .foregroundStyle(model.accent.accentText)
        case .mochi(_, let text):
            MochiPeekText(text: text, accent: model.accent)
        case .charging(let level):
            percent(level, tint: Theme.charging)
        case .lowBattery(let level):
            Text(model.lowBatteryText(level))
                .font(Theme.wing)
                .foregroundStyle(Theme.low)
                .lineLimit(1)
                .contentTransition(.numericText(value: Double(level)))
        case .volume(let level, let muted):
            VolumePeekBar(level: level, muted: muted, accent: model.accent)
        case .brightness(let level), .keyboardBacklight(let level):
            LevelPeekBar(level: level, accent: model.accent, label: "Brightness")
        case .device(let name, _, let connected, let battery):
            DevicePeekName(name: name, connected: connected, battery: battery, accent: model.accent)
        case .download(let url):
            DownloadPeekName(url: url)
        case .screenshot(let url):
            ScreenshotPeekName(url: url, accent: model.accent)
        case .transcript(let app, _, let text):
            TranscriptPeekText(app: app, text: text, accent: model.accent)
        case .meeting(let title, let minutes, _, _):
            MeetingPeekText(title: title, minutes: minutes, accent: model.accent)
        case .dictation:
            if model.freeFlow.isCommandMode {
                Text(model.freeFlow.phase == .transcribing ? "Editing" : "Edit")
                    .font(Theme.wingCaption)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .accessibilityLabel("Editing the selected text")
            } else {
                switch model.freeFlow.phase {
                case .transcribing:
                    Text("Working")
                        .font(Theme.wingCaption)
                        .foregroundStyle(Theme.textSecondary)
                case .initializing:
                    Text("Start")
                        .font(Theme.wingCaption)
                        .foregroundStyle(Theme.textSecondary)
                default:
                    DictationTimeText(freeFlow: model.freeFlow)
                }
            }
        case .dictationFailed(let text):
            MarqueeText(text: text, font: Theme.label, color: Theme.text, speed: 30, gap: 24, isActive: true)
                .frame(maxWidth: 80, alignment: .trailing)
        }
    }

    private func percent(_ level: Int, tint: Color) -> some View {
        Text("\(level)%")
            .font(Theme.wing)
            .foregroundStyle(tint)
            .contentTransition(.numericText(value: Double(level)))
    }

    static func volumeSymbol(level: Double, muted: Bool) -> String {
        if muted || level <= 0.001 { return "speaker.slash.fill" }
        if level < 0.34 { return "speaker.wave.1.fill" }
        if level < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }
}

/// New track: title glides past, artist beneath, right-aligned toward the notch's edge.
private struct TrackPeekTitle: View {
    let track: TrackInfo?
    let accent: Accent
    @Environment(\.wingHeight) private var wingHeight

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            MarqueeText(
                text: track?.title ?? "",
                font: .system(size: 10.5, weight: .semibold, design: .rounded),
                color: Theme.text,
                speed: 26,
                gap: 24,
                isActive: true
            )
            if !PeekViews.isCompact(notchHeight: wingHeight), let artist = track?.artist, !artist.isEmpty {
                Text(artist)
                    .font(Theme.wingCaption)
                    .foregroundStyle(accent.accentText)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: 78, alignment: .trailing)
        .accessibilityElement(children: .combine)
    }
}

/// mm:ss of the primary timer, ticking once a second.
private struct TimerWingDigits: View {
    let service: TimerService
    let accent: Accent

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = service.remaining(at: context.date)
            Text(Self.format(remaining))
                .font(Theme.wing)
                .foregroundStyle(service.primary?.isPaused == true ? Theme.textTertiary : accent.accentText)
                .contentTransition(.numericText(countsDown: true))
                .liquidAnimation(Theme.Motion.ripple, value: Int(remaining.rounded(.up)))
        }
    }

    static func format(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds.rounded(.up)))
        return s >= 3600
            ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
            : String(format: "%d:%02d", s / 60, s % 60)
    }
}

// MARK: - Expanded

/// Open panel: a header that flanks the hardware notch, then the active page.
/// Nothing pops in: the header and each page's surfaces flow in one after
/// another (`flowIn`), pages change with the current, and everything leaves
/// quickly so the silhouette can close around it.
struct ExpandedView: View {
    @Bindable var model: NotchViewModel
    /// The page to show (the root trails `model.currentPage` by a beat; see `NotchView`).
    let page: Page
    /// +1 when the new page lies to the right of the old one.
    let direction: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Shared by the edit canvas, the tray and the floating preview.
    @State private var drag = EditDrag()

    var body: some View {
        let editor = model.editor
        VStack(spacing: 0) {
            Group {
                if let editor {
                    EditHeader(model: model, editor: editor)
                        .transition(.liquid(blur: 4, scale: 0.98, anchor: .top, offsetY: 0))
                } else {
                    NotchHeader(model: model)
                        .transition(.liquid(blur: 4, scale: 0.98, anchor: .top, offsetY: 0))
                }
            }
            .frame(height: model.headerHeight)
            .flowIn(index: 0)
            .padding(.bottom, NotchLayout.headerGap)

            // Only the visible page is mounted, so widgets on other pages
            // never tick.
            ZStack {
                if let editor {
                    EditCanvas(model: model, editor: editor, page: page, drag: drag)
                        .id(page.id)
                        .transition(.liquidPage(direction: direction, distance: NotchLayout.pageDrift, reduceMotion: reduceMotion))
                } else {
                    PageContentView(model: model, page: page)
                        .id(page.id)
                        .transition(.liquidPage(direction: direction, distance: NotchLayout.pageDrift, reduceMotion: reduceMotion))
                }
            }
            .frame(width: model.pageSize.width, height: model.pageSize.height)

            if let editor {
                EditTray(model: model, editor: editor, drag: drag)
                    .frame(height: NotchLayout.trayHeight - NotchLayout.trayGap)
                    .padding(.top, NotchLayout.trayGap)
                    .transition(.liquid(blur: 6, scale: 0.96, anchor: .top, offsetY: -8))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, NotchLayout.pageInset)
        .padding(.bottom, NotchLayout.bottomInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .coordinateSpace(.named(EditDrag.space))
        // A widget being carried from the gallery floats over everything.
        .overlay(alignment: .topLeading) {
            if editor != nil { GalleryDragPreview(model: model, drag: drag) }
        }
        .foregroundStyle(Theme.text)
        .contextMenu {
            if model.isEditing {
                Button("Done Editing") { model.endEditing() }
            } else {
                Button("Edit Widgets…") { model.beginEditing() }
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard !model.isEditing else { return false }
            model.shelf.add(urls)
            model.selectShelf()
            return !urls.isEmpty
        } isTargeted: { targeted in
            guard !model.isEditing else { return }
            model.isDropTargeted = targeted
            if targeted { model.selectShelf() }
        }
    }
}

/// One page's content: its widgets on the grid.
struct PageContentView: View {
    let model: NotchViewModel
    let page: Page

    var body: some View {
        WidgetPageView(model: model, widgets: page.widgets)
    }
}

// MARK: - Header

/// Pure width math for the header's page tabs, so they never slide under the
/// hardware notch. Mirrors `TabButton`'s layout: an icon, the selected tab's
/// title, horizontal padding (2 pt more on the selected tab), 4 pt gaps.
enum HeaderMetrics {
    static let iconWidth: CGFloat = 14
    static let titleSpacing: CGFloat = 5
    static let tabSpacing: CGFloat = 4
    static let selectedExtraPadding: CGFloat = 2
    /// Today's per-tab padding, used whenever the tabs fit.
    static let defaultPadding: CGFloat = 8
    static let minPadding: CGFloat = 4
    /// A title narrower than this is hidden rather than truncated.
    static let minTitleWidth: CGFloat = 24
    /// Header row's own horizontal padding: what lines the selected tab's
    /// icon up with the cards' content below it.
    static let headerPadding: CGFloat = Theme.cardPadding - defaultPadding - selectedExtraPadding
    /// Kept beside the notch, and between the tabs and battery on the island.
    static let notchGap: CGFloat = 2
    static let islandGap: CGFloat = 24
    /// Room kept on the island for the edit button and the battery badge
    /// ("100%" plus its glyph).
    static let batteryReserve: CGFloat = 110

    struct Fit: Equatable {
        var tabPadding: CGFloat
        /// nil: the title shows in full. 0: it is hidden (the icon stays).
        var titleMaxWidth: CGFloat?

        var showsTitle: Bool { titleMaxWidth != 0 }
        static let standard = Fit(tabPadding: defaultPadding, titleMaxWidth: nil)
    }

    /// Width of `pageCount` tabs with `padding`, the selected one showing a
    /// title `titleWidth` wide (0 for none).
    static func width(pageCount: Int, padding: CGFloat, titleWidth: CGFloat) -> CGFloat {
        guard pageCount > 0 else { return 0 }
        let n = CGFloat(pageCount)
        let title = titleWidth > 0 ? titleSpacing + titleWidth : 0
        return n * (iconWidth + 2 * padding) + 2 * selectedExtraPadding + (n - 1) * tabSpacing + title
    }

    /// Today's look when it fits; else the padding is tightened, then the
    /// selected title is truncated to the room left, then hidden.
    static func fit(pageCount: Int, selectedTitleWidth: CGFloat, available: CGFloat) -> Fit {
        var padding = defaultPadding
        while padding >= minPadding {
            if width(pageCount: pageCount, padding: padding, titleWidth: selectedTitleWidth) <= available {
                return Fit(tabPadding: padding, titleMaxWidth: nil)
            }
            padding -= 1
        }
        let room = available - width(pageCount: pageCount, padding: minPadding, titleWidth: 0) - titleSpacing
        return Fit(tabPadding: minPadding, titleMaxWidth: room >= minTitleWidth ? room.rounded(.down) : 0)
    }

    /// Width the tab group may take: beside the notch (it is centred in the
    /// panel), or on the island the whole row less the battery.
    static func available(panelWidth: CGFloat, notchWidth: CGFloat, contentInset: CGFloat, island: Bool,
                          reserve: CGFloat = batteryReserve) -> CGFloat {
        let leading = contentInset + NotchLayout.pageInset + headerPadding
        if island {
            return panelWidth - 2 * leading - islandGap - reserve
        }
        return (panelWidth - notchWidth) / 2 - leading - notchGap
    }

    /// Rendered width of a tab title (`Theme.caption`).
    @MainActor static func titleWidth(_ title: String) -> CGFloat {
        let font = NSFont.systemFont(ofSize: 11, weight: .medium)
        return (title as NSString).size(withAttributes: [.font: font]).width.rounded(.up)
    }
}


/// Compact icon tabs, one per page, on the left of the notch (only the
/// selected one unfurls its title, so the pages fit beside the hardware),
/// battery on the right.
private struct NotchHeader: View {
    @Bindable var model: NotchViewModel
    @Namespace private var tabSelection

    /// Tightens the tabs only when today's look wouldn't fit beside the notch.
    private var fit: HeaderMetrics.Fit {
        HeaderMetrics.fit(
            pageCount: model.visiblePages.count,
            selectedTitleWidth: HeaderMetrics.titleWidth(model.currentPage.name),
            available: HeaderMetrics.available(
                panelWidth: model.expandedSize.width,
                notchWidth: model.notchSize.width,
                contentInset: model.expandedContentInset,
                island: model.isFloatingIsland,
                reserve: model.recorder.phase.isLive ? RecordingControls.reserve : HeaderMetrics.batteryReserve
            )
        )
    }

    var body: some View {
        let fit = fit
        HStack(spacing: 0) {
            HStack(spacing: HeaderMetrics.tabSpacing) {
                let current = model.currentPage.id
                ForEach(model.visiblePages) { page in
                    TabButton(
                        title: page.name,
                        symbol: page.symbol,
                        selected: current == page.id,
                        fit: fit,
                        badge: page.contains(.shelf) ? model.shelf.items.count : 0,
                        live: page.contains(.timer) && model.timers.isActive,
                        accent: model.accent,
                        namespace: tabSelection
                    ) {
                        model.select(page.id)
                    }
                }
            }
            Spacer(minLength: model.isFloatingIsland ? HeaderMetrics.islandGap : model.notchSize.width + 12)
            if model.recorder.phase.isLive {
                // While recording the header holds its controls.
                RecordingControls(recorder: model.recorder, accent: model.accent,
                                  onStop: { model.onRequestCollapse?() })
                    .transition(.liquid(blur: 4, scale: 0.94, anchor: .trailing, offsetY: 0))
            } else {
                HeaderTools(model: model)
                if model.showsHeaderBattery {
                    BatteryBadge(battery: model.battery)
                }
            }
        }
        .padding(.horizontal, HeaderMetrics.headerPadding)
    }
}

/// The header's quick tools, small and always there: ask the AI, start a
/// screen recording, and edit the widgets. Three bare, quiet icons: no
/// capsule, so the selected tab is the only outlined thing in the row.
struct HeaderTools: View {
    let model: NotchViewModel

    var body: some View {
        let accent = model.accent
        HStack(spacing: 2) {
            HeaderTool(label: "Ask AI (\(model.askAIShortcut))", accent: accent) {
                model.onRequestCollapse?()
                model.onAskAI?()
            } icon: { hovering in
                Image(systemName: "sparkles")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(hovering ? accent.accentText : Theme.textSecondary)
            }
            HeaderTool(label: "Record screen (\(model.recorder.settings.shortcut.display))", accent: accent) {
                model.recorder.openSetup()
                model.onRequestCollapse?()
            } icon: { _ in
                Circle().fill(Theme.record).frame(width: 8, height: 8)
            }
            HeaderTool(label: "Edit widgets", accent: accent) {
                model.beginEditing()
            } icon: { _ in
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }
}

/// One tool in `HeaderTools`: a 24 pt round hit area that lights on hover.
private struct HeaderTool<Icon: View>: View {
    let label: String
    let accent: Accent
    let action: () -> Void
    @ViewBuilder let icon: (Bool) -> Icon
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            icon(hovering)
                .opacity(hovering ? 1 : 0.9)
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.white.opacity(0.08)).opacity(hovering ? 1 : 0))
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle(scale: 0.92))
        .onHover { hovering = $0 }
        .liquidAnimation(Theme.Motion.hover, value: hovering)
        .help(label)
        .accessibilityLabel(label)
    }
}

struct TabButton: View {
    let title: String
    let symbol: String
    let selected: Bool
    /// Padding and title room from `HeaderMetrics.fit`.
    let fit: HeaderMetrics.Fit
    let badge: Int
    let live: Bool
    let accent: Accent
    let namespace: Namespace.ID
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 10.5, weight: .bold))
                    .frame(width: 14)
                    .overlay(alignment: .topTrailing) { indicator }
                if selected && fit.showsTitle {
                    titleText
                        .transition(.liquid(blur: 4, scale: 0.9, anchor: .leading, offsetY: 0))
                }
            }
            .foregroundStyle(selected ? Theme.text : (hovering ? Theme.textSecondary : Theme.textTertiary))
            .padding(.horizontal, fit.tabPadding + (selected ? HeaderMetrics.selectedExtraPadding : 0))
            .frame(height: 24)
            .background {
                if selected {
                    Capsule()
                        .fill(Color.white.opacity(0.10))
                        .overlay(Capsule().strokeBorder(
                            LinearGradient(colors: [.white.opacity(0.14), .clear], startPoint: .top, endPoint: .center),
                            lineWidth: 0.5
                        ))
                        .matchedGeometryEffect(id: "tab", in: namespace)
                } else {
                    Capsule().fill(Color.white.opacity(0.05)).opacity(hovering ? 1 : 0)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering = $0 }
        .liquidAnimation(Theme.Motion.hover, value: hovering)
        .help(title)
        .accessibilityLabel(badge > 0 ? "\(title), \(badge) items" : title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// In full when there is room; else truncated to the room left.
    @ViewBuilder private var titleText: some View {
        let text = Text(title).font(Theme.caption).lineLimit(1)
        if let max = fit.titleMaxWidth {
            text.truncationMode(.tail)
                .frame(width: min(HeaderMetrics.titleWidth(title), max), alignment: .leading)
        } else {
            text.fixedSize()
        }
    }

    @ViewBuilder private var indicator: some View {
        if badge > 0 && !selected {
            Text("\(badge)")
                .font(.system(size: 7.5, weight: .heavy, design: .rounded))
                .foregroundStyle(.black)
                .padding(.horizontal, 3)
                .frame(minWidth: 11, minHeight: 11)
                .background(Capsule().fill(accent.accent))
                .offset(x: 7, y: -6)
                .transition(.scale.combined(with: .opacity))
        } else if live && !selected {
            Circle()
                .fill(accent.accent)
                .frame(width: 5, height: 5)
                .offset(x: 3, y: -2)
                .transition(.scale.combined(with: .opacity))
        }
    }
}

struct BatteryBadge: View {
    let battery: BatteryService

    var body: some View {
        if battery.hasBattery {
            let tint: Color = battery.isPluggedIn ? Theme.charging : (battery.isLow ? Theme.low : Theme.textSecondary)
            HStack(spacing: 5) {
                Text("\(battery.level)%")
                    .font(Theme.time(11, weight: .medium))
                    .contentTransition(.numericText(value: Double(battery.level)))
                Image(systemName: battery.symbolName)
                    .font(.system(size: 14, weight: .regular))
                    .symbolRenderingMode(.hierarchical)
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .animation(Theme.Motion.drift, value: tint)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Battery \(battery.level) percent\(battery.isPluggedIn ? ", charging" : "")")
        }
    }
}

/// Root of the panel: lays the island out in design units and draws it at the
/// screen's scale, anchored to the top edge so it still hangs from the notch.
struct ScaledNotchView: View {
    let model: NotchViewModel

    var body: some View {
        GeometryReader { proxy in
            let s = max(model.scale, 0.01)
            NotchView(model: model)
                .frame(width: proxy.size.width / s, height: proxy.size.height / s)
                .scaleEffect(s, anchor: .top)
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
        }
    }
}
