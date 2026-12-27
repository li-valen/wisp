import WispMath

/// One math line of the stream, next to the engine's `DrawCommand`. Each case is named after its line, so `@obj` is `.obj`.
/// All `latex` is as the stream sent it, and may not parse. A label or note the line leaves out is "".
public enum MathCommand: Equatable, Sendable {
    /// `@board math`, `@board diagram` or `@board plane`.
    case board(kind: MathBoardKind, title: String = "")
    /// `latex` is one displayed line and `note` a short reason for it.
    case math(latex: String, note: String = "")
    /// Rows count down and columns to the right, from 0 or 1.
    case obj(id: String, row: Int, col: Int, latex: String)
    /// Sides are those of someone who walks from `from` to `to`. A positive `bend` curves to the left, a negative one
    /// to the right. Without a `side`, the app picks one.
    case map(from: String, to: String, latex: String = "", kind: MapKind = .plain, side: LabelSide? = nil, bend: Int = 0)
    /// At least three objects, each listed once, whose maps enclose a face that commutes.
    case commute(ids: [String])
    /// What a plane shows. A second one takes the place of the first.
    case matrix(Matrix2)
    case vector(PlaneVector)
    /// `@text` or `@code`: more lines, or with a number the one that takes the place of that line. None takes it away.
    case text([TextLine], number: Int? = nil)
}

/// The boards that hold math and nothing else. Raw values are the words used in the stream, next to those of `BoardKind`.
public enum MathBoardKind: String, CaseIterable, Sendable {
    /// Lines of math, one under the other.
    case math
    /// Objects on a grid with maps between them.
    case diagram
    /// What a 2 by 2 matrix does to the plane.
    case plane
    /// Headings, steps, lists, paragraphs and code, to read and to copy.
    case text
}

/// How the arrow of a map is drawn. Raw values are the words used in the stream.
public enum MapKind: String, CaseIterable, Sendable {
    case plain, mono, epi, iso, dashed
    /// Two lines without a head, for objects that are the same.
    case equal
}

/// The side of its arrow that a map's label is on, for someone who walks along it. Raw values are the words of the stream.
public enum LabelSide: String, CaseIterable, Sendable {
    case left, right
}

/// Caps that keep a runaway stream cheap to lay out and draw, next to `CanvasLimits`.
public enum MathLimits {
    public static let lines = 30
    public static let objects = 30
    public static let maps = 60
    public static let faces = 30
    /// The highest row or column number of an object. The lowest is 0.
    public static let grid = 12
    /// The strongest bend of a map, to either side.
    public static let bend = 3
    /// Characters of LaTeX in a math line, enough for an 8 by 8 matrix. The parser drops a line with more.
    public static let lineLength = 1000
    /// The same for an object or a map, and the length to which a label with formulas is cut.
    public static let symbolLength = 240
    /// Levels of nesting in a formula. The parser drops a deeper one, and treats it as text inside a label.
    public static let depth = LatexNesting.maxDepth
}
