import Foundation
import WispCanvas

/// Why a draw line was left out. The words are for Claude, who gets them with the next question.
public struct StageLineError: Error, Equatable, Sendable, LocalizedError {
    public let reason: String
    public var errorDescription: String? { reason }

    init(_ reason: String) { self.reason = reason }
}

/// The names of the lines that only stages have. Whoever looks for draw lines in the middle of a sentence has to know them.
public enum StageLineName {
    public static let put = "put", move = "move"
    public static let all: Set<String> = [put, move]
}

/// Reads the lines of the stream that belong to a stage. All that is quoted is for people, and all that is not is names, numbers
/// and formulas.
enum StageLine {
    /// Whether a line that starts with "@" is for this reader and not for those of the engine.
    static func isStage(_ line: String) -> Bool {
        let words = line.split(maxSplits: 2) { $0 == " " || $0 == "\t" || $0 == "\r" }
        guard let name = words.first, name.first == "@" else { return false }
        return StageLineName.all.contains(String(name.dropFirst())) || (name == "@board" && words.count > 1 && StageKind(rawValue: String(words[1])) != nil)
    }

    /// The board line of Wisp's own plane as the engine reads it: with its title and nothing else. Ranges and marks are for stages, but a plane
    /// must not get lost because of them. Nil for every other line, and for one that is right already.
    static func plane(_ line: String) -> String? {
        guard let tokens = LineToken.tokens(in: line), tokens.starts(with: [.word("@board"), .word("plane")]), tokens.count > 2 else { return nil }
        let titles = tokens.compactMap { token -> String? in if case let .text(text) = token { return text } else { return nil } }
        guard tokens.count > 2 + titles.count || titles.count > 1 else { return nil }
        return "@board plane " + ReplySplitter.quoted(titles.first ?? "")
    }

    /// `@vector 1 2 "v"`, which is a line of Wisp's plane, as an arrow on squared paper. Nil for every other line.
    static func arrow(for line: String, number: Int) -> Thing? {
        guard let tokens = LineToken.tokens(in: line), case let words = tokens.compactMap({ if case let .word(word) = $0 { return word } else { return nil } }),
              words.count == 3, words[0] == "@vector" else { return nil }
        let label = tokens.compactMap { token -> String? in if case let .text(text) = token { return text } else { return nil } }.first ?? ""
        let id = StageWords.isName(label) && FormulaWords.isFree(label) ? label : "v\(number)"
        // The engine has read both numbers before, so nothing is lost if they were no place.
        guard let tip = try? StageWords.place(words[1] + "," + words[2]) else { return nil }
        return Thing(id: id, shape: .arrow(from: nil, to: tip), label: label)
    }

    /// Several movements on one line, with commas between them, are as many lines, and they begin together. Every other line stays as it is.
    static func steps(in line: String) -> [String] {
        guard let tokens = LineToken.tokens(in: line), tokens.first == .word("@" + StageLineName.move) else { return [line] }
        var lines: [[LineToken]] = [[]]
        for token in tokens.dropFirst() {
            if case let .word(word) = token, Motion.names.contains(word), case let .word(last)? = lines.last?.last, last.last == "," {
                lines[lines.count - 1][lines[lines.count - 1].count - 1] = .word(String(last.dropLast()))
                lines.append([])
            }
            lines[lines.count - 1].append(token)
        }
        guard lines.count > 1 else { return [line] }
        return lines.enumerated().map { number, tokens in
            let words = tokens.map { token in if case let .text(text) = token { ReplySplitter.quoted(text) } else if case let .word(word) = token { word } else { "" } }
            return (["@" + StageLineName.move] + words + (number == 0 ? [] : ["with"])).joined(separator: " ")
        }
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
        default: view = StageView(x: ranges[0], y: ranges[1], below: kind == .plot && ranges.count > 2 ? ranges[2] : nil)
        }
        // One range is x, and y follows from the curves.
        return .board(kind: kind, title: title, view: view, mark: mark, across: ranges.count == 1 && !kind.isTrueToScale ? ranges[0] : nil)
    }

    /// The ranges on a board line that nobody can use. The board is there without them, but Claude has to hear of it.
    static func lostRanges(in line: String) -> [String] {
        guard let tokens = LineToken.tokens(in: line), tokens.first == .word("@board") else { return [] }
        return tokens.compactMap { if case let .word(word) = $0 { return word } else { return nil } }.filter { $0.contains("..") && StageWords.range($0) == nil }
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

    /// Where something ends is written `0..2`. Two plain numbers at the end mean the same.
    static func spanned(_ words: ArraySlice<String>) -> ArraySlice<String> {
        let ends = words.suffix(2)
        guard words.count > 2, ends.count == 2, ends.allSatisfy({ Double($0) != nil }) else { return words }
        return words.dropLast(2) + [ends.joined(separator: "..")]
    }

    /// `(1,2)` is the place `1,2`. A bracket around anything else stays.
    private static func bare(_ word: String) -> String {
        guard word.first == "(", word.last == ")" else { return word }
        let inside = String(word.dropFirst().dropLast())
        var depth = 0
        for letter in inside {
            depth += letter == "(" ? 1 : letter == ")" ? -1 : 0
            if depth < 0 { return word }
        }
        return split(inside).count == 2 ? inside : word
    }

    /// `(0,0),(7,0),(7,7)` and `A,B,C` are several places. `1,2` is one, and so is `a,b`, whatever these are.
    private static func separate(_ word: String) -> [String] {
        let parts = split(word)
        let isRow = parts.allSatisfy { bare($0) != $0 } || parts.count > 2 && (parts.allSatisfy(isName) || parts.count.isMultiple(of: 2) && parts.allSatisfy { Double($0) != nil })
        return parts.count > 1 && isRow ? parts : [word]
    }

    /// What stands between the commas outside of all brackets.
    static func split(_ word: String) -> [String] {
        var (parts, depth) = ([""], 0)
        for letter in word {
            depth += "([{".contains(letter) ? 1 : ")]}".contains(letter) ? -1 : 0
            if letter == ",", depth == 0 { parts.append("") } else { parts[parts.count - 1].append(letter) }
        }
        return parts
    }

    /// The formulas between the commas of a word, at most two.
    static func parts(_ word: String) throws -> [Formula] {
        let word = bare(word)
        let tokens = try Formula.tokens(in: word)
        let parts = FormulaParser.parts(of: tokens, at: ",")
        guard parts.count <= 2 else { throw StageLineError("a place has two coordinates") }
        guard parts.count == 2 else { return [try Formula(word)] }
        let sources = split(word)
        guard sources.count == 2 else { throw StageLineError("a place is written 1,2") }
        return [try Formula(sources[0], FormulaParser.node(from: parts[0])), try Formula(sources[1], FormulaParser.node(from: parts[1]))]
    }

    static func place(_ word: String) throws -> Place {
        let word = bare(word), parts = try parts(word)
        return Place(source: word, value: parts.count == 2 ? .pair(parts[0], parts[1]) : .named(parts[0]))
    }

    /// Two plain numbers next to each other are meant as one place, although there should be a comma.
    static func places(_ words: ArraySlice<String>) throws -> [Place] {
        var (places, rest) = ([Place](), words.flatMap(separate)[...])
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
