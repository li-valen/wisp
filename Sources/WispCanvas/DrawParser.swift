import CoreGraphics

/// One part of the reply, in the order it arrived.
public enum Piece: Equatable, Sendable {
    /// Text to speak. Never empty, and may stop anywhere in a line.
    case speech(String)
    case draw(DrawCommand)
}

/// Splits a streamed reply into speech and draw commands. Use one splitter per reply.
///
/// Speech is passed on at once. Only blanks at the start of a line are held, because an "@" may follow them. A draw line
/// is held until it ends; one that is malformed, or past `CanvasLimits`, is dropped and never spoken. The result does not
/// depend on where the chunks are cut, except that speech is cut there too.
public struct StreamSplitter: Sendable {
    private enum LineState {
        case undecided, speech, draw, overlong
    }

    /// Bytes in a draw line, well above any real one. A longer line is dropped, so an endless one cannot fill memory.
    private static let maxDrawLine = 4096

    private var state = LineState.undecided
    /// The leading blanks of an undecided line, or a draw line so far.
    private var held = ""
    private var limiter = DrawLimiter()

    public init() {}

    public mutating func feed(_ chunk: String) -> [Piece] {
        var output = PieceList()
        var rest = chunk.utf8[...]
        while !rest.isEmpty {
            switch state {
            case .undecided: rest = decide(rest, into: &output)
            case .speech: rest = speak(rest, into: &output)
            case .draw, .overlong: rest = hold(rest, into: &output)
            }
        }
        return output.finished()
    }

    /// Ends the reply: hands over what was held and resets the splitter, limits included.
    public mutating func finish() -> [Piece] {
        var output = PieceList()
        switch state {
        case .undecided: output.append(speech: held[...])
        case .draw: endDrawLine(into: &output)
        case .speech, .overlong: break
        }
        self = StreamSplitter()
        return output.finished()
    }

    /// Looks for the first character that is not blank and picks the state from it.
    private mutating func decide(_ text: Substring.UTF8View, into output: inout PieceList) -> Substring.UTF8View {
        let start = text.firstIndex { !DrawByte.blanks.contains($0) } ?? text.endIndex
        held += Substring(text[..<start])
        guard start < text.endIndex else { return text[start...] }
        if text[start] == DrawByte.at {
            state = .draw
        } else {
            state = .speech
            output.append(speech: held[...])
        }
        held = ""
        return text[start...]
    }

    private mutating func speak(_ text: Substring.UTF8View, into output: inout PieceList) -> Substring.UTF8View {
        let newline = text.firstIndex(of: DrawByte.newline)
        let next = newline.map(text.index(after:)) ?? text.endIndex
        output.append(speech: Substring(text[..<next]))
        if newline != nil { state = .undecided }
        return text[next...]
    }

    private mutating func hold(_ text: Substring.UTF8View, into output: inout PieceList) -> Substring.UTF8View {
        let end = text.firstIndex(of: DrawByte.newline) ?? text.endIndex
        let line = text[..<end]
        if state == .draw, held.utf8.count + line.count <= Self.maxDrawLine {
            held += Substring(line)
        } else {
            state = .overlong
            held = ""
        }
        guard end < text.endIndex else { return text[end...] }
        endDrawLine(into: &output)
        return text[text.index(after: end)...]
    }

    private mutating func endDrawLine(into output: inout PieceList) {
        if state == .draw, let command = DrawLine.command(in: held), limiter.admits(command) {
            output.append(command)
        }
        held = ""
        state = .undecided
    }
}

private enum DrawByte {
    static let at = UInt8(ascii: "@"), newline = UInt8(ascii: "\n")
    static let blanks = [UInt8(ascii: " "), UInt8(ascii: "\t"), UInt8(ascii: "\r")]
}

/// Joins neighbouring speech, so one chunk gives as few pieces as possible.
private struct PieceList {
    private var pieces: [Piece] = []
    private var speech = ""

    mutating func append(speech text: Substring) {
        speech += text
    }

    mutating func append(_ command: DrawCommand) {
        flush()
        pieces.append(.draw(command))
    }

    mutating func finished() -> [Piece] {
        flush()
        return pieces
    }

    private mutating func flush() {
        guard !speech.isEmpty else { return }
        pieces.append(.speech(speech))
        speech = ""
    }
}

// MARK: - Limits

/// Counts what a reply has drawn, by the same rules as `Board`. Sending a known id again is always allowed.
private struct DrawLimiter {
    private var board = BoardCount()
    /// Marks stay counted for the whole reply. `@board` and `@clear` only start a new board.
    private var marks = 0

    private struct BoardCount {
        var nodes: Set<String> = [], groups: Set<String> = [], bars: Set<String> = []
        var edges: Set<Board.Edge.ID> = []
        var dots = 0, columnRows = 0
    }

    mutating func admits(_ command: DrawCommand) -> Bool {
        switch command {
        case .point, .circle, .box, .arrow, .underline, .step:
            return Self.add(1, to: &marks, limit: CanvasLimits.marks)
        case .board, .clear:
            board = BoardCount()
            return true
        case let .node(id, _, _):
            return Self.insert(id, into: &board.nodes, limit: CanvasLimits.nodes)
        case let .edge(from, to, _):
            return Self.insert(Board.Edge.ID(from: from, to: to), into: &board.edges, limit: CanvasLimits.edges)
        case let .group(id, _, _):
            return Self.insert(id, into: &board.groups, limit: CanvasLimits.nodes)
        case let .bar(label, _):
            return Self.insert(label, into: &board.bars, limit: CanvasLimits.marks)
        case .dot:
            return Self.add(1, to: &board.dots, limit: CanvasLimits.marks)
        case .col:
            return Self.add(1, to: &board.columnRows, limit: CanvasLimits.nodes)
        case .item:
            // An item that comes first also opens an untitled column.
            return Self.add(board.columnRows == 0 ? 2 : 1, to: &board.columnRows, limit: CanvasLimits.nodes)
        case .focus:
            return true
        }
    }

    private static func add(_ amount: Int, to count: inout Int, limit: Int) -> Bool {
        guard count < limit else { return false }
        count += amount
        return true
    }

    private static func insert<ID: Hashable>(_ id: ID, into ids: inout Set<ID>, limit: Int) -> Bool {
        if ids.contains(id) { return true }
        guard ids.count < limit else { return false }
        ids.insert(id)
        return true
    }
}

// MARK: - One draw line

private struct MalformedLine: Error {}

private enum DrawLine {
    /// The command in a whole line that starts with "@", or nil when any part of it is wrong or left over.
    static func command(in line: String) -> DrawCommand? {
        do {
            var fields = DrawFields(rest: try DrawTokenizer.tokens(in: line)[...])
            let name = try fields.word()
            let command = try screenCommand(name, &fields) ?? boardCommand(name, &fields)
            return fields.isEmpty ? command : nil
        } catch {
            return nil // The protocol asks for a malformed line to be dropped.
        }
    }

    private static func screenCommand(_ name: String, _ fields: inout DrawFields) throws -> DrawCommand? {
        switch name {
        case "@point":
            return .point(at: try fields.point(), label: fields.label(), screen: try fields.screen())
        case "@circle":
            return .circle(around: try fields.rect(), label: fields.label(), screen: try fields.screen())
        case "@box":
            return .box(around: try fields.rect(), label: fields.label(), screen: try fields.screen())
        case "@arrow":
            let (from, to) = (try fields.point(), try fields.point())
            return .arrow(from: from, to: to, label: fields.label(), screen: try fields.screen())
        case "@underline":
            let (at, width) = (try fields.point(), try fields.length())
            return .underline(at: at, width: width, label: fields.label(), screen: try fields.screen())
        case "@step":
            let number = try fields.stepNumber()
            return .step(number: number, at: try fields.point(), label: fields.label(), screen: try fields.screen())
        default:
            return nil
        }
    }

    private static func boardCommand(_ name: String, _ fields: inout DrawFields) throws -> DrawCommand {
        switch name {
        case "@board": return .board(kind: try fields.kind(), title: fields.label())
        case "@node":
            let (id, text) = (try fields.word(), try fields.visibleText())
            return .node(id: id, text: text, kind: try fields.isEmpty ? .step : fields.kind())
        case "@edge": return .edge(from: try fields.word(), to: try fields.word(), label: fields.label())
        case "@group": return .group(id: try fields.word(), title: try fields.text(), members: try fields.words())
        case "@bar": return .bar(label: try fields.visibleText(), value: try fields.number())
        case "@dot": return .dot(label: try fields.text(), x: try fields.number(), y: try fields.number())
        case "@col": return .col(title: try fields.text())
        case "@item": return .item(text: try fields.visibleText())
        case "@focus": return .focus(id: try fields.name())
        case "@clear": return .clear
        default: throw MalformedLine()
        }
    }
}

private enum DrawToken {
    /// `text` was in quotes, and is already cleaned and cut.
    case word(String), text(String)
}

/// Reads the tokens of a line from left to right. Every method throws when the next token does not fit.
private struct DrawFields {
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

    mutating func text() throws -> String {
        guard case let .text(text)? = rest.popFirst() else { throw MalformedLine() }
        return text
    }

    mutating func visibleText() throws -> String {
        guard case let text = try text(), !text.isEmpty else { throw MalformedLine() }
        return text
    }

    /// The label if one comes next, else "".
    mutating func label() -> String {
        guard case let .text(text)? = rest.first else { return "" }
        rest = rest.dropFirst()
        return text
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

// MARK: - Tokens

/// Works on scalars, not characters: a combining mark after a quote must not hide the quote.
private enum DrawTokenizer {
    static func tokens(in line: String) throws -> [DrawToken] {
        var tokens: [DrawToken] = []
        var rest = line.unicodeScalars[...]
        while let start = rest.firstIndex(where: { !isBlank($0) }) {
            rest = rest[start...]
            tokens.append(rest.first == "\"" ? .text(try takeText(&rest)) : .word(try takeWord(&rest)))
        }
        return tokens
    }

    private static func isBlank(_ scalar: Unicode.Scalar) -> Bool {
        scalar == " " || scalar == "\t" || scalar == "\r"
    }

    private static func takeWord(_ rest: inout Substring.UnicodeScalarView) throws -> String {
        let end = rest.firstIndex(where: isBlank) ?? rest.endIndex
        let word = rest[..<end]
        guard !word.contains("\"") else { throw MalformedLine() }
        rest = rest[end...]
        return String(Substring(word))
    }

    /// Takes a quoted string, which must be closed and followed by a blank or the end of the line.
    private static func takeText(_ rest: inout Substring.UnicodeScalarView) throws -> String {
        var raw = String.UnicodeScalarView()
        rest.removeFirst()
        while let scalar = rest.popFirst() {
            if scalar == "\"" {
                guard rest.first.map(isBlank) ?? true else { throw MalformedLine() }
                return clean(raw)
            }
            raw.append(contentsOf: scalar == "\\" ? takeEscape(&rest) : [scalar])
        }
        throw MalformedLine()
    }

    /// `\"` and `\\` stand for the second character and `\n` for a space. Any other backslash is kept as written.
    private static func takeEscape(_ rest: inout Substring.UnicodeScalarView) -> [Unicode.Scalar] {
        guard let next = rest.first, next == "\"" || next == "\\" || next == "n" else { return ["\\"] }
        rest.removeFirst()
        return [next == "n" ? " " : next]
    }

    /// One space for each run of blanks and control characters, no marks that reorder text, and cut to the limit.
    private static func clean(_ raw: String.UnicodeScalarView) -> String {
        var text = String.UnicodeScalarView()
        for scalar in raw where !isReordering(scalar) {
            let isSpace = scalar.properties.isWhitespace || scalar.properties.generalCategory == .control
            guard isSpace else { text.append(scalar); continue }
            if let last = text.last, last != " " { text.append(" ") }
        }
        if text.last == " " { text.removeLast() }
        let label = String(text)
        return label.count > CanvasLimits.labelLength ? label.prefix(CanvasLimits.labelLength - 1) + "…" : label
    }

    private static func isReordering(_ scalar: Unicode.Scalar) -> Bool {
        (0x202A...0x202E).contains(scalar.value) || (0x2066...0x2069).contains(scalar.value)
    }
}
