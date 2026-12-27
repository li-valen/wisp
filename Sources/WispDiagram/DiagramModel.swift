/// A commutative diagram so far. Immutable: `applying` returns the next one.
///
/// Arrays keep the order of arrival. Sending an object or a map again updates it in place, so the layout stays stable.
public struct Diagram: Equatable, Sendable {
    public struct Object: Equatable, Sendable, Identifiable {
        public let id: String
        /// Only the order of rows and columns matters. Two objects may name the same cell.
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

    /// Identified by its ends, label and bend, so parallel maps are all kept. `from` and `to` may be equal: a loop.
    public struct Map: Equatable, Sendable, Identifiable {
        public struct ID: Hashable, Sendable {
            public let from: String
            public let to: String
            public let latex: String
            public let bend: Int

            public init(from: String, to: String, latex: String = "", bend: Int = 0) {
                self.from = from
                self.to = to
                self.latex = latex
                self.bend = bend
            }
        }

        public let from: String
        public let to: String
        public let latex: String
        public let kind: MapKind
        public let side: LabelSide?
        public let bend: Int
        /// How many objects were there when the map arrived, or nil when that is not known. The side of its label is
        /// picked from those alone, so a label never changes sides because the diagram grew.
        public let objectsBefore: Int?
        public var id: ID { ID(from: from, to: to, latex: latex, bend: bend) }

        public init(
            from: String, to: String, latex: String = "", kind: MapKind = .plain, side: LabelSide? = nil, bend: Int = 0,
            objectsBefore: Int? = nil
        ) {
            self.from = from
            self.to = to
            self.latex = latex
            self.kind = kind
            self.side = side
            self.bend = bend
            self.objectsBefore = objectsBefore
        }
    }

    /// A face that commutes. The same objects in another order are the same face.
    public struct Face: Equatable, Sendable, Identifiable {
        public let ids: [String]
        public var id: Set<String> { Set(ids) }

        public init(ids: [String]) { self.ids = ids }
    }

    public let title: String
    public let objects: [Object]
    /// Every map received, including those whose objects have not arrived. Only `drawableMaps` are drawn.
    public let maps: [Map]
    public let faces: [Face]
    /// The last id sent with `@focus`. It may be unknown.
    public let focusedID: String?

    public init(title: String = "", objects: [Object] = [], maps: [Map] = [], faces: [Face] = [], focusedID: String? = nil) {
        self.title = title
        self.objects = objects
        self.maps = maps
        self.faces = faces
        self.focusedID = focusedID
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

public extension Diagram {
    /// The diagram after `line`. Additions past `DiagramLimits` leave it unchanged.
    func applying(_ line: DiagramLine) -> Diagram {
        switch line {
        case let .board(title):
            return Diagram(title: title)
        case let .object(id, row, col, latex):
            let object = Object(id: id, row: DiagramLimits.cells.nearest(to: row), col: DiagramLimits.cells.nearest(to: col), latex: latex)
            return with(objects: Self.upserting(object, in: objects, limit: DiagramLimits.objects))
        case let .map(from, to, latex, kind, side, bend):
            let bend = DiagramLimits.bends.nearest(to: bend)
            let known = maps.first { $0.id == Map.ID(from: from, to: to, latex: latex, bend: bend) }
            let map = Map(
                from: from, to: to, latex: latex, kind: kind, side: side, bend: bend,
                objectsBefore: known.map(\.objectsBefore) ?? objects.count
            )
            return with(maps: Self.upserting(map, in: maps, limit: DiagramLimits.maps))
        case let .commute(ids):
            return with(faces: Self.upserting(Face(ids: ids), in: faces, limit: DiagramLimits.faces))
        case let .focus(id):
            return with(focusedID: id)
        case .clear:
            return Diagram()
        }
    }

    private func with(objects: [Object]? = nil, maps: [Map]? = nil, faces: [Face]? = nil, focusedID: String? = nil) -> Diagram {
        Diagram(
            title: title, objects: objects ?? self.objects, maps: maps ?? self.maps, faces: faces ?? self.faces,
            focusedID: focusedID ?? self.focusedID
        )
    }

    /// Replaces the element with the same id in place, or appends while there is room.
    private static func upserting<T: Identifiable>(_ element: T, in all: [T], limit: Int) -> [T] {
        guard all.contains(where: { $0.id == element.id }) else { return all.count < limit ? all + [element] : all }
        return all.map { $0.id == element.id ? element : $0 }
    }
}

private extension ClosedRange<Int> {
    func nearest(to value: Int) -> Int { Swift.max(lowerBound, Swift.min(upperBound, value)) }
}
