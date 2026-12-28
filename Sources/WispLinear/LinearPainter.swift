import CoreGraphics
import WispCanvas
import WispVisuals

/// Squared paper with its axes, vectors, spans and what matrices do to them, and all that `WrittenPainter` draws. Whatever it leaves out is
/// drawn by the next painter.
public struct LinearPainter: StagePainter {
    public init() {}

    public func ground(_: StageFrame, _ brush: Brush) -> [InkMark]? { brush.room.kind == .grid ? SquaredPaper.ground(brush) : nil }

    public func marks(_ figure: Figure, _ brush: Brush) -> [InkMark]? {
        switch figure.form {
        case let .grid(map): return SquaredPaper.moved(map, figure, brush)
        case let .arrow(from, to): return VectorInk.arrow(from, to, figure, brush)
        case let .span(along): return VectorInk.span(along, figure, brush)
        default: return WrittenPainter().marks(figure, brush)
        }
    }

    public func labelSpots(_ figure: Figure, _ brush: Brush) -> [Spot]? {
        guard case let .span(along) = figure.form else { return WrittenPainter().labelSpots(figure, brush) }
        return VectorInk.nameSpots(along, before: figure.before, in: brush.room)
    }
}

/// The pictures that are written in one word, such as `(1,2,3)(4,5)`, `d4/r2` and `space:[…]`, and shapes that a matrix has pressed flat.
///
/// It has to stand before a painter that draws shapes, or that has a picture for every stamp, and it answers nil for all that is theirs:
/// `[WrittenPainter(), SketchPainter(reel), PlotPainter(), LinearPainter()]`.
public struct WrittenPainter: StagePainter {
    /// One of each kind for the prompt, among the names of the stamps. Each is one word there.
    public static let taught = ["(1,2,3)", "d4/r2", "space:[1,0,0;0,1,0;0,0,0]b(1,2,2)"]

    public init() {}

    /// A picture of space has axes of its own, and a second set of them would stand still behind the one that turns.
    public func hidesTrace(_ figure: Figure, during motion: Motion) -> Bool {
        guard case .turn = motion, case let .stamp(word, _, _, _) = figure.form else { return false }
        return SpaceWord(word) != nil
    }

    public func marks(_ figure: Figure, _ brush: Brush) -> [InkMark]? {
        switch figure.form {
        // Only a matrix presses a shape flat. One that was written thin stays as it is.
        case let .polygon(spots) where figure.before != nil, let .outline(spots, true) where figure.before != nil:
            return PressedInk.marks(brush.room.points(spots), figure, brush)
        case .oval where figure.before != nil: return PressedInk.marks(brush.room.points(Outline.ring(figure.form)), figure, brush)
        case let .stamp(word, spot, size, _): return Written.marks(word, at: spot, height: size, figure, brush)
        default: return nil
        }
    }

    public func labelSpots(_ figure: Figure, _ brush: Brush) -> [Spot]? {
        guard case let .stamp(word, spot, size, _) = figure.form else { return nil }
        return Written.nameSpots(word, at: spot, height: size, in: brush.room)
    }
}
