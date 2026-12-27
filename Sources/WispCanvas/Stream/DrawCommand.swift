import CoreGraphics
import WispMath

/// One draw line of the stream. Each case is named after its line, so `@col` is `.col`.
///
/// Screen cases use screenshot pixels with a top-left origin. `screen` counts from 1; a trailing `s2` is screen 2.
/// A label the line leaves out is "".
public enum DrawCommand: Equatable, Sendable {
    // On the screen
    case point(at: CGPoint, label: String = "", screen: Int = 1)
    case circle(around: CGRect, label: String = "", screen: Int = 1)
    case box(around: CGRect, label: String = "", screen: Int = 1)
    case arrow(from: CGPoint, to: CGPoint, label: String = "", screen: Int = 1)
    case underline(at: CGPoint, width: CGFloat, label: String = "", screen: Int = 1)
    case step(number: Int, at: CGPoint, label: String = "", screen: Int = 1)

    // On a board
    case board(kind: BoardKind, title: String = "")
    /// `@board math` and `@board diagram`. A case of its own, so that the engine knows only the kinds it draws.
    case mathBoard(kind: MathBoardKind, title: String = "")
    case node(id: String, text: String, kind: NodeKind = .step)
    case edge(from: String, to: String, label: String = "")
    case group(id: String, title: String, members: [String])
    case bar(label: String, value: Double)
    case dot(label: String, x: Double, y: Double)
    case col(title: String)
    case item(text: String)
    /// `latex` is one displayed line and `note` a short reason for it.
    case math(latex: String, note: String = "")
    /// Rows count down and columns to the right, from 0 or 1.
    case obj(id: String, row: Int, col: Int, latex: String)
    /// Sides are those of someone who walks from `from` to `to`. A positive `bend` curves to the left, a negative one
    /// to the right. Without a `side`, the app picks one.
    case map(
        from: String, to: String, latex: String = "", kind: MapKind = .plain, side: LabelSide? = nil, bend: Int = 0
    )
    /// At least three objects, each listed once, whose maps enclose a face that commutes.
    case commute(ids: [String])
    /// A node, an object, or the number of a math line, counted from 1.
    case focus(id: String)
    case clear

    /// The screen a screen command draws on, or nil for a board command.
    public var screen: Int? {
        switch self {
        case let .point(_, _, screen), let .circle(_, _, screen), let .box(_, _, screen),
             let .arrow(_, _, _, screen), let .underline(_, _, _, screen), let .step(_, _, _, screen):
            return screen
        case .board, .mathBoard, .node, .edge, .group, .bar, .dot, .col, .item, .math, .obj, .map, .commute, .focus,
             .clear:
            return nil
        }
    }
}

/// Raw values are the words used in the stream.
public enum BoardKind: String, CaseIterable, Sendable {
    case flow, tree, cycle, timeline, compare, chart
}

/// The boards that hold math and nothing else. Raw values are the words used in the stream, next to `BoardKind`.
public enum MathBoardKind: String, CaseIterable, Sendable {
    /// Lines of math, one under the other.
    case math
    /// Objects on a grid with maps between them.
    case diagram
}

/// Raw values are the words used in the stream. A node line without a kind is a `step`.
public enum NodeKind: String, CaseIterable, Sendable {
    case start, step, decision, data, result, note
}

/// How the arrow of a map is drawn. Raw values are the words used in the stream.
public enum MapKind: String, CaseIterable, Sendable {
    case plain, mono, epi, iso, dashed
    /// Two lines without a head, for objects that are the same.
    case equal
}

/// The side of its arrow that a map's label is on. Raw values are the words used in the stream.
public enum LabelSide: String, CaseIterable, Sendable {
    case left, right
}

/// Caps that keep a runaway stream cheap to lay out and draw.
public enum CanvasLimits {
    /// Nodes on a board. Groups, and compare columns plus their items, have the same cap.
    public static let nodes = 60
    public static let edges = 120
    /// Marks on the screen. Chart bars and chart dots have the same cap.
    public static let marks = 200
    /// Characters in a label without formulas. The parser cuts longer text; `Board` checks no lengths.
    public static let labelLength = 120

    public static let mathLines = 30
    public static let objects = 30
    public static let maps = 60
    public static let faces = 30
    /// The highest row or column number of an object. The lowest is 0.
    public static let grid = 12
    /// The strongest bend of a map, to either side.
    public static let bend = 3
    /// Characters of LaTeX in a math line, enough for an 8 by 8 matrix. The parser drops a line with more.
    public static let mathLength = 1000
    /// The same for an object or a map, and the length to which a label with formulas is cut.
    public static let symbolLength = 240
    /// Levels of nesting in a formula. The parser drops a deeper one, and treats it as text inside a label.
    public static let mathDepth = LatexNesting.maxDepth
}
