import SwiftUI

struct ClipboardView: View {
    let store: ClipboardStore
    let accent: Accent
    /// The latest-transcript card takes 232 pt, so only the Full widget shows it.
    var showsHero = true
    /// Inside Shelf & Clipboard: a smaller empty state that fits half a tile.
    var compact = false
    /// Asks the panel to take keyboard focus (for the search field).
    var requestKeyboard: (() -> Void)? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var filter: ClipboardStore.Filter = .all
    @State private var searching: Bool
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    init(store: ClipboardStore, accent: Accent, showsHero: Bool = true, compact: Bool = false,
         requestKeyboard: (() -> Void)? = nil, startsSearching: Bool = false, startsFilter: ClipboardStore.Filter = .all) {
        self.store = store
        self.accent = accent
        self.showsHero = showsHero
        self.compact = compact
        self.requestKeyboard = requestKeyboard
        _searching = State(initialValue: startsSearching)
        _filter = State(initialValue: startsFilter)
    }

    var body: some View {
        let hero = heroItem
        Group {
            if store.items.isEmpty {
                EmptyClipboard(accent: accent, compact: compact)
                    .flowIn(index: 1)
                    .transition(.liquid(reduceMotion: reduceMotion))
            } else {
                HStack(alignment: .top, spacing: Theme.spacing) {
                    if let hero {
                        TranscriptHero(item: hero, store: store, accent: accent)
                            .frame(width: 232)
                            .flowIn(index: 1)
                            .transition(.liquid(reduceMotion: reduceMotion))
                    }
                    VStack(spacing: 4) {
                        header
                            .frame(height: 20)
                            .flowIn(index: 2)
                        clips(excluding: hero?.id)
                    }
                }
                .transition(.liquid(reduceMotion: reduceMotion))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .liquidAnimation(Theme.Motion.ripple, value: store.items.map(\.id))
        .liquidAnimation(Theme.Motion.gentle, value: filter)
        .onChange(of: store.sources.map(\.key)) { _, keys in
            // An app filter whose last clip went away falls back to All.
            if case .app(let key) = filter, !keys.contains(key) { filter = .all }
        }
        .onChange(of: store.items.contains(where: \.pinned)) { _, any in
            if !any, filter == .pinned { filter = .all }
        }
        .onChange(of: store.items.map(\.kind)) { _, kinds in
            // A kind filter whose last clip went away falls back to All.
            let empty: Bool = switch filter {
            case .text: !kinds.contains(.text)
            case .links: !kinds.contains(.link)
            case .images: !kinds.contains(.image)
            case .files: !kinds.contains(.file)
            default: false
            }
            if empty { filter = .all }
        }
    }

    // MARK: Pieces

    /// The newest transcript of the last day, unless a filter hides it.
    private var heroItem: ClipboardStore.Item? {
        guard showsHero, !isSearching, let latest = store.latestTranscript() else { return nil }
        guard filter == .all || filter == .transcripts || filter.includes(latest) else { return nil }
        return latest
    }

    private var isSearching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    private func visible(excluding heroID: UUID?) -> [ClipboardStore.Item] {
        store.items.filter { item in
            guard item.id != heroID else { return false }
            guard filter.includes(item) else { return false }
            return ClipboardStore.matches(item, query: query)
        }
    }

    @ViewBuilder private func clips(excluding heroID: UUID?) -> some View {
        let shown = visible(excluding: heroID)
        if shown.isEmpty {
            Text(isSearching ? "No matches for “\(query.trimmingCharacters(in: .whitespaces))”"
                 : filter == .transcripts ? "No other transcripts yet" : "Nothing else here yet")
                .font(Theme.caption)
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .card(accent: accent)
                .transition(.opacity)
        } else {
            // The edges fade so a card cut by the panel dissolves rather than ending mid-word.
            EdgeFadeScroll(fade: 24) {
                LazyHStack(spacing: Theme.spacing) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { i, item in
                        ClipChip(item: item, store: store, accent: accent)
                            .flowIn(index: min(i, 8) + 3)
                            .transition(.liquid(reduceMotion: reduceMotion))
                    }
                }
                .padding(.horizontal, 2)
                .padding(.vertical, 2)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            // Clear stays pinned outside the scroller; the chips scroll and fade at both edges.
            EdgeFadeScroll(fade: 14) {
                HStack(spacing: 4) {
                    FilterChip(title: "All", count: store.items.count, selected: filter == .all, accent: accent) {
                        filter = .all
                    }
                    if store.items.contains(where: \.pinned) {
                        FilterChip(title: "Pinned", symbol: "pin.fill", selected: filter == .pinned,
                                   accent: accent) { filter = .pinned }
                    }
                    kindChip(.text, title: "Text", symbol: "doc.text")
                    kindChip(.links, title: "Links", symbol: "link")
                    kindChip(.images, title: "Images", symbol: "photo")
                    kindChip(.files, title: "Files", symbol: "folder")
                    if store.items.contains(where: \.isTranscript) {
                        FilterChip(title: "Transcripts", symbol: "waveform", selected: filter == .transcripts,
                                   accent: accent) { filter = .transcripts }
                    }
                    ForEach(store.sources, id: \.key) { source in
                        FilterChip(title: source.name, source: source, selected: filter == .app(source.key),
                                   accent: accent) { filter = .app(source.key) }
                    }
                }
                .padding(.horizontal, 1)
            }
            .frame(minWidth: 0, maxWidth: .infinity)
            .layoutPriority(0)
            searchControl
            if store.items.contains(where: { !$0.pinned }) {
                Button { Theme.Motion.animate(Theme.Motion.settle) { store.clearUnpinned() } } label: {
                    Text("Clear")
                        .buttonText()
                        .foregroundStyle(Theme.textSecondary)
                }
                .buttonStyle(SurfaceButtonStyle(accent: accent, padding: EdgeInsets(top: 3, leading: 8, bottom: 3, trailing: 8)))
                .fixedSize()
                .layoutPriority(1)
                .transition(.opacity)
                .help("Clear unpinned")
                .accessibilityLabel("Clear unpinned clipboard items")
            }
        }
    }

    /// One content-type chip, shown only while that kind is in the history.
    @ViewBuilder private func kindChip(_ kind: ClipboardStore.Filter, title: String, symbol: String) -> some View {
        if store.items.contains(where: { kind.includes($0) }) {
            FilterChip(title: title, symbol: symbol, selected: filter == kind,
                       accent: accent) { filter = kind }
        }
    }

    /// A magnifier that opens into a small field (so the chips keep fitting).
    /// Esc closes and clears; ⌘F opens it while the panel has the keyboard.
    @ViewBuilder private var searchControl: some View {
        if searching {
            HStack(spacing: 4) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: Theme.buttonIconSize, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
                TextField("Search", text: $query)
                    .textFieldStyle(.plain)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.text)
                    .focused($searchFocused)
                    .onExitCommand(perform: closeSearch)
                    .accessibilityLabel("Search clipboard")
            }
            .padding(.horizontal, 8)
            .frame(width: 120, height: 20)
            .background(Capsule(style: .continuous).fill(accent.hover)
                .overlay(Capsule(style: .continuous).strokeBorder(searchFocused ? accent.accent : Theme.hairline, lineWidth: 1)))
            .transition(.opacity)
            .onAppear { focusSearch() }
        } else {
            Button(action: openSearch) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: Theme.buttonIconSize, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
            }
            .buttonStyle(SurfaceButtonStyle(accent: accent, padding: EdgeInsets(top: 3, leading: 7, bottom: 3, trailing: 7)))
            .keyboardShortcut("f", modifiers: .command)
            .help("Search clipboard (⌘F)")
            .accessibilityLabel("Search clipboard")
        }
    }

    private func openSearch() {
        Theme.Motion.animate(Theme.Motion.ripple) { searching = true }
    }

    private func focusSearch() {
        requestKeyboard?()
        Task { @MainActor in searchFocused = true }
    }

    private func closeSearch() {
        query = ""
        searchFocused = false
        Theme.Motion.animate(Theme.Motion.ripple) { searching = false }
    }
}

// MARK: - Filter chip

private struct FilterChip: View {
    let title: String
    var count: Int? = nil
    var symbol: String? = nil
    var source: SourceApp? = nil
    let selected: Bool
    let accent: Accent
    let action: () -> Void

    var body: some View {
        Button {
            Theme.Motion.animate(Theme.Motion.ripple, action)
        } label: {
            HStack(spacing: 4) {
                if let source {
                    SourceIcon(source: source, size: 11, accent: accent)
                } else if let symbol {
                    Image(systemName: symbol).font(.system(size: Theme.buttonIconSize, weight: .semibold))
                }
                // Truncates rather than wraps: app names can be long.
                Text(title).lineLimit(1)
                if let count {
                    Text("\(count)")
                        .foregroundStyle(selected ? accent.accentText.opacity(0.75) : Theme.textTertiary)
                        .contentTransition(.numericText())
                }
            }
            .font(Theme.button)
            .foregroundStyle(selected ? accent.accentText : Theme.textSecondary)
            .frame(maxWidth: 110)
        }
        .buttonStyle(SurfaceButtonStyle(accent: selected ? accent : nil,
                                        padding: EdgeInsets(top: 3, leading: 8, bottom: 3, trailing: 8)))
        .overlay {
            if selected {
                Capsule(style: .continuous).fill(accent.wash(0.16)).allowsHitTesting(false)
            }
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityLabel("Show \(title)")
    }
}

// MARK: - Latest transcript

/// The newest dictation, front and centre: who dictated it, when, the words,
/// and one-tap Copy / Paste.
private struct TranscriptHero: View {
    let item: ClipboardStore.Item
    let store: ClipboardStore
    let accent: Accent

    @State private var hovering = false
    @State private var feedback: Feedback?

    enum Feedback: Equatable { case copied, pasted, pressPaste }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                SourceIcon(source: item.source, size: 16, accent: accent)
                VStack(alignment: .leading, spacing: 0) {
                    Text(item.source?.name ?? "Dictation")
                        .font(Theme.label)
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    RelativeTime(date: item.date, prefix: "Latest transcript · ")
                }
                Spacer(minLength: 4)
                WaveAccent(accent: accent, active: hovering)
                    .frame(width: 30, height: 14)
            }
            Text(item.text)
                .font(Theme.body)
                .foregroundStyle(Theme.text)
                .lineLimit(3)
                .lineSpacing(1)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .textSelection(.enabled)
            HStack(spacing: 6) {
                Button(action: copy) {
                    Label(feedback == .copied ? "Copied" : "Copy",
                          systemImage: feedback == .copied ? "checkmark" : "doc.on.doc")
                        .buttonText()
                        .foregroundStyle(feedback == .copied ? accent.accentText : Theme.textSecondary)
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(SurfaceButtonStyle(accent: accent, padding: EdgeInsets(top: 4, leading: 9, bottom: 4, trailing: 9)))
                .accessibilityHint("Copies the transcript")

                Button(action: paste) {
                    Label(feedback == .pasted ? "Pasted" : "Paste",
                          systemImage: feedback == .pasted ? "checkmark" : "arrow.down.doc")
                        .buttonText()
                        .foregroundStyle(Theme.base)
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(SurfaceButtonStyle(accent: accent, prominent: true,
                                                padding: EdgeInsets(top: 4, leading: 9, bottom: 4, trailing: 9)))
                .accessibilityHint("Pastes the transcript into the app you were using")

                if feedback == .pressPaste {
                    Text("Copied — press ⌘V")
                        .font(Theme.wingCaption)
                        .foregroundStyle(accent.accentText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .transition(.opacity.combined(with: .offset(x: -4)))
                }
                Spacer(minLength: 0)
                if let target = item.pastedInto, feedback == nil {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.turn.down.right").font(.system(size: 8, weight: .bold))
                        SourceIcon(source: target, size: 11, accent: accent)
                    }
                    .foregroundStyle(Theme.textTertiary)
                    .help("Dictated into \(target.name)")
                    .accessibilityLabel("Dictated into \(target.name)")
                }
            }
        }
        .padding(10)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(alignment: .topLeading) {
            // A soft wash of light where the words begin.
            RadialGradient(colors: [accent.wash(0.16), .clear], center: .topLeading, startRadius: 0, endRadius: 160)
                .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
                .allowsHitTesting(false)
        }
        .card(highlighted: hovering || feedback != nil, accent: accent)
        .onHover { h in Theme.Motion.animate(Theme.Motion.hover) { hovering = h } }
        .contextMenu {
            Button(item.pinned ? "Unpin" : "Pin") { store.togglePin(item) }
            Button("Delete", role: .destructive) { store.delete(item) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Latest transcript from \(item.source?.name ?? "dictation")")
        .id(item.id)
    }

    private func copy() {
        store.copy(item)
        show(.copied)
    }

    private func paste() {
        switch store.paste(item) {
        case .pasted: show(.pasted)
        case .copiedOnly: show(.pressPaste, for: 3)
        }
    }

    private func show(_ f: Feedback, for seconds: Double = 1.4) {
        Theme.Motion.animate(Theme.Motion.ripple) { feedback = f }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            guard feedback == f else { return }
            Theme.Motion.animate(Theme.Motion.gentle) { feedback = nil }
        }
    }
}

/// Seven soft bars, like a voice caught mid-word. Still at rest; they swell a
/// little on hover (one spring, no running timeline).
private struct WaveAccent: View {
    let accent: Accent
    let active: Bool
    private static let rest: [CGFloat] = [0.35, 0.7, 0.5, 1, 0.6, 0.8, 0.4]
    private static let lifted: [CGFloat] = [0.55, 0.9, 0.75, 0.8, 1, 0.6, 0.65]

    var body: some View {
        GeometryReader { geo in
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<7, id: \.self) { i in
                    Capsule(style: .continuous)
                        .fill(LinearGradient(colors: [accent.from, accent.to], startPoint: .bottom, endPoint: .top))
                        .frame(width: 2, height: max(2, geo.size.height * (active ? Self.lifted[i] : Self.rest[i])))
                        .animation(Theme.Motion.adaptive(Theme.Motion.ripple).delay(Double(i) * 0.02), value: active)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .opacity(0.85)
        .accessibilityHidden(true)
    }
}

/// "2 min ago", refreshed twice a minute while visible.
private struct RelativeTime: View {
    let date: Date
    var prefix = ""

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            Text(prefix + Self.describe(date, now: context.date))
                .font(Theme.wingCaption)
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(1)
        }
    }

    static func describe(_ date: Date, now: Date) -> String {
        let seconds = now.timeIntervalSince(date)
        if seconds < 45 { return "just now" }
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f.localizedString(for: date, relativeTo: now)
    }
}

/// A source app's icon, or a quiet glyph when it has none.
private struct SourceIcon: View {
    let source: SourceApp?
    let size: CGFloat
    let accent: Accent

    var body: some View {
        if let icon = AppIconCache.icon(for: source) {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        } else {
            Image(systemName: SpeechApps.isSpeechApp(source) ? "waveform" : "app.dashed")
                .font(.system(size: size * 0.75, weight: .semibold))
                .foregroundStyle(accent.accentText)
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        }
    }
}

// MARK: - Empty state

private struct EmptyClipboard: View {
    let accent: Accent
    var compact = false

    var body: some View {
        VStack(spacing: compact ? 5 : 8) {
            DriftingOrb(systemName: "doc.on.clipboard", accent: accent, size: compact ? 30 : 48)
            VStack(spacing: 2) {
                Text("Nothing copied yet").font(Theme.title)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Text(compact
                     ? "Copy or dictate something and it drifts in here."
                     : "Copy text, links, images or files, or dictate with Wispr Flow, Superwhisper, VoiceInk or Handy, and it drifts in here.")
                    .font(Theme.caption).foregroundStyle(Theme.textTertiary)
                    .multilineTextAlignment(.center)
                    .lineLimit(compact ? 2 : nil)
                    .frame(maxWidth: 420)
            }
            .padding(.horizontal, compact ? 8 : 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .card(accent: accent)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Clip chip

private struct ClipChip: View {
    let item: ClipboardStore.Item
    let store: ClipboardStore
    let accent: Accent

    @State private var hovering = false
    @State private var copied = false

    var body: some View {
        Button(action: recopy) {
            VStack(alignment: .leading, spacing: 6) {
                ClipCardHeader(item: item, store: store, accent: accent, copied: copied, showsActions: hovering)
                content
                Spacer(minLength: 0)
            }
            .padding(Theme.cardPadding)
            // Up to 100 pt tall; shorter under Shelf & Clipboard's switch
            // (the text drops a line rather than spill).
            .frame(width: 152, alignment: .topLeading)
            .frame(minHeight: 64, maxHeight: 100, alignment: .topLeading)
            .card(highlighted: copied || hovering, accent: accent)
            .scaleEffect(hovering ? 1.015 : 1)
        }
        .buttonStyle(PressableStyle())
        .onHover { h in Theme.Motion.animate(Theme.Motion.hover) { hovering = h } }
        .contextMenu {
            if item.kind == .text || item.kind == .link {
                Button("Paste") { _ = store.paste(item) }
            }
            if ClipboardAIAction.isOffered(for: item.kind) {
                Menu("Ask AI") { ClipAIMenuItems(item: item, store: store) }
            }
            if item.kind == .image, item.ocrText != nil {
                Button("Copy Text") { store.copyRecognizedText(item) }
            }
            Button(item.pinned ? "Unpin" : "Pin") { store.togglePin(item) }
            Button("Delete", role: .destructive) { store.delete(item) }
        }
        .help(item.source.map { "From \($0.name)" } ?? "")
        .accessibilityLabel("\(item.displayLabel): \(item.text.prefix(80))\(item.pinned ? ", pinned" : "")")
        .accessibilityHint("Copies this item again")
        .clipActions(item, store: store)
    }

    @ViewBuilder private var content: some View {
        switch item.kind {
        case .image:
            if let t = item.thumbnail {
                Image(nsImage: t).resizable().aspectRatio(contentMode: .fill)
                    .frame(maxWidth: .infinity, maxHeight: 54)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous))
            }
        case .file:
            let first = (item.text.split(separator: "\n").first.map(String.init) ?? "")
            let name = (first as NSString).lastPathComponent
            let n = item.text.split(separator: "\n").count
            Text(n > 1 ? "\(name) +\(n - 1)" : name)
                .font(Theme.body).foregroundStyle(Theme.text).lineLimit(3)
        case .link:
            Text(item.text).font(Theme.body).foregroundStyle(accent.accentText)
                .lineLimit(3).truncationMode(.middle)
        case .text:
            Text(item.text).font(Theme.body).foregroundStyle(Theme.text).lineLimit(3)
        }
    }

    private func recopy() {
        store.copy(item)
        Theme.Motion.animate(Theme.Motion.ripple) { copied = true }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.2))
            Theme.Motion.animate(Theme.Motion.gentle) { copied = false }
        }
    }
}

// MARK: - Strip

/// The Clipboard in one row (Wide) or one column (Tall): the newest clips,
/// one line each in a sideways strip, or two lines each in a list under a
/// count and Clear. Click a clip to copy it again; its context menu pins,
/// deletes or asks AI. The filters and the search stay with Large and up.
struct ClipboardStrip: View {
    let store: ClipboardStore
    let accent: Accent
    /// Tall: a list, newest first, under a count and Clear.
    let vertical: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if store.items.isEmpty {
                empty
                    .transition(.liquid(reduceMotion: reduceMotion))
            } else if vertical {
                VStack(alignment: .leading, spacing: 5) {
                    header
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(spacing: 5) {
                            ForEach(store.items) { item in
                                MiniClip(item: item, store: store, accent: accent, lines: 2)
                                    .transition(.liquid(reduceMotion: reduceMotion))
                            }
                        }
                    }
                    .mask {
                        LinearGradient(stops: [.init(color: .black, location: 0.85), .init(color: .clear, location: 1)],
                                       startPoint: .top, endPoint: .bottom)
                    }
                }
                .transition(.liquid(reduceMotion: reduceMotion))
            } else {
                EdgeFadeScroll(fade: 20) {
                    LazyHStack(spacing: Theme.spacing) {
                        ForEach(store.items) { item in
                            MiniClip(item: item, store: store, accent: accent, lines: 1)
                                .frame(width: 150)
                                .transition(.liquid(reduceMotion: reduceMotion))
                        }
                    }
                }
                .transition(.liquid(reduceMotion: reduceMotion))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .liquidAnimation(Theme.Motion.ripple, value: store.items.map(\.id))
    }

    /// How many, and Clear (unpinned) when there is something to clear.
    private var header: some View {
        HStack(spacing: 6) {
            Text("\(store.items.count) \(store.items.count == 1 ? "clip" : "clips")")
                .font(Theme.label)
                .foregroundStyle(Theme.textTertiary)
                .contentTransition(.numericText())
            Spacer(minLength: 4)
            if store.items.contains(where: { !$0.pinned }) {
                Button { Theme.Motion.animate(Theme.Motion.settle) { store.clearUnpinned() } } label: {
                    Text("Clear").buttonText().foregroundStyle(Theme.textSecondary)
                }
                .buttonStyle(SurfaceButtonStyle(accent: accent, padding: EdgeInsets(top: 2, leading: 8, bottom: 2, trailing: 8)))
                .help("Clear unpinned")
                .accessibilityLabel("Clear unpinned clipboard items")
            }
        }
        .padding(.horizontal, 4)
        .frame(height: 18)
    }

    /// The emblem beside (Wide) or over (Tall) what will appear here.
    private var empty: some View {
        let title = Text("Nothing copied yet")
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.85)
        return Group {
            if vertical {
                VStack(spacing: 5) {
                    DriftingOrb(systemName: "doc.on.clipboard", accent: accent, size: 34)
                    title
                    Text("Copies drift in here.")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.textTertiary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                }
                .padding(.horizontal, 10)
            } else {
                HStack(spacing: 10) {
                    DriftingOrb(systemName: "doc.on.clipboard", accent: accent, size: 30)
                    VStack(alignment: .leading, spacing: 1) {
                        title
                        ViewThatFits(in: .horizontal) {
                            Text("Copy something and it drifts in here.")
                            Text("Copies drift in here.")
                        }
                        .font(Theme.caption)
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .card(accent: accent)
        .accessibilityElement(children: .combine)
    }
}

/// A clip in a strip or a list: where it came from over one or two lines of
/// it (a thumbnail for an image). Click copies it again.
private struct MiniClip: View {
    let item: ClipboardStore.Item
    let store: ClipboardStore
    let accent: Accent
    let lines: Int

    @State private var hovering = false
    @State private var copied = false

    var body: some View {
        Button(action: recopy) {
            VStack(alignment: .leading, spacing: 3) {
                ClipCardHeader(item: item, store: store, accent: accent, copied: copied, showsActions: hovering,
                               iconSize: 11)
                content
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            // A strip's card is the row's height: the clip sits in its middle.
            .frame(maxWidth: .infinity, maxHeight: lines == 1 ? .infinity : nil, alignment: lines == 1 ? .leading : .topLeading)
            .card(highlighted: copied || hovering, accent: accent)
        }
        .buttonStyle(PressableStyle(scale: 0.97))
        .onHover { h in Theme.Motion.animate(Theme.Motion.hover) { hovering = h } }
        .contextMenu {
            if item.kind == .text || item.kind == .link {
                Button("Paste") { _ = store.paste(item) }
            }
            if ClipboardAIAction.isOffered(for: item.kind) {
                Menu("Ask AI") { ClipAIMenuItems(item: item, store: store) }
            }
            if item.kind == .image, item.ocrText != nil {
                Button("Copy Text") { store.copyRecognizedText(item) }
            }
            Button(item.pinned ? "Unpin" : "Pin") { store.togglePin(item) }
            Button("Delete", role: .destructive) { store.delete(item) }
        }
        .help(item.source.map { "From \($0.name)" } ?? "Click to copy again")
        .accessibilityLabel("\(item.displayLabel): \(item.text.prefix(80))\(item.pinned ? ", pinned" : "")")
        .accessibilityHint("Copies this item again")
        .clipActions(item, store: store)
    }

    @ViewBuilder private var content: some View {
        if item.kind == .image, let t = item.thumbnail {
            Image(nsImage: t).resizable().aspectRatio(contentMode: .fill)
                .frame(maxWidth: .infinity)
                .frame(height: lines == 1 ? 15 : 28)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        } else {
            Text(item.previewText)
                .font(.system(size: 11.5))
                .foregroundStyle(item.kind == .link ? accent.accentText : Theme.text)
                .lineLimit(lines)
                .truncationMode(item.kind == .link ? .middle : .tail)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func recopy() {
        store.copy(item)
        Theme.Motion.animate(Theme.Motion.ripple) { copied = true }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.2))
            Theme.Motion.animate(Theme.Motion.gentle) { copied = false }
        }
    }
}

private extension ClipboardStore.Item {
    /// The app it came from when known, else its kind.
    var displayLabel: String {
        if let source { return source.name }
        switch kind {
        case .text: return "Text"
        case .link: return "Link"
        case .image: return "Image"
        case .file: return "File"
        }
    }

    var kindSymbol: String {
        switch kind {
        case .text: "text.alignleft"
        case .link: "link"
        case .image: "photo"
        case .file: "doc"
        }
    }

    /// One short line of it: a file's name (+ how many more), else the text.
    var previewText: String {
        guard kind == .file else { return text.replacingOccurrences(of: "\n", with: " ") }
        let paths = text.split(separator: "\n")
        let name = ((paths.first.map(String.init) ?? "") as NSString).lastPathComponent
        return paths.count > 1 ? "\(name) +\(paths.count - 1)" : name
    }
}

// MARK: - Card header

/// A clip card's top line: the app it came from (or its kind) and its
/// badges; while the card is hovered, or one of them has the keyboard,
/// Ask AI, Pin and Delete in a small trailing capsule instead of the
/// badges. The capsule takes its own room in the row, so the name
/// truncates before it rather than running under it, at any card width.
/// VoiceOver reaches the same three as the card's actions.
struct ClipCardHeader: View {
    /// The narrowest header (a clip in the Tall list) and the widest (a
    /// clip in the Wide strip); the Shelf page's cards sit between.
    nonisolated static let narrowestCard: CGFloat = 112
    nonisolated static let widestCard: CGFloat = 130

    let item: ClipboardStore.Item
    let store: ClipboardStore
    let accent: Accent
    let copied: Bool
    /// The card is hovered.
    let showsActions: Bool
    var iconSize: CGFloat = 12

    @FocusState private var focused: Bool

    var body: some View {
        let shown = showsActions || focused
        let name = copied ? "Copied" : item.displayLabel
        // No stack spacing: hidden, the capsule must not leave a gap.
        HStack(spacing: 0) {
            Group {
                if item.source != nil {
                    SourceIcon(source: item.source, size: iconSize, accent: accent)
                } else {
                    Image(systemName: item.kindSymbol)
                        .font(.system(size: iconSize - 2, weight: .semibold))
                        .foregroundStyle(accent.accentText)
                }
            }
            .padding(.trailing, 5)
            Text(name)
                .font(Theme.label)
                .foregroundStyle(copied ? accent.accentText : Theme.textTertiary)
                .lineLimit(1)
                .truncationMode(.tail)
                .part(name)
            Spacer(minLength: 4)
            if !shown {
                badges.transition(.opacity)
            }
            actions
                .fixedSize()
                // Hidden, it keeps no room (the name gets the whole row) but
                // stays in the tree so Tab can still land on it.
                .frame(width: shown ? nil : 0, alignment: .trailing)
                .opacity(shown ? 1 : 0)
                .allowsHitTesting(shown)
                .accessibilityHidden(!shown)
        }
        .frame(height: 14)
        .liquidAnimation(Theme.Motion.hover, value: shown)
    }

    /// Transcript, has-text and pinned marks.
    @ViewBuilder private var badges: some View {
        HStack(spacing: 4) {
            if item.isTranscript {
                Image(systemName: "waveform").font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(accent.accentText)
            }
            if item.kind == .image, item.ocrText != nil {
                Text("Aa").font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(accent.accentText)
                    .help("Has text you can copy")
                    .accessibilityLabel("Contains text")
            }
            if item.pinned {
                Image(systemName: "pin.fill").font(.system(size: 8.5))
                    .foregroundStyle(accent.accentText)
                    .accessibilityLabel("Pinned")
            }
        }
    }

    /// Ask AI (text and links), Pin and Delete on a soft capsule.
    private var actions: some View {
        HStack(spacing: 0) {
            if ClipboardAIAction.isOffered(for: item.kind) {
                Menu {
                    ClipAIMenuItems(item: item, store: store)
                } label: {
                    Image(systemName: "sparkles")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(accent.accentText)
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .focused($focused)
                .help("Ask AI about this text")
                .accessibilityLabel("Ask AI about this text")
                .part("Ask AI about this text")
            }
            HeaderGlyph(systemName: item.pinned ? "pin.slash" : "pin", label: item.pinned ? "Unpin" : "Pin",
                        tint: item.pinned ? accent.accentText : Theme.textSecondary) {
                Theme.Motion.animate(Theme.Motion.ripple) { store.togglePin(item) }
            }
            .focused($focused)
            .part(item.pinned ? "Unpin" : "Pin")
            HeaderGlyph(systemName: "xmark", label: "Delete", tint: Theme.textSecondary) {
                Theme.Motion.animate(Theme.Motion.ripple) { store.delete(item) }
            }
            .focused($focused)
            .part("Delete")
        }
        .padding(.horizontal, 1)
        .background {
            Capsule(style: .continuous)
                .fill(accent.hover)
                .overlay(Capsule(style: .continuous).strokeBorder(accent.hairline, lineWidth: 1))
        }
    }

    /// Where the name and each button sit, by label, for anyone laying out
    /// around them (and for the tests that keep them apart).
    struct PartFrames: PreferenceKey {
        static let defaultValue: [String: Anchor<CGRect>] = [:]
        static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
            value.merge(nextValue()) { $1 }
        }
    }
}

/// A small glyph in a card header's capsule, lit while hovered.
private struct HeaderGlyph: View {
    let systemName: String
    let label: String
    let tint: Color
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(hovering ? Theme.text : tint)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 18, height: 18)
                .background(Circle().fill(Theme.hover).frame(width: 16, height: 16).opacity(hovering ? 1 : 0))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .onHover { h in Theme.Motion.animate(Theme.Motion.hover) { hovering = h } }
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Summarize, Explain, Translate, Fix Grammar and Ask…, each opening the pill.
struct ClipAIMenuItems: View {
    let item: ClipboardStore.Item
    let store: ClipboardStore

    var body: some View {
        ForEach(ClipboardAIAction.menuActions, id: \.title) { action in
            Button(action.title) { store.onAskAI?(item.text, action) }
        }
        Divider()
        Button("Ask…") { store.onAskAI?(item.text, nil) }
    }
}

extension View {
    /// The pin, delete and AI actions a clip card offers VoiceOver.
    func clipActions(_ item: ClipboardStore.Item, store: ClipboardStore) -> some View {
        accessibilityAction(named: item.pinned ? "Unpin" : "Pin") { store.togglePin(item) }
            .accessibilityAction(named: "Delete") { store.delete(item) }
            .accessibilityActions {
                if ClipboardAIAction.isOffered(for: item.kind) {
                    ForEach(ClipboardAIAction.menuActions, id: \.title) { action in
                        Button("Ask AI: \(action.title)") { store.onAskAI?(item.text, action) }
                    }
                }
            }
    }
}

private extension View {
    func part(_ label: String) -> some View {
        anchorPreference(key: ClipCardHeader.PartFrames.self, value: .bounds) { [label: $0] }
    }
}
