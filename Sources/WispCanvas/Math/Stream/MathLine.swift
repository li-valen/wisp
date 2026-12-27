/// Reads the lines of the stream that are math.
enum MathLine {
    /// Thrown by anything that reads a line. The line is then dropped.
    struct Malformed: Error {}

    private static let names: Set<String> = ["@math", "@obj", "@map", "@commute", "@matrix", "@vector"]

    /// Whether a line that starts with "@" is for this reader and not for the engine's.
    static func isMath(_ line: String) -> Bool {
        let words = line.split(maxSplits: 2) { $0 == " " || $0 == "\t" || $0 == "\r" }
        guard let name = words.first.map(String.init) else { return false }
        return names.contains(name) || TextReader.isText(name) || (name == "@board" && words.count > 1 && MathBoardKind(rawValue: String(words[1])) != nil)
    }

    /// The command in a whole line, or nil when any part of it is wrong or left over.
    static func command(in line: String) -> MathCommand? {
        if TextReader.reads(line) { return TextReader.command(in: line) }
        do {
            var fields = MathFields(rest: try MathToken.tokens(in: line)[...])
            let command = try command(named: try fields.word(), &fields)
            return fields.isEmpty ? command : nil
        } catch {
            return nil // The protocol asks for a malformed line to be dropped.
        }
    }

    private static func command(named name: String, _ fields: inout MathFields) throws -> MathCommand {
        switch name {
        case "@board":
            guard let kind = MathBoardKind(rawValue: try fields.word()) else { throw Malformed() }
            return .board(kind: kind, title: fields.label())
        case "@math":
            return .math(latex: try fields.latex(limit: MathLimits.lineLength), note: fields.label())
        case "@obj":
            let (id, row, col) = (try fields.word(), try fields.gridNumber(), try fields.gridNumber())
            return .obj(id: id, row: row, col: col, latex: try fields.latex(limit: MathLimits.symbolLength))
        case "@map":
            let (from, to, latex) = (try fields.word(), try fields.word(), try fields.optionalLatex())
            let style = try fields.mapStyle()
            return .map(from: from, to: to, latex: latex, kind: style.kind, side: style.side, bend: style.bend)
        case "@commute":
            return .commute(ids: try fields.corners())
        case "@matrix":
            return .matrix(Matrix2(try fields.number(), try fields.number(), try fields.number(), try fields.number()))
        case "@vector":
            return .vector(PlaneVector(try fields.number(), try fields.number(), label: fields.label()))
        default:
            throw Malformed()
        }
    }
}

/// Reads the tokens of a line from left to right. Every method throws when the next token does not fit.
private struct MathFields {
    typealias MapStyle = (kind: MapKind, side: LabelSide?, bend: Int)

    var rest: ArraySlice<MathToken>
    var isEmpty: Bool { rest.isEmpty }

    mutating func word() throws -> String {
        guard case let .word(word)? = rest.popFirst() else { throw MathLine.Malformed() }
        return word
    }

    /// An entry of a matrix or a vector.
    mutating func number() throws -> PlaneNumber {
        guard let number = PlaneNumber(try word()) else { throw MathLine.Malformed() }
        return number
    }

    /// The label if one comes next, else "".
    mutating func label() -> String {
        guard case let .text(raw)? = rest.first else { return "" }
        rest = rest.dropFirst()
        return LiteralText.label(raw)
    }

    /// LaTeX with something in it.
    mutating func latex(limit: Int) throws -> String {
        guard case let .text(raw)? = rest.popFirst(), case let latex = try LiteralText.latex(raw, limit: limit), !latex.isEmpty else {
            throw MathLine.Malformed()
        }
        return latex
    }

    /// The LaTeX if a string comes next, else "".
    mutating func optionalLatex() throws -> String {
        guard case let .text(raw)? = rest.first else { return "" }
        rest = rest.dropFirst()
        return try LiteralText.latex(raw, limit: MathLimits.symbolLength)
    }

    mutating func gridNumber() throws -> Int {
        guard let number = Int(try word()), (0 ... MathLimits.grid).contains(number) else { throw MathLine.Malformed() }
        return number
    }

    /// The words after a map's label, in any order and each at most once.
    mutating func mapStyle() throws -> MapStyle {
        var kind: MapKind?, side: LabelSide?, bend: Int?
        while !rest.isEmpty {
            let word = try word()
            if kind == nil, let next = MapKind(rawValue: word) {
                kind = next
            } else if side == nil, let next = LabelSide(rawValue: word) {
                side = next
            } else if bend == nil, word == "bend" {
                bend = try bendAmount()
            } else {
                throw MathLine.Malformed()
            }
        }
        return (kind ?? .plain, side, bend ?? 0)
    }

    /// Held to the range, because someone used to TikZ writes degrees.
    private mutating func bendAmount() throws -> Int {
        guard let bend = Int(try word()) else { throw MathLine.Malformed() }
        return min(max(bend, -MathLimits.bend), MathLimits.bend)
    }

    /// The objects around a face, each once. Fewer than three have nothing between them.
    mutating func corners() throws -> [String] {
        var corners: [String] = []
        while !rest.isEmpty {
            let corner = try word()
            if !corners.contains(corner) { corners.append(corner) }
        }
        guard corners.count >= 3 else { throw MathLine.Malformed() }
        return corners
    }
}

private enum MathToken {
    /// `text` was in quotes. It is as written, except that `\"` is already a quote.
    case word(String), text(String)

    /// Works on scalars, not characters: a combining mark after a quote must not hide the quote.
    static func tokens(in line: String) throws -> [MathToken] {
        var tokens: [MathToken] = []
        var rest = line.unicodeScalars[...]
        while let start = rest.firstIndex(where: { !isBlank($0) }) {
            rest = rest[start...]
            tokens.append(rest.first == "\"" ? .text(try takeText(&rest)) : .word(try takeWord(&rest)))
        }
        return tokens
    }

    private static func isBlank(_ scalar: Unicode.Scalar) -> Bool { scalar == " " || scalar == "\t" || scalar == "\r" }

    private static func takeWord(_ rest: inout Substring.UnicodeScalarView) throws -> String {
        let end = rest.firstIndex(where: isBlank) ?? rest.endIndex
        let word = rest[..<end]
        guard !word.contains("\"") else { throw MathLine.Malformed() }
        rest = rest[end...]
        return String(Substring(word))
    }

    /// Takes a quoted string, which must be closed and followed by a blank or the end of the line.
    private static func takeText(_ rest: inout Substring.UnicodeScalarView) throws -> String {
        rest.removeFirst()
        guard let text = LiteralText.takeQuoted(&rest), rest.first.map(isBlank) ?? true else { throw MathLine.Malformed() }
        return text
    }
}
