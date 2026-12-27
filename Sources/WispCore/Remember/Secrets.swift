import Foundation

/// Passwords, codes and keys. They must not end up in a file or in front of every question. The idea is Freefall's, see THIRD_PARTY.md.
enum Secrets {
    /// Something secret, and a word that says that it follows. "I use 1Password as my password manager" gives nothing away.
    private static let named = WordPattern(
        #"(?i)\b(?:pass ?words?|pass ?codes?|passphrases?|pins?|pin codes?|(?:api|secret|access|private|recovery|license) keys?|access tokens?"#
            + #"|(?:security|recovery|backup|verification|entry|door|alarm) codes?|cvv|cvc|(?:seed|recovery) phrases?|social security(?: number)?|ssn"#
            + #"|(?:passport|card|credit card|account|routing) numbers?)\b(?! manager)[^.!?]*?(?:\b(?:is|are|was|equals)\b|[:=]|\d)"#
    )
    /// The number of a payment card. A phone number has fewer digits.
    private static let card = WordPattern(#"(?<![\d+])(?:\d[ -]?){12,18}\d(?!\d)"#)
    private static let shortestKey = 20

    static func isOne(_ text: String) -> Bool {
        named.matches(text) || card.matches(text) || text.split(whereSeparator: \.isWhitespace).contains(where: isKey)
    }

    /// Long, without a gap, letters and digits mixed. An address on the web has a slash or a dot soon.
    private static func isKey(_ word: Substring) -> Bool {
        guard word.count >= shortestKey, !word.contains("://"), !word.hasPrefix("www.") else { return false }
        let isPlain = word.allSatisfy { ($0.isASCII && ($0.isLetter || $0.isNumber)) || "-_./+=,;:".contains($0) }
        return isPlain && word.contains(where: \.isNumber) && word.contains(where: \.isLetter)
    }
}
