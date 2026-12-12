import SwiftUI

@MainActor
@Observable
final class NotchViewModel {

    // MARK: Activities

    /// What the collapsed notch shows in its side "wings".
    ///
    /// Two kinds: *ongoing* activities (`media`, `timer`) stay as long as the
    /// thing they mirror is alive; *peeks* are short swells via `pulse(_:)`
    /// that take over the wings for a moment and then ebb back.
    enum Activity: Equatable {
        // Ongoing
        case media
        case timer
        /// A screen recording is running, paused or saving.
        case recording
        /// FreeFlow is listening, or typing what was said.
        case dictation
        // Peeks
        case trackChange(String)
        case charging(Int)
        case lowBattery(Int)
        case timerDone
        /// FreeFlow couldn't type what was said (the reason, when known).
        case dictationFailed(String)
        /// Mochi's face and a line of text (full charge, good morning).
        case mochi(mood: MochiMood, text: String)
        case volume(level: Double, muted: Bool)
        case brightness(level: Double)
        case keyboardBacklight(level: Double)
        case device(name: String, symbol: String, connected: Bool, battery: BluetoothBattery? = nil)
        case download(URL)
        /// A new screenshot or screen recording file.
        case screenshot(URL)
        case transcript(app: String, bundleID: String?, text: String)
        /// A call is about to start (`minutes` 0 = now): one click joins.
        case meeting(title: String, minutes: Int, link: MeetingLink, id: String)

        /// Higher wins. A peek never interrupts a more important one.
        var priority: Int {
            switch self {
            case .lowBattery: 90
            case .timerDone: 80
            case .meeting: 75
            case .charging: 70
            case .device: 60
            case .transcript: 55
            case .download: 50
            case .screenshot: 45
            case .dictation: 45
            case .dictationFailed: 55
            case .trackChange: 40
            case .mochi: 35
            case .volume, .brightness, .keyboardBacklight: 30
            case .recording: 25
            case .timer: 20
            case .media: 10
            }
        }

        /// How long a peek lingers before it ebbs back.
        var duration: Double {
            switch self {
            case .lowBattery: 5
            case .volume, .brightness, .keyboardBacklight: 1.8
            case .charging, .mochi: 3
            case .timerDone, .trackChange: 3.5
            case .meeting: 6
            case .screenshot: 4
            case .transcript: 3
            case .dictationFailed: 6
            default: 2.5
            }
        }

        /// Peeks that still matter when the panel is open or over fullscreen.
        var isUrgent: Bool {
            switch self {
            case .lowBattery, .timerDone, .meeting: true
            default: false
            }
        }

        /// Peeks a click on the collapsed island acts on.
        var isClickable: Bool {
            switch self {
            case .meeting, .screenshot: true
            default: false
            }
        }

        /// Same kind, ignoring payload (a volume peek may replace a volume peek).
        func isSameKind(as other: Activity) -> Bool {
            switch (self, other) {
            case (.media, .media), (.timer, .timer), (.recording, .recording), (.trackChange, .trackChange),
                 (.charging, .charging), (.lowBattery, .lowBattery), (.timerDone, .timerDone),
                 (.volume, .volume), (.brightness, .brightness), (.keyboardBacklight, .keyboardBacklight),
                 (.device, .device), (.download, .download), (.screenshot, .screenshot),
                 (.transcript, .transcript), (.meeting, .meeting), (.mochi, .mochi),
                 (.dictation, .dictation), (.dictationFailed, .dictationFailed):
                true
            default:
                false
            }
        }

        /// Stable identity for transitions: payload changes inside one kind
        /// (volume level, battery percent) animate in place instead of re-entering.
        var kindID: String {
            switch self {
            case .media: "media"
            case .timer: "timer"
            case .recording: "recording"
            case .trackChange: "track"
            case .charging: "charging"
            case .lowBattery: "low"
            case .timerDone: "timerDone"
            case .volume: "volume"
            case .brightness: "brightness"
            case .keyboardBacklight: "keyboard"
            case .device: "device"
            case .download: "download"
            case .screenshot: "screenshot"
            case .transcript: "transcript"
            case .dictation: "dictation"
            case .dictationFailed: "dictationFailed"
            case .meeting: "meeting"
            case .mochi: "mochi"
            }
        }
    }

    // MARK: State

    var isExpanded = false {
        didSet {
            if isExpanded, !oldValue { transcriptHistory.refresh() }
            if !isExpanded, oldValue { showDeferredReaction() }
        }
    }
    /// The selected page. May briefly name a page that no longer exists
    /// (removed, or the temporary Shelf emptied); `currentPage` falls back.
    private(set) var pageID: Page.ID
    /// Set by file drags and `selectShelf()`: keeps the temporary Shelf page
    /// visible while empty until the panel closes.
    private(set) var shelfSummoned = false
    /// Design units: the whole island is laid out at its designed size and
    /// drawn at `scale` (see `NotchGeometry.scale`). `notchSize` is stored in
    /// design units (hardware size ÷ scale) so the collapsed island still
    /// matches the hardware notch exactly once scaled.
    var notchSize = CGSize(width: 185, height: 32)
    var scale: CGFloat = 1
    var isDropTargeted = false
    /// The screen has a camera housing: the middle of the island is out of
    /// bounds for content. Without one Mochi draws the notch, and its middle
    /// can carry text (the song-start banner).
    var hasHardwareNotch = true
    /// The island lives on a screen without a hardware notch and floats.
    var isFloatingIsland = false
    /// A fullscreen app covers the island's screen.
    var isSuppressed = false
    private(set) var transientActivity: Activity?
    private(set) var daylight = Theme.daylight(at: .now)

    // MARK: Services

    let nowPlaying = NowPlayingService()
    let lyrics = LyricsService()
    let characterClones = CharacterCloneService()
    let battery = BatteryService()
    let calendar: CalendarService
    let weather: WeatherService
    let shelf: ShelfStore
    let clipboard: ClipboardStore
    /// The Clock widget's choices (an optional second city).
    let clockSettings = ClockSettings()
    let timers = TimerService()
    let volume = VolumeService()
    let brightness = BrightnessService()
    let bluetooth = BluetoothService()
    let downloads = DownloadsWatcher()
    let screenshots = ScreenshotWatcher()
    /// Screen recording (setup, capture, the finished movie).
    let recorder: RecorderModel
    /// The user's pages, in header order.
    let layout: LayoutStore
    /// Running dictation apps (launch/terminate notifications, no polling).
    let speechApps: SpeechAppMonitor
    /// Reads dictation apps' own history (Handy, Superwhisper) into the clipboard.
    let transcriptHistory: TranscriptHistory
    /// Set by the window controller: closes the panel (before a Paste lands).
    @ObservationIgnored var onRequestCollapse: (() -> Void)?
    /// Set by the window controller: opens the panel (a click on a screenshot peek).
    @ObservationIgnored var onRequestExpand: (() -> Void)?
    /// Set by the app: the Ask AI widget summons the AI pill.
    @ObservationIgnored var onAskAI: (() -> Void)?
    /// The AI pill's shortcut as text, shown on the Ask AI widget.
    var askAIShortcut = Shortcut.askAI.display

    /// Peeks that need a permission are opt-in (status menu → Peeks); turning
    /// one on is its "first use" and may show the system prompt then.
    var bluetoothPeeks: Bool {
        didSet {
            defaults.set(bluetoothPeeks, forKey: Keys.bluetooth)
            bluetoothPeeks ? bluetooth.start() : bluetooth.stop()
        }
    }
    var downloadPeeks: Bool {
        didSet {
            defaults.set(downloadPeeks, forKey: Keys.downloads)
            downloadPeeks ? downloads.start() : downloads.stop()
        }
    }
    var volumePeeks: Bool {
        didSet {
            defaults.set(volumePeeks, forKey: Keys.volume)
            volumePeeks ? volume.start() : volume.stop()
        }
    }

    /// When the header shows the battery (status menu, or the edit header).
    var headerBattery: HeaderBatteryMode {
        didSet { defaults.set(headerBattery.rawValue, forKey: HeaderBatteryMode.defaultsKey) }
    }

    /// Whether the header draws the battery now: the setting allows it for
    /// the current charge, and the Mac has a battery.
    var showsHeaderBattery: Bool {
        battery.hasBattery && headerBattery.isVisible(level: battery.level, charging: battery.isPluggedIn)
    }

    /// Optionally, the closed notch keeps the song's name beside the playing
    /// bars. Off by default: the notch stays small while music plays, and
    /// the whole name shows once, across the notch, when a song starts.
    var showsSongName: Bool {
        didSet { defaults.set(showsSongName, forKey: Keys.songName) }
    }

    var brightnessPeeks: Bool {
        didSet {
            defaults.set(brightnessPeeks, forKey: Keys.brightness)
            brightnessPeeks ? brightness.start() : brightness.stop()
        }
    }

    /// A thumbnail peek when a screenshot or recording is saved.
    var screenshotPeeks: Bool {
        didSet { defaults.set(screenshotPeeks, forKey: Keys.screenshots); updateScreenshotWatcher() }
    }
    /// New screenshots also land on the Shelf (as references, never copies).
    var screenshotsToShelf: Bool {
        didSet { defaults.set(screenshotsToShelf, forKey: Keys.screenshotsShelf); updateScreenshotWatcher() }
    }

    /// A Join peek shortly before calls that carry a video link.
    var meetingPeeks: Bool {
        didSet { defaults.set(meetingPeeks, forKey: Keys.meetings) }
    }

    /// The chosen accent palette (status menu → Theme).
    var theme: NotchTheme {
        didSet { defaults.set(theme.rawValue, forKey: NotchTheme.defaultsKey) }
    }
    /// While music plays, the album art's colours take over the theme.
    var themeFollowsArtwork: Bool {
        didSet { defaults.set(themeFollowsArtwork, forKey: NotchTheme.followsArtworkKey) }
    }

    /// Mochi's face reacts: a celebrating face on a finished timer, a happy
    /// one on a full charge, a sleepy good morning, and the personalities
    /// in `MochiReactions` (curious, worried, focused, groovy, proud, shy).
    var mochiReactions: Bool {
        didSet { defaults.set(mochiReactions, forKey: MochiReactions.reactionsKey) }
    }
    /// The finished-timer peek shows Mochi's celebrating face, not the checkmark.
    var timerDoneShowsFace: Bool { mochiReactions }

    // Visual features: on by default, but each can be turned off.
    var lyricsEnabled: Bool {
        didSet {
            defaults.set(lyricsEnabled, forKey: Keys.lyrics)
            if lyricsEnabled { refreshLyrics() } else { lyrics.clear() }
        }
    }
    var characterClonesEnabled: Bool {
        didSet {
            defaults.set(characterClonesEnabled, forKey: Keys.characterClones)
            characterClones.onSettingChanged(enabled: characterClonesEnabled)
        }
    }
    /// The rules for when Mochi reacts; tests swap in one with their own clock.
    @ObservationIgnored var reactions: MochiReactions
    @ObservationIgnored private var wakeObservers: [(center: NotificationCenter, token: any NSObjectProtocol)] = []

    private enum Keys {
        static let meetings = "notch.peek.meetings"
        static let screenshots = "notch.peek.screenshots"
        static let screenshotsShelf = "notch.screenshots.shelf"
        static let brightness = "notch.peek.brightness"
        static let songName = "notch.media.songName"
        static let bluetooth = "notch.peek.bluetooth"
        static let downloads = "notch.peek.downloads"
        static let volume = "notch.peek.volume"
        static let lyrics = "notch.feature.lyrics"
        static let characterClones = "notch.feature.characterClones"
    }

    @ObservationIgnored private let defaults: UserDefaults
    /// How headphone battery is read; replaced in tests.
    @ObservationIgnored var batteryReader: any BluetoothBatteryReading = LiveBluetoothBatteryReader()
    @ObservationIgnored var batteryRetryInterval: Duration = .seconds(1)
    /// Called when a device's battery retry loop ends (read, exhausted, or
    /// cancelled); tests wait on it instead of sleeping.
    @ObservationIgnored var onBatteryReadingFinished: (@Sendable () -> Void)?
    /// Connected Bluetooth devices' last battery levels, read when each
    /// connected (with Bluetooth peeks on), for the Battery widget.
    private(set) var deviceBatteries: [DeviceBattery] = []
    /// FreeFlow dictation. Inert until the app connects the engine.
    let freeFlow = FreeFlowModel()
    /// Tests that check a peek after slow async work hold every peek this
    /// long, so a busy machine can't time the peek out first. nil in the app.
    @ObservationIgnored var peekHoldOverride: Double?
    @ObservationIgnored private var batteryTask: Task<Void, Never>?
    private static let batteryAttempts = 3
    @ObservationIgnored private var daylightTimer: Timer?
    /// Opens meeting links; replaced in tests.
    @ObservationIgnored var meetingOpener: any MeetingOpening = SystemMeetingOpener()
    @ObservationIgnored private var reminder: MeetingReminder?
    @ObservationIgnored private var reminderTimer: Timer?

    /// `defaults`, `pasteboard` and `calendarAccess` are injectable so tests
    /// never touch the user's settings, clipboard or calendar.
    init(defaults: UserDefaults = .standard, pasteboard: NSPasteboard = .general,
         calendarAccess: CalendarService.Access? = nil, recorder: RecorderModel? = nil,
         weatherFetcher: any WeatherFetching = LiveWeatherFetcher(), locationProvider: (any LocationProviding)? = nil) {
        self.defaults = defaults
        // Inert until a recording is set up: no permission is asked here.
        self.recorder = recorder ?? Self.makeRecorder(defaults: defaults)
        let layout = LayoutStore(defaults: defaults)
        self.layout = layout
        pageID = layout.layout.pages[0].id
        calendar = CalendarService(access: calendarAccess, defaults: defaults)
        weather = WeatherService(defaults: defaults, fetcher: weatherFetcher, locations: locationProvider)
        shelf = ShelfStore(defaults: defaults)
        let speech = SpeechAppMonitor()
        speechApps = speech
        clipboard = ClipboardStore(pasteboard: pasteboard, defaults: defaults,
                                   runningSpeechApps: { speech.running },
                                   frontmostApp: { SpeechAppMonitor.frontmostSource() })
        transcriptHistory = TranscriptHistory(store: clipboard, defaults: defaults)
        bluetoothPeeks = defaults.bool(forKey: Keys.bluetooth)
        downloadPeeks = defaults.bool(forKey: Keys.downloads)
        volumePeeks = defaults.object(forKey: Keys.volume) as? Bool ?? true
        headerBattery = HeaderBatteryMode.load(from: defaults)
        meetingPeeks = defaults.object(forKey: Keys.meetings) as? Bool ?? true
        screenshotPeeks = defaults.object(forKey: Keys.screenshots) as? Bool ?? true
        screenshotsToShelf = defaults.object(forKey: Keys.screenshotsShelf) as? Bool ?? true
        brightnessPeeks = defaults.object(forKey: Keys.brightness) as? Bool ?? true
        showsSongName = defaults.object(forKey: Keys.songName) as? Bool ?? false
        theme = NotchTheme.load(from: defaults)
        themeFollowsArtwork = NotchTheme.loadFollowsArtwork(from: defaults)
        mochiReactions = defaults.object(forKey: MochiReactions.reactionsKey) as? Bool ?? true
        lyricsEnabled = defaults.object(forKey: Keys.lyrics) as? Bool ?? true
        characterClonesEnabled = defaults.object(forKey: Keys.characterClones) as? Bool ?? true
        reactions = MochiReactions(defaults: defaults)
        // An edit while the panel is closed: the next open starts on the
        // first page instead of wherever a reorder left it.
        layout.onChange = { [weak self] in
            guard let self, !isExpanded else { return }
            resetToFirstPage()
        }
        brightness.onChange = { [weak self] kind, level in
            self?.pulse(kind == .display ? .brightness(level: level) : .keyboardBacklight(level: level))
        }
    }
    @ObservationIgnored private var pulseTask: Task<Void, Never>?

    private static func makeRecorder(defaults: UserDefaults) -> RecorderModel {
        #if DEBUG
        if RecorderDebug.isDemo { return RecorderDebug.demoRecorder(defaults: defaults) }
        #endif
        return RecorderModel(
            settings: RecorderSettings(defaults: defaults),
            engine: ScreenCaptureEngine(),
            permissions: LiveRecorderPermissions(defaults: defaults)
        )
    }

    func start() {
        nowPlaying.start()
        battery.start()
        let reminder = MeetingReminder(isEnabled: { [weak self] in self?.meetingPeeks ?? false },
                                       oneMinuteNotice: { [weak self] in self?.meetingWantsOneMinuteNotice ?? false }) { [weak self] due in
            self?.pulse(.meeting(title: due.title, minutes: due.minutes, link: due.link, id: due.id))
        }
        self.reminder = reminder
        calendar.onReload = { [weak self] in
            guard let self else { return }
            reminder.check(self.calendar.meetingEvents)
        }
        calendar.start()
        // Reloads come once a minute; the reminder wants finer timing.
        reminderTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                reminder.check(self.calendar.meetingEvents)
            }
        }
        reminderTimer?.tolerance = 3
        speechApps.onChange = { [weak self] running in
            guard let self else { return }
            clipboard.speechAppsChanged()
            transcriptHistory.speechAppsChanged(running)
        }
        speechApps.start()
        clipboard.pasteTarget = { [weak self] in self?.speechApps.lastExternalApp }
        clipboard.onRequestCollapse = { [weak self] in self?.onRequestCollapse?() }
        clipboard.onPin = { [weak self] in self?.clipboardItemPinned() }
        clipboard.onTranscript = { [weak self] item in
            let text = item.text.split(whereSeparator: \.isNewline).joined(separator: " ")
            self?.pulse(.transcript(app: item.source?.name ?? "Dictation", bundleID: item.source?.bundleID,
                                    text: String(text.prefix(120))))
        }
        clipboard.start()
        transcriptHistory.start(running: speechApps.running)
        if volumePeeks { volume.start() }
        if brightnessPeeks { brightness.start() }
        if bluetoothPeeks { bluetooth.start() }
        if downloadPeeks { downloads.start() }
        updateScreenshotWatcher()
        screenshots.onScreenshot = { [weak self] url in self?.screenshotTaken(url) }

        battery.onPluggedIn = { [weak self] in
            guard let self else { return }
            pulse(.charging(battery.level))
        }
        battery.onLowBattery = { [weak self] in
            guard let self else { return }
            pulse(.lowBattery(battery.level))
        }
        nowPlaying.onTrackChange = { [weak self] id in
            guard let self else { return }
            refreshLyrics()
            guard nowPlaying.isPlaying else { return }
            trackStarted(id: id, title: nowPlaying.track?.title)
        }
        nowPlaying.onPlayingChange = { [weak self] playing in
            self?.musicPlayingChanged(playing)
            self?.refreshLyrics()
        }
        musicPlayingChanged(nowPlaying.isPlaying)
        battery.onChange = { [weak self] in
            guard let self else { return }
            batteryReadingChanged(level: battery.level, pluggedIn: battery.isPluggedIn)
        }
        // Prime the cycle so an already-full battery at launch stays quiet.
        _ = reactions.batteryChanged(level: battery.level, pluggedIn: battery.isPluggedIn)
        _ = reactions.lowBatteryWorry(level: battery.level, pluggedIn: battery.isPluggedIn)
        observeWake()
        reactToWake()
        if lyricsEnabled { refreshLyrics() }
        characterClones.onSettingChanged(enabled: characterClonesEnabled)
        timers.onFinish = { [weak self] timer in
            self?.timerFinished(total: timer.total)
        }
        timers.onStart = { [weak self] timer in
            self?.timerStarted(total: timer.total)
        }
        recorder.onStarted = { [weak self] in self?.recordingStarted() }
        volume.onChange = { [weak self] level, muted in
            self?.pulse(.volume(level: level, muted: muted))
        }
        bluetooth.onConnect = { [weak self] device in
            self?.deviceConnected(device)
        }
        bluetooth.onDisconnect = { [weak self] device in
            self?.deviceDisconnected(device)
        }
        downloads.onFinished = { [weak self] url in
            self?.pulse(.download(url))
        }

        // Colors drift continuously through the day; a minute is far finer
        // than the eye can follow at this blend rate.
        daylightTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.reactionTick()
                let next = Theme.daylight(at: .now)
                guard next != self.daylight else { return }
                withAnimation(Theme.Motion.drift) { self.daylight = next }
            }
        }
        daylightTimer?.tolerance = 10
    }

    // MARK: Derived state

    /// The ongoing activity, if any: a recording outranks dictation, which
    /// outranks a timer, which outranks music.
    var ongoingActivity: Activity? {
        if recorder.phase.isLive { return .recording }
        if freeFlow.isActive { return .dictation }
        if timers.isActive { return .timer }
        if nowPlaying.isPlaying { return .media }
        return nil
    }

    var activity: Activity? {
        transientActivity ?? ongoingActivity
    }

    var accent: Accent {
        NotchTheme.resolve(theme: theme, followsArtwork: themeFollowsArtwork,
                           artwork: nowPlaying.track != nil ? nowPlaying.artworkAccent : nil, daylight: daylight)
    }

    /// Top corner radius of the open panel.
    static let expandedTopRadius: CGFloat = 20
    /// Top corner radius (the ears) of the closed island.
    static let collapsedTopRadius: CGFloat = 8

    var topRadius: CGFloat { isExpanded ? Self.expandedTopRadius : Self.collapsedTopRadius }

    /// Inset of the closed island's wings from its side edges: the ears.
    var wingEdgeInset: CGFloat { Self.collapsedTopRadius }
    var bottomRadius: CGFloat {
        if isFloatingIsland { return isExpanded ? 30 : notchSize.height / 2 }
        return isExpanded ? 30 : 13
    }

    /// Wing width while music plays with the song name shown.
    static let songWingWidth: CGFloat = 96

    /// What the song-start banner reads: the title, then the artist.
    var trackBannerText: String {
        guard let track = nowPlaying.track else { return "" }
        return track.artist.isEmpty ? track.title : "\(track.title) · \(track.artist)"
    }

    /// Font of the song-start banner (shared by the view and the sizing).
    static let trackBannerFontSize: CGFloat = 11.5

    /// The song-start peek never widens the notch on a drawn notch: the name
    /// fills the notch at its playing size (gliding through when it's long),
    /// then fades back to the artwork and bars. Beside a camera housing the
    /// middle can't carry text, so the right wing holds the name instead.
    var trackBannerWingWidth: CGFloat {
        if !hasHardwareNotch { return wingWidth(for: .media) }
        return max(wingWidth, Self.textWingWidth)
    }

    /// Whether the song-start peek is the name filling the whole notch.
    var showsTrackBanner: Bool {
        if case .trackChange? = activity { return !hasHardwareNotch }
        return false
    }

    /// Rendered width of `text` in the banner font.
    static func bannerTextWidth(_ text: String) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        var font = NSFont.systemFont(ofSize: trackBannerFontSize, weight: .semibold)
        if let rounded = font.fontDescriptor.withDesign(.rounded) { font = NSFont(descriptor: rounded, size: trackBannerFontSize) ?? font }
        return ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    /// The base wing: a square slot as wide as the notch is tall, plus a
    /// hair, so the artwork (and the bars opposite) sit a point further from
    /// the island's side than from its top and bottom.
    var wingWidth: CGFloat { notchSize.height + 2 }

    /// Wings sized to the longest thing they show, plus the inset a wide
    /// wing keeps from the island's edge (`NotchLayout.wideWingInset`).
    /// "100%" beside the charging bolt.
    static let percentWingWidth: CGFloat = 40
    /// The level bar beside the speaker or sun.
    static let levelWingWidth: CGFloat = 46
    /// A timer's "1:39:00", its ring, "Done".
    static let timeWingWidth: CGFloat = 54
    /// A recording's "10:00:00".
    static let recordingWingWidth: CGFloat = 62
    /// Wings for peeks that carry a name: device, download, meeting, and a
    /// new song's name beside a camera housing.
    static let textWingWidth: CGFloat = 84
    /// Wings for the longer lines: a screenshot's "Click to open Shelf",
    /// Mochi's line, a transcript.
    static let wideTextWingWidth: CGFloat = 88

    /// Wings breathe to fit what they hold: glyphs stay compact, names get room.
    func wingWidth(for activity: Activity) -> CGFloat {
        switch activity {
        case .media: showsSongName && nowPlaying.track != nil ? max(wingWidth, Self.songWingWidth) : wingWidth
        case .lowBattery: max(wingWidth, mochiReactions ? Self.wideTextWingWidth : Self.percentWingWidth)
        case .charging: max(wingWidth, Self.percentWingWidth)
        case .volume, .brightness, .keyboardBacklight: max(wingWidth, Self.levelWingWidth)
        case .timer, .timerDone: max(wingWidth, Self.timeWingWidth)
        case .recording, .dictation: max(wingWidth, Self.recordingWingWidth)
        case .trackChange: trackBannerWingWidth
        case .device, .download, .meeting: max(wingWidth, Self.textWingWidth)
        case .screenshot, .mochi, .transcript, .dictationFailed: max(wingWidth, Self.wideTextWingWidth)
        }
    }

    /// Wings wider than the base slot hug the island's outer edge instead
    /// of centring their content.
    func hasWideWings(_ activity: Activity) -> Bool {
        wingWidth(for: activity) > wingWidth + 4
    }

    /// Where the album artwork rests in the closed island (island
    /// coordinates): in the leading wing, centred in a compact wing or
    /// `NotchLayout.wideWingInset` in from a wide one's edge, and centred
    /// in the island's height. The wing's own layout leaves this room.
    func wingArtworkFrame(for activity: Activity) -> CGRect {
        let side = NotchLayout.wingArtworkSide(notchHeight: notchSize.height)
        let width = wingWidth(for: activity)
        let x = wingEdgeInset + (hasWideWings(activity) ? NotchLayout.wideWingInset : (width - side) / 2)
        return CGRect(x: x, y: (notchSize.height - side) / 2, width: side, height: side)
    }

    /// The notch, its two wings, and the ears either side.
    var collapsedSize: CGSize {
        let wings = activity.map { wingWidth(for: $0) * 2 } ?? 0
        return CGSize(width: notchSize.width + wings + 2 * wingEdgeInset, height: notchSize.height)
    }

    /// Height of the open panel's header row: the notch's height, but never
    /// less than the tabs need (a drawn notch on a Mac without one is short).
    var headerHeight: CGFloat { max(notchSize.height, 28) }

    /// Width of the open panel.
    static let expandedWidth: CGFloat = 620
    /// The open panel below its header row: the gap, the page, the bottom inset.
    static let expandedBodyHeight: CGFloat = 144

    /// The open panel. Edit mode adds the tray (gallery or inspector) below the page.
    var expandedSize: CGSize {
        CGSize(width: Self.expandedWidth,
               height: headerHeight + Self.expandedBodyHeight + (isEditing ? NotchLayout.trayHeight : 0))
    }

    var currentSize: CGSize { isExpanded ? expandedSize : collapsedSize }

    /// Inset of the open panel's content from its silhouette's side edges.
    var expandedContentInset: CGFloat { isFloatingIsland ? 12 : Self.expandedTopRadius }

    /// The open panel's page area (design units), whether or not it is open:
    /// the panel inside the corner and page insets, below the header. Edit
    /// mode and the gallery lay widgets out on it too; the tray below
    /// doesn't change it.
    var pageSize: CGSize {
        let pageTop = headerHeight + NotchLayout.headerGap
        return CGSize(
            width: expandedSize.width - 2 * (expandedContentInset + NotchLayout.pageInset),
            height: headerHeight + Self.expandedBodyHeight - pageTop - NotchLayout.bottomInset
        )
    }

    // MARK: Mochi's reactions

    /// Shows Mochi's face with a line, when it may: reactions are on, ten
    /// minutes have passed since the last one, and no more important peek
    /// is up. While the panel is open it waits for the panel to close (a
    /// minute at most). True when it showed.
    @discardableResult
    func react(_ mood: MochiMood, _ text: String) -> Bool {
        guard mochiReactions, reactions.cooldownClear else { return false }
        if isExpanded {
            reactions.deferReaction(mood, text: text)
            return false
        }
        guard pulse(.mochi(mood: mood, text: text)) else { return false }
        reactions.noteReaction()
        return true
    }

    private func showDeferredReaction() {
        guard let held = reactions.takeDeferred() else { return }
        react(held.mood, held.text)
    }

    /// The Mochi face a peek's leading glyph shows, if any: its own on a
    /// Mochi peek; with reactions on, celebrating on a finished timer and
    /// worried on low battery or a call a minute away.
    func peekFace(for activity: Activity) -> MochiMood? {
        switch activity {
        case .mochi(let mood, _): mood
        case .timerDone: mochiReactions ? .celebrating : nil
        case .lowBattery: mochiReactions ? .worried : nil
        case .meeting(_, let minutes, _, _): mochiReactions && minutes == 1 ? .worried : nil
        default: nil
        }
    }

    /// The low-battery peek's readout: "10% left" beside Mochi's worried face.
    func lowBatteryText(_ level: Int) -> String {
        mochiReactions ? "\(level)% left" : "\(level)%"
    }

    /// With reactions on, a call gets a second peek a minute before it
    /// starts, with Mochi's worried face.
    var meetingWantsOneMinuteNotice: Bool { mochiReactions }

    /// A battery reading: Mochi is happy once when the charge reaches 100%
    /// on power, and worried (on the urgent low-battery peek, outside the
    /// cooldown) when it falls to 10% unplugged.
    func batteryReadingChanged(level: Int, pluggedIn: Bool) {
        guard mochiReactions else { return }
        if reactions.lowBatteryWorry(level: level, pluggedIn: pluggedIn) {
            pulse(.lowBattery(level))
        }
        if reactions.batteryChanged(level: level, pluggedIn: pluggedIn) {
            react(.happy, "Fully charged")
        }
    }

    func refreshLyrics() {
        guard lyricsEnabled, let track = nowPlaying.track else {
            if !lyrics.lines.isEmpty || lyrics.isLoading { lyrics.clear() }
            return
        }
        lyrics.trackChanged(
            title: track.title,
            artist: track.artist,
            album: track.album,
            duration: track.duration,
            enabled: lyricsEnabled
        )
    }

    /// Music started or stopped.
    func musicPlayingChanged(_ playing: Bool) {
        reactions.musicChanged(playing: playing)
    }

    /// A new song is playing: after half an hour without music Mochi is
    /// curious (in place of the song peek), otherwise the song peek.
    func trackStarted(id: String, title: String?) {
        if reactions.songStarted(), react(.curious, MochiReactions.curiousText(title: title)) { return }
        pulse(.trackChange(id))
    }

    /// Now and then (the minute timer): twenty minutes of music, Mochi grooves.
    func reactionTick() {
        guard mochiReactions, reactions.cooldownClear, reactions.grooveDue() else { return }
        react(.groovy, "Good vibes")
    }

    /// A timer started: 15 minutes or more is a focus session.
    func timerStarted(total: TimeInterval) {
        guard mochiReactions, reactions.focusTimerStarted(duration: total) else { return }
        react(.focused, "Focus mode")
    }

    /// A timer finished: the done peek, or on a focus streak Mochi's proud face.
    func timerFinished(total: TimeInterval) {
        if mochiReactions, let streak = reactions.focusCompleted(duration: total),
           react(.proud, "\(streak)-day streak!") {
            return
        }
        pulse(.timerDone)
    }

    /// A screen recording started (not a resume).
    func recordingStarted() {
        react(.focused, "Recording")
    }

    /// A clipping was pinned: the day's first makes Mochi shy.
    func clipboardItemPinned() {
        guard mochiReactions, reactions.firstPinToday() else { return }
        react(.shy, "I'll keep that safe")
    }

    /// Whether the login screen is up. A greeting then would go unseen and
    /// use up the day's, so wakes wait for the unlock. Injectable for tests.
    @ObservationIgnored var isScreenLocked: () -> Bool = {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return session?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    /// A wake, unlock or launch: the first of the day (from 5am) gets a sleepy
    /// good morning, once it can be seen (unlocked, notch not hidden or open).
    func reactToWake() {
        guard mochiReactions, !isScreenLocked(), !isSuppressed, !isExpanded, reactions.cooldownClear else { return }
        if reactions.greetingDue() {
            react(.sleepy, "Good morning")
        }
    }

    private func observeWake() {
        guard wakeObservers.isEmpty else { return }
        let workspace = NSWorkspace.shared.notificationCenter
        let distributed = DistributedNotificationCenter.default()
        let sources: [(NotificationCenter, Notification.Name)] = [
            (workspace, NSWorkspace.didWakeNotification),
            (workspace, NSWorkspace.screensDidWakeNotification),
            (distributed, Notification.Name("com.apple.screenIsUnlocked")),
        ]
        for (center, name) in sources {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.reactToWake() }
            }
            wakeObservers.append((center, token))
        }
    }

    // MARK: Actions

    /// Briefly swells a peek into the collapsed wings.
    ///
    /// Quiet while the panel is open or a fullscreen app is in front (unless
    /// urgent), and never cuts off a more important peek still on screen.
    /// True when it showed.
    @discardableResult
    func pulse(_ activity: Activity, seconds: Double? = nil) -> Bool {
        if !activity.isUrgent, isExpanded || isSuppressed { return false }
        if let current = transientActivity,
           current.priority > activity.priority,
           !current.isSameKind(as: activity) {
            return false
        }

        pulseTask?.cancel()
        if transientActivity?.isSameKind(as: activity) == true {
            // Same kind: update in place with a small ripple, no re-entry.
            Theme.Motion.animate(Theme.Motion.ripple) { transientActivity = activity }
        } else {
            Theme.Motion.animate(Theme.Motion.flow) { transientActivity = activity }
        }
        let hold = seconds ?? peekHoldOverride ?? activity.duration
        pulseTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(hold))
            guard !Task.isCancelled else { return }
            Theme.Motion.animate(Theme.Motion.settle) { self?.transientActivity = nil }
        }
        return true
    }

    /// Joins the meeting the collapsed island is showing (a click on the
    /// island; see `NotchController`), and lets the peek go. False when no
    /// meeting peek is up.
    @discardableResult
    func joinShownMeeting() -> Bool {
        guard case .meeting(_, _, let link, _)? = transientActivity else { return false }
        link.open(using: meetingOpener)
        pulseTask?.cancel()
        Theme.Motion.animate(Theme.Motion.settle) { transientActivity = nil }
        return true
    }

    /// The collapsed island was clicked (see `NotchController`): acts on the
    /// peek it shows. A meeting joins the call; a screenshot opens the Shelf.
    /// A tap-to-toggle dictation stops and types what was said. False when
    /// nothing has a click action (the notch opens as usual).
    @discardableResult
    func handleCollapsedClick() -> Bool {
        switch transientActivity {
        case .meeting?:
            return joinShownMeeting()
        case .screenshot?:
            pulseTask?.cancel()
            Theme.Motion.animate(Theme.Motion.settle) { transientActivity = nil }
            selectShelf()
            onRequestExpand?()
            return true
        default:
            guard freeFlow.clickStopsDictation else { return false }
            freeFlow.finish()
            return true
        }
    }

    // MARK: Screenshots

    /// Only watches while a screenshot setting needs it.
    private func updateScreenshotWatcher() {
        screenshotPeeks || screenshotsToShelf ? screenshots.start() : screenshots.stop()
    }

    /// A screenshot or recording was saved: park it on the Shelf and/or peek.
    func screenshotTaken(_ url: URL) {
        if screenshotsToShelf { shelf.add([url]) }
        if screenshotPeeks { pulse(.screenshot(url)) }
    }

    // MARK: Bluetooth battery

    /// A device peek at once; the battery follows when the device reports it.
    func deviceConnected(_ device: BluetoothService.Device) {
        batteryTask?.cancel()
        pulse(.device(name: device.name, symbol: device.symbolName, connected: true))
        let reader = batteryReader
        let interval = batteryRetryInterval
        let attempts = Self.batteryAttempts
        let finished = onBatteryReadingFinished
        // The loop runs off the main actor: its sleeps and reads are waits,
        // not UI work. On the main actor each retry queued behind whatever
        // else the main thread was doing, which starved this loop for over
        // ten seconds in a contended parallel CI run. Showing the reading
        // is the only step that returns to the main actor.
        batteryTask = Task.detached(priority: .utility) { [weak self] in
            defer { finished?() }
            // Levels often arrive a second or two after the connection.
            for attempt in 0..<attempts {
                try? await Task.sleep(for: interval)
                guard !Task.isCancelled else { return }
                let battery = await reader.read(name: device.name, address: device.address,
                                                allowSlow: attempt == attempts - 1)
                guard !Task.isCancelled else { return }
                if let battery, !battery.isEmpty {
                    await self?.showBattery(battery, for: device)
                    return
                }
            }
        }
    }

    /// Disconnect peeks never show battery.
    func deviceDisconnected(_ device: BluetoothService.Device) {
        batteryTask?.cancel()
        deviceBatteries.removeAll { $0.address == device.address }
        pulse(.device(name: device.name, symbol: device.symbolName, connected: false))
    }

    /// Keeps the reading for the Battery widget, and updates the device peek
    /// in place, only while that same peek is still showing.
    private func showBattery(_ battery: BluetoothBattery, for device: BluetoothService.Device) {
        let reading = DeviceBattery(name: device.name, address: device.address, symbolName: device.symbolName, battery: battery)
        if let i = deviceBatteries.firstIndex(where: { $0.address == device.address }) {
            deviceBatteries[i] = reading
        } else {
            deviceBatteries.append(reading)
        }
        guard case .device(let name, let symbol, true, _)? = transientActivity, name == device.name else { return }
        pulse(.device(name: name, symbol: symbol, connected: true, battery: battery))
    }

    // MARK: Pages

    /// The pages in the header: the layout's, plus a temporary Shelf while
    /// no page holds a Shelf widget but the Shelf holds files (or a drag
    /// summoned it). Outside edit mode an empty page is never shown (the
    /// first stays when every page is empty, with a hint to add widgets);
    /// edit mode shows exactly the layout's own pages, empty ones too, so
    /// something can be dropped on them.
    var visiblePages: [Page] {
        let pages = layout.layout.pages
        guard editor == nil else { return pages }
        let filled = pages.filter { !$0.widgets.isEmpty }
        let shown = filled.isEmpty ? Array(pages.prefix(1)) : filled
        guard !layout.layout.contains(.shelf), !shelf.items.isEmpty || shelfSummoned else { return shown }
        return shown + [Page.temporaryShelf()]
    }

    /// What the Shelf & Clipboard widget shows at Large, where only one fits.
    /// Until the user picks, the Clipboard while the Shelf is empty and the
    /// Shelf once it holds files. A file drag picks the Shelf.
    var shelfClipboardPane: ShelfClipboardPane {
        get { chosenPane ?? (shelf.items.isEmpty ? .clipboard : .files) }
        set { chosenPane = newValue }
    }
    private var chosenPane: ShelfClipboardPane?

    /// Where the Now Playing artwork rests in the open panel: the first
    /// visible page's first Now Playing widget, if it has one. Elsewhere a
    /// Now Playing widget keeps an empty artwork slot.
    var artworkWidget: (page: Page.ID, widget: WidgetItem)? {
        guard let first = visiblePages.first,
              let widget = first.widgets.first(where: { $0.kind == .nowPlaying }) else { return nil }
        return (first.id, widget)
    }

    /// Where the Now Playing artwork rests in the open panel (panel
    /// coordinates): the slot `NowPlayingLayout` leaves on the first page's
    /// Now Playing card. With none there, it fades where it would rest on a
    /// Large card at the page's leading edge.
    var cardArtworkFrame: CGRect {
        let page = CGPoint(x: expandedContentInset + NotchLayout.pageInset, y: headerHeight + NotchLayout.headerGap)
        guard let widget = artworkWidget?.widget else {
            let side = NotchLayout.artworkSide
            return CGRect(x: page.x + Theme.cardPadding, y: page.y + (pageSize.height - side) / 2, width: side, height: side)
        }
        let card = WidgetGrid.frame(for: widget.size, at: widget.position, in: pageSize, gap: Theme.grid)
        return NowPlayingLayout.artworkRect(for: widget.size, in: card.size)
            .offsetBy(dx: page.x + card.minX, dy: page.y + card.minY)
    }

    /// The page on screen: the selected one, or the first if it is gone.
    var currentPage: Page {
        let pages = visiblePages
        let id = editor?.page?.id ?? pageID
        return pages.first { $0.id == id } ?? pages[0]
    }

    /// Compares against `pageID`, not `currentPage`, so selecting the page
    /// shown as a fallback repairs a dangling `pageID`.
    func select(_ id: Page.ID) {
        if let editor {
            Theme.Motion.animate(Theme.Motion.gentle) { editor.selectPage(id) }
            return
        }
        guard id != pageID, visiblePages.contains(where: { $0.id == id }) else { return }
        Theme.Motion.animate(Theme.Motion.gentle) { pageID = id }
    }

    /// Cycles the open panel's pages (two-finger swipe, keyboard), wrapping.
    func switchPage(by delta: Int) {
        let pages = visiblePages
        guard let index = pages.firstIndex(where: { $0.id == currentPage.id }) else { return }
        let count = pages.count
        let next = pages[((index + delta) % count + count) % count]
        Theme.Motion.animate(Theme.Motion.gentle) { pageID = next.id }
    }

    /// A file drag reached the notch: show the Shelf page, or the temporary
    /// one when the Shelf has no page.
    func selectShelf() {
        shelfSummoned = true
        shelfClipboardPane = .files
        guard let shelfPage = visiblePages.first(where: { $0.contains(.shelf) }) else { return }
        select(shelfPage.id)
    }

    /// The panel closed: next time it opens on the first page.
    func resetToFirstPage() {
        shelfSummoned = false
        pageID = visiblePages[0].id
    }

    // MARK: Edit mode

    /// Non-nil while widgets are being edited in the notch.
    private(set) var editor: CustomizeModel?
    var isEditing: Bool { editor != nil }
    /// Called when edit mode starts or ends (the controller resizes the
    /// window and keeps the panel open).
    @ObservationIgnored var onEditingChange: ((Bool) -> Void)?
    /// Set by the controller: lets the panel take the keyboard (renaming a page).
    @ObservationIgnored var requestKeyboard: (() -> Void)?
    /// Set by the controller: runs a modal panel (Choose… apps) above the
    /// notch without edit mode ending when the click lands outside it.
    @ObservationIgnored var presentModal: ((() -> Void) -> Void)?

    /// Runs `body` (which shows a modal panel) through `presentModal`.
    func runModal(_ body: () -> Void) {
        if let presentModal { presentModal(body) } else { body() }
    }

    /// Starts edit mode on the page on screen (or the page holding `widget`,
    /// selected). The temporary Shelf isn't part of the layout, so editing
    /// from it starts on the first page.
    func beginEditing(selecting widget: WidgetItem.ID? = nil) {
        if let editor {
            if let widget, let owner = layout.layout.page(of: widget) {
                editor.selectPage(owner.id)
                editor.select(widget: widget)
            }
            return
        }
        let session = CustomizeModel(store: layout, page: currentPage.id, widget: widget)
        Theme.Motion.animate(Theme.Motion.flow) { editor = session }
        onEditingChange?(true)
    }

    /// Ends edit mode, staying on the page that was being edited. Pages
    /// left empty (their last widget removed, or added with + and never
    /// filled) are deleted now; if the edited page was one of them, the
    /// notch falls back to the first page.
    func endEditing() {
        guard let editor else { return }
        let edited = editor.page?.id ?? pageID
        Theme.Motion.animate(Theme.Motion.settle) {
            self.editor = nil
            layout.removeEmptyPages()
            let pages = visiblePages
            pageID = pages.contains { $0.id == edited } ? edited : pages[0].id
        }
        onEditingChange?(false)
    }
}

/// The half of Shelf & Clipboard a Large widget shows.
enum ShelfClipboardPane: String, CaseIterable, Hashable, Sendable {
    case files, clipboard

    var title: String {
        switch self {
        case .files: "Files"
        case .clipboard: "Clipboard"
        }
    }

    var symbol: String {
        switch self {
        case .files: "tray.full.fill"
        case .clipboard: "doc.on.clipboard.fill"
        }
    }
}
