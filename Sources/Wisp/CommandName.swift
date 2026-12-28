import WispVisuals

/// The command that a line of an answer starts with, read in as many parts as the line comes in.
struct CommandName {
    /// The commands that put something on a board of math or text, or start one.
    private static let math = ["math", "obj", "map", "matrix", "vector", "board", "text", "code"]
    /// As much of a line as a name needs, with the "@".
    private static let longest = 12

    private var start = ""

    mutating func read(_ part: Substring.UnicodeScalarView) {
        let rest = start.isEmpty ? part.drop { $0.properties.isWhitespace } : part
        start.unicodeScalars.append(contentsOf: rest.prefix(Self.longest - start.unicodeScalars.count))
    }

    /// Also true for a misspelled name such as "@maths", because its line is lost just the same.
    var isMath: Bool {
        guard start.first == "@" else { return false }
        return Self.math.contains(where: start.dropFirst().lowercased().hasPrefix)
    }
}

extension VisualPiece {
    var isDrawn: Bool { if case .speech = self { false } else { true } }
}

extension String.UnicodeScalarView {
    /// The parts that end with `separator`, and what is left after the last one.
    func split(keeping separator: Unicode.Scalar) -> [Substring.UnicodeScalarView] {
        let ends = indices.filter { self[$0] == separator }.map(index(after:))
        return zip([startIndex] + ends, ends + [endIndex]).map { self[$0 ..< $1] }.filter { !$0.isEmpty }
    }
}
