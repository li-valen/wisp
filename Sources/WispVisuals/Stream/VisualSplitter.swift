import WispCanvas

/// One part of the reply, in the order it arrived: what `ReplyPiece` has, and lines about stages.
public enum VisualPiece: Equatable, Sendable {
    /// Text to speak. Never empty, and may stop anywhere in a line.
    case speech(String)
    case draw(DrawCommand)
    case math(MathCommand)
    case stage(StageCommand)
    /// Over the person's screen, and on no board.
    case note(ScreenNote)
    /// A line about a stage, or a note for the screen, that could not be read, and why. Never spoken and never logged: it goes back to Claude with the next
    /// question, see `StageText`.
    case unread(line: String, reason: String)
}

/// Splits a streamed reply into speech and all the kinds of drawing. Use one for each reply, in place of `ReplySplitter`, which still
/// reads every line that is not about a stage.
///
/// Where the chunks are cut never changes the result, except that speech is cut there too.
public struct VisualSplitter: Sendable {
    private enum LineState { case start, passing, held, overlong }

    /// Bytes in a draw line. As many as the engine takes, because a whole letter can be one.
    private static let maxDrawLine = 16_384
    private static let (at, newline) = (UInt8(ascii: "@"), UInt8(ascii: "\n"))
    private static let blanks: Set<UInt8> = [UInt8(ascii: " "), UInt8(ascii: "\t"), UInt8(ascii: "\r")]

    private var state = LineState.start
    /// The blanks at the start of a line, or a draw line so far.
    private var line = ""
    private var others = ReplySplitter()

    public init() {}

    public mutating func feed(_ chunk: String) -> [VisualPiece] {
        var (pieces, rest) = ([VisualPiece](), chunk.utf8[...])
        while !rest.isEmpty {
            if state == .start { rest = begin(rest) }
            guard !rest.isEmpty else { break }
            let end = rest.firstIndex(of: Self.newline).map(rest.index(after:)) ?? rest.endIndex
            let isWhole = rest[..<end].last == Self.newline
            take(String(Substring(rest[..<end])), isWhole: isWhole, into: &pieces)
            rest = rest[end...]
        }
        return pieces
    }

    /// Ends the reply: hands over what was held and starts anew.
    public mutating func finish() -> [VisualPiece] {
        var pieces: [VisualPiece] = []
        if state == .held { endLine(into: &pieces) } else if state == .start, !line.isEmpty { pass(line, into: &pieces) }
        pieces += others.finish().map(VisualPiece.init)
        self = VisualSplitter()
        return pieces
    }

    /// Finds out from the first character that is not blank what kind of line it is.
    private mutating func begin(_ text: Substring.UTF8View) -> Substring.UTF8View {
        let start = text.firstIndex { !Self.blanks.contains($0) } ?? text.endIndex
        line += String(Substring(text[..<start]))
        if start < text.endIndex { state = text[start] == Self.at ? .held : .passing }
        return text[start...]
    }

    private mutating func take(_ text: String, isWhole: Bool, into pieces: inout [VisualPiece]) {
        switch state {
        case .start, .passing:
            pass(line + text, into: &pieces)
            line = ""
        case .held:
            line += text
            if line.utf8.count > Self.maxDrawLine { (state, line) = (.overlong, "") } else if isWhole { endLine(into: &pieces) }
        case .overlong: break
        }
        if isWhole { state = .start }
    }

    private mutating func endLine(into pieces: inout [VisualPiece]) {
        defer { line = "" }
        let text = line.last == "\n" ? String(line.dropLast()) : line
        if ScreenNote.isNote(text) { return pieces.append(ScreenNote(line: text).map(VisualPiece.note) ?? .unread(line: text, reason: ScreenNote.form)) }
        guard StageLine.isStage(text) else { return pass(StageLine.plane(text).map { $0 + "\n" } ?? line, into: &pieces) }
        for text in StageLine.steps(in: text) { read(text, into: &pieces) }
    }

    private func read(_ text: String, into pieces: inout [VisualPiece]) {
        do {
            pieces.append(.stage(try StageLine.command(in: text)))
            pieces += StageLine.lostRanges(in: text).map { .unread(line: $0, reason: "a range goes from one number to another one, between -10^12 and 10^12") }
        } catch {
            pieces.append(.unread(line: text.filter { $0 != "\r" }, reason: error.localizedDescription))
        }
    }

    private mutating func pass(_ text: String, into pieces: inout [VisualPiece]) {
        for piece in others.feed(text).map(VisualPiece.init) {
            // One chunk gives as few pieces of speech as possible.
            if case let .speech(more) = piece, case let .speech(words)? = pieces.last {
                pieces[pieces.count - 1] = .speech(words + more)
            } else {
                pieces.append(piece)
            }
        }
    }
}

extension VisualPiece {
    init(_ piece: ReplyPiece) {
        switch piece {
        case let .speech(text): self = .speech(text)
        case let .draw(command): self = .draw(command)
        case let .math(command): self = .math(command)
        }
    }
}
