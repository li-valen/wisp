/// Cuts a streamed reply into whole sentences, so speech can start before the reply is complete.
///
/// Text from the first "[" on waits until `finish()`, where the point tag is removed. The way the text was split into
/// pieces never changes the result.
public struct SpeechChunker: Sendable {
    private let pending: String

    public init() {
        self.init(pending: "")
    }

    private init(pending: String) {
        self.pending = pending
    }

    /// Returns the chunker to use for the next piece, and the sentences that are now complete.
    public func appending(_ text: String) -> (SpeechChunker, [String]) {
        let all = pending + text
        let bracket = all.unicodeScalars.firstIndex(of: "[")
        let open = all[..<(bracket ?? all.endIndex)]
        let split = SentenceSplitter.split(open, isEndKnown: bracket != nil)
        return (SpeechChunker(pending: String(all[split.rest...])), split.sentences)
    }

    /// Returns everything not yet emitted, without tags.
    public func finish() -> [String] {
        let spoken = PointTagParser.parse(pending).spoken
        let split = SentenceSplitter.split(spoken[...], isEndKnown: true)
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

    /// `isEndKnown` is true when nothing more can be added to `text`, so punctuation at its end counts.
    static func split(_ text: Substring, isEndKnown: Bool) -> (sentences: [String], rest: String.Index) {
        var sentences: [String] = []
        var start = text.startIndex
        var index = text.startIndex
        while index < text.endIndex {
            guard text[index].isNewline || text[index].endsSentence else {
                index = text.index(after: index)
                continue
            }
            let end = endOfMarks(in: text, from: index)
            if isBoundary(in: text[start...], from: index, to: end, isEndKnown: isEndKnown) {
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
