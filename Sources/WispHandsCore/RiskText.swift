import Foundation

/// A name or a dialog, ready to look for words in it: in any case, without accents and invisible characters.
struct RiskText {
    /// Longer texts are cut before they are looked at.
    private static let longest = 10_000

    let words: [String]
    /// The words with a blank before and after each, so that whole words in a row can be found.
    private let line: String
    private let isChinese: Bool

    init(_ text: String) {
        let visible = text.unicodeScalars.prefix(Self.longest).filter { !$0.properties.isDefaultIgnorableCodePoint }
        let folded = String(String.UnicodeScalarView(visible)).folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil
        )
        self.init(words: folded.split { !$0.isLetter && !$0.isNumber }.map { LookalikeLetters.read(String($0)) })
    }

    private init(words: [String]) {
        self.words = words
        line = " " + words.joined(separator: " ") + " "
        isChinese = words.contains { $0.unicodeScalars.contains { $0.properties.isIdeographic } }
    }

    var firstWord: String? { words.first }
    var isBlank: Bool { words.isEmpty }
    var count: Int { words.count }

    /// Whether this is all of it, in this order.
    func isAny(of phrases: [RiskText]) -> Bool { phrases.contains { $0.words == words } }

    /// Whether it begins with one of these phrases.
    func begins(with phrases: [RiskText]) -> Bool { phrases.contains { words.starts(with: $0.words) } }

    /// Whether it ends with one of them.
    func ends(with phrases: [RiskText]) -> Bool { phrases.contains { words.suffix($0.count).elementsEqual($0.words) } }

    func hasPhrase(of phrases: [RiskText]) -> Bool { phrases.contains(where: hasPhrase) }

    /// Whether these words are in it in a row. Chinese is written without blanks, so there any place counts.
    func hasPhrase(_ phrase: RiskText) -> Bool {
        phrase.isChinese ? line.contains(phrase.words.joined()) : line.contains(phrase.line)
    }

    /// Whether all these words are in it, in any order: "Place your order" has "place order".
    func hasAll(_ phrase: RiskText) -> Bool {
        phrase.isChinese ? hasPhrase(phrase) : phrase.words.allSatisfy(words.contains)
    }

    func hasAny(_ phrases: [RiskText]) -> Bool {
        phrases.contains(where: hasAll)
    }

    /// Whether one of these is among the words. For names that are never in Chinese.
    func hasWord(of names: Set<String>) -> Bool {
        !names.isDisjoint(with: words)
    }

    /// Whether one of the words starts with this.
    func hasWord(startingWith starts: [RiskText]) -> Bool {
        starts.contains { start in
            start.isChinese ? hasPhrase(start) : words.contains { $0.hasPrefix(start.words.joined()) }
        }
    }

    /// Whether the first word starts with one of these.
    func starts(with starts: [RiskText]) -> Bool {
        guard let first = firstWord else { return false }
        return starts.contains { first.hasPrefix($0.words.joined()) }
    }

    /// Without what only looks like a risk: "Send to Back", "Don't send", "Undo Send".
    func withoutHarmless() -> RiskText {
        let rest = RiskWords.harmless.reduce(line) { rest, phrase in
            phrase.isChinese ? rest.replacingOccurrences(of: phrase.words.joined(), with: " ")
                : rest.replacingOccurrences(of: phrase.line, with: " ")
        }
        let kept = rest.split(separator: " ").reduce(into: (words: [String](), isNegated: false)) { kept, word in
            // A word that is left out does not negate the next one: "Do not cancel, pay".
            if !kept.isNegated { kept.words.append(String(word)) }
            kept.isNegated = !kept.isNegated && RiskWords.negations.contains { negation in
                kept.words.suffix(negation.words.count).elementsEqual(negation.words)
            }
        }
        return RiskText(words: kept.words)
    }

    /// "Post" on a button is an order, but in "View post" it is a thing. It counts at the start and after "and".
    func hasOrder(_ verbs: [RiskText]) -> Bool {
        verbs.contains { verb in
            words.indices.contains { index in
                words[index] == verb.words.first && (index == 0 || RiskWords.joining.contains(words[index - 1]))
            }
        }
    }
}
