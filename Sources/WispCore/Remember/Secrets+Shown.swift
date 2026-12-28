/// A password that Wisp has read off the screen, on a board or in its answer. `isOne` is for what somebody says of their own, and takes any word for one. Here
/// people also read about passwords, in code and in explanations: a name alone is nothing, and its value has to look like one.
public extension Secrets {
    private static let things = #"(?:pass ?words?|pass ?codes?|passphrases?|(?:api|secret|access|private|recovery|license) keys?|(?:access|auth|secret|bearer) tokens?"#
        + #"|client secrets?|(?:security|recovery|backup|verification|access|entry|door|gate|alarm|garage|safe|lock|login) codes?|cvv|cvc|(?:seed|recovery) phrases?"#
        + #"|social security(?: number)?|ssn|(?:passport|card|credit card|account|routing) numbers?)"#
    private static let joined = #"(?:['’]s\s+|(?: (?!(?:and|but|or|because|so)\b)[^\s.,;:!?=]+){0,5}? (?:is|are|was)\s+|\s*[:=]+\s*)"#
    private static let units = #"(?!\d+[- ]?(?:char|digit|letter|step|factor|word|time|minute|second|hour|day|bit|byte))"#
    /// 4821, 4 8 2 1 or hunter2-blue-horse.
    private static let value = units + #"(?:\d(?:[ -]?\d){2,}|(?!1password|sha|md5|bcrypt|argon|base64|utf|oauth)(?=[^\s()]*\d)(?=[^\s()]*[a-z])[^\s()]{4,})"#
    /// After a colon a single word is enough, unless it says what goes there.
    private static let word = #"(?!(?:required|optional|wrong|correct|incorrect|expired|hidden|empty|none|null|nil|true|false|unknown|encrypted|hashed|string|text|varchar|bytes?|yes|same|weak|strong"#
        + #"|missing|invalid|valid|forgotten|saved|input|here)\b)(?=\S*[a-z])[^\s().,$\[\]{}<>]{4,}[ ,;]*(?:\n|$)"#

    private static let told = WordPattern("(?i)\\b" + things + "\\b" + joined + value)
    private static let listed = WordPattern("(?i)\\b" + things + #"\s*[:=]\s*"# + word)
    private static let pin = WordPattern(#"(?i)\bpin(?: codes?| numbers?)?\b"# + joined.replacing("*[:=]+", with: "*[:=]*") + units + #"\d(?:[ -]?\d){3,}"#)
    private static let before = WordPattern(#"(?i)(?<!\S)(?=\S*\d)(?=\S*[a-z])\S{4,} is (?:my|your|our|the|[a-z]+['’]s) (?:[a-z-]+ ){0,2}?"# + things + #"[\s.!]*$"#)
    private static let card = WordPattern(#"(?<!\d)\d{4}[ -]\d{4}[ -]\d{4}[ -]\d{3,4}(?!\d)"#)
    private static let key = WordPattern(#"(?<![A-Za-z0-9])(?:sk-|ghp_|gho_|xox[bp]-|AKIA)[A-Za-z0-9_-]{12,}"#)

    /// - Parameter text: One line of a board, as a draw line too, or an answer.
    static func isShown(in text: String) -> Bool {
        let plain = text.filter { $0 != "*" && $0 != "`" }.map { $0 == "\"" ? "\n" : $0 == "_" ? " " : String($0) }.joined()
        return [told, listed, pin, before, card].contains { $0.matches(plain) } || key.matches(text)
    }
}
