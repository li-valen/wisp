// The sentences, their amounts and which of them only count in a browser come from Freefall's instant.py, and the words that stop from its
// utterance.py (MIT, see THIRD_PARTY.md).
import Foundation

/// Recognizes the short commands that need no Claude: "scroll down a bit", "next tab", "press command T", "click", "again", "stop".
///
/// It has to be the whole sentence, apart from words such as "please". Anything more is for Claude, and so is whatever stands in quotes: that is
/// something to write or to look for. Hand it the person's own words, never text from a screen or an answer.
public enum InstantWords {
    public static func wish(in sentence: String) -> InstantWish? {
        plainWords(in: sentence).flatMap { wish(in: $0, spelled: spelledWords(in: sentence)) }
    }

    /// Whether a sentence that is still being said is a command, or can become one with more words. Yes when in doubt.
    public static func mayBecomeWish(_ soFar: String) -> Bool {
        guard let words = plainWords(in: soFar) else { return false }
        let spelled = spelledWords(in: soFar)
        if words.isEmpty || InstantLists.before.goOn(after: words) || wish(in: words, spelled: spelled) != nil { return true }
        // "For me" ends a command: "do it for me" does not become "do it again".
        let mayGoOn = (quick + others).contains { rule in
            var reader = PhraseReader(words)
            _ = rule(&reader)
            return reader.mayGoOn
        }
        return mayGoOn || SpokenChord.reading(of: spelled).mayGoOn || isThanking(after: words, spelled: spelled)
    }

    /// Whether it is a command that no further word would turn into something else, so that nobody has to wait long for one. Not "go back", which may
    /// go on with "to the inbox".
    public static func isComplete(_ sentence: String) -> Bool {
        guard let words = plainWords(in: sentence) else { return false }
        return quick.contains { wish(in: ending(words), by: $0) != nil }
    }

    /// Whether it names something: "cancel this", and not "never mind".
    public static func pointsAtSomething(_ sentence: String) -> Bool { plain(sentence).contains { ["this", "that", "it", "eso"].contains($0) } }

    /// "Cancel this" is about an order or a meeting as well, and "stop it" is not.
    public static func cancelsThat(_ sentence: String) -> Bool { plain(sentence).contains("cancel") && pointsAtSomething(sentence) }

    /// "Undo that", and not "undo" or "press command Z", which name what to do.
    public static func undoesThat(_ sentence: String) -> Bool { wish(in: sentence) == .key(InstantWish.undo) && pointsAtSomething(sentence) }

    /// "Stop, and which one is it?" Only the word itself: "never mind the last one" takes back one thing and not all of it.
    public static func beginsWithStop(_ sentence: String) -> Bool {
        var reader = PhraseReader(plain(sentence)[...])
        while reader.take(InstantLists.beforeStop) != nil || reader.take(InstantLists.before) != nil {}
        return reader.rest.first.map(InstantLists.stopWords.contains) ?? false
    }

    /// Whether it is nothing that a task would have to end for: "um", "okay, thanks", "yes, go on".
    public static func leavesTaskAlone(_ sentence: String) -> Bool {
        var reader = PhraseReader(plain(sentence)[...])
        while reader.take(InstantLists.before) != nil || reader.take(InstantLists.goingOn) != nil {}
        return reader.isAtEnd && !sentence.contains("?")
    }

    // MARK: - Reading

    typealias Rule = @Sendable (inout PhraseReader) -> InstantWish?

    private static let quick: [Rule] = [stop, again, tabOrZoom, scroll]
    private static let others: [Rule] = [shortcut, click, scrollSome]

    private static func wish(in words: ArraySlice<String>, by rule: Rule) -> InstantWish? {
        var reader = PhraseReader(words)
        guard let wish = rule(&reader), reader.isAtEnd else { return nil }
        return wish
    }

    private static func wish(in words: ArraySlice<String>, spelled: @autoclosure () -> ArraySlice<String>) -> InstantWish? {
        for rule in quick + others { if let wish = wish(in: ending(words), by: rule) { return wish } }
        return SpokenChord.reading(of: ending(spelled())).chord.map { .key($0) }
    }

    /// "Undo that for", which can only go on with "me".
    private static func isThanking(after words: ArraySlice<String>, spelled: ArraySlice<String>) -> Bool {
        isPolitelyEnding(words) { wish(in: $0, spelled: spelled.dropLast(words.count - $0.count)) != nil }
    }

    /// - Parameter isWhole: Whether these words, without the last ones, are all of a command.
    static func isPolitelyEnding(_ words: ArraySlice<String>, after isWhole: (ArraySlice<String>) -> Bool) -> Bool {
        InstantLists.after.contains { phrase in
            (1 ..< max(phrase.count, 1)).contains { length in
                words.count > length && words.suffix(length).elementsEqual(phrase.prefix(length)) && isWhole(words.dropLast(length))
            }
        }
    }

    // MARK: - The words of a sentence

    private static let quotes = Set("\"“”„«»‘")
    private static let mayAsk: Set<String> = ["can", "could", "would", "will"]

    /// No command is longer, and most questions are.
    private static let longestCommand = 100

    /// In small letters, without accents, punctuation and what is only polite before a command. Nil for a question, and for something in quotes.
    static func plainWords(in sentence: String) -> ArraySlice<String>? {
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
    static func beginning(_ words: [String]) -> ArraySlice<String> {
        var rest = words[...]
        while let (_, length) = InstantLists.before.next(in: rest) { rest = rest.dropFirst(length) }
        return rest
    }

    /// Without what changes nothing behind one.
    static func ending(_ words: ArraySlice<String>) -> ArraySlice<String> {
        var rest = words
        while let length = InstantLists.after.first(where: { rest.count > $0.count && rest.suffix($0.count).elementsEqual($0) })?.count {
            rest = rest.dropLast(length)
        }
        return rest
    }

    // MARK: - Rules

    @Sendable private static func stop(_ reader: inout PhraseReader) -> InstantWish? {
        // "No, please stop."
        while reader.take(InstantLists.beforeStop) != nil || reader.take(InstantLists.before) != nil {}
        guard reader.take(InstantLists.stop) != nil else { return nil }
        // "Stop, stop!"
        while reader.take(InstantLists.stop) != nil {}
        return .stop
    }

    @Sendable private static func again(_ reader: inout PhraseReader) -> InstantWish? { reader.take(InstantLists.again).map { .again($0) } }
    @Sendable private static func shortcut(_ reader: inout PhraseReader) -> InstantWish? { reader.take(InstantLists.shortcuts) }
    @Sendable private static func click(_ reader: inout PhraseReader) -> InstantWish? { reader.take(InstantLists.clicks) }

    @Sendable private static func tabOrZoom(_ reader: inout PhraseReader) -> InstantWish? {
        if let tab = reader.take(InstantLists.tabs) { return .key(tab, times: times(&reader)) }
        guard let zoom = reader.take(InstantLists.zooms) else { return nil }
        return .key(zoom, times: reader.take(InstantLists.zoomAmounts) ?? times(&reader))
    }

    /// "Twice", "three times", "again". Once if nothing is said.
    private static func times(_ reader: inout PhraseReader) -> Int {
        if reader.take(InstantLists.onceMore) != nil { return 1 }
        if reader.take(InstantLists.twice) != nil { return 2 }
        let start = reader
        if let number = number(&reader), InstantLists.mostTimes.contains(number), reader.take(InstantLists.units) == .time { return number }
        reader.goBack(to: start)
        return 1
    }

    private static func number(_ reader: inout PhraseReader) -> Int? { reader.take(InstantLists.numbers) ?? reader.takeDigits() }

    // MARK: - Scrolling

    private struct Amount {
        let value: ScrollAmount
        /// Nothing says of what, as in "the right one" and "two left".
        var isBareNumber = false
    }

    @Sendable private static func scroll(_ reader: inout PhraseReader) -> InstantWish? {
        if let direction = allTheWay(&reader) { return .scroll(direction, .allTheWay) }
        if let direction = reader.take(InstantLists.pageKeys) { return .scroll(direction, .pages(Double(times(&reader)))) }
        let verb = reader.take(InstantLists.verbs)
        let isBack = verb != nil && reader.take(InstantLists.back) != nil
        let before = amount(&reader)
        guard let direction = reader.take(InstantLists.directions) else { return nil }
        let isAgain = reader.take(InstantLists.onceMore) != nil
        let amount = before ?? amount(&reader)
        if verb == .scroll, amount == nil, isBack || isAgain { return .again(.towards(direction)) }
        guard verb == .scroll || saysHowFar(amount, direction, verb, isBefore: before != nil) else { return nil }
        return .scroll(direction, amount?.value ?? .usual)
    }

    /// Without "scroll" the amount has to show that this is meant. "Go down" alone can mean many things, and "the right one", "two down" and "a bit to
    /// the left" are answers to a question.
    private static func saysHowFar(_ amount: Amount?, _ direction: ScrollDirection, _ verb: InstantLists.Verb?, isBefore: Bool) -> Bool {
        guard let amount else { return false }
        return direction.isVertical ? !(amount.isBareNumber && isBefore) : verb != nil && !amount.isBareNumber
    }

    /// "Scroll a bit" goes down. It is not in `quick`, because "up" may still come. "Scroll a lot more" is for Claude: nobody says where.
    @Sendable private static func scrollSome(_ reader: inout PhraseReader) -> InstantWish? {
        guard reader.take(InstantLists.verbs) == .scroll, !reader.rest.contains(where: ["more", "further"].contains),
              let amount = amount(&reader), !amount.isBareNumber else { return nil }
        return .scroll(.down, amount.value)
    }

    /// "To the top", "go back to the very top of the page", "scroll all the way down", "scroll down all the way".
    private static func allTheWay(_ reader: inout PhraseReader) -> ScrollDirection? {
        let start = reader
        let verb = reader.take(InstantLists.verbs)
        let isAllBefore = reader.take(InstantLists.allTheWay) != nil
        _ = reader.take(InstantLists.back)
        let direction = reader.take(InstantLists.directions)
        let isAll = isAllBefore || reader.take(InstantLists.allTheWay) != nil
        if let end = reader.take(InstantLists.ends) {
            _ = reader.take(InstantLists.ofWhat)
            return end
        }
        if let end = reader.take(InstantLists.vagueEnds), reader.take(InstantLists.ofWhat) != nil || [.scroll, .jump].contains(verb) { return end }
        if isAll, let direction, direction.isVertical || verb == .scroll { return direction }
        reader.goBack(to: start)
        return nil
    }

    /// "A bit", "by 8", "two full pages".
    private static func amount(_ reader: inout PhraseReader) -> Amount? {
        let start = reader
        _ = reader.take(InstantLists.just)
        let isBy = reader.take(InstantLists.by) != nil
        if let amount = reader.take(InstantLists.amounts) { return Amount(value: amount) }
        if let amount = counted(&reader) { return Amount(value: amount.value, isBareNumber: amount.isBareNumber && !isBy) }
        reader.goBack(to: start)
        return nil
    }

    private static func counted(_ reader: inout PhraseReader) -> Amount? {
        let isArticle = reader.take(InstantLists.article) != nil
        guard let number = isArticle ? 1 : number(&reader) else { return nil }
        let unit = reader.take(InstantLists.units)
        // "Scroll down a" is not finished.
        guard !isArticle || unit == .page else { return nil }
        switch unit {
        case .page: return InstantLists.mostTimes.contains(number) ? Amount(value: .pages(Double(number))) : nil
        case .line: return LineLimits.scrollSteps.contains(number) ? Amount(value: .steps(max(1, number / InstantLists.linesPerStep))) : nil
        case .time, .step, nil:
            let steps = number.multipliedReportingOverflow(by: unit == .time ? LineLimits.usualScroll : 1).partialValue
            return LineLimits.scrollSteps.contains(steps) ? Amount(value: .steps(steps), isBareNumber: unit == nil) : nil
        }
    }
}
