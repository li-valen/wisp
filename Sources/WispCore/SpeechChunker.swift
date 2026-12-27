/// Cuts a streamed reply into whole sentences, so speech can start before the reply is complete.
///
/// The very first piece may be shorter: it ends at the first comma, semicolon or colon that has enough words before it, so
/// the voice does not wait for the whole first sentence.
///
/// Text from the first "[" on waits until `finish()`, where the point tag is removed. The way the text was split into
/// pieces never changes the result.
public struct SpeechChunker: Sendable {
    private let pending: String
    /// Whether nothing was handed out yet.
    private let isAtStart: Bool

    public init() {
        self.init(pending: "", isAtStart: true)
    }

    private init(pending: String, isAtStart: Bool) {
        self.pending = pending
        self.isAtStart = isAtStart
    }

    /// Returns the chunker to use for the next piece, and the sentences that are now complete.
    public func appending(_ text: String) -> (SpeechChunker, [String]) {
        let all = pending + text
        let bracket = all.unicodeScalars.firstIndex(of: "[")
        let open = all[..<(bracket ?? all.endIndex)]
        let split = SentenceSplitter.split(open, isEndKnown: bracket != nil, startsWithClause: isAtStart)
        let next = SpeechChunker(pending: String(all[split.rest...]), isAtStart: isAtStart && split.sentences.isEmpty)
        return (next, split.sentences)
    }

    /// Returns everything not yet emitted, without tags.
    public func finish() -> [String] {
        let spoken = PointTagParser.parse(pending).spoken
        let split = SentenceSplitter.split(spoken[...], isEndKnown: true, startsWithClause: isAtStart)
        return split.sentences + SentenceSplitter.speakable(spoken[split.rest...])
    }
}

/// Finds sentence ends. When in doubt it does not split: two sentences spoken together sound better than a pause
/// after "Dr.".
private enum SentenceSplitter {
    private static let closers = "\"')]}*_`\u{2019}\u{201D}\u{00BB}\u{300D}\u{300F}\u{FF09}"
    private static let openers = "\"'([{*_`\u{2018}\u{201C}\u{00AB}\u{300C}\u{300E}\u{FF08}"
    private static let abbreviations: Set<String> = [
        "mr", "mrs", "ms", "dr", "prof", "sr", "jr", "st", "vs", "etc", "approx", "dept", "inc", "ltd", "corp",
    ]
    private static let longestListMarker = 2
    /// Fewer words would sound chopped off, and would be over before the rest of the sentence is here.
    private static let shortestClause = 4
    /// The same for scripts that put no spaces between words.
    private static let shortestClauseInLetters = 8

    /// `isEndKnown` is true when nothing more can be added to `text`, so punctuation at its end counts. With
    /// `startsWithClause` the first piece may end at a comma.
    static func split(
        _ text: Substring, isEndKnown: Bool, startsWithClause: Bool
    ) -> (sentences: [String], rest: String.Index) {
        var sentences: [String] = []
        var start = text.startIndex
        var index = text.startIndex
        while index < text.endIndex {
            let mark = text[index]
            let mayBeClause = startsWithClause && sentences.isEmpty && mark.endsClause
            guard mark.isNewline || mark.endsSentence || mayBeClause else {
                index = text.index(after: index)
                continue
            }
            let end = endOfMarks(in: text, from: index)
            let isEnd = mayBeClause
                ? isClause(text[start..<index], followedBy: text[end...], mark: mark)
                : isBoundary(in: text[start...], from: index, to: end, isEndKnown: isEndKnown)
            if isEnd {
                sentences += speakable(text[start..<end])
                start = end
            }
            index = end
        }
        return (sentences, start)
    }

    static func speakable(_ text: Substring) -> [String] {
        guard text.hasLettersOrDigits, let first = text.firstIndex(where: { !$0.isWhitespace }),
              let last = text.lastIndex(where: { !$0.isWhitespace }) else { return [] }
        return [String(text[first...last])]
    }

    /// Skips a run such as `?!`, `...` or `."`. A line break stands alone.
    private static func endOfMarks(in text: Substring, from index: String.Index) -> String.Index {
        let next = text.index(after: index)
        if text[index].isNewline { return next }
        return text[next...].firstIndex { !$0.endsSentence && !closers.contains($0) } ?? text.endIndex
    }

    /// The mark has to be followed by a gap, so "1,964" and "9:45" stay whole. At the end of the text that is not known yet.
    private static func isClause(_ words: Substring, followedBy next: Substring, mark: Character) -> Bool {
        guard let following = next.first else { return false }
        if mark.isFullWidthPause { return words.count { $0.isLetter || $0.isNumber } >= shortestClauseInLetters }
        guard following.isWhitespace else { return false }
        return words.split(whereSeparator: \.isWhitespace).count { $0.hasLettersOrDigits } >= shortestClause
    }

    private static func isBoundary(
        in sentence: Substring, from mark: String.Index, to end: String.Index, isEndKnown: Bool
    ) -> Bool {
        if sentence[mark].isNewline { return true }
        guard end < sentence.endIndex || isEndKnown else { return false }
        let marks = sentence[mark..<end]
        let isFollowedByGap = end == sentence.endIndex || sentence[end].isWhitespace
        guard isFollowedByGap || marks.contains(where: \.isFullWidthStop) else { return false }
        return marks != "." || !isPeriodInsideSentence(sentence[..<mark])
    }

    /// True for "Dr", "e.g", "J", and for a list number such as "2" that opens the sentence.
    private static func isPeriodInsideSentence(_ before: Substring) -> Bool {
        let wordStart = before.lastIndex(where: \.isWhitespace).map(before.index(after:)) ?? before.startIndex
        let word = before[wordStart...].drop { openers.contains($0) }
        guard !word.isEmpty else { return false }
        if abbreviations.contains(word.lowercased()) { return true }
        if word.split(separator: ".").allSatisfy({ $0.count == 1 && $0.first?.isLetter == true }) { return true }
        let isFirstWord = before[..<wordStart].allSatisfy(\.isWhitespace)
        return isFirstWord && word.count <= longestListMarker && word.allSatisfy(\.isNumber)
    }
}
