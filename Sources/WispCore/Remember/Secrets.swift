import Foundation

/// Passwords, codes and keys. They must not end up in a file, in front of every question or in a question at all. The idea is Freefall's, see
/// THIRD_PARTY.md.
public enum Secrets {
    private static let codes = "security|recovery|backup|verification|access|entry|door|gate|alarm|garage|safe|lock|unlock|login"
    private static let places = "door|gate|house|home|apartment|flat|building|garage|alarm|safe|lock|bike|phone|laptop|suitcase|locker|office|entrance|elevator|card"
    private static let names = #"\b(?:pass ?words?|pass ?codes?|passphrases?|pins?|pin (?:codes?|numbers?)|(?:api|secret|access|private|recovery|license) keys?|access tokens?"#
        + "|(?:\(codes)) codes?|codes? (?:for|to|of) (?:(?:my|our|the) )?(?:[a-z]+ )?(?:\(places))|cvv|cvc|(?:seed|recovery) phrases?|social security(?: number)?|ssn"
        + #"|(?:passport|card|credit card|account|routing) numbers?)\b(?! (?:manager|collection))"#
    /// "Is in 1Password", "is too long" and "is easy to forget" give nothing away.
    private static let noValue = "in|on|at|saved|stored|kept|not|very|too|so|always|never|managed|under|behind|by|required|wrong|correct|expired|the same|long|short|"
        + "strong|weak|easy|hard|safe|lost|gone"

    private static let named = WordPattern("(?i)" + names)
    /// With a value soon after it, and no other thought in between: "I have two pins and my bike is red".
    private static let told = WordPattern(
        "(?i)" + names + #"(?:['’]s|(?: (?!and\b|but\b|or\b|because\b|so\b)[^\s.,;!?]+){0,7}? (?:is|are|was|equals)|\s*[:=])\s+(?!(?:"# + noValue + #")\b)\S"#
    )
    /// "My PIN 4821", "password hunter2". Not "passwords in 1Password".
    private static let behind = WordPattern("(?i)" + names + #"[\s,:=-]+(?:\d(?:[ -]?\d){2,}|(?!1password)(?=[^\s]*\d)(?=[^\s]*[a-z])\S{4,})"#)
    /// "Blue horse is my wifi password."
    private static let before = WordPattern("(?i)\\S (?:is|are) (?:my|our|the|[a-z]+['’]s) (?:[a-z-]+ ){0,2}?" + names + #"(?!\s+(?:is|are|was)\b)"#)
    /// "My wifi password blue horse."
    private static let alone = WordPattern(
        #"(?i)\bremember (?:that )?(?:(?:my|our) (?:[a-z-]+ )?)?(?:password|passcode|passphrase|pin) "#
            + #"(?!(?:for|to|on|in|of|is|manager|collection|field|page|reset|dialog|box|and|or|with|from|does|has|needs|must|can|should|will|thing)\b)[a-z]"#
    )
    /// "My login is sam and hunter2."
    private static let login = WordPattern(#"(?i)\b(?:log-?ins?|credentials?) (?:is|are)\b[^.!?]* (?:and|slash) \S"#)
    /// "My bike lock is 1234."
    private static let lock = WordPattern(#"(?i)\b(?:combination|lock|keypad|key for (?:my|our|the) \w+) is \d[\d -]{2,}"#)
    /// The number of a payment card. A phone number has fewer digits.
    private static let card = WordPattern(#"(?<![\d+])(?:\d[ -]?){12,18}\d(?!\d)"#)
    private static let shortestKey = 20

    public static func isOne(_ text: String) -> Bool {
        [told, behind, before, alone, login, lock, card].contains { $0.matches(text) } || text.split(whereSeparator: \.isWhitespace).contains(where: isKey)
    }

    /// Whether it speaks of one. What it is may still come.
    static func isNamed(in text: String) -> Bool { named.matches(text) }

    /// Long, without a gap, letters and digits mixed. An address on the web has a slash or a dot soon.
    private static func isKey(_ word: Substring) -> Bool {
        guard word.count >= shortestKey, !word.contains("://"), !word.hasPrefix("www.") else { return false }
        let isPlain = word.allSatisfy { ($0.isASCII && ($0.isLetter || $0.isNumber)) || "-_./+=,;:".contains($0) }
        return isPlain && word.contains(where: \.isNumber) && word.contains(where: \.isLetter)
    }
}
