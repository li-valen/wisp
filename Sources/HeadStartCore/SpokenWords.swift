import Foundation

/// The words of a transcript in the form they are compared in: without case, sentence punctuation and filler.
///
/// When in doubt two transcripts differ. That costs one early request, while calling two different sentences the same could
/// carry out the wrong one.
public struct SpokenWords: Equatable, Sendable {
    public let words: [String]
    private let language: String

    /// `language` is the one that was listened for, such as "en". What is filler in one is a word in another.
    public init(_ text: String, language: String = "en") {
        let filler = Self.filler[language] ?? []
        words = Self.pieces(of: Self.unified(text)).filter { !filler.contains($0) }
        self.language = language
    }

    /// Chinese and Japanese characters count half, as most words there have two.
    public var count: Int {
        let characters = words.filter { $0.first.map(Self.isIdeograph) ?? false }.count
        return words.count - characters + (characters + 1) / 2
    }

    /// Whether the user may be talking about what the mouse points at. In languages without a list here it is always possible.
    public var mayMeanPointer: Bool {
        guard language == "en", !words.contains(where: { $0.first.map(Self.isIdeograph) ?? false }) else { return true }
        return !Self.pointing.isDisjoint(with: words)
    }

    // MARK: - Word lists

    /// Sounds without a meaning only. "Like", "ER", "mhm" and "please" can matter, and the German "um" is a word.
    private static let filler: [String: Set<String>] = [
        "en": ["um", "umm", "uh", "uhh", "uhm", "erm", "hm", "hmm"], "de": ["äh", "ähm", "öh", "öhm", "hm", "hmm"],
        "fr": ["euh", "heu", "hm", "hmm"], "es": ["eh", "ehm", "hm", "hmm"], "zh": ["嗯", "呃"],
    ]

    private static let pointing: Set<String> = [
        "this", "that", "these", "those", "here", "there", "it", "mouse", "pointer", "cursor", "what's", "that's", "it's",
    ]

    // MARK: - Splitting

    private static func unified(_ text: String) -> String {
        text.precomposedStringWithCanonicalMapping.lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "\u{2018}", with: "'")
            .replacingOccurrences(of: "\u{02BC}", with: "'")
    }

    private static func pieces(of text: String) -> [String] {
        let characters = Array(text)
        var (pieces, word) = ([String](), "")
        for (index, character) in characters.enumerated() {
            let next = index + 1 < characters.count ? characters[index + 1] : nil
            if !isIdeograph(character), belongs(character, after: word.last, before: next) {
                word.append(character)
                continue
            }
            if !word.isEmpty { pieces.append(word) }
            word = ""
            if isIdeograph(character) { pieces.append(String(character)) }
        }
        return word.isEmpty ? pieces : pieces + [word]
    }

    /// Whether a character is part of a word and not between two. Marks inside of numbers and names keep their meaning: 3.5,
    /// 10:30, -5, a.txt, don't. So do signs such as % and $.
    private static func belongs(_ character: Character, after previous: Character?, before next: Character?) -> Bool {
        guard !character.isWhitespace else { return false }
        guard breaks.contains(character) else { return true }
        let isInside = (previous?.isLetter ?? false || previous?.isNumber ?? false) && (next?.isLetter ?? false || next?.isNumber ?? false)
        switch character {
        case "'": return isInside
        case ".", "-": return isInside || previous == nil && next?.isNumber ?? false
        case ",", ":": return previous?.isNumber ?? false && next?.isNumber ?? false
        default: return false
        }
    }

    private static let breaks: Set<Character> = [
        ".", ",", ":", ";", "!", "?", "'", "\"", "-", "(", ")", "[", "]", "\u{2026}", "\u{2013}", "\u{2014}", "\u{201C}", "\u{201D}",
        "\u{201E}", "\u{00AB}", "\u{00BB}", "\u{00BF}", "\u{00A1}", "\u{3002}", "\u{FF0C}", "\u{3001}", "\u{FF1F}", "\u{FF01}",
        "\u{FF1B}", "\u{FF1A}", "\u{300A}", "\u{300B}", "\u{300C}", "\u{300D}", "\u{FF08}", "\u{FF09}",
    ]

    private static func isIdeograph(_ character: Character) -> Bool {
        switch character.unicodeScalars.first?.value ?? 0 {
        case 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0x20000...0x323AF: return true
        default: return false
        }
    }
}
