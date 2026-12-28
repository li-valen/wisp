/// One line of the stream that is about a stage, next to the engine's `DrawCommand` and `MathCommand`.
public enum StageCommand: Equatable, Sendable {
    /// `@board plot|grid|sketch "title" -3..3 -1..9 play`
    /// - Parameter across: How far x goes on a plot that says nothing of y.
    case board(kind: StageKind, title: String = "", view: StageView? = nil, mark: MotionMark = .still, across: ClosedRange<Double>? = nil)
    /// `@put id shape "label" look`
    case put(Thing)
    /// `@put id gone`
    case remove(id: String)
    /// `@move motion ... "caption" pace`
    case step(Step)
    /// The engine's `@focus` and `@axis`, when a stage is open.
    case focus(id: String)
    case axes(x: String, y: String)
}
