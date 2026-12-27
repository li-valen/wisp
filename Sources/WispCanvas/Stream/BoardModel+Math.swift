/// What a math board and a diagram are made of. All `latex` is as the stream sent it, and may not parse.
public extension Board {
    /// One displayed line. Lines are never replaced, so equal ones may follow each other.
    struct MathLine: Equatable, Sendable, Identifiable {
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
    struct Object: Equatable, Sendable, Identifiable {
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
    struct Map: Equatable, Sendable, Identifiable {
        public struct ID: Hashable, Sendable {
            public let from: String
            public let to: String
            public let latex: String
            public let bend: Int

            public init(from: String, to: String, latex: String, bend: Int) {
                self.from = from
                self.to = to
                self.latex = latex
                self.bend = bend
            }
        }

        public let from: String
        public let to: String
        /// The label, or "".
        public let latex: String
        public let kind: MapKind
        /// The side of the label for someone who walks along the arrow, or nil to let the layout pick.
        public let side: LabelSide?
        /// 0 is straight. Positive curves to the walker's left, negative to the right, up to `CanvasLimits.bend`.
        public let bend: Int
        /// How many objects were there when the map arrived, or nil when that is not known. The layout picks the side of
        /// its label from those alone, so that a label never changes sides because the diagram grew.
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

    /// A face that commutes, given by the objects around it. The same objects in another order are the same face.
    struct Face: Equatable, Sendable, Identifiable {
        public let ids: [String]
        public var id: Set<String> { Set(ids) }

        public init(ids: [String]) {
            self.ids = ids
        }
    }

    /// The maps whose two ends are both on the board.
    var drawableMaps: [Map] {
        let known = Set(objects.map(\.id))
        return maps.filter { known.contains($0.from) && known.contains($0.to) }
    }

    /// The faces with at least three objects, all on the board.
    var drawableFaces: [Face] {
        let known = Set(objects.map(\.id))
        return faces.filter { $0.id.count >= 3 && $0.id.isSubset(of: known) }
    }
}
