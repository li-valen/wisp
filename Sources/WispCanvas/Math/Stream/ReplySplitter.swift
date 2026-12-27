/// One part of the reply, in the order it arrived: what the engine's `Piece` has, and math.
public enum ReplyPiece: Equatable, Sendable {
    /// Text to speak. Never empty, and may stop anywhere in a line.
    case speech(String)
    case draw(DrawCommand)
    case math(MathCommand)
}

/// Splits a streamed reply into speech, draw commands and math. Use one for each reply, in place of the engine's
/// `StreamSplitter`, which still reads every line that is not math.
///
/// Speech is passed on at once. Only blanks at the start of a line are held, because an "@" may follow them. A draw line
/// is held until it ends; one that is malformed, or past its limits, is dropped and never spoken. The result does not
/// depend on where the chunks are cut, except that speech is cut there too.
public struct ReplySplitter: Sendable {
    private enum LineState {
        case undecided, speech, draw, overlong
    }

    /// Bytes in a draw line, well above any real one, and a whole letter can be one. A longer line is dropped, so an endless one cannot fill memory.
    private static let maxDrawLine = 16_384

    private var state = LineState.undecided
    /// The leading blanks of an undecided line, or a draw line so far.
    private var held = ""
    private var engine = StreamSplitter()
    private var limiter = MathLimiter()

    public init() {}

    public mutating func feed(_ chunk: String) -> [ReplyPiece] {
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
    public mutating func finish() -> [ReplyPiece] {
        var output = PieceList()
        switch state {
        case .undecided: output.append(speech: held[...])
        case .draw: endDrawLine(into: &output)
        case .speech, .overlong: break
        }
        self = ReplySplitter()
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
        if state == .draw {
            if MathLine.isMath(held) {
                if let command = MathLine.command(in: held), limiter.admits(command) { output.append(.math(command)) }
            } else {
                // The engine counts its own limits, so it has to see each of its lines, and only those.
                for case let .draw(command) in engine.feed(LiteralText.engineLine(held) + "\n") {
                    limiter.note(command)
                    output.append(.draw(command))
                }
            }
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
    private var pieces: [ReplyPiece] = []
    private var speech = ""

    mutating func append(speech text: Substring) { speech += text }

    mutating func append(_ piece: ReplyPiece) {
        flush()
        pieces.append(piece)
    }

    mutating func finished() -> [ReplyPiece] {
        flush()
        return pieces
    }

    private mutating func flush() {
        guard !speech.isEmpty else { return }
        pieces.append(.speech(speech))
        speech = ""
    }
}

/// Counts the math on a board, by the same rules as `MathBoard`. Sending a known id again is always allowed.
private struct MathLimiter {
    private var lines = 0
    private var objects: Set<String> = []
    private var maps: Set<MathBoard.Map.ID> = []
    private var faces: Set<MathBoard.Face.ID> = []
    private var vectors: Set<PlaneVector.ID> = []
    private var texts = 0

    /// A new board of the engine's starts the count again.
    mutating func note(_ command: DrawCommand) {
        switch command {
        case .board, .clear: self = MathLimiter()
        default: break
        }
    }

    mutating func admits(_ command: MathCommand) -> Bool {
        switch command {
        case .board:
            self = MathLimiter()
            return true
        case .math:
            guard lines < MathLimits.lines else { return false }
            lines += 1
            return true
        case let .obj(id, _, _, _):
            return Self.insert(id, into: &objects, limit: MathLimits.objects)
        case let .map(from, to, latex, _, _, bend):
            return Self.insert(.init(from: from, to: to, latex: latex, bend: bend), into: &maps, limit: MathLimits.maps)
        case let .commute(ids):
            return Self.insert(Set(ids), into: &faces, limit: MathLimits.faces)
        case .matrix:
            return true
        case let .vector(vector):
            return Self.insert(vector.id, into: &vectors, limit: MathLimits.vectors)
        case let .text(lines, _):
            texts += lines.count
            return texts <= TextLimits.linesOfAnswer
        }
    }

    private static func insert<ID: Hashable>(_ id: ID, into ids: inout Set<ID>, limit: Int) -> Bool {
        if ids.contains(id) { return true }
        guard ids.count < limit else { return false }
        ids.insert(id)
        return true
    }
}
