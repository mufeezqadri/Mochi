import Foundation

/// Reveals a streaming answer word by word. The brain sends the whole answer
/// so far each time it grows; words then appear one every 25ms, faster when
/// a lot arrives at once, so whatever is known is always on show within
/// 1.2s. Pure: every question about it takes the time.
struct StreamReveal: Equatable {
    /// The cadence for a normal trickle of words.
    static let wordInterval: TimeInterval = 0.025
    /// The longest a backlog takes to appear.
    static let maxCatchUp: TimeInterval = 1.2

    /// Everything the brain has sent so far.
    private(set) var text = ""
    /// Where each word of `text` ends.
    private var wordEnds: [String.Index] = []
    private var anchorTime = Date.distantPast
    /// Words shown at `anchorTime` (fractional between words).
    private var anchorCount = 0.0
    private var interval = StreamReveal.wordInterval
    /// When everything sent so far will be on show.
    private(set) var finish = Date.distantPast

    init() {}

    /// Already on show in full (a finished answer, shown again).
    init(showing text: String) {
        self.text = text
        wordEnds = Self.wordEnds(in: text)
        anchorCount = Double(wordEnds.count)
    }

    /// The answer so far is now `newText`.
    mutating func update(to newText: String, at now: Date) {
        guard newText != text else { return }
        let shown = Double(visibleWords(at: now))
        let ends = Self.wordEnds(in: newText)
        // Words already on show stay, as long as the new text still starts with them.
        let common = Self.endOfCommonPrefix(text, newText)
        let kept = Double(ends.prefix { $0 <= common }.count)
        text = newText
        wordEnds = ends
        anchorTime = now
        anchorCount = min(shown, kept)
        let backlog = Double(ends.count) - anchorCount
        interval = backlog > 0 ? min(Self.wordInterval, Self.maxCatchUp / backlog) : Self.wordInterval
        finish = now.addingTimeInterval(max(backlog, 0) * interval)
    }

    /// How many words are on show at `now`.
    func visibleWords(at now: Date) -> Int {
        let elapsed = max(now.timeIntervalSince(anchorTime), 0)
        // A little slack (a thousandth of a word), so a word due exactly now
        // isn't lost to rounding: today's dates only carry about 0.1µs.
        let count = anchorCount + elapsed / interval + 1e-3
        return min(Int(count.rounded(.down)), wordEnds.count)
    }

    /// The text on show at `now`: whole words, with the text's own spacing.
    func visibleText(at now: Date) -> String {
        let count = visibleWords(at: now)
        guard count > 0 else { return "" }
        return count == wordEnds.count ? text : String(text[..<wordEnds[count - 1]])
    }

    func isComplete(at now: Date) -> Bool {
        visibleWords(at: now) == wordEnds.count
    }

    /// Where, in `new`, it stops matching `old`.
    private static func endOfCommonPrefix(_ old: String, _ new: String) -> String.Index {
        var a = old.startIndex, b = new.startIndex
        while a < old.endIndex, b < new.endIndex, old[a] == new[b] {
            a = old.index(after: a)
            b = new.index(after: b)
        }
        return b
    }

    private static func wordEnds(in text: String) -> [String.Index] {
        var ends: [String.Index] = []
        var inWord = false
        var index = text.startIndex
        while index < text.endIndex {
            let isSpace = text[index].isWhitespace
            if isSpace, inWord { ends.append(index) }
            inWord = !isSpace
            index = text.index(after: index)
        }
        if inWord { ends.append(text.endIndex) }
        return ends
    }
}
