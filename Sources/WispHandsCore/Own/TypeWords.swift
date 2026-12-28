// That a description is for Claude and quotes are typed word for word comes from Freefall's instant.py (MIT, see THIRD_PARTY.md). The word lists are Wisp's.
import Foundation

/// "Type see you at five": types just these words where the cursor is.
///
/// Only if it is clear that they are the words. "Type a reply to Anna" describes a text, which Claude writes, and "type hello and send it" asks for
/// more. When in doubt it is for Claude, who can type as well: that takes a few seconds, and a description in somebody's mail would have to be deleted.
public enum TypeWords {
    /// - Parameter isSpoken: The recognizer has put a full stop at the end, which nobody has said.
    public static func text(in sentence: String, isSpoken: Bool, among names: OpenNames) -> String? {
        guard var text = body(of: sentence) else { return nil }
        if let quoted = quoted(in: text) { return isTypeable(quoted) ? quoted : nil }
        if isSpoken { text = withoutStop(text, isAsked: sentence) }
        guard isTypeable(text), !text.contains(where: quotes.contains), !hasSingleQuotes(text) else { return nil }
        return TextOrTask(text).isText(among: names) ? text : nil
    }

    /// Whether a sentence that is still being said is one, or can become one. The words so far are enough: more of them only make it a task.
    public static func mayBecomeText(_ soFar: String, among names: OpenNames) -> Bool {
        guard let text = body(of: soFar) else {
            let words = InstantWords.plain(String(soFar.prefix(beginning)))
            return InstantLists.before.goOn(after: InstantWords.beginning(words)) || InstantWords.beginning(words) == [verb]
        }
        return TextOrTask(text).mayBecomeText(among: names)
    }

    // MARK: - Reading

    private static let verb = "type"

    /// Whether one can begin with this word.
    static func mayBegin(with word: String) -> Bool { word == verb }

    /// So much of a sentence tells whether it begins with typing.
    private static let beginning = 60, mostWordsBefore = 8
    /// With the one that closes it.
    private static let pairs: [Character: Set<Character>] = ["\"": ["\""], "“": ["”", "\""], "„": ["“", "”"], "«": ["»"], "‘": ["’"], "'": ["'"]]
    /// An apostrophe is no quotation mark. Backticks are for code, which nobody dictates.
    private static let quotes = Set("\"“”„«»`")

    /// Everything after the verb, as it was written. Nil without one, and without anything after it.
    private static func body(of sentence: String) -> String? {
        guard sentence.prefix(beginning).range(of: verb, options: .caseInsensitive) != nil else { return nil }
        let parts = sentence.split(maxSplits: mostWordsBefore, whereSeparator: \.isWhitespace)
        let words = parts.map { InstantWords.plain(String($0)).joined() }
        let rest = InstantWords.beginning(words)
        guard rest.first == verb, rest.startIndex < parts.count - 1 else { return nil }
        let text = sentence[parts[rest.startIndex].endIndex...].trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// Whether single ones stand around a word, as a compiler writes them: "Type 'string' is not assignable". Not "James' place" and "don't".
    private static func hasSingleQuotes(_ text: String) -> Bool {
        text.range(of: #"(?<![\p{L}\p{N}])['‘]\S(.*\S)?['’](?![\p{L}\p{N}])"#, options: .regularExpression) != nil
    }

    /// What stands between the first sign and the last one, if that is all there is.
    private static func quoted(in text: String) -> String? {
        let whole = text.hasSuffix(".") ? String(text.dropLast()) : text
        guard whole.count > 2, let first = whole.first, let last = whole.last, let closing = pairs[first], closing.contains(last) else { return nil }
        let inner = String(whole.dropFirst().dropLast())
        // "a" and "b" are two texts. A single one inside may be an apostrophe, if letters stand on both sides of it.
        let isSingle = "'’".contains(last)
        let hasMore = isSingle ? inner.range(of: #"['‘’](?![\p{L}\p{N}])|(?<![\p{L}\p{N}])['‘’]"#, options: .regularExpression) != nil : inner.contains(last)
        return hasMore ? nil : inner
    }

    /// The last full stop, but not the one of "p.m." and not three of them. In "Can you type yes?" the question mark belongs to the question.
    private static func withoutStop(_ text: String, isAsked sentence: String) -> String {
        if text.hasSuffix("?"), let first = InstantWords.plain(String(sentence.prefix(beginning))).first, ["can", "could", "would", "will"].contains(first) { return String(text.dropLast()) }
        guard text.hasSuffix("."), !text.hasSuffix(".."), text.range(of: #"(^|\s)(\p{L}\.){2,}$"#, options: .regularExpression) == nil else { return text }
        return String(text.dropLast())
    }

    /// A line break would be a press of Return, and Tab leads away from the field.
    private static func isTypeable(_ text: String) -> Bool {
        text.contains { !$0.isWhitespace } && text.count <= LineLimits.typedCharacters && text.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil
    }
}
