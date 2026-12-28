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
/// `[WrittenPainter(reel), SketchPainter(reel, …), PlotPainter(reel), LinearPainter()]`. Made with the reel, it knows how much paper each picture has.
public struct WrittenPainter: StagePainter {
    private let seats: WrittenSeats

    public init() { seats = WrittenSeats() }
    public init(_ reel: Reel) { seats = WrittenSeats(reel) }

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
        case let .stamp(word, spot, size, _):
            guard WrittenWord(word) != nil else { return nil }
            // An empty box with a code in it would tell nobody anything.
            return Written.marks(word, in: seats.seat(of: figure.id, at: spot, height: size, in: brush.room), figure, brush) ?? []
        default: return nil
        }
    }

    public func labelSpots(_ figure: Figure, _ brush: Brush) -> [Spot]? {
        guard case let .stamp(word, spot, size, _) = figure.form, WrittenWord(word) != nil else { return nil }
        return Written.nameSpots(word, in: seats.seat(of: figure.id, at: spot, height: size, in: brush.room), brush.room)
    }

    public func problem(_ figure: Figure, _: Brush) -> String? {
        guard case let .stamp(word, _, _, _) = figure.form, let kind = WrittenWord(word), !Written.isKnown(word) else { return nil }
        switch kind {
        case .space: return "space takes one matrix by its rows, [1,0,0;0,1,0;0,0,0], and vectors with three numbers, b(1,2,2)"
        case .permutation: return "a permutation is written (1,2,3)(4,5), with numbers up to \(CycleWord.most)"
        case .group: return "there is a picture for z2 to z24, d3 to d6, s3, s4, a3, a4, v4, q8 and z2xz2, and for their subgroups, as in d4/r2, s4/d4 or z12/4"
        }
    }

    /// Where such a picture is, for arrows that go to it. Nil for everything else.
    public func frame(of figure: Figure, in room: StageRoom) -> CGRect? {
        guard case let .stamp(word, spot, size, _) = figure.form, WrittenWord(word) != nil else { return nil }
        return Written.frame(word, isNamed: !figure.label.isEmpty, in: seats.seat(of: figure.id, at: spot, height: size, in: room))
    }
}
