import WispCanvas

/// Finds what a later rung repeats of the board that it goes on with. Claude may name that board again and write its first lines
/// once more. They are there already, so none of them is drawn twice, and the board does not start over.
struct RepeatedLines {
    /// False for an answer that comes from Claude now. There, naming a board means to draw it anew.
    let isLookedFor: Bool
    /// What was repeated until now. Nil until the board is named again, and from the first line on that is new.
    private let again: LiveBoard?

    init(isLookedFor: Bool) { self.init(isLookedFor: isLookedFor, again: nil) }

    private init(isLookedFor: Bool, again: LiveBoard?) { (self.isLookedFor, self.again) = (isLookedFor, again) }

    /// The board with the line on it, which is the same board if the line was there already.
    func adding(_ piece: ReplyPiece, to board: LiveBoard) -> (RepeatedLines, LiveBoard) {
        // A highlight is no line of the board, and may be somewhere else now.
        if case .draw(.focus) = piece { return (self, board.applying(piece)) }
        let isBoard = piece.newTitle.map { !board.isEmpty && $0 == board.title } ?? false
        let longer = isBoard ? LiveBoard().applying(piece) : again?.applying(piece)
        guard isLookedFor, let longer, board.starts(with: longer) else {
            return (RepeatedLines(isLookedFor: isLookedFor), board.applying(piece))
        }
        return (RepeatedLines(isLookedFor: true, again: longer), board)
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
