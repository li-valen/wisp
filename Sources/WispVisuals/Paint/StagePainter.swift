import CoreGraphics
import WispCanvas

/// Turns forms into ink. Plots, linear algebra and sketching each have one. A pure function of its input, called off the main thread.
///
/// A painter answers nil for what is not its own. The first one that does not answer nil is taken, and `PlainPainter` is always last.
/// It never writes labels or numbers of the board: `StageScene` places them all, by one rule.
public protocol StagePainter: Sendable {
    /// The paper before anything is on it: axes, a grid, or nothing. Painted once.
    func ground(_ frame: StageFrame, _ brush: Brush) -> [InkMark]?

    /// One figure. Called for every frame in which the figure is among `Reel.movers`, so it has about half a millisecond.
    ///
    /// Use `figure.id` as the seed of its strokes and always the same number of points for a curve, or the ink will tremble.
    func marks(_ figure: Figure, _ brush: Brush) -> [InkMark]?

    /// What the name of a figure may stand next to, best first. Nil for `StageForm.labelSpots`.
    func labelSpots(_ figure: Figure, _ brush: Brush) -> [Spot]?

    /// Where the middle of the name may be, best first, for a painter that knows it exactly. They are tried before `labelSpots`.
    func labelPlaces(_ figure: Figure, _ brush: Brush) -> [Spot]?

    /// Why a figure cannot be drawn although it could be read, such as a group that nobody knows. For Claude. Its marks are then empty.
    func problem(_ figure: Figure, _ brush: Brush) -> String?

    /// Whether the finished picture of a figure, which shows through while it comes about, would only be in the way of this motion.
    func hidesTrace(_ figure: Figure, during motion: Motion) -> Bool
}

public extension StagePainter {
    func ground(_: StageFrame, _: Brush) -> [InkMark]? { nil }
    func labelSpots(_: Figure, _: Brush) -> [Spot]? { nil }
    func labelPlaces(_: Figure, _: Brush) -> [Spot]? { nil }
    func problem(_: Figure, _: Brush) -> String? { nil }
    func hidesTrace(_: Figure, during _: Motion) -> Bool { false }
}

public extension StageStroke.Grip {
    /// For lines that have to be right. It strays so little that a straight line looks straight.
    static let steady = StageStroke.Grip(weight: 2.4, wobble: 0.35)
}

/// What a painter needs to know about the paper.
public struct Brush: Equatable, Sendable {
    public let room: StageRoom
    public let theme: CanvasTheme
    /// The names of the axes. "" for none.
    public let xName: String, yName: String

    /// Dark enough on this paper for lines. The four inks are for words as well.
    public func ink(_ figure: Figure) -> InkColor {
        let ink = figure.tint == .ink ? theme.ink : NamedInk(figure.tint)?.line ?? marker(figure.tint).ink
        return figure.isFaint ? theme.paper.mixed(with: ink, by: 0.42) : ink
    }

    /// For arrows, which are broad enough for the coral that is Wisp's own. Thin lines and words have to be darker, and the other markers are too pale for
    /// a line of any kind.
    public func arrowInk(_ figure: Figure) -> InkColor {
        guard figure.tint == .coral else { return ink(figure) }
        return figure.isFaint ? theme.paper.mixed(with: theme.coral.tint, by: 0.5) : theme.coral.tint
    }

    /// For its name. Words have to be read, also those of something faint.
    public func nameInk(_ figure: Figure) -> InkColor {
        guard figure.tint == .ink else { return marker(figure.tint).ink }
        return figure.isFaint ? theme.softInk : theme.ink
    }

    /// For what is inside of a shape. Thin enough that lines and grids under it can still be seen.
    public func wash(_ figure: Figure) -> InkColor {
        let tint = figure.tint == .ink ? theme.apricot.tint : marker(figure.tint).tint
        return tint.opacity(figure.isFaint ? 0.14 : 0.32)
    }

    public func marker(_ tint: Tint) -> CanvasTheme.Marker {
        switch tint {
        case .coral, .ink: return theme.coral
        case .sage: return theme.sage
        case .lilac: return theme.lilac
        case .apricot: return theme.apricot
        default: return NamedInk(tint)?.marker ?? theme.coral
        }
    }

    /// A line as this figure has it: whole or dashed, and as far as the pen has come.
    public func line(_ route: [CGPoint], _ figure: Figure, _ grip: StageStroke.Grip = .steady, color: InkColor? = nil) -> [InkMark] {
        let color = color ?? ink(figure)
        guard figure.isDashed else { return [.pen(.line(route, grip, seed: figure.id), color, upTo: figure.reach)] }
        let dashes = StageStroke.dashes(route, grip, seed: figure.id)
        return dashes.prefix(Int((Double(dashes.count) * figure.reach).rounded(.up))).map { .pen($0, color) }
    }
}
