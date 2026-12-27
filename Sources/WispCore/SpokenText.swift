import Foundation

/// Writes a sentence out the way a person would say it, for the natural voice. English only.
///
/// The voice reads plain numbers, money, dates, times and most units well on its own. This covers what it gets wrong or
/// leaves out: keys, code, file names, versions, short forms and math. The macOS voice does not need it.
public enum SpokenText {
    public static func reading(of text: String) -> String {
        let steps = [
            SpokenRules.cleanup, SpokenRules.keys, SpokenCode.rules, SpokenMath.rules, SpokenRules.shortForms, SpokenRules.tidying,
            SpokenWords.rules,
        ]
        return steps.reduce(text) { text, rules in rules.reduce(text) { $1.applied(to: $0) } }
    }
}

/// Replaces every match of a pattern. `$1` in the replacement stands for the first group.
struct SpokenRule: Sendable {
    private let pattern: NSRegularExpression
    private let replacement: String
    /// Rules about nested things, such as f(g(x)), work from the inside out.
    private let repeats: Bool
    private static let deepestNesting = 5

    init(_ pattern: String, _ replacement: String, repeats: Bool = false) {
        do {
            self.pattern = try NSRegularExpression(pattern: pattern)
        } catch {
            preconditionFailure("The rule \(pattern) is not a pattern")  // rules are constants, and a test uses them all
        }
        self.replacement = replacement
        self.repeats = repeats
    }

    func applied(to text: String) -> String {
        var result = text
        for _ in 0..<(repeats ? Self.deepestNesting : 1) {
            let range = NSRange(result.startIndex..., in: result)
            let next = pattern.stringByReplacingMatches(in: result, range: range, withTemplate: replacement)
            if next == result { break }
            result = next
        }
        return result
    }

    /// One rule per entry, for words that are replaced as they stand.
    static func words(_ list: KeyValuePairs<String, String>, before: String = #"(?<![\w.])"#, after: String = #"(?!\w)"#) -> [SpokenRule] {
        list.map { SpokenRule(before + NSRegularExpression.escapedPattern(for: $0) + after, $1) }
    }
}

enum SpokenRules {
    static let cleanup = [
        SpokenRule(#"https?://(www\.)?"#, ""),
        SpokenRule(#"[`]|\*\*|(?<!\S)#{1,6}\s"#, ""),
        SpokenRule(#"(?<!\w)\*(\w[^*]*)\*(?!\w)"#, "$1"),
        SpokenRule(#"[\u2212]"#, "-"),
        SpokenRule(#"[\u2018\u2019]"#, "'"),
    ]

    /// "Cmd+Shift+4" and "⌘C" are said like "Command Shift 4" and "Command C".
    static let keys = SpokenRule.words([
        "⌘": "Command ", "⌥": "Option ", "⌃": "Control ", "⇧": "Shift ", "⏎": "Return", "⎋": "Escape", "⌫": "Delete",
    ], before: "", after: #"\+?"#) + SpokenRule.words([
        "Cmd": "Command", "CMD": "Command", "cmd": "Command", "Ctrl": "Control", "CTRL": "Control", "ctrl": "Control",
        "Opt": "Option", "Esc": "Escape", "esc": "Escape", "Del": "Delete", "Fn": "Function", "fn": "Function",
    ]) + [
        SpokenRule(#"\b(Command|Control|Option|Shift|Alt|Function)\s?[+-]\s?(?=\w)"#, "$1 ", repeats: true),
    ]

    static let shortForms = SpokenRule.words([
        "w/o": "without", "w/": "with ", "Q&A": "Q and A", "R&D": "R and D",
    ], after: "") + [
        SpokenRule(#"(?<=[A-Za-z]) St\.(?=\s+(?:[a-z]|$)|[,;]|$)"#, " Street"),
        SpokenRule(#"\bSt\.(?=\s[A-Z])"#, "Saint"),
        SpokenRule(#"\bNo\.\s?(?=\d)"#, "number "),
        SpokenRule(#"(?<!\w)#(?=\d)"#, "number "),
        SpokenRule(#"\b([Aa])\.m\."#, "AM"),
        SpokenRule(#"\b([Pp])\.m\."#, "PM"),
        SpokenRule(#"(\d)\s?hrs?\b(?:\.(?=\s+[a-z]))?"#, "$1 hours"),
        SpokenRule(#"(\d)\s?mins?\b(?:\.(?=\s+[a-z]))?"#, "$1 minutes"),
        SpokenRule(#"(\d)\s?secs?\b(?:\.(?=\s+[a-z]))?"#, "$1 seconds"),
        // "The 90s" and "1990s" are years.
        SpokenRule(#"(?<!\bthe |\d{3}|['\d])(\d{1,3}(?:\.\d+)?)\s?s\b"#, "$1 seconds"),
        SpokenRule(#"(\d)\s?ms\b"#, "$1 milliseconds"),
        SpokenRule(#"(\d)\s?[Kk]B"#, "$1 kilobytes"),
        SpokenRule(#"(\d)\s?MB"#, "$1 megabytes"),
        SpokenRule(#"(\d)\s?GB"#, "$1 gigabytes"),
        SpokenRule(#"(\d)\s?TB"#, "$1 terabytes"),
        SpokenRule(#"(?<=bytes)(?:/s|ps)\b"#, " per second"),
        SpokenRule(#"(\d)\s?km/h\b"#, "$1 kilometers per hour"),
        SpokenRule(#"(\d)\s?m/s\b"#, "$1 meters per second"),
        SpokenRule(#"(\d)\s?px\b"#, "$1 pixels"),
        SpokenRule(#"(\d)\s?fps\b"#, "$1 frames per second"),
        SpokenRule(#"(?<![$€£\d.,])(\d[\d.,]*)k\b"#, "$1 thousand"),
        SpokenRule(#"(?<![$€£\d.,])(\d[\d.,]*)M\b"#, "$1 million"),
        SpokenRule(#"(?<![$€£\d.,])(\d+\.\d+)B\b"#, "$1 billion"),
        SpokenRule(#"(\d)\s?°(?=\s[a-z])"#, "$1 degree"),
        // "1 hours" and the like come from the rules above.
        SpokenRule(#"(?<![\d.,])1 (hour|minute|second|millisecond|kilobyte|megabyte|gigabyte|terabyte|pixel)s\b"#, "1 $1"),
        SpokenRule(#"(?<=\w)\s?&\s?(?=\w)"#, " and "),
    ] + roman

    private static let roman = zip(["II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X", "XI", "XII"], 2...).map { numeral, number in
        SpokenRule("\\b(Chapter|Part|Section|Act|Volume|Phase|Type|Book|Article|War|Appendix|Title) \(numeral)\\b", "$1 \(number)")
    }

    static let tidying = [
        SpokenRule(#"\(\s*\)"#, ""),
        SpokenRule(#"[_|\\{}]+"#, " "),
        SpokenRule(#"(?<=\bthe )-(?= )"#, "minus"),
        SpokenRule(#"\s+([,.;:!?])"#, "$1"),
        SpokenRule(#",(\s*,)+"#, ","),
        SpokenRule(#"\s{2,}"#, " "),
        SpokenRule(#"^\s+|\s+$"#, ""),
    ]
}
