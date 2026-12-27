/// One diagram line of the stream. The parser belongs to the canvas; these are the cases it feeds to a `Diagram`.
public enum DiagramLine: Equatable, Sendable {
    case board(title: String = "")
    /// Rows count down and columns to the right, from 0 or 1.
    case object(id: String, row: Int, col: Int, latex: String)
    /// Sides are those of someone who walks from `from` to `to`. A positive `bend` curves to the walker's left.
    case map(from: String, to: String, latex: String = "", kind: MapKind = .plain, side: LabelSide? = nil, bend: Int = 0)
    /// The objects around a face, in any order.
    case commute(ids: [String])
    case focus(id: String)
    case clear
}

/// How the arrow of a map is drawn. Raw values are the words used in the stream.
public enum MapKind: String, CaseIterable, Sendable {
    case plain, mono, epi, iso, dashed
    /// Two lines without a head, for objects that are the same.
    case equal
}

/// The side of its arrow that a map's label is on, for someone who walks along it.
public enum LabelSide: String, CaseIterable, Sendable {
    case left, right
}

/// Caps that keep a runaway stream cheap. The same numbers as in the canvas parser.
public enum DiagramLimits {
    public static let objects = 30
    public static let maps = 60
    public static let faces = 30
    /// Rows and columns. Numbers outside are moved to the nearest one inside.
    public static let cells = 0 ... 12
    public static let bends = -3 ... 3
}
