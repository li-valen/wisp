import CoreGraphics

/// A board of which only a part can be seen yet. All of it is laid out already, so nothing on it ever has to move or change its size because the rest
/// comes. Wisp's own.
public extension LaidOutSheet {
    /// - Parameter seen: What has come so far of the same board, and what the voice is at.
    func showing(_ seen: LiveBoard) -> LaidOutSheet {
        switch self {
        case let .ink(board): .ink(board.showing(seen.ink))
        case let .lines(board): .lines(board.showing(seen.math))
        case let .diagram(board): .diagram(board.showing(seen.math))
        // One picture, whatever the voice is at.
        case let .plane(plane): .plane(plane.focusing(on: seen.math.focusedID))
        case .text: self
        }
    }
}

public extension LiveBoard {
    /// The same board with the highlight that another one has.
    func focused(like other: LiveBoard) -> LiveBoard {
        let ink = Board(
            kind: ink.kind, title: ink.title, nodes: ink.nodes, edges: ink.edges, groups: ink.groups, bars: ink.bars, dots: ink.dots, xAxis: ink.xAxis,
            yAxis: ink.yAxis, columns: ink.columns, focusedID: other.ink.focusedID
        )
        return LiveBoard(ink: ink, math: math.focusing(other.math.focusedID))
    }
}

extension LaidOutBoard {
    /// Lines come with the second of their nodes, and the axis of a timeline is there from the start.
    func showing(_ seen: Board) -> LaidOutBoard {
        let known = Set(seen.nodes.map(\.id)), links = Set(seen.edges.map(\.id)), named = Set(seen.groups.map(\.id))
        let columns = zip(columns, seen.columns).map { Column(frame: $0.frame, title: $0.title, items: Array($0.items.prefix($1.items.count))) }
        let drawing = Drawing(
            nodes: nodes.filter { known.contains($0.id) }, edges: edges.filter { !$0.isExpected && links.contains($0.id) && known.isSuperset(of: [$0.from, $0.to]) },
            groups: groups.filter { group in named.contains(group.id) && nodes.contains { $0.groupID == group.id && known.contains($0.id) } },
            timeline: timeline.map { Timeline(start: $0.start, end: $0.end, tickRadius: $0.tickRadius, ticks: $0.ticks.filter { known.contains($0.id) }) },
            columns: columns, bars: Array(bars.prefix(seen.bars.count)),
            plot: plot.map {
                Plot(frame: $0.frame, xTicks: $0.xTicks, yTicks: $0.yTicks, dotRadius: $0.dotRadius, dots: Array($0.dots.prefix(seen.dots.count)), xName: $0.xName, yName: $0.yName)
            }
        )
        return LaidOutBoard(kind: kind, size: size, scale: scale, title: title, drawing: drawing, focusedID: seen.focusedID)
    }
}

private extension LaidOutMathBoard {
    func showing(_ seen: MathBoard) -> LaidOutMathBoard {
        let known = Set(seen.lines.map(\.id))
        return LaidOutMathBoard(board: board.focusing(seen.focusedID), size: size, room: room, rows: rows.filter { known.contains($0.id) }, margin: margin, em: em)
    }
}

private extension LaidOutDiagram {
    func showing(_ seen: MathBoard) -> LaidOutDiagram {
        let known = Set(seen.objects.map(\.id)), maps = Set(seen.maps.map(\.id)), named = Set(seen.faces.map(\.id))
        return LaidOutDiagram(
            title: title, size: size, room: room, scale: scale, objects: objects.filter { known.contains($0.id) },
            arrows: arrows.filter { maps.contains($0.id) && known.isSuperset(of: [$0.id.from, $0.id.to]) }, faces: faces.filter { named.contains($0.id) && known.isSuperset(of: $0.id) },
            focusedID: seen.focusedID
        )
    }
}

private extension LaidOutPlane {
    func focusing(on id: String?) -> LaidOutPlane {
        LaidOutPlane(board: board.focusing(id), size: size, room: room, plane: plane, matrix: matrix, facts: facts, labels: labels, lines: lines, plays: plays)
    }
}
