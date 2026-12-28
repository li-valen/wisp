// The pairs of letters come from Freefall's decide/local.py (MIT, see THIRD_PARTY.md).
import Foundation

/// Letters of other alphabets that are drawn like Latin ones: "Ѕеnd" with two Cyrillic letters is read as everybody sees it.
enum LookalikeLetters {
    private static let latin: [Character: Character] = [
        "а": "a", "в": "b", "е": "e", "ё": "e", "і": "i", "ї": "i", "ј": "j", "к": "k", "м": "m", "н": "h", "о": "o", "р": "p", "с": "c", "т": "t",
        "у": "y", "х": "x", "ѕ": "s", "ԁ": "d", "ԛ": "q", "ԝ": "w", "һ": "h", "ӏ": "l",
        "α": "a", "β": "b", "ε": "e", "η": "n", "ι": "i", "κ": "k", "ν": "v", "ο": "o", "ρ": "p", "τ": "t", "υ": "u", "χ": "x", "ϲ": "c", "ϳ": "j",
    ]

    /// The word in Latin letters, if every letter in it is one or looks like one: "купить" stays what it is. Expects lowercase.
    static func read(_ word: String) -> String {
        guard word.utf8.contains(where: { $0 >= 0x80 }) else { return word }
        // Bold and script letters from the part of Unicode that is for formulas, as in advertising.
        let plain = word.precomposedStringWithCompatibilityMapping.lowercased()
        let read = plain.compactMap { $0.isASCII ? $0 : latin[$0] }
        return read.count == plain.count ? String(read) : plain
    }
}
