import CoreGraphics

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
    /// A line drawn by hand: straight for two places, and a curve through more.
    case pen(through: [CGPoint], label: String = "", screen: Int = 1)
    /// A wide, clear stroke over some words.
    case marker(over: CGRect, label: String = "", screen: Int = 1)

    // On a board
    case board(kind: BoardKind, title: String = "")
    case node(id: String, text: String, kind: NodeKind = .step)
    case edge(from: String, to: String, label: String = "")
    case group(id: String, title: String, members: [String])
    case bar(label: String, value: Double)
    case dot(label: String, x: Double, y: Double)
    /// The names of the two axes of a chart of dots.
    case axis(x: String, y: String = "")
    case col(title: String)
    case item(text: String)
    case focus(id: String)
    case clear

    /// The screen a screen command draws on, or nil for a board command.
    public var screen: Int? {
        switch self {
        case let .point(_, _, screen), let .circle(_, _, screen), let .box(_, _, screen),
             let .arrow(_, _, _, screen), let .underline(_, _, _, screen), let .step(_, _, _, screen),
             let .pen(_, _, screen), let .marker(_, _, screen):
            return screen
        case .board, .node, .edge, .group, .bar, .dot, .axis, .col, .item, .focus, .clear:
            return nil
        }
    }
}

/// Raw values are the words used in the stream.
public enum BoardKind: String, CaseIterable, Sendable {
    case flow, tree, cycle, timeline, compare, chart
}

/// Raw values are the words used in the stream. A node line without a kind is a `step`.
public enum NodeKind: String, CaseIterable, Sendable {
    case start, step, decision, data, result, note
}

/// Caps that keep a runaway stream cheap to lay out and draw.
public enum CanvasLimits {
    /// Nodes on a board. Groups, and compare columns plus their items, have the same cap.
    public static let nodes = 60
    public static let edges = 120
    /// Marks on the screen. Chart bars and chart dots have the same cap.
    public static let marks = 200
    /// Places that one stroke of the pen goes through.
    public static let places = 48
    /// Characters in any quoted string. The parser cuts longer text; `Board` does not check it.
    public static let labelLength = 120
}
