import WispCanvas

/// Splits an answer into words and draw commands while it streams in.
///
/// `ReplySplitter` knows a draw line by the "@" at its start. Claude sometimes puts one right behind a sentence, a bullet or
/// another draw line, and that would be read out. So this starts a new line before every command first. Where the answer was
/// cut into pieces never changes the result.
struct AnswerSplitter {
    static let commands: Set<String> = [
        "point", "circle", "box", "arrow", "underline", "step", "board", "node", "edge", "group", "focus", "clear",
        "col", "item", "bar", "dot", "axis", "math", "obj", "map", "commute", "matrix", "vector",
    ]

    private var lines = ReplySplitter()
    private var line = Line()
    /// The end of the text so far, if it could still become a command, such as "@poi".
    private var held = ""

    mutating func feed(_ chunk: String) -> [ReplyPiece] {
        lines.feed(separated(chunk))
    }

    /// Hands over what is left. The start of a command that never came is dropped, like a draw line that was cut off.
    mutating func finish() -> [ReplyPiece] {
        let isWhole = Self.commands.contains(held.dropFirst().lowercased())
        let last = isWhole ? lines.feed("\n" + held) : []
        let rest = lines.finish()
        self = AnswerSplitter()
        return last + rest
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
            if scalar == "@", line.canStartCommand {
                switch Self.finding(after: text[(index + 1)...]) {
                case .unfinished:
                    held.unicodeScalars.append(contentsOf: text[index...])
                    return String(output)
                case .command where !line.isBlank:
                    output.append("\n")
                    line = Line()
                case .command, .words:
                    break
                }
            }
            output.append(scalar)
            line.read(scalar)
        }
        return String(output)
    }

    private static func finding(after rest: ArraySlice<Unicode.Scalar>) -> Finding {
        let letters = rest.prefix { $0.properties.isAlphabetic }
        let word = String(String.UnicodeScalarView(letters)).lowercased()
        if letters.count == rest.count { return commands.contains { $0.hasPrefix(word) } ? .unfinished : .words }
        return commands.contains(word) ? .command : .words
    }
}
