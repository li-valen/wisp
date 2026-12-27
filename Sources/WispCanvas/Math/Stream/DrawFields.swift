import CoreGraphics

/// Reads the tokens of a line from left to right. Every method throws when the next token does not fit.
struct DrawFields {
    /// Far above any screenshot or chart, and small enough to keep the layout arithmetic finite.
    private static let pixels: ClosedRange<Double> = -100_000...100_000
    static let values: ClosedRange<Double> = -1e15...1e15
    private static let stepNumbers = 0...999
    private static let screens = 1...16
    /// Keeps out "nan", "inf" and hex, which `Double` would read.
    private static let numberBytes = Set("0123456789+-.eE".utf8)

    var rest: ArraySlice<DrawToken>
    var isEmpty: Bool { rest.isEmpty }

    mutating func word() throws -> String {
        guard case let .word(word)? = rest.popFirst() else { throw MalformedLine() }
        return word
    }

    /// An id, or the label of a bar in quotes.
    mutating func name() throws -> String {
        if case .text = rest.first { return try visibleText() }
        return try word()
    }

    /// All the words that are left, at least one.
    mutating func words() throws -> [String] {
        var words = [try word()]
        while !rest.isEmpty { words.append(try word()) }
        return words
    }

    /// A quoted string, cleaned and cut to its limit. It may be empty.
    mutating func text() throws -> String {
        DrawText.label(try rawText())
    }

    private mutating func rawText() throws -> String {
        guard case let .text(raw)? = rest.popFirst() else { throw MalformedLine() }
        return raw
    }

    mutating func visibleText() throws -> String {
        guard case let text = try text(), !text.isEmpty else { throw MalformedLine() }
        return text
    }

    /// The label if one comes next, else "".
    mutating func label() -> String {
        guard case let .text(raw)? = rest.first else { return "" }
        rest = rest.dropFirst()
        return DrawText.label(raw)
    }

    mutating func kind<Kind: RawRepresentable>() throws -> Kind where Kind.RawValue == String {
        guard let kind = Kind(rawValue: try word()) else { throw MalformedLine() }
        return kind
    }

    mutating func point() throws -> CGPoint {
        CGPoint(x: try number(in: Self.pixels), y: try number(in: Self.pixels))
    }

    /// A width or height, which must be above zero.
    mutating func length() throws -> CGFloat {
        guard case let length = try number(in: Self.pixels), length > 0 else { throw MalformedLine() }
        return length
    }

    mutating func rect() throws -> CGRect {
        CGRect(origin: try point(), size: CGSize(width: try length(), height: try length()))
    }

    mutating func stepNumber() throws -> Int {
        guard let number = Int(try word()), Self.stepNumbers.contains(number) else { throw MalformedLine() }
        return number
    }

    /// The trailing "s2", or 1 at the end of the line.
    mutating func screen() throws -> Int {
        guard !isEmpty else { return 1 }
        let word = try word()
        guard word.first == "s", let screen = Int(word.dropFirst()), Self.screens.contains(screen) else {
            throw MalformedLine()
        }
        return screen
    }

    mutating func number(in range: ClosedRange<Double> = values) throws -> Double {
        let word = try word()
        guard word.utf8.allSatisfy(Self.numberBytes.contains), let number = Double(word), range.contains(number) else {
            throw MalformedLine()
        }
        return number
    }
}

// MARK: - Math

extension DrawFields {
    /// The kind of a math board if that comes next, else nil, and the word stays for the engine's own kinds.
    mutating func mathKind() -> MathBoardKind? {
        guard case let .word(word)? = rest.first, let kind = MathBoardKind(rawValue: word) else { return nil }
        rest = rest.dropFirst()
        return kind
    }

    typealias MapStyle = (kind: MapKind, side: LabelSide?, bend: Int)

    /// LaTeX with something in it.
    mutating func latex(limit: Int) throws -> String {
        guard case let latex = try DrawText.latex(try rawText(), limit: limit), !latex.isEmpty else {
            throw MalformedLine()
        }
        return latex
    }

    /// The LaTeX if a string comes next, else "".
    mutating func optionalLatex() throws -> String {
        guard case .text? = rest.first else { return "" }
        return try DrawText.latex(try rawText(), limit: MathLimits.symbolLength)
    }

    mutating func gridNumber() throws -> Int {
        guard let number = Int(try word()), (0...MathLimits.grid).contains(number) else { throw MalformedLine() }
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
                throw MalformedLine()
            }
        }
        return (kind ?? .plain, side, bend ?? 0)
    }

    /// Held to the range, because someone used to TikZ writes degrees.
    private mutating func bendAmount() throws -> Int {
        guard let bend = Int(try word()) else { throw MalformedLine() }
        return min(max(bend, -MathLimits.bend), MathLimits.bend)
    }

    /// The objects around a face, each once. Fewer than three have nothing between them.
    mutating func corners() throws -> [String] {
        let corners = try words().reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        guard corners.count >= 3 else { throw MalformedLine() }
        return corners
    }
}
