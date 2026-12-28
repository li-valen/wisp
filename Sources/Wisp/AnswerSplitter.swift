import WispCanvas
import WispVisuals

/// What one line of an answer gave, or a part of a line.
struct AnswerLine: Equatable {
    let pieces: [VisualPiece]
    /// The line was math for a board, and nothing of it can be drawn: it is malformed, too long, or one too many.
    let isLostMath: Bool
}

/// Splits an answer into words and draw commands while it streams in.
///
/// `VisualSplitter` knows a draw line by the "@" at its start. Claude sometimes puts one right behind a sentence, a bullet or
/// another draw line, and that would be read out. So this starts a new line before every command first. Where the answer was
/// cut into pieces never changes the result.
struct AnswerSplitter {
    static let commands = StageLineName.all.union(ScreenNote.names).union([
        "point", "circle", "box", "arrow", "underline", "step", "pen", "marker", "board", "node", "edge", "group", "focus", "clear",
        "col", "item", "bar", "dot", "axis", "math", "obj", "map", "commute", "matrix", "vector",
        "text", "code",
    ])

    private var splitter = VisualSplitter()
    private var name = CommandName()
    private var line = Line()
    private var string = StringOverLines()
    /// The end of the text so far, if it could still become a command, such as "@poi".
    private var held = ""

    mutating func feed(_ chunk: String) -> [VisualPiece] { lines(in: chunk).flatMap(\.pieces) }
    mutating func finish() -> [VisualPiece] { lastLines().flatMap(\.pieces) }

    /// The same as `feed`, line by line, to tell which ones get lost. The math package drops those without a word.
    mutating func lines(in chunk: String) -> [AnswerLine] { read(separated(chunk)) }

    /// What is known about the line that arrives now. At its very beginning nobody knows.
    var nextLine: Captions.NextLine { !held.isEmpty || line.isDrawn ? .drawing : line.isBlank ? .unknown : .words }

    /// Hands over what is left. The start of a command that never came is dropped, like a draw line that was cut off.
    mutating func lastLines() -> [AnswerLine] {
        let isWhole = Self.commands.contains(held.dropFirst().lowercased())
        let last = read(string.end() + (isWhole ? "\n" + held : ""))
        let rest = ended(splitter.finish())
        self = AnswerSplitter()
        return last + [rest]
    }

    private mutating func read(_ text: String) -> [AnswerLine] {
        text.unicodeScalars.split(keeping: "\n").map { part in
            name.read(part)
            let pieces = splitter.feed(String(part))
            return part.last == "\n" ? ended(pieces) : AnswerLine(pieces: pieces, isLostMath: false)
        }
    }

    /// The splitter keeps a draw line to itself until it is complete, so all of it is in the last pieces.
    private mutating func ended(_ pieces: [VisualPiece]) -> AnswerLine {
        defer { name = CommandName() }
        return AnswerLine(pieces: pieces, isLostMath: name.isMath && !pieces.contains(where: \.isDrawn))
    }

    /// The words of an answer that also drew, as one paragraph. The draw lines between them left line breaks behind.
    static func joined(_ words: String) -> String {
        words.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    // MARK: - Finding commands inside a line

    private enum Finding { case command, unfinished, words }

    /// What matters about the line that is being read.
    private struct Line {
        var isBlank = true
        var isDrawn = false
        private var isQuoted = false
        private var isEscaped = false
        private var isInWord = false

        /// A command starts a word, and not inside a label.
        var canStartCommand: Bool { !isInWord && !(isDrawn && isQuoted) }

        mutating func read(_ scalar: Unicode.Scalar) {
            if scalar == "\n" { return self = Line() }
            if isBlank, scalar == "@" { isDrawn = true }
            if scalar == "\"", !isEscaped { isQuoted.toggle() }
            isEscaped = scalar == "\\" && !isEscaped
            isInWord = scalar.properties.isAlphabetic || scalar.properties.numericType != nil
            isBlank = isBlank && scalar.properties.isWhitespace
        }
    }

    private mutating func separated(_ chunk: String) -> String {
        let text = Array((held + chunk).unicodeScalars)
        held = ""
        var output = String.UnicodeScalarView()
        for (index, scalar) in text.enumerated() {
            if scalar == "@", line.canStartCommand, !string.isGoingOn {
                switch Self.finding(after: text[(index + 1)...]) {
                case .unfinished:
                    held.unicodeScalars.append(contentsOf: text[index...])
                    return String(output)
                case .command where string.isBetweenLines:
                    output.append(contentsOf: (string.end() + "\n").unicodeScalars)
                case .command where !line.isBlank:
                    output.append("\n")
                    (line, string) = (Line(), StringOverLines())
                case .command, .words:
                    break
                }
            }
            string.read(scalar, into: &output)
            line.read(scalar)
        }
        return String(output)
    }

    private static func finding(after rest: ArraySlice<Unicode.Scalar>) -> Finding {
        let letters = rest.prefix { $0.properties.isAlphabetic }
        let word = String(String.UnicodeScalarView(letters)).lowercased()
        if letters.count == rest.count { return commands.contains { $0.hasPrefix(word) } ? .unfinished : .words }
        guard commands.contains(word) else { return .words }
        guard let isString = WrittenCommand.isFollowedByString(word, rest.dropFirst(letters.count)) else { return .unfinished }
        return isString ? .command : .words
    }
}
