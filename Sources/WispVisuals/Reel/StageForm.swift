import Foundation

/// What a thing on a stage looks like at one moment, in the numbers of the stage. Painters turn it into ink.
public enum StageForm: Equatable, Sendable {
    /// Shown as "h = 0.10" in a corner when the thing has a label, and not at all without one.
    case number(Double)
    case dot(Spot)
    case arrow(from: Spot, to: Spot)
    /// Straight from place to place.
    case line([Spot])
    /// Smooth through all places.
    case path([Spot])
    case polygon([Spot])
    /// Smooth through all places and closed.
    case blob([Spot])
    /// Center, and the ends of its two half axes measured from there. A circle that went through a linear map is one of these.
    case oval(Spot, Spot, Spot)
    /// The smaller angle at the middle spot, between the ways to the other two.
    case angle(Spot, at: Spot, Spot)
    case graph(Graph)
    case trail(Trail)
    /// Where a formula in x and y is zero.
    case contour(SpotFormula)
    case field(SpotFormula, SpotFormula)
    /// Between a graph and another one, or the axis.
    case area(Graph, Graph?)
    case bars([Bar])
    case text(Spot)
    /// The squares of the paper, as far as all the matrices on the board have moved them.
    case grid(LinearMap)
    /// The line through the origin along this vector.
    case span(Spot)
    /// A small drawing by name, its middle, its height and how far it is turned.
    case stamp(String, Spot, size: Double, angle: Double)
    /// Between two shapes, while one turns into the other.
    case outline([Spot], isClosed: Bool)

    public struct Bar: Equatable, Sendable {
        public let from: Double, to: Double, height: Double
    }
}

/// The height of a curve over x, at one moment.
public struct Graph: Equatable, Sendable {
    let program: Program
    let slots: [Double]
    /// Nil runs across the whole board.
    public let from: Double?, to: Double?
    /// What the finished picture gives this graph, unless it was moved.
    public var placement = Placement.still
    /// It only has values at whole numbers, and is a row of dots.
    public internal(set) var isCounted = false
    /// The graph that this one grows out of, and how far it has come.
    private(set) var start: [Graph] = []
    private(set) var part = 1.0

    init(program: Program, slots: [Double], from: Double?, to: Double?) {
        (self.program, self.slots, self.from, self.to) = (program, slots, from, to)
    }

    /// Not finite where there is no value.
    public func height(at x: Double) -> Double {
        let height = program.value(at: x, slots: slots)
        return start.first.map { $0.height(at: x) * (1 - part) + height * part } ?? height
    }

    /// Before `placement`.
    public func heights(at places: [Double]) -> [Double] {
        let heights = program.values(at: places, slots: slots)
        guard let first = start.first else { return heights }
        return zip(first.heights(at: places), heights).map { $0 * (1 - part) + $1 * part }
    }

    func grown(from other: Graph, by part: Double) -> Graph {
        var graph = self
        (graph.start, graph.part) = ([other], part)
        return graph
    }
}

/// A path by its two coordinates over t, at one moment.
public struct Trail: Equatable, Sendable {
    let across: Program, up: Program
    let slots: [Double]
    public let from: Double, to: Double
    public var placement = Placement.still
    /// Only for whole numbers, as single dots.
    public internal(set) var isCounted = false

    public func spot(at t: Double) -> Spot { placement(Spot(across.value(at: t, slots: slots), up.value(at: t, slots: slots))) }

    public func spots(at places: [Double]) -> [Spot] {
        zip(across.values(at: places, slots: slots), up.values(at: places, slots: slots)).map { placement(Spot($0, $1)) }
    }
}

/// A formula in x and y, at one moment.
public struct SpotFormula: Equatable, Sendable {
    let program: Program
    let slots: [Double]

    public func value(at spot: Spot) -> Double { program.value(at: spot.x, spot.y, slots: slots) }
}

// MARK: - Moving

public extension StageForm {
    /// The same form somewhere else. Nil for what is tied to the axes and cannot be moved as a whole.
    func placed(by move: Placement) -> StageForm? {
        switch self {
        case let .dot(spot): return .dot(move(spot))
        case let .arrow(from, to): return .arrow(from: move(from), to: move(to))
        case let .line(spots): return .line(spots.map(move.callAsFunction))
        case let .polygon(spots): return .polygon(spots.map(move.callAsFunction))
        // A map that stretches takes the whole curve along, not only the spots it was drawn through.
        case let .path(spots):
            return move.map.keepsShape ? .path(spots.map(move.callAsFunction)) : .outline(Outline.smooth(spots, isClosed: false).map(move.callAsFunction), isClosed: false)
        case let .blob(spots):
            return move.map.keepsShape ? .blob(spots.map(move.callAsFunction)) : .outline(Outline.smooth(spots, isClosed: true).map(move.callAsFunction), isClosed: true)
        case let .outline(spots, isClosed): return .outline(spots.map(move.callAsFunction), isClosed: isClosed)
        case let .oval(center, first, second): return .oval(move(center), move.map(first), move.map(second))
        case let .angle(first, corner, last): return .angle(move(first), at: move(corner), move(last))
        case let .text(spot): return .text(move(spot))
        case let .span(along): return .span(move.map(along))
        case let .stamp(name, spot, size, angle):
            // A picture of a thing is not stretched, it only turns.
            let ahead = move.map(Spot(1, 0))
            return .stamp(name, move(spot), size: size, angle: angle + (ahead.length > 0 ? atan2(ahead.y, ahead.x) : 0))
        case var .graph(graph):
            graph.placement = move.after(graph.placement)
            return .graph(graph)
        case var .trail(trail):
            trail.placement = move.after(trail.placement)
            return .trail(trail)
        case .number, .contour, .field, .area, .bars, .grid: return nil
        }
    }

    /// The place that other lines mean by the name of this thing. Nil when it has none.
    var place: Spot? {
        switch self {
        case let .dot(spot), let .text(spot), let .arrow(_, spot), let .oval(spot, _, _), let .stamp(_, spot, _, _), let .angle(_, spot, _), let .span(spot):
            return spot
        case .polygon, .blob, .line, .path, .outline:
            let spots = corners
            return spots.isEmpty ? nil : spots.reduce(.origin, +) / Double(spots.count)
        case .number, .graph, .trail, .contour, .field, .area, .bars, .grid: return nil
        }
    }

    /// The spots it is made of. Empty for what is made by a formula.
    var corners: [Spot] {
        switch self {
        case let .dot(spot), let .text(spot), let .stamp(_, spot, _, _): return [spot]
        case let .arrow(from, to): return [from, to]
        case let .line(spots), let .path(spots), let .polygon(spots), let .blob(spots), let .outline(spots, _): return spots
        case let .oval(center, first, second): return [center + first, center + second, center - first, center - second]
        case let .angle(first, corner, last): return [first, corner, last]
        case let .bars(bars): return bars.flatMap { [Spot($0.from, 0), Spot($0.to, $0.height)] }
        case .number, .graph, .trail, .contour, .field, .area, .grid, .span: return []
        }
    }
}
