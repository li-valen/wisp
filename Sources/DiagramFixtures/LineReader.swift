import WispDiagram

/// Reads the diagram lines of the stream, so that the examples are written the way the model writes them.
///
/// For tests and pictures only. The app's own parser has the limits and the tolerance that a live stream needs.
public enum LineReader {
    public static func diagram(_ stream: String) -> Diagram {
        lines(stream).reduce(Diagram()) { $0.applying($1) }
    }

    public static func lines(_ stream: String) -> [DiagramLine] {
        stream.split(separator: "\n").map(String.init).filter { !$0.allSatisfy(\.isWhitespace) }.map { text in
            guard let line = line(tokens(text)) else { preconditionFailure("not a diagram line: \(text)") }
            return line
        }
    }

    private static func line(_ tokens: [String]) -> DiagramLine? {
        guard let name = tokens.first else { return nil }
        let rest = Array(tokens.dropFirst())
        switch name {
        case "@board" where rest.first == "diagram": return .board(title: rest.count > 1 ? rest[1] : "")
        case "@obj" where rest.count == 4:
            guard let row = Int(rest[1]), let col = Int(rest[2]) else { return nil }
            return .object(id: rest[0], row: row, col: col, latex: rest[3])
        case "@map" where rest.count >= 3: return map(rest)
        case "@commute" where rest.count >= 2: return .commute(ids: rest)
        case "@focus" where rest.count == 1: return .focus(id: rest[0])
        case "@clear" where rest.isEmpty: return .clear
        default: return nil
        }
    }

    private static func map(_ rest: [String]) -> DiagramLine? {
        var (kind, side, bend) = (MapKind.plain, LabelSide?.none, 0)
        var options = rest.dropFirst(3)
        while let word = options.popFirst() {
            if let known = MapKind(rawValue: word) {
                kind = known
            } else if let known = LabelSide(rawValue: word) {
                side = known
            } else if word == "bend", let number = options.popFirst().flatMap(Int.init) {
                bend = number
            } else {
                return nil
            }
        }
        return .map(from: rest[0], to: rest[1], latex: rest[2], kind: kind, side: side, bend: bend)
    }

    /// Words and quoted strings. Only `\"` is an escape; every other backslash belongs to the LaTeX.
    private static func tokens(_ line: String) -> [String] {
        var tokens: [String] = []
        var rest = Substring(line)
        while let start = rest.firstIndex(where: { !$0.isWhitespace }) {
            rest = rest[start...]
            guard rest.first == "\"" else {
                let word = rest.prefix { !$0.isWhitespace }
                tokens.append(String(word))
                rest = rest[word.endIndex...]
                continue
            }
            var text = ""
            rest.removeFirst()
            while let next = rest.popFirst(), next != "\"" {
                if next == "\\", rest.first == "\"" { text.append(rest.removeFirst()) } else { text.append(next) }
            }
            tokens.append(text)
        }
        return tokens
    }
}
