import CoreGraphics
import Foundation

/// The way of the pen while it draws one mark, for the companion that holds it.
public struct MarkPen: Equatable, Sendable {
    /// One stroke, drawn during a part of the time.
    struct Leg: Equatable, Sendable {
        let points: [CGPoint]
        let window: ClosedRange<CGFloat>
    }

    let legs: [Leg]
    /// In seconds.
    public let length: TimeInterval

    private static let lengths = 0.3 ... 0.62
    /// In points per second, on top of the shortest time.
    private static let speed = 3000.0

    init(legs: [Leg]) {
        self.init(legs: legs, length: min(Self.lengths.lowerBound + Self.way(of: legs) / Self.speed, Self.lengths.upperBound))
    }

    private init(legs: [Leg], length: TimeInterval) { (self.legs, self.length) = (legs, length) }

    private static func way(of legs: [Leg]) -> CGFloat {
        legs.reduce(0) { $0 + zip($1.points, $1.points.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) } }
    }

    /// The same strokes in less time.
    public func within(_ limit: TimeInterval) -> MarkPen { MarkPen(legs: legs, length: min(length, limit)) }

    /// Where the tip is, from 0 to 1. Between two strokes it is on its way to the next.
    public func nib(at progress: Double) -> CGPoint {
        let progress = CGFloat(progress)
        guard let last = legs.last(where: { $0.window.lowerBound <= progress }) ?? legs.first else { return .zero }
        guard progress > last.window.upperBound, let next = legs.first(where: { $0.window.lowerBound > progress }) else {
            return last.point(at: InkElement.penned(InkElement.part(progress, of: last.window)))
        }
        let way = InkElement.part(progress, of: last.window.upperBound ... next.window.lowerBound)
        return last.point(at: 1).moved(toward: next.point(at: 0), by: InkElement.penned(way))
    }

    /// The same way on another surface, such as the desktop.
    public func mapped(_ place: (CGPoint) -> CGPoint) -> MarkPen {
        MarkPen(legs: legs.map { Leg(points: $0.points.map(place), window: $0.window) }, length: length)
    }
}

extension MarkPen.Leg {
    /// Points are as far apart in time as `InkStroke.path(upTo:)` takes them to be.
    func point(at part: CGFloat) -> CGPoint {
        guard points.count > 1 else { return points.first ?? .zero }
        let reach = part * CGFloat(points.count - 1), whole = min(Int(reach), points.count - 2)
        return points[whole].moved(toward: points[whole + 1], by: reach - CGFloat(whole))
    }
}

/// How the companion draws a mark and where it rests afterwards, in points from the top left corner of the screen.
public struct MarkStaging: Equatable, Sendable {
    public let pen: MarkPen
    public let rest: CGPoint
    /// How far its tip leans clockwise from straight up while it rests, in radians.
    public let lean: Double
    /// What it covers there, together with its label.
    public let covers: CGRect
    /// The label itself. Nil if there is none, or no place for it.
    public let label: CGRect?
    public var hasLabel: Bool { label != nil }
}
