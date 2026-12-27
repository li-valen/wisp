/// Everything drawn on the board so far. Immutable: `applying` returns the next board.
///
/// Arrays keep the order in which things first arrived. Sending a node, edge, group or bar again updates it in place,
/// so the layout stays stable while a board streams in.
public struct Board: Equatable, Sendable {
    public struct Node: Equatable, Sendable, Identifiable {
        public let id: String
        public let text: String
        public let kind: NodeKind

        public init(id: String, text: String, kind: NodeKind = .step) {
            self.id = id
            self.text = text
            self.kind = kind
        }
    }

    /// Identified by its two ends. `from` and `to` may be equal, which is a loop on one node.
    public struct Edge: Equatable, Sendable, Identifiable {
        public struct ID: Hashable, Sendable {
            public let from: String
            public let to: String

            public init(from: String, to: String) {
                self.from = from
                self.to = to
            }
        }

        public let from: String
        public let to: String
        public let label: String
        public var id: ID { ID(from: from, to: to) }

        public init(from: String, to: String, label: String = "") {
            self.from = from
            self.to = to
            self.label = label
        }
    }

    /// `members` are node ids. Some may be unknown, and one node may be listed in several groups.
    public struct Group: Equatable, Sendable, Identifiable {
        public let id: String
        public let title: String
        public let members: [String]

        public init(id: String, title: String, members: [String]) {
            self.id = id
            self.title = title
            self.members = members
        }
    }

    /// Identified by its label. `value` is finite and may be negative.
    public struct Bar: Equatable, Sendable, Identifiable {
        public let label: String
        public let value: Double
        public var id: String { label }

        public init(label: String, value: Double) {
            self.label = label
            self.value = value
        }
    }

    /// Labels may repeat, so identify a dot by its index. `x` and `y` are finite, in chart units with y pointing up.
    public struct Dot: Equatable, Sendable {
        public let label: String
        public let x: Double
        public let y: Double

        public init(label: String, x: Double, y: Double) {
            self.label = label
            self.x = x
            self.y = y
        }
    }

    /// Titles may repeat, so identify a column by its index.
    public struct Column: Equatable, Sendable {
        public let title: String
        public let items: [String]

        public init(title: String, items: [String] = []) {
            self.title = title
            self.items = items
        }
    }

    /// How the engine lays the board out. Means nothing when there is a `mathKind`.
    public let kind: BoardKind
    /// Set for a board of math, which the engine only gives its paper and its title.
    public let mathKind: MathBoardKind?
    public let title: String
    public let nodes: [Node]
    /// Every edge received, including those whose nodes have not arrived. Lay out `drawableEdges` instead.
    public let edges: [Edge]
    public let groups: [Group]
    public let bars: [Bar]
    public let dots: [Dot]
    public let columns: [Column]
    public let lines: [MathLine]
    public let objects: [Object]
    /// Every map received, including those whose objects have not arrived. Lay out `drawableMaps` instead.
    public let maps: [Map]
    /// Every face received. Lay out `drawableFaces` instead.
    public let faces: [Face]
    /// The last id sent with `@focus`: a node, an object or a math line. It may be unknown.
    public let focusedID: String?

    public init(
        kind: BoardKind = .flow, mathKind: MathBoardKind? = nil, title: String = "", nodes: [Node] = [], edges: [Edge] = [], groups: [Group] = [],
        bars: [Bar] = [], dots: [Dot] = [], columns: [Column] = [], lines: [MathLine] = [], objects: [Object] = [],
        maps: [Map] = [], faces: [Face] = [], focusedID: String? = nil
    ) {
        self.kind = kind
        self.mathKind = mathKind
        self.title = title
        self.nodes = nodes
        self.edges = edges
        self.groups = groups
        self.bars = bars
        self.dots = dots
        self.columns = columns
        self.lines = lines
        self.objects = objects
        self.maps = maps
        self.faces = faces
        self.focusedID = focusedID
    }

    /// True when there is nothing to show, not even a title.
    public var isEmpty: Bool {
        title.isEmpty && nodes.isEmpty && bars.isEmpty && dots.isEmpty && columns.isEmpty && lines.isEmpty
            && objects.isEmpty
    }

    /// The edges whose two ends are both on the board.
    public var drawableEdges: [Edge] {
        let known = Set(nodes.map(\.id))
        return edges.filter { known.contains($0.from) && known.contains($0.to) }
    }
}

// MARK: - Applying commands

public extension Board {
    /// The board after `command`. Screen commands, and additions past `CanvasLimits`, leave it unchanged.
    /// `@board` starts a new board and `@clear` returns to `Board()`.
    func applying(_ command: DrawCommand) -> Board {
        switch command {
        case let .board(kind, title):
            return Board(kind: kind, title: title)
        case let .mathBoard(kind, title):
            return Board(mathKind: kind, title: title)
        case let .node(id, text, kind):
            return with(nodes: nodes.upserting(Node(id: id, text: text, kind: kind), limit: CanvasLimits.nodes))
        case let .edge(from, to, label):
            return with(edges: edges.upserting(Edge(from: from, to: to, label: label), limit: CanvasLimits.edges))
        case let .group(id, title, members):
            let group = Group(id: id, title: title, members: members)
            return with(groups: groups.upserting(group, limit: CanvasLimits.nodes))
        case let .bar(label, value):
            guard value.isFinite else { return self }
            return with(bars: bars.upserting(Bar(label: label, value: value), limit: CanvasLimits.marks))
        case let .dot(label, x, y):
            guard x.isFinite, y.isFinite, dots.count < CanvasLimits.marks else { return self }
            return with(dots: dots + [Dot(label: label, x: x, y: y)])
        case let .col(title):
            guard hasColumnRoom else { return self }
            return with(columns: columns + [Column(title: title)])
        case let .item(text):
            return addingItem(text)
        case .math, .obj, .map, .commute:
            return applyingMath(command)
        case let .focus(id):
            return with(focusedID: id)
        case .clear:
            return Board()
        case .point, .circle, .box, .arrow, .underline, .step:
            return self
        }
    }
}

private extension Board {
    var hasColumnRoom: Bool {
        columns.reduce(0) { $0 + 1 + $1.items.count } < CanvasLimits.nodes
    }

    /// Adds to the last column, or to a new untitled one when an item comes first.
    func addingItem(_ text: String) -> Board {
        guard hasColumnRoom else { return self }
        let last = columns.last ?? Column(title: "")
        return with(columns: columns.dropLast() + [Column(title: last.title, items: last.items + [text])])
    }

    func applyingMath(_ command: DrawCommand) -> Board {
        switch command {
        case let .math(latex, note):
            guard lines.count < CanvasLimits.mathLines else { return self }
            // The voice goes on to the new line, so an older one gives its highlight back.
            return with(lines: lines + [MathLine(number: lines.count + 1, latex: latex, note: note)], focusedID: .some(nil))
        case let .obj(id, row, col, latex):
            let object = Object(id: id, row: row, col: col, latex: latex)
            return with(objects: objects.upserting(object, limit: CanvasLimits.objects))
        case let .map(from, to, latex, kind, side, bend):
            let id = Map.ID(from: from, to: to, latex: latex, bend: bend)
            let known = maps.first { $0.id == id }
            let map = Map(
                from: from, to: to, latex: latex, kind: kind, side: side, bend: bend,
                objectsBefore: known.map(\.objectsBefore) ?? objects.count
            )
            return with(maps: maps.upserting(map, limit: CanvasLimits.maps))
        case let .commute(ids):
            return with(faces: faces.upserting(Face(ids: ids), limit: CanvasLimits.faces))
        default:
            return self
        }
    }

    func with(
        nodes: [Node]? = nil, edges: [Edge]? = nil, groups: [Group]? = nil, bars: [Bar]? = nil,
        dots: [Dot]? = nil, columns: [Column]? = nil, lines: [MathLine]? = nil, objects: [Object]? = nil,
        maps: [Map]? = nil, faces: [Face]? = nil, focusedID: String?? = nil
    ) -> Board {
        Board(
            kind: kind, mathKind: mathKind, title: title, nodes: nodes ?? self.nodes, edges: edges ?? self.edges,
            groups: groups ?? self.groups, bars: bars ?? self.bars, dots: dots ?? self.dots,
            columns: columns ?? self.columns, lines: lines ?? self.lines, objects: objects ?? self.objects,
            maps: maps ?? self.maps, faces: faces ?? self.faces, focusedID: focusedID ?? self.focusedID
        )
    }
}

private extension Array where Element: Identifiable {
    /// Replaces the element with the same id in place, or appends while there is room.
    func upserting(_ element: Element, limit: Int) -> [Element] {
        guard contains(where: { $0.id == element.id }) else {
            return count < limit ? self + [element] : self
        }
        return map { $0.id == element.id ? element : $0 }
    }
}
