import CoreGraphics
import WispCanvas
import WispVisuals

/// Axes with numbers, curves, paths, areas, bars, equations, fields, and the points on a plot. Whatever it leaves out is drawn by the others.
public struct PlotPainter: StagePainter {
    private let ends: OpenEnds

    public init() { ends = OpenEnds() }

    /// Made with the reel, it knows which end of two pieces of a curve a dot has filled.
    public init(_ reel: Reel) { ends = OpenEnds(reel) }

    public func ground(_: StageFrame, _ brush: Brush) -> [InkMark]? {
        brush.room.kind == .plot ? PlotGround(brush).marks : nil
    }

    public func marks(_ figure: Figure, _ brush: Brush) -> [InkMark]? {
        switch figure.form {
        case let .graph(graph) where graph.isCounted: return CurveInk(figure, brush).dots(PlotSpots.terms(of: graph, in: brush.room))
        case let .trail(trail) where trail.isCounted: return CurveInk(figure, brush).dots(PlotSpots.terms(of: trail))
        case let .graph(graph):
            var curve = CurveTracer.traced(graph, in: brush.room)
            curve.rings += ends.of(figure.id, graph).map(brush.room.point).filter(brush.room.reach.contains)
            return CurveInk(figure, brush).marks(curve)
        case let .trail(trail): return CurveInk(figure, brush).marks(CurveTracer.traced(trail, in: brush.room))
        case let .area(top, bottom): return AreaInk(figure, brush).marks(top, bottom)
        case let .bars(bars): return BarInk(figure, brush).marks(bars)
        case let .contour(formula): return CurveInk(figure, brush).marks(ContourTracer(formula, in: brush.room).trace())
        case let .field(across, up): return FieldInk(figure, brush).marks(across, up)
        case let .dot(spot) where brush.room.kind == .plot: return CurveInk(figure, brush).dot(spot)
        default: return nil
        }
    }

    public func labelSpots(_ figure: Figure, _ brush: Brush) -> [Spot]? {
        let spots = PlotSpots(room: brush.room)
        switch figure.form {
        case let .graph(graph) where graph.isCounted: return PlotSpots.some(of: PlotSpots.terms(of: graph, in: brush.room))
        case let .trail(trail) where trail.isCounted: return PlotSpots.some(of: PlotSpots.terms(of: trail))
        case let .graph(graph): return spots.on(graph)
        case let .trail(trail): return spots.around(trail)
        case let .area(top, bottom): return spots.inside(top, bottom)
        case let .bars(bars): return spots.on(bars)
        case let .contour(formula): return spots.around(ContourTracer(formula, in: brush.room).trace())
        case .field: return spots.corners
        default: return nil
        }
    }
}
