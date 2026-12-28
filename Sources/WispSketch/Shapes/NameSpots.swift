import CoreGraphics
import Foundation
import WispCanvas
import WispVisuals

/// Puts names exactly where they look best: under a stamp, over the bow of an arrow, in the opening of an angle. The first place that is free is
/// taken. All of them are the middles of names.
struct NameSpots {
    let room: StageRoom
    let size: CGSize

    init(_ label: String, on form: StageForm, _ room: StageRoom) {
        self.room = room
        size = StageLabel.size(label, on: form, in: room.kind)
    }

    /// A name that would leave the paper moves back onto it. `thing` is where its thing is: once that has left, the name goes with it.
    func centered(at middles: [CGPoint], of thing: CGPoint? = nil) -> [Spot] {
        let isHere = thing.map(room.reach.contains) ?? true
        return middles.map { middle in
            let corner = CGPoint(x: middle.x - size.width / 2, y: middle.y + size.height / 2), area = room.area
            let inside = CGPoint(x: max(area.minX, min(corner.x, area.maxX - size.width)), y: max(area.minY + size.height - 4, min(corner.y, area.maxY + 2)))
            let kept = isHere ? inside : corner
            return room.spot(CGPoint(x: kept.x + size.width / 2, y: kept.y - size.height / 2))
        }
    }

    /// Around a point, first on the side that is away from the middle of the paper. Corners of a figure are named outside of it that way,
    /// whatever comes later. A point in the middle has its name at the upper right.
    func outward(from point: CGPoint, radius: CGFloat) -> [Spot] {
        let area = room.area, lean = 0.12
        let way = CGVector(dx: (point.x - area.midX) / area.width * 2 + lean, dy: (point.y - area.midY) / area.height * 2 - lean)
        let start = atan2(way.dy, way.dx)
        return centered(at: [0, 45, -45, 90, -90, 180].map { degrees in
            let turn = start + degrees * .pi / 180
            return beside(point, toward: CGVector(dx: cos(turn), dy: sin(turn)), air: radius + 2)
        }, of: point)
    }

    /// The middle of the name when it stands on this side of a point, with some air between.
    func beside(_ point: CGPoint, toward way: CGVector, air: CGFloat = 5) -> CGPoint {
        let reach = abs(way.dx) * size.width / 2 + abs(way.dy) * size.height / 2 + air
        return CGPoint(x: point.x + way.dx * reach, y: point.y + way.dy * reach)
    }

    /// Further away in steps until the line that is named does not bow into its name.
    private func clear(_ middle: CGPoint, of route: [CGPoint], toward way: CGVector) -> CGPoint {
        (0 ... 10).lazy.map { CGPoint(x: middle.x + way.dx * CGFloat($0) * 3, y: middle.y + way.dy * CGFloat($0) * 3) }.first { middle in
            let frame = CGRect(x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width, height: size.height).insetBy(dx: -4, dy: 0)
            return !route.contains(where: frame.contains)
        } ?? middle
    }

    /// On both sides of a line, at some parts of its length, close to it and then one and two lines of words further away. `isLeftFirst` begins on its left,
    /// as seen by the pen.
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
        return centered(at: [5, 16, 34].flatMap { air in
            places.flatMap { place -> [CGPoint] in
                let isLeft = isLeftFirst || place.left.dy < -0.01 || (abs(place.left.dy) <= 0.01 && place.left.dx > 0)
                let first = isLeft ? place.left : CGVector(dx: -place.left.dx, dy: -place.left.dy)
                return [first, CGVector(dx: -first.dx, dy: -first.dy)].map { clear(beside(place.point, toward: $0, air: air), of: route, toward: $0) }
            }
        })
    }
}
