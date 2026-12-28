import CoreGraphics
import WispCanvas
import WispVisuals

/// Puts names exactly where they look best: under a stamp, over the bow of an arrow, in the opening of an angle.
///
/// `NamePlan` tries the place up and to the right of a spot first. So the spot that is down and to the left of the wanted place gives just
/// that place, and the name still moves aside when something is there already.
struct NameSpots {
    let room: StageRoom
    let size: CGSize

    /// From a spot to the corner of its name, as `NamePlan` has it.
    static let gap = CGSize(width: 4.8, height: 2.4)
    static let widest: CGFloat = 200

    init(_ label: String, _ room: StageRoom) {
        self.room = room
        size = label.isEmpty ? .zero : CanvasTheme.measure(label, .note, Self.widest)
    }

    func centered(at middles: [CGPoint]) -> [Spot] {
        middles.map { room.spot(CGPoint(x: $0.x - size.width / 2 - Self.gap.width, y: $0.y + size.height / 2 + Self.gap.height)) }
    }

    /// The middle of the name when it stands on this side of a point, with some air between.
    func beside(_ point: CGPoint, toward way: CGVector, air: CGFloat = 5) -> CGPoint {
        let reach = abs(way.dx) * size.width / 2 + abs(way.dy) * size.height / 2 + air
        return CGPoint(x: point.x + way.dx * reach, y: point.y + way.dy * reach)
    }

    /// On both sides of a line, at some parts of its length. `isLeftFirst` begins on its left, as seen by the pen.
    func along(_ route: [CGPoint], at parts: [Double], isLeftFirst: Bool = false) -> [Spot] {
        guard route.count > 1 else { return [] }
        let places = parts.map { part -> (point: CGPoint, left: CGVector) in
            let index = max(0, min(route.count - 2, Int(Double(route.count - 1) * part)))
            let (from, to) = (route[index], route[index + 1])
            let length = max(hypot(to.x - from.x, to.y - from.y), 0.001)
            let point = CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2)
            return (point, CGVector(dx: (to.y - from.y) / length, dy: (from.x - to.x) / length))
        }
        // Names stand on top of a line rather than under it.
        return centered(at: places.flatMap { place -> [CGPoint] in
            let isLeft = isLeftFirst || place.left.dy < -0.01 || (abs(place.left.dy) <= 0.01 && place.left.dx > 0)
            let first = isLeft ? place.left : CGVector(dx: -place.left.dx, dy: -place.left.dy)
            return [beside(place.point, toward: first), beside(place.point, toward: CGVector(dx: -first.dx, dy: -first.dy))]
        })
    }
}
