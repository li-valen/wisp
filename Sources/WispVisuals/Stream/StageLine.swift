import Foundation
import WispCanvas

/// Why a draw line was left out. The words are for Claude, who gets them with the next question.
public struct StageLineError: Error, Equatable, Sendable, LocalizedError {
    public let reason: String
    public var errorDescription: String? { reason }

    init(_ reason: String) { self.reason = reason }
}

/// Reads the lines of the stream that belong to a stage. All that is quoted is for people, and all that is not is names, numbers
/// and formulas.
enum StageLine {
    /// Whether a line that starts with "@" is for this reader and not for those of the engine.
    static func isStage(_ line: String) -> Bool {
        let words = line.split(maxSplits: 2) { $0 == " " || $0 == "\t" || $0 == "\r" }
        guard let name = words.first else { return false }
        return name == "@put" || name == "@move" || (name == "@board" && words.count > 1 && StageKind(rawValue: String(words[1])) != nil)
    }

    static func command(in line: String) throws -> StageCommand {
        guard let tokens = LineToken.tokens(in: line) else { throw StageLineError("a quote is not closed") }
        let words = StageWords.joined(tokens.compactMap { if case let .word(word) = $0 { return word } else { return nil } })
        let texts = tokens.compactMap { token -> String? in if case let .text(text) = token { return text } else { return nil } }
        guard texts.count <= 1 else { throw StageLineError("there is more than one text in quotes") }
        do {
            switch words.first {
            case "@board": return try board(words.dropFirst(), title: texts.first ?? "")
            case "@put": return try ThingReader.command(words.dropFirst(), text: texts.first)
            case "@move": return .step(try StepReader.step(words.dropFirst(), caption: texts.first ?? ""))
            default: throw StageLineError("there is no such line")
            }
        } catch let error as FormulaError {
            throw StageLineError(error.localizedDescription)
        }
    }

    /// The title is what matters. A word that means nothing here is passed over, because without this line there is no board at all.
    private static func board(_ words: ArraySlice<String>, title: String) throws -> StageCommand {
        guard let kind = words.first.flatMap(StageKind.init) else { throw StageLineError("there is no such board") }
        let rest = words.dropFirst()
        let ranges = rest.compactMap(StageWords.range)
        let mark = rest.lazy.compactMap(MotionMark.init).first ?? .still
        let view: StageView?
        switch ranges.count {
        case 0: view = nil
        case 1: view = kind.isTrueToScale ? StageView(x: ranges[0], y: ranges[0]) : nil
        default: view = StageView(x: ranges[0], y: ranges[1])
        }
        return .board(kind: kind, title: title, view: view, mark: mark)
    }
}

/// The words of a line outside of its quotes.
enum StageWords {
    /// Formulas are written without blanks. Where one has some anyway, its parts belong together when a sign stands at the cut or
    /// a bracket is open: `x^2 - 1` is one word, and `1 -2` stays two.
    static func joined(_ words: [String]) -> [String] {
        words.reduce(into: []) { joined, word in
            guard let last = joined.last, last.first != "@", belongs(word, to: last) else { return joined.append(word) }
            joined[joined.count - 1] = last + word
        }
    }

    private static func belongs(_ word: String, to last: String) -> Bool {
        let depth = last.reduce(0) { $0 + ($1 == "(" ? 1 : $1 == ")" ? -1 : 0) }
        guard depth <= 0, let end = last.last, let start = word.first else { return depth > 0 }
        return "+-*/^=,(".contains(end) || "+*/^=,)".contains(start) || word == "-"
    }

    static func isName(_ word: String) -> Bool {
        guard let first = word.first, first.isASCII, first.isLetter, word.count <= 20 else { return false }
        return word.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }
    }

    static func name(_ word: String?) throws -> String {
        guard let word, isName(word) else { throw StageLineError("a name is missing. Names are letters and digits") }
        return word
    }

    /// `0..2pi`, or nil for a word that is something else.
    static func span(_ word: String) throws -> StageSpan? {
        let plain = word.replacingOccurrences(of: "...", with: "..").replacingOccurrences(of: "…", with: "..")
        guard let dots = plain.range(of: "..") else { return nil }
        return StageSpan(from: try Formula(String(plain[..<dots.lowerBound])), to: try Formula(String(plain[dots.upperBound...])))
    }

    /// A span with two different numbers for ends, in order. Nil for everything else.
    static func range(_ word: String) -> ClosedRange<Double>? {
        // A word that is no span, or a broken one, is no range either.
        guard let span = (try? span(word)) ?? nil, let from = span.from.constant, let to = span.to.constant, from != to else { return nil }
        guard StageLimits.range.contains(from), StageLimits.range.contains(to) else { return nil }
        return min(from, to) ... max(from, to)
    }

    /// The formulas between the commas of a word, at most two.
    static func parts(_ word: String) throws -> [Formula] {
        let tokens = try Formula.tokens(in: word)
        let parts = FormulaParser.parts(of: tokens, at: ",")
        guard parts.count <= 2 else { throw StageLineError("a place has two coordinates") }
        guard parts.count == 2 else { return [try Formula(word)] }
        let sources = halves(of: word)
        return [try Formula(sources.0, FormulaParser.node(from: parts[0])), try Formula(sources.1, FormulaParser.node(from: parts[1]))]
    }

    /// The text on either side of the comma that stands outside all brackets.
    private static func halves(of word: String) -> (String, String) {
        var depth = 0
        for index in word.indices {
            if "([{".contains(word[index]) { depth += 1 }
            if ")]}".contains(word[index]) { depth -= 1 }
            if word[index] == ",", depth == 0 { return (String(word[..<index]), String(word[word.index(after: index)...])) }
        }
        return (word, "")
    }

    static func place(_ word: String) throws -> Place {
        let parts = try parts(word)
        return Place(source: word, value: parts.count == 2 ? .pair(parts[0], parts[1]) : .named(parts[0]))
    }

    /// Two plain numbers next to each other are meant as one place, although there should be a comma.
    static func places(_ words: ArraySlice<String>) throws -> [Place] {
        var (places, rest) = ([Place](), words)
        while let word = rest.popFirst() {
            if let next = rest.first, Double(word) != nil, Double(next) != nil {
                rest = rest.dropFirst()
                places.append(try place(word + "," + next))
            } else {
                places.append(try place(word))
            }
        }
        guard places.count <= StageLimits.places else { throw StageLineError("there are too many places") }
        return places
    }
}
