import CoreGraphics
import Foundation
import WispCanvas
import WispVisuals

/// Free shapes, blobs, angles, dots, arrows between things, and the stamps. Whatever it leaves out is drawn by the others.
///
/// Made with the reel, it knows which things an arrow joins. Then it has to come before the painter of vectors:
/// `[WrittenPainter(reel), SketchPainter(reel, …), PlotPainter(reel), LinearPainter()]`. A stamp that has no drawing is a card with its word on it, so no
/// guess of Claude's goes wrong.
public struct SketchPainter: StagePainter {
    private let links: Links
    private let angles: Angles
    private let plan: SketchPlan

    public init() { (links, angles, plan) = (Links(), Angles(), SketchPlan()) }

    /// - Parameter drawn: Where a picture is that a painter before this one draws, so that arrows stop at its edge.
    public init(_ reel: Reel, drawn: @escaping @Sendable (Figure, StageRoom) -> CGRect? = { _, _ in nil }) {
        plan = SketchPlan(reel, drawn)
        (links, angles) = (Links(reel, plan), Angles(reel))
    }

    public func marks(_ figure: Figure, _ brush: Brush) -> [InkMark]? {
        let (room, shapes) = (brush.room, SketchShapes(figure: figure, brush: brush))
        switch figure.form {
        case let .dot(spot): return shapes.dot(room.point(spot))
        case let .line(spots): return shapes.open(joined(room.points(spots), figure, room))
        case let .path(spots):
            let route = joined(room.points(Outline.smooth(spots, isClosed: false)), figure, room)
            // From one thing to another it is a way there, and not a string between them.
            return links[figure.id]?.to == nil ? shapes.open(route) : shapes.arrow(route)
        case let .outline(spots, false): return shapes.open(room.points(spots))
        case .polygon, .blob, .oval, .outline(_, true): return shapes.closed(SketchShapes.ring(figure.form, room))
        case let .angle(first, corner, last):
            return shapes.angle(room.point(first), room.point(corner), room.point(last), slack: angles.slack(figure.id))
        case let .arrow(from, to): return links[figure.id].map { shapes.arrow(links.arrow(room.point(from), room.point(to), $0, room)) }
        case let .stamp(name, spot, size, angle): return StampInk.marks(name, figure, brush, at: spot, size: size, angle: angle)
        default: return nil
        }
    }

    public func labelPlaces(_ figure: Figure, _ brush: Brush) -> [Spot]? {
        let room = brush.room
        let names = NameSpots(figure.label, on: figure.form, room)
        switch figure.form {
        case let .dot(spot): return room.kind == .sketch ? names.outward(from: room.point(spot), radius: Body.dotRadius) : nil
        case let .line(spots): return names.along(joined(room.points(spots), figure, room), at: Self.parts)
        case let .path(spots): return names.along(joined(room.points(Outline.smooth(spots, isClosed: false)), figure, room), at: Self.parts)
        case let .arrow(from, to):
            return links[figure.id].map { names.along(links.arrow(room.point(from), room.point(to), $0, room), at: Self.parts, isLeftFirst: true) }
        case let .angle(first, corner, last):
            return names.centered(at: SketchShapes.anglePlaces(room.point(first), room.point(corner), room.point(last), names))
        case let .oval(center, first, second): return ovalSpots(center, first, second, names)
        case .blob: return blobSpots(SketchShapes.ring(figure.form, room), figure, names)
        case let .stamp(name, spot, size, _): return StampInk.nameSpots(name, at: room.point(spot), height: size * room.scale.height, drop: plan.drop(figure.id, room), names)
        default: return nil
        }
    }

    // MARK: - Pieces

    /// Where along a line its name may stand, the middle first.
    private static let parts = [0.5, 0.35, 0.65, 0.2, 0.8]

    /// A line or a path between things that it names stops at their edges.
    private func joined(_ route: [CGPoint], _ figure: Figure, _ room: StageRoom) -> [CGPoint] {
        links[figure.id].map { links.cut(route, $0, room) } ?? route
    }

    /// Outside of a circle, on top of it first, so that its middle stays free and no neighbor beside it is named by mistake.
    private func ovalSpots(_ center: Spot, _ first: Spot, _ second: Spot, _ names: NameSpots) -> [Spot] {
        names.centered(at: [90, 45, 135, 315, 225, 270].map { degrees in
            let turn = degrees * Double.pi / 180
            let (edge, middle) = (names.room.point(center + first * cos(turn) + second * sin(turn)), names.room.point(center))
            let length = max(hypot(edge.x - middle.x, edge.y - middle.y), 0.001)
            return names.beside(edge, toward: CGVector(dx: (edge.x - middle.x) / length, dy: (edge.y - middle.y) / length))
        })
    }

    /// The name of a large shape stands near its top, because things usually go into its middle. A small one is named in the middle.
    private func blobSpots(_ ring: [CGPoint], _ figure: Figure, _ names: NameSpots) -> [Spot]? {
        let box = CGPath.ring(ring).boundingBoxOfPath
        guard box.height > 130, box.width > names.size.width * 2, let top = Self.top(of: ring, under: box.minY + 12 + names.size.height) else { return nil }
        let middle = CGPoint(x: top, y: box.minY + 12 + names.size.height / 2)
        return [names.room.spot(middle)] + (figure.form.place.map { [$0] } ?? [])
    }

    /// The middle of a shape at one height.
    private static func top(of ring: [CGPoint], under height: CGFloat) -> CGFloat? {
        let crossings = zip(ring, ring.dropFirst() + ring.prefix(1)).filter { ($0.y > height) != ($1.y > height) }.map { from, to in
            from.x + (to.x - from.x) * (height - from.y) / (to.y - from.y)
        }
        guard let left = crossings.min(), let right = crossings.max() else { return nil }
        return (left + right) / 2
    }
}

/// Which angles may get a square corner. One that only passes 90 degrees on its way must not flash a square.
private struct Angles {
    /// In degrees. Claude writes places with few digits.
    private static let slack = 0.6
    private static let exact = 0.02

    private let moving: Set<String>, right: Set<String>

    init() { (moving, right) = ([], []) }

    init(_ reel: Reel) {
        moving = reel.movers
        right = Set(reel.still.figures.filter { figure in
            guard case let .angle(first, corner, last) = figure.form else { return false }
            let (one, two) = (first - corner, last - corner)
            return abs((one * two).sum()) < one.length * two.length * Self.slack * .pi / 180
        }.map(\.id))
    }

    func slack(_ id: String) -> Double { !moving.contains(id) ? Self.slack : right.contains(id) ? Self.exact : -1 }
}
