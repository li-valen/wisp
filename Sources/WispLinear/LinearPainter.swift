import CoreGraphics
import WispCanvas
import WispVisuals

/// Squared paper with its axes, vectors, spans and what matrices do to them, and the pictures of `WrittenDrawing`: maps of space,
/// permutations, symmetries and cosets. Whatever it leaves out is drawn by the next painter.
public struct LinearPainter: StagePainter {
    public init() {}

    public func ground(_: StageFrame, _ brush: Brush) -> [InkMark]? { brush.room.kind == .grid ? SquaredPaper.ground(brush) : nil }

    public func marks(_ figure: Figure, _ brush: Brush) -> [InkMark]? {
        switch figure.form {
        case let .grid(map): return SquaredPaper.moved(map, figure, brush)
        case let .arrow(from, to): return VectorInk.arrow(from, to, figure, brush)
        case let .span(along): return VectorInk.span(along, figure, brush)
        // Only a matrix presses a shape flat. One that was written thin stays as it is.
        case let .polygon(spots) where figure.before != nil, let .outline(spots, true) where figure.before != nil:
            return PressedInk.marks(brush.room.points(spots), figure, brush)
        case .oval where figure.before != nil: return PressedInk.marks(brush.room.points(Outline.ring(figure.form)), figure, brush)
        case let .stamp(word, spot, size, _):
            return Written.drawing(word, height: size, in: brush.room)?.marks(around: brush.room.point(spot), figure, brush)
        default: return nil
        }
    }

    public func labelSpots(_ figure: Figure, _ brush: Brush) -> [Spot]? {
        switch figure.form {
        case let .span(along): return VectorInk.nameSpots(along, before: figure.before, in: brush.room)
        case let .stamp(word, spot, size, _):
            return Written.drawing(word, height: size, in: brush.room).map { Written.nameSpots($0, at: spot, in: brush.room) }
        default: return nil
        }
    }
}
