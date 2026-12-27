/// A part of a streamed answer: words and draw lines, or the place where Wisp stops until it is asked for more.
public enum HoldPiece: Equatable, Sendable {
    /// Never empty, and may stop anywhere.
    case text(String)
    case hold
}

/// Cuts a streamed answer at each line that holds only `@hold`, and takes that line out.
///
/// The mark also counts behind the last sentence of a line and in front of the first one, because reading out what should
/// wait would be worse than any other mistake. Inside a line it is a word. Where the stream was cut never changes the result.
public struct HoldSplitter: Sendable {
    private static let mark = Array("@hold".unicodeScalars)

    /// The end of the text so far, if it may still become the mark.
    private let pending: String
    private let isAtLineStart: Bool
    private let isInWord: Bool

    public init() {
        self.init(pending: "", isAtLineStart: true, isInWord: false)
    }

    private init(pending: String, isAtLineStart: Bool, isInWord: Bool) {
        self.pending = pending
        self.isAtLineStart = isAtLineStart
        self.isInWord = isInWord
    }

    /// Returns the splitter to use for the next piece, and what is certain by now.
    public func appending(_ chunk: String) -> (HoldSplitter, [HoldPiece]) {
        let all = Array((pending + chunk).unicodeScalars)
        var (pieces, text) = ([HoldPiece](), String.UnicodeScalarView())
        var (index, isAtLineStart, isInWord) = (0, isAtLineStart, isInWord)
        var rest = ""
        while index < all.count {
            let scalar = all[index]
            if scalar == "@", !isInWord {
                switch Self.reading(all[index...], isAtLineStart: isAtLineStart) {
                case .unfinished:
                    rest = String(String.UnicodeScalarView(all[index...]))
                    index = all.count
                    continue
                case let .hold(end):
                    pieces += Self.words(text) + [.hold]
                    (text, index, isAtLineStart) = (.init(), end, true)
                    continue
                case .words: break
                }
            }
            text.append(scalar)
            isInWord = scalar.isPartOfWord
            isAtLineStart = scalar == "\n" || (isAtLineStart && scalar.properties.isWhitespace)
            index += 1
        }
        return (HoldSplitter(pending: rest, isAtLineStart: isAtLineStart, isInWord: isInWord), pieces + Self.words(text))
    }

    /// What is left at the end of the answer.
    public func finish() -> [HoldPiece] {
        guard !pending.isEmpty else { return [] }
        let word = pending.lowercased().prefix { !$0.isWhitespace }
        return word == "@hold" ? [.hold] : [.text(pending)]
    }

    private enum Reading {
        case unfinished, words
        /// With the index of what comes after it.
        case hold(end: Int)
    }

    private static func reading(_ text: ArraySlice<Unicode.Scalar>, isAtLineStart: Bool) -> Reading {
        let start = text.prefix(mark.count)
        guard zip(start, mark).allSatisfy({ $0.properties.lowercaseMapping == String($1) }) else { return .words }
        let rest = text.dropFirst(mark.count)
        guard let next = rest.first(where: { $0 == "\n" || !$0.properties.isWhitespace }), let end = rest.firstIndex(of: next) else {
            return .unfinished
        }
        // In a line of its own the mark takes the line break along. Behind a sentence the break still ends the sentence.
        if next == "\n" { return .hold(end: isAtLineStart ? end + 1 : end) }
        return isAtLineStart && !rest[rest.startIndex].isPartOfWord ? .hold(end: rest.startIndex) : .words
    }

    private static func words(_ text: String.UnicodeScalarView) -> [HoldPiece] { text.isEmpty ? [] : [.text(String(text))] }
}

private extension Unicode.Scalar {
    var isPartOfWord: Bool { properties.isAlphabetic || properties.numericType != nil }
}
