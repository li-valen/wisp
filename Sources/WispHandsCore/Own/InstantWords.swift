// The sentences, their amounts and which of them only count in a browser come from Freefall's instant.py, and the words that stop from its
// utterance.py (MIT, see THIRD_PARTY.md).
import Foundation

/// Recognizes the short commands that need no Claude: "scroll down a bit", "next tab", "press command T", "click", "again", "stop".
///
/// It has to be the whole sentence, apart from words such as "please". Anything more is for Claude, and so is whatever stands in quotes: that is
/// something to write or to look for. Hand it the person's own words, never text from a screen or an answer.
public enum InstantWords {
    public static func wish(in sentence: String) -> InstantWish? {
        guard let words = plainWords(in: sentence) else { return nil }
        for rule in quick + others { if let wish = wish(in: ending(words), by: rule) { return wish } }
        return SpokenChord.reading(of: ending(spelledWords(in: sentence))).chord.map { .key($0) }
    }

    /// Whether a sentence that is still being said is a command, or can become one with more words. Yes when in doubt.
    public static func mayBecomeWish(_ soFar: String) -> Bool {
        guard let words = plainWords(in: soFar) else { return false }
        if words.isEmpty || InstantLists.before.goOn(after: words) || wish(in: soFar) != nil { return true }
        // "For me" ends a command: "do it for me" does not become "do it again".
        let mayGoOn = (quick + others).contains { rule in
            var reader = PhraseReader(words)
            _ = rule(&reader)
            return reader.mayGoOn
        }
        return mayGoOn || SpokenChord.reading(of: spelledWords(in: soFar)).mayGoOn || isThanking(after: words)
    }

    /// Whether it is a command that no further word would turn into something else, so that nobody has to wait long for one. Not "go back", which may
    /// go on with "to the inbox".
    public static func isComplete(_ sentence: String) -> Bool {
        guard let words = plainWords(in: sentence) else { return false }
        return quick.contains { wish(in: ending(words), by: $0) != nil }
    }

    // MARK: - Reading

    typealias Rule = @Sendable (inout PhraseReader) -> InstantWish?

    private static let quick: [Rule] = [stop, again, tabOrZoom, scroll]
    private static let others: [Rule] = [shortcut, click]

    private static func wish(in words: ArraySlice<String>, by rule: Rule) -> InstantWish? {
        var reader = PhraseReader(words)
        guard let wish = rule(&reader), reader.isAtEnd else { return nil }
        return wish
    }

    /// "Undo that for", which can only go on with "me".
    private static func isThanking(after words: ArraySlice<String>) -> Bool {
        InstantLists.after.contains { phrase in
            (1 ..< max(phrase.count, 1)).contains { length in
                guard words.count > length, words.suffix(length).elementsEqual(phrase.prefix(length)) else { return false }
                return (quick + others).contains { wish(in: words.dropLast(length), by: $0) != nil }
            }
        }
    }

    // MARK: - The words of a sentence

    private static let quotes = Set("\"“”„«»‘")
    private static let mayAsk: Set<String> = ["can", "could", "would", "will"]

    /// No command is longer, and most questions are.
    private static let longestCommand = 100

    /// In small letters, without accents, punctuation and what is only polite before a command. Nil for a question, and for something in quotes.
    private static func plainWords(in sentence: String) -> ArraySlice<String>? {
        guard sentence.utf16.count <= longestCommand, !isQuoted(sentence) else { return nil }
        let words = plain(sentence)
        // "Can you scroll down?" asks for it, and "Back?" asks what that is.
        if sentence.contains("?"), !words.contains(where: mayAsk.contains) { return nil }
        return beginning(words)
    }

    static func plain(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .filter { !"'’".contains($0) }.split { !$0.isLetter && !$0.isNumber && !isMark($0) }.map(String.init)
    }

    /// Hindi and Arabic write some vowels as marks, which are neither letters nor numbers when they stand alone.
    private static func isMark(_ character: Character) -> Bool { character.unicodeScalars.allSatisfy(\.properties.isDiacritic) && !character.isASCII }

    private static func isQuoted(_ sentence: String) -> Bool {
        sentence.contains(where: quotes.contains) || sentence.hasPrefix("'") || sentence.contains(" '")
    }

    /// As they were written, because "cmd+." and "cmd+t" say more than words. Only the end of the sentence is cut off.
    private static func spelledWords(in sentence: String) -> ArraySlice<String> {
        guard !isQuoted(sentence), !sentence.contains("?") || mayAsk.contains(plain(sentence).first ?? "") else { return [] }
        return beginning(sentence.lowercased().split(whereSeparator: \.isWhitespace).map { word in
            guard let last = word.last, ".,!?".contains(last), word.dropLast().last.map({ $0.isLetter || $0.isNumber }) ?? false else { return String(word) }
            return String(word.dropLast())
        })
    }

    /// Without what changes nothing before a command.
    private static func beginning(_ words: [String]) -> ArraySlice<String> {
        var rest = words[...]
        while let (_, length) = InstantLists.before.next(in: rest) { rest = rest.dropFirst(length) }
        return rest
    }

    /// Without what changes nothing behind one.
    private static func ending(_ words: ArraySlice<String>) -> ArraySlice<String> {
        var rest = words
        while let length = InstantLists.after.first(where: { rest.count > $0.count && rest.suffix($0.count).elementsEqual($0) })?.count {
            rest = rest.dropLast(length)
        }
        return rest
    }

    // MARK: - Rules

    @Sendable private static func stop(_ reader: inout PhraseReader) -> InstantWish? {
        guard let word = reader.take(InstantLists.stop) else { return nil }
        // "Stop, stop!"
        while !reader.isAtEnd, reader.take(InstantLists.stop) == word {}
        return .stop
    }

    @Sendable private static func again(_ reader: inout PhraseReader) -> InstantWish? { reader.take(InstantLists.again).map { .again($0) } }
    @Sendable private static func shortcut(_ reader: inout PhraseReader) -> InstantWish? { reader.take(InstantLists.shortcuts) }
    @Sendable private static func click(_ reader: inout PhraseReader) -> InstantWish? { reader.take(InstantLists.clicks) }

    @Sendable private static func tabOrZoom(_ reader: inout PhraseReader) -> InstantWish? {
        if let tab = reader.take(InstantLists.tabs) { return .key(tab) }
        guard let zoom = reader.take(InstantLists.zooms) else { return nil }
        return .key(zoom, times: reader.take(InstantLists.zoomAmounts) ?? 1)
    }

    @Sendable private static func scroll(_ reader: inout PhraseReader) -> InstantWish? {
        if let direction = allTheWay(&reader) { return .scroll(direction, .allTheWay) }
        if let direction = reader.take(InstantLists.pageKeys) { return .scroll(direction, .pages(1)) }
        // "Go down" alone can mean many things.
        let isScroll = reader.take(InstantLists.moving) ?? false
        let before = amount(&reader)
        guard let direction = reader.take(InstantLists.directions) else { return nil }
        let amount = before ?? amount(&reader)
        guard isScroll || amount != nil else { return nil }
        return .scroll(direction, amount ?? .usual)
    }

    /// "To the top", "go back to the very top of the page", "scroll all the way down".
    private static func allTheWay(_ reader: inout PhraseReader) -> ScrollDirection? {
        let start = reader
        _ = reader.take(InstantLists.goingFar)
        let isAll = reader.take(InstantLists.allTheWay) ?? false
        _ = reader.take(InstantLists.back)
        let direction = reader.take(InstantLists.ways)
        if let end = reader.take(InstantLists.ends) {
            _ = reader.take(InstantLists.ofWhat)
            return end
        }
        if isAll, let direction { return direction }
        reader.goBack(to: start)
        return nil
    }

    /// "A bit", "by 8", "two full pages".
    private static func amount(_ reader: inout PhraseReader) -> ScrollAmount? {
        let start = reader
        _ = reader.take(InstantLists.by)
        if let amount = reader.take(InstantLists.amounts) ?? counted(&reader) { return amount }
        reader.goBack(to: start)
        return nil
    }

    private static func counted(_ reader: inout PhraseReader) -> ScrollAmount? {
        let isArticle = reader.take(InstantLists.article) ?? false
        guard let number = isArticle ? 1 : reader.take(InstantLists.numbers) ?? reader.takeDigits() else { return nil }
        let unit = reader.take(InstantLists.units)
        // "Scroll down a" is not finished.
        guard !isArticle || unit == .page else { return nil }
        switch unit {
        case .page: return InstantLists.mostPages.contains(number) ? .pages(Double(number)) : nil
        case .line: return LineLimits.scrollSteps.contains(number) ? .steps(max(1, number / InstantLists.linesPerStep)) : nil
        case .time, .step, nil:
            let steps = number.multipliedReportingOverflow(by: unit == .time ? LineLimits.usualScroll : 1).partialValue
            return LineLimits.scrollSteps.contains(steps) ? .steps(steps) : nil
        }
    }
}
