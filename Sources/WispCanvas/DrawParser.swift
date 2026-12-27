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
