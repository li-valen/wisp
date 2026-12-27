import WispCanvas

/// Finds what a later rung repeats of the board that it goes on with. Claude may name that board again and write its first lines
/// once more. They are there already, so none of them is drawn twice, and the board does not start over.
struct RepeatedLines {
    /// What was repeated until now. Nil until the board is named again, and from the first line on that is new.
    private var again: LiveBoard?

    /// Whether the line is on the board already.
    mutating func contain(_ piece: ReplyPiece, on board: LiveBoard) -> Bool {
        if let title = piece.newTitle {
            let isSame = !board.isEmpty && title == board.title
            again = isSame ? LiveBoard().applying(piece) : nil
            return isSame
        }
        // A highlight adds nothing to the board, and may be somewhere else now.
        if case .draw(.focus) = piece { return false }
        guard let longer = again?.applying(piece) else { return false }
        again = board.starts(with: longer) ? longer : nil
        return again != nil
    }
}

extension ReplyPiece {
    /// The title of the board that this line starts, or nil for any other line.
    var newTitle: String? {
        switch self {
        case let .draw(.board(_, title)), let .math(.board(_, title)): return title
        case .speech, .draw, .math: return nil
        }
    }
}

private extension LiveBoard {
    /// Whether everything on the other board is on this one, too.
    func starts(with other: LiveBoard) -> Bool { ink.starts(with: other.ink) && math.starts(with: other.math) }
}

private extension Board {
    func starts(with other: Board) -> Bool {
        let areColumnsHere = other.columns.count <= columns.count && zip(columns, other.columns).allSatisfy { mine, theirs in
            mine.title == theirs.title && mine.items.starts(with: theirs.items)
        }
        let isAxisHere = [other.xAxis, other.yAxis] == ["", ""] || [other.xAxis, other.yAxis] == [xAxis, yAxis]
        return areColumnsHere && isAxisHere && dots.starts(with: other.dots) && other.nodes.allSatisfy(nodes.contains)
            && other.edges.allSatisfy(edges.contains) && other.groups.allSatisfy(groups.contains) && other.bars.allSatisfy(bars.contains)
    }
}

private extension MathBoard {
    func starts(with other: MathBoard) -> Bool {
        lines.starts(with: other.lines) && other.objects.allSatisfy(objects.contains) && other.faces.allSatisfy { faces.map(\.id).contains($0.id) }
            && other.maps.allSatisfy { map in maps.contains { $0.id == map.id && $0.kind == map.kind && $0.side == map.side } }
    }
}
