import Foundation

/// What Wisp typed can be a letter or a code. Where an answer or a name on the screen repeats it, only its length is kept.
///
/// It is found word for word: all of a text, each of its lines and each of its sentences, also when only the beginning is there with "…"
/// behind it. Something said in other words, or a single word of it, is not found. docs/privacy.md says so.
public struct TypedText: Equatable, Sendable {
    /// Shorter ones are in every other sentence. So many letters are also what a piece is looked up by.
    private static let shortest = 3
    /// How somebody ends a text that goes on.
    private static let cuts: [[Character]] = [["…"], [".", ".", "."]]

    /// Folded, by their first letters.
    private let pieces: [[Character]: Set<[Character]>]

    public init() { pieces = [:] }
    private init(_ pieces: [[Character]: Set<[Character]>]) { self.pieces = pieces }

    /// This and one more text.
    public func adding(_ text: String) -> TypedText {
        let lines = text.split { $0.isNewline || $0 == "\t" }.map(String.init)
        let sentences = lines.flatMap(Self.sentences).filter { !Self.isOneWord($0) }
        let found = ([lines.joined(separator: " ")] + lines + sentences)
            .flatMap { [$0, $0.trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))] }
            .map { Folded($0).characters }
            .filter { $0.count >= Self.shortest }
        return TypedText(found.reduce(into: pieces) { $0[Array($1.prefix(Self.shortest)), default: []].insert($1) })
    }

    // MARK: - Hiding

    /// "[13 characters]" for each place that repeats something typed. All places are found in the text as it was, so that nothing is hidden twice.
    public func hidden(in text: String) -> String {
        guard !pieces.isEmpty else { return text }
        let characters = Array(text)
        var (next, done) = ("", 0)
        for place in places(in: Folded(characters)) {
            next += String(characters[done ..< place.lowerBound]) + "[\(place.count) characters]"
            done = place.upperBound
        }
        return done == 0 ? text : next + String(characters[done...])
    }

    /// The same for what stands in quotation marks, as names do in the steps of a task. The words around them are Wisp's own.
    public func hiddenInNames(of text: String) -> String {
        guard !pieces.isEmpty else { return text }
        return text.components(separatedBy: "\"").enumerated().map { $0.isMultiple(of: 2) ? $1 : hidden(in: $1) }.joined(separator: "\"")
    }

    /// In the numbers of the text that was folded. Those that overlap are one.
    private func places(in text: Folded) -> [Range<Int>] {
        var found: [Range<Int>] = []
        for start in text.characters.indices.dropLast(Self.shortest - 1) where text.isEdge(at: start) {
            guard let length = longest(at: start, in: text) else { continue }
            let place = text.places[start] ..< text.places[start + length - 1] + 1
            if let last = found.last, place.lowerBound < last.upperBound {
                found[found.count - 1] = last.lowerBound ..< max(last.upperBound, place.upperBound)
            } else {
                found.append(place)
            }
        }
        return found
    }

    private func longest(at start: Int, in text: Folded) -> Int? {
        let rest = text.characters[start...]
        return pieces[Array(rest.prefix(Self.shortest))]?.compactMap { piece in
            let same = zip(piece, rest).prefix { $0 == $1 }.count
            if same == piece.count { return text.isEdge(at: start + same) ? same : nil }
            return Self.cuts.contains(where: rest.dropFirst(same).starts) ? same : nil
        }.max()
    }

    // MARK: - Reading

    private static func sentences(_ line: String) -> [String] {
        var sentences: [String] = []
        line.enumerateSubstrings(in: line.startIndex..., options: .bySentences) { sentence, _, _, _ in sentences += [sentence].compactMap { $0 } }
        return sentences
    }

    /// "Thanks." is a sentence as well, and would then be hidden wherever somebody says thanks.
    private static func isOneWord(_ sentence: String) -> Bool {
        let words = sentence.split(whereSeparator: \.isWhitespace)
        return words.count < 2 && !sentence.contains { $0.isLetter && !$0.isSpaced }
    }

    /// A text as it is compared: small letters, one kind of quotation mark and single spaces.
    private struct Folded {
        let characters: [Character]
        /// Where each of them stood.
        let places: [Int]

        init(_ text: String) { self.init(Array(text.trimmingCharacters(in: .whitespaces))) }

        init(_ text: [Character]) {
            let kept = text.indices.filter { $0 == 0 || !text[$0].isWhitespace || !text[$0 - 1].isWhitespace }
            (characters, places) = (kept.map { text[$0].folded }, kept)
        }

        /// Whether no word goes on across this place. Chinese and other scripts without spaces have an edge everywhere.
        func isEdge(at index: Int) -> Bool {
            guard index > 0, index < characters.count else { return true }
            return !characters[index - 1].isPartOfSpacedWord || !characters[index].isPartOfSpacedWord
        }
    }
}

private extension Character {
    /// Letters of scripts that put no spaces between words, or that hang endings on them, such as Korean.
    private static let unspaced: [ClosedRange<UInt32>] = [
        0x0E00...0x0EFF, 0x1000...0x109F, 0x1100...0x11FF, 0x1780...0x17FF, 0x2E80...0xA4CF, 0xAC00...0xD7FF, 0xF900...0xFAFF, 0x20000...0x3FFFF,
    ]

    var isSpaced: Bool {
        guard !isASCII, let scalar = unicodeScalars.first else { return true }
        return !Self.unspaced.contains { $0.contains(scalar.value) }
    }

    var isPartOfSpacedWord: Bool { (isLetter || isNumber) && isSpaced }

    var folded: Character {
        if isWhitespace { return " " }
        if "\"“”„«»‘’‚‹›`".contains(self) { return "'" }
        let small = lowercased()
        return small.count == 1 ? Character(small) : self
    }
}
