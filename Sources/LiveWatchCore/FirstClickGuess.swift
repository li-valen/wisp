import Foundation
import WispHandsCore

// The rule is the one of Freefall's first_press.py (MIT, see THIRD_PARTY.md).

/// Which element Claude will probably click first. It only compares words: no model is asked, and a wrong guess costs a look.
public enum FirstClickGuess {
    private static let mostCandidates = 24
    private static let clickable: Set<ElementKind> = [
        .button, .link, .checkbox, .switch, .radio, .tab, .popup, .item, .disclosure, .row, .cell,
    ]

    /// A click on the one element whose name shares the most words with the request. Nil when none does, or two do equally.
    public static func command(for request: String, in list: ElementList) -> HandCommand? {
        let said = words(of: request)
        guard !said.isEmpty else { return nil }
        let candidates = list.elements
            .filter { clickable.contains($0.kind) && !$0.states.contains(.dimmed) && $0.name.contains { !$0.isWhitespace } }
            .prefix(mostCandidates)
        let shared = candidates.map { (id: $0.id, count: said.intersection(words(of: $0.name)).count) }
        guard let most = shared.map(\.count).max(), most > 0 else { return nil }
        let best = shared.filter { $0.count == most }
        return best.count == 1 ? .click(.element(best[0].id)) : nil
    }

    private static func words(of text: String) -> Set<String> {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        return Set(folded.split { !$0.isLetter && !$0.isNumber }.map(String.init)).subtracting(small)
    }

    /// In every language that `RiskJudge` knows and that has blanks between words. Without accents, as the words above are.
    private static let small: Set<String> = [
        "a", "an", "the", "to", "of", "in", "on", "for", "and", "or", "my", "this", "that", "it", "is", "be",
        "der", "die", "das", "den", "dem", "ein", "eine", "und", "oder", "zu", "auf", "im", "an", "mein", "ist",
        "le", "la", "les", "un", "une", "de", "du", "des", "et", "ou", "au", "mon", "ma", "ce", "est",
        "el", "los", "las", "una", "del", "y", "o", "en", "al", "mi", "es",
    ]
}
