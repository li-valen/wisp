/// Takes the "@do" lines out of a streamed reply. Use one splitter per reply. Only lines with the `StepMark` of this launch are
/// steps. One that starts with "@do" alone is unreadable: Claude forgot the ending, or reads out a line from the screen.
///
/// All other text goes on at once and unchanged. Only the start of a line is held, while it may still become an "@do" line.
/// An "@do" line is held until it ends. The result does not depend on where the chunks are cut, except that text is cut
/// there too.
public struct HandsSplitter: Sendable {
    private enum LineState {
        case start, text, step
        /// Too long or without the ending of the mark, and already reported.
        case refused
    }

    private static let bareLength = StepMark.start.utf8.count
    private static let newline = UInt8(ascii: "\n")
    /// The canvas counts the same three as blanks.
    private static let blanks = Array(" \t\r".utf8)

    private let mark: StepMark
    private let markBytes: [UInt8]
    private var state = LineState.start
    /// What was held back of a line's start, or an "@do" line so far.
    private var held = ""
    /// How many bytes of the mark the line's start has so far.
    private var matched = 0

    public init(mark: StepMark = .ofThisLaunch) {
        self.mark = mark
        markBytes = Array(mark.text.utf8)
    }

    public mutating func feed(_ chunk: String) -> [HandsPiece] {
        var output = PieceList()
        var rest = chunk.utf8[...]
        while !rest.isEmpty {
            switch state {
            case .start: rest = decide(rest, into: &output)
            case .text: rest = pass(rest, into: &output)
            case .step, .refused: rest = collect(rest, into: &output)
            }
        }
        return output.finished()
    }

    /// Takes the last line as complete and resets the splitter. Call it only when the reply ended normally: a line that was
    /// cut off can look like a whole one.
    public mutating func finish() -> [HandsPiece] {
        var output = PieceList()
        switch state {
        case .start where isMark: output.append(.unreadable)
        case .start: output.append(text: held[...])
        case .step: endStep(into: &output)
        case .text, .refused: break
        }
        self = HandsSplitter(mark: mark)
        return output.finished()
    }

    /// Reads on until it is clear whether the line is an "@do" line.
    private mutating func decide(_ bytes: Substring.UTF8View, into output: inout PieceList) -> Substring.UTF8View {
        let end = bytes.indices.first { !isStillOpen(after: bytes[$0]) } ?? bytes.endIndex
        held += Substring(bytes[..<end])
        guard end < bytes.endIndex else { return bytes[end...] }
        let isWord = bytes[end] == Self.newline || Self.blanks.contains(bytes[end])
        if isWord, matched == markBytes.count {
            state = .step
        } else if isWord, isMark {
            state = .refused
            output.append(.unreadable)
            held = ""
        } else {
            state = .text
            output.append(text: held[...])
            held = ""
        }
        matched = 0
        return bytes[end...]
    }

    /// Whether the line has begun with the mark, with or without its ending.
    private var isMark: Bool { matched == markBytes.count || matched == Self.bareLength }

    /// Whether the line can still go either way with this byte. Counts the bytes of the mark.
    private mutating func isStillOpen(after byte: UInt8) -> Bool {
        if matched == 0, Self.blanks.contains(byte) { return true }
        guard matched < markBytes.count, byte == markBytes[matched] else { return false }
        matched += 1
        return true
    }

    private mutating func pass(_ bytes: Substring.UTF8View, into output: inout PieceList) -> Substring.UTF8View {
        let newline = bytes.firstIndex(of: Self.newline)
        let next = newline.map(bytes.index(after:)) ?? bytes.endIndex
        output.append(text: Substring(bytes[..<next]))
        if newline != nil { state = .start }
        return bytes[next...]
    }

    /// A line that gets too long is reported right away and not kept, so an endless one cannot fill memory.
    private mutating func collect(_ bytes: Substring.UTF8View, into output: inout PieceList) -> Substring.UTF8View {
        let end = bytes.firstIndex(of: Self.newline) ?? bytes.endIndex
        let more = bytes[..<end]
        if state == .step, held.utf8.count + more.count <= LineLimits.bytes {
            held += Substring(more)
        } else if state == .step {
            output.append(.unreadable)
            held = ""
            state = .refused
        }
        guard end < bytes.endIndex else { return bytes[end...] }
        if state == .step { endStep(into: &output) }
        state = .start
        return bytes[bytes.index(after: end)...]
    }

    private mutating func endStep(into output: inout PieceList) {
        output.append(HandLine.step(in: held, mark: mark).map(HandsPiece.step) ?? .unreadable)
        held = ""
    }
}

/// Joins neighbouring text, so one chunk gives as few pieces as possible.
private struct PieceList {
    private var pieces: [HandsPiece] = []
    private var text = ""

    mutating func append(text more: Substring) {
        text += more
    }

    mutating func append(_ piece: HandsPiece) {
        flush()
        pieces.append(piece)
    }

    mutating func finished() -> [HandsPiece] {
        flush()
        return pieces
    }

    private mutating func flush() {
        guard !text.isEmpty else { return }
        pieces.append(.text(text))
        text = ""
    }
}
