/// Counts what a reply has drawn, by the same rules as `LiveBoard`. Sending a known id again is always allowed.
struct DrawLimiter {
    private var board = BoardCount()
    /// Marks stay counted for the whole reply. `@board` and `@clear` only start a new board.
    private var marks = 0

    private struct BoardCount {
        var nodes: Set<String> = [], groups: Set<String> = [], bars: Set<String> = []
        var edges: Set<Board.Edge.ID> = []
        var dots = 0, columnRows = 0
        var objects: Set<String> = [], maps: Set<MathBoard.Map.ID> = [], faces: Set<MathBoard.Face.ID> = []
        var lines = 0
    }

    mutating func admits(_ piece: Piece) -> Bool {
        switch piece {
        case .speech: return true
        case let .draw(command): return admits(command)
        case let .math(command): return admits(command)
        }
    }

    private mutating func admits(_ command: DrawCommand) -> Bool {
        switch command {
        case .point, .circle, .box, .arrow, .underline, .step:
            return Self.add(1, to: &marks, limit: CanvasLimits.marks)
        case .board, .clear:
            board = BoardCount()
            return true
        case let .node(id, _, _):
            return Self.insert(id, into: &board.nodes, limit: CanvasLimits.nodes)
        case let .edge(from, to, _):
            return Self.insert(Board.Edge.ID(from: from, to: to), into: &board.edges, limit: CanvasLimits.edges)
        case let .group(id, _, _):
            return Self.insert(id, into: &board.groups, limit: CanvasLimits.nodes)
        case let .bar(label, _):
            return Self.insert(label, into: &board.bars, limit: CanvasLimits.marks)
        case .dot:
            return Self.add(1, to: &board.dots, limit: CanvasLimits.marks)
        case .col:
            return Self.add(1, to: &board.columnRows, limit: CanvasLimits.nodes)
        case .item:
            // An item that comes first also opens an untitled column.
            return Self.add(board.columnRows == 0 ? 2 : 1, to: &board.columnRows, limit: CanvasLimits.nodes)
        case .focus:
            return true
        }
    }

    private mutating func admits(_ command: MathCommand) -> Bool {
        switch command {
        case .board:
            board = BoardCount()
            return true
        case .math:
            return Self.add(1, to: &board.lines, limit: MathLimits.lines)
        case let .obj(id, _, _, _):
            return Self.insert(id, into: &board.objects, limit: MathLimits.objects)
        case let .map(from, to, latex, _, _, bend):
            return Self.insert(.init(from: from, to: to, latex: latex, bend: bend), into: &board.maps, limit: MathLimits.maps)
        case let .commute(ids):
            return Self.insert(Set(ids), into: &board.faces, limit: MathLimits.faces)
        }
    }

    private static func add(_ amount: Int, to count: inout Int, limit: Int) -> Bool {
        guard count < limit else { return false }
        count += amount
        return true
    }

    private static func insert<ID: Hashable>(_ id: ID, into ids: inout Set<ID>, limit: Int) -> Bool {
        if ids.contains(id) { return true }
        guard ids.count < limit else { return false }
        ids.insert(id)
        return true
    }
}
