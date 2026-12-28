import WispMath

/// A math board as text again, for an app that tells Claude what is on it. No picture says as much in as few tokens.
public extension MathBoard {
    /// The lines of the stream that make this board, in an order in which everything a line names is there already.
    var drawLines: [String] {
        let kind = kind ?? (!lines.isEmpty ? .math : !plane.isEmpty ? .plane : page.isEmpty ? .diagram : .text)
        return ["@board \(kind.rawValue) \(ReplySplitter.quoted(title))"]
            + lines.map { "@math \(ReplySplitter.quoted($0.latex))" + ($0.note.isEmpty ? "" : " " + ReplySplitter.quoted($0.note)) }
            + objects.map { "@obj \($0.id) \($0.row) \($0.col) \(ReplySplitter.quoted($0.latex))" }
            + drawableMaps.map(Self.line)
            + drawableFaces.map { "@commute " + $0.ids.joined(separator: " ") }
            + plane.drawLines + page.drawLines
            + (focusedID.map { ["@focus " + ($0.contains { $0 == " " || $0 == "\"" } ? ReplySplitter.quoted($0) : $0)] } ?? [])
    }

    private static func line(of map: Map) -> String {
        let label = map.latex.isEmpty ? "" : " " + ReplySplitter.quoted(map.latex)
        let kind = map.kind == .plain ? "" : " " + map.kind.rawValue
        return "@map \(map.from) \(map.to)" + label + kind + (map.side.map { " " + $0.rawValue } ?? "") + (map.bend == 0 ? "" : " bend \(map.bend)")
    }

    /// Everything on the board that has a name, as it is read aloud.
    var spokenNames: [String] {
        ([title] + lines.map(\.note)).map(MathText.spoken) + (lines.map(\.latex) + objects.map(\.latex) + maps.map(\.latex)).map(MathRenderer.readable)
            + plane.spokenNames + page.spokenHeadings
    }
}

public extension ReplySplitter {
    /// A string between quotes, written so that a splitter reads it back. Backslashes stay as they are, since they are LaTeX.
    /// Only one right before a quote has no way to be written, and is left out.
    static func quoted(_ text: String) -> String {
        let parts = text.split(separator: "\"", omittingEmptySubsequences: false).map { part in
            part.reversed().prefix { $0 == "\\" }.count.isMultiple(of: 2) ? part : part.dropLast()
        }
        return "\"" + parts.joined(separator: "\\\"") + "\""
    }
}
