/// Lines of math, a commutative diagram or a plane, as far as it has been drawn. Immutable: `applying` returns the next one.
///
/// Arrays keep the order of arrival. Sending an object, map or face again updates it in place, so the layout stays stable
/// while a board streams in.
public struct MathBoard: Equatable, Sendable {
    /// One displayed line. Lines are never replaced, so equal ones may follow each other.
    public struct Line: Equatable, Sendable, Identifiable {
        /// Counts from 1 in the order of arrival.
        public let number: Int
        public let latex: String
        /// A short reason, or "".
        public let note: String
        /// The number as text, which is what `@focus 2` refers to.
        public var id: String { String(number) }

        public init(number: Int, latex: String, note: String = "") {
            self.number = number
            self.latex = latex
            self.note = note
        }
    }

    /// Rows count down and columns to the right. Only the order matters: the first may be 0 or 1, with gaps between.
    /// The stream may put two objects in one cell.
    public struct Object: Equatable, Sendable, Identifiable {
        public let id: String
        public let row: Int
        public let col: Int
        public let latex: String

        public init(id: String, row: Int, col: Int, latex: String) {
            self.id = id
            self.row = row
            self.col = col
            self.latex = latex
        }
    }

    /// Identified by its ends, label and bend, so parallel maps are all kept. The stream may leave out their bends, and
    /// they then share a path. `from` and `to` may be equal, which is a loop.
    public struct Map: Equatable, Sendable, Identifiable {
        public struct ID: Hashable, Sendable {
            public let from: String
            public let to: String
            public let latex: String
            public let bend: Int
        }

        public let id: ID
        public let kind: MapKind
        /// The side of the label, or nil to let the layout pick.
        public let side: LabelSide?
        /// How many objects were there when the map arrived, or nil when that is not known. The layout picks the side of
        /// its label from those alone, so that a label never changes sides because the diagram grew.
        public let objectsBefore: Int?

        public var from: String { id.from }
        public var to: String { id.to }
        /// The label, or "".
        public var latex: String { id.latex }
        /// 0 is straight. Positive curves to the walker's left, negative to the right, up to `MathLimits.bend`.
        public var bend: Int { id.bend }

        public init(
            from: String, to: String, latex: String = "", kind: MapKind = .plain, side: LabelSide? = nil, bend: Int = 0,
            objectsBefore: Int? = nil
        ) {
            id = ID(from: from, to: to, latex: latex, bend: bend)
            self.kind = kind
            self.side = side
            self.objectsBefore = objectsBefore
        }
    }

    /// A face that commutes, given by the objects around it. The same objects in another order are the same face.
    public struct Face: Equatable, Sendable, Identifiable {
        public let ids: [String]
        public var id: Set<String> { Set(ids) }

        public init(ids: [String]) { self.ids = ids }
    }

    /// Nil when no `@board` line named one of them.
    public let kind: MathBoardKind?
    public let title: String
    public let lines: [Line]
    public let objects: [Object]
    /// Every map received, including those whose objects have not arrived. Only `drawableMaps` are drawn.
    public let maps: [Map]
    /// Every face received. Only `drawableFaces` are drawn.
    public let faces: [Face]
    /// The object or line last named by `@focus`. It may be unknown.
    public let focusedID: String?
    /// The matrix of a plane, and its vectors.
    public let plane: PlaneFigure
    /// What is written on a board of text.
    public let page: TextPage

    public init(
        kind: MathBoardKind? = nil, title: String = "", lines: [Line] = [], objects: [Object] = [], maps: [Map] = [],
        faces: [Face] = [], focusedID: String? = nil, plane: PlaneFigure = PlaneFigure(), page: TextPage = TextPage()
    ) {
        self.kind = kind
        self.title = title
        self.lines = lines
        self.objects = objects
        self.maps = maps
        self.faces = faces
        self.focusedID = focusedID
        self.plane = plane
        self.page = page
    }

    /// The maps whose two ends are both on the board.
    public var drawableMaps: [Map] {
        let known = Set(objects.map(\.id))
        return maps.filter { known.contains($0.from) && known.contains($0.to) }
    }

    /// The faces with at least three objects, all on the board.
    public var drawableFaces: [Face] {
        let known = Set(objects.map(\.id))
        return faces.filter { $0.id.count >= 3 && $0.id.isSubset(of: known) }
    }
}

// MARK: - Applying commands

public extension MathBoard {
    /// The board after `command`. Additions past `MathLimits` leave it unchanged, and `.board` starts a new one.
    func applying(_ command: MathCommand) -> MathBoard {
        switch command {
        case let .board(kind, title):
            return MathBoard(kind: kind, title: title)
        case let .math(latex, note):
            guard lines.count < MathLimits.lines else { return self }
            // The voice goes on to the new line, so an older one gives its highlight back.
            return with(lines: lines + [Line(number: lines.count + 1, latex: latex, note: note)]).focusing(nil)
        case let .obj(id, row, col, latex):
            let cells = 0 ... MathLimits.grid
            let object = Object(id: id, row: cells.nearest(to: row), col: cells.nearest(to: col), latex: latex)
            return with(objects: objects.upserting(object, limit: MathLimits.objects))
        case let .map(from, to, latex, kind, side, bend):
            let bend = (-MathLimits.bend ... MathLimits.bend).nearest(to: bend)
            let known = maps.first { $0.id == Map.ID(from: from, to: to, latex: latex, bend: bend) }
            let map = Map(
                from: from, to: to, latex: latex, kind: kind, side: side, bend: bend,
                objectsBefore: known.map(\.objectsBefore) ?? objects.count
            )
            return with(maps: maps.upserting(map, limit: MathLimits.maps))
        case let .commute(ids):
            return with(faces: faces.upserting(Face(ids: ids), limit: MathLimits.faces))
        case let .matrix(matrix):
            return with(plane: plane.with(matrix)).focusing(nil)
        case let .vector(vector):
            return with(plane: plane.adding(vector))
        case let .text(lines, number):
            return writing(page.applying(lines, number: number))
        }
    }

    internal func writing(_ page: TextPage) -> MathBoard { with(page: page).focusing(nil) }

    func focusing(_ id: String?) -> MathBoard {
        MathBoard(kind: kind, title: title, lines: lines, objects: objects, maps: maps, faces: faces, focusedID: id, plane: plane, page: page)
    }

    /// The same board under another title.
    internal func titled(_ title: String) -> MathBoard {
        MathBoard(kind: kind, title: title, lines: lines, objects: objects, maps: maps, faces: faces, focusedID: focusedID, plane: plane, page: page)
    }

    private func with(
        lines: [Line]? = nil, objects: [Object]? = nil, maps: [Map]? = nil, faces: [Face]? = nil, plane: PlaneFigure? = nil, page: TextPage? = nil
    ) -> MathBoard {
        MathBoard(
            kind: kind, title: title, lines: lines ?? self.lines, objects: objects ?? self.objects, maps: maps ?? self.maps,
            faces: faces ?? self.faces, focusedID: focusedID, plane: plane ?? self.plane, page: page ?? self.page
        )
    }
}

private extension Array where Element: Identifiable {
    /// Replaces the element with the same id in place, or appends while there is room.
    func upserting(_ element: Element, limit: Int) -> [Element] {
        guard contains(where: { $0.id == element.id }) else { return count < limit ? self + [element] : self }
        return map { $0.id == element.id ? element : $0 }
    }
}

private extension ClosedRange<Int> {
    func nearest(to value: Int) -> Int { Swift.max(lowerBound, Swift.min(upperBound, value)) }
}
