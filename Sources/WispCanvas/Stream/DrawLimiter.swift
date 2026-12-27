/// Counts what a reply has drawn, by the same rules as `Board`. Sending a known id again is always allowed.
struct DrawLimiter {
    private var board = BoardCount()
    /// Marks stay counted for the whole reply. `@board` and `@clear` only start a new board.
    private var marks = 0

    private struct BoardCount {
        var nodes: Set<String> = [], groups: Set<String> = [], bars: Set<String> = []
        var edges: Set<Board.Edge.ID> = []
        var dots = 0, columnRows = 0
        var objects: Set<String> = [], maps: Set<Board.Map.ID> = [], faces: Set<Board.Face.ID> = []
        var mathLines = 0
    }

    mutating func admits(_ command: DrawCommand) -> Bool {
        switch command {
        case .point, .circle, .box, .arrow, .underline, .step:
            return Self.add(1, to: &marks, limit: CanvasLimits.marks)
        case .board, .mathBoard, .clear:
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
        case .math, .obj, .map, .commute:
            return admitsMath(command)
        case .focus:
            return true
        }
    }

    private mutating func admitsMath(_ command: DrawCommand) -> Bool {
        switch command {
        case .math:
            return Self.add(1, to: &board.mathLines, limit: CanvasLimits.mathLines)
        case let .obj(id, _, _, _):
            return Self.insert(id, into: &board.objects, limit: CanvasLimits.objects)
        case let .map(from, to, latex, _, _, bend):
            let id = Board.Map.ID(from: from, to: to, latex: latex, bend: bend)
            return Self.insert(id, into: &board.maps, limit: CanvasLimits.maps)
        case let .commute(ids):
            return Self.insert(Set(ids), into: &board.faces, limit: CanvasLimits.faces)
        default:
            return true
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
