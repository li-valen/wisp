import CoreGraphics

/// Finds the outline of every commuting face, and a clear place for its sign.
struct DiagramFacer {
    let faces: [MathBoard.Face]
    let objects: [MathBoard.Object]
    let routed: [DiagramRouter.Routed]
    let middles: [CGPoint]
    let obstacles: [DiagramObstacle]
    /// Objects and labels.
    let boxes: [CGRect]

    private static let smallestArea: CGFloat = 900
    private static let samples = 11
    /// Signs closer than this to the same place in two faces are at the same place.
    private static let tolerance: CGFloat = 1

    private struct Outlined {
        let face: MathBoard.Face
        let corners: [CGPoint]
        let outline: [CGPoint]
    }

    /// A face, and where a point of the first face of its group is in this one.
    private struct Twin {
        let index: Int
        let place: (CGPoint) -> CGPoint
    }

    func laidOut() -> [LaidOutDiagram.Face] {
        let outlined = faces.compactMap(outlined)
        let badges = groups(of: outlined).reduce(into: [Int: LaidOutDiagram.Face.Badge]()) { badges, group in
            let taken = Array(badges.values)
            if let shared = shared(group, outlined, besides: taken) { return badges.merge(shared) { first, _ in first } }
            for twin in group { badges[twin.index] = badge(in: outlined[twin.index].outline, besides: Array(badges.values)) }
        }
        return outlined.enumerated().map { index, face in
            LaidOutDiagram.Face(id: face.face.id, ids: face.face.ids, outline: face.outline, badge: badges[index])
        }
    }

    // MARK: Outline

    private func outlined(_ face: MathBoard.Face) -> Outlined? {
        let corners = face.ids.reduce(into: [Int]()) { corners, id in
            if let index = objects.firstIndex(where: { $0.id == id }), !corners.contains(index) { corners.append(index) }
        }
        guard corners.count >= 3 else { return nil }
        let outline = outline(around: corners)
        return abs(outline.signedArea) > Self.smallestArea ? Outlined(face: face, corners: corners.map { middles[$0] }, outline: outline) : nil
    }

    /// The corners may come in any order. The best one follows the most maps: the given order, or the one around the middle.
    private func outline(around corners: [Int]) -> [CGPoint] {
        let middle = Self.middle(of: corners.map { middles[$0] })
        func angle(_ corner: Int) -> CGFloat { atan2(middles[corner].y - middle.y, middles[corner].x - middle.x) }
        let around = corners.sorted { (angle($0), $0) < (angle($1), $1) }
        func score(_ order: [Int]) -> Int { sides(of: order).filter { route(from: $0, to: $1) != nil }.count }
        let order = score(corners) > score(around) ? corners : around
        return sides(of: order).flatMap { from, to in [middles[from]] + (route(from: from, to: to) ?? []) }
    }

    private func sides(of order: [Int]) -> [(Int, Int)] { Array(zip(order, order.dropFirst() + order.prefix(1))) }

    /// The points of the shortest map between two objects, from the first to the second whichever way it runs.
    private func route(from: Int, to: Int) -> [CGPoint]? {
        let joining = routed.filter { ($0.link.from, $0.link.to) == (from, to) || ($0.link.from, $0.link.to) == (to, from) }
        guard let shortest = joining.min(by: { $0.route.length < $1.route.length }) else { return nil }
        return shortest.link.from == from ? shortest.route.points : shortest.route.points.reversed()
    }

    // MARK: Faces that match

    /// Faces that are mirror images or copies of each other. Their signs should be too, or it looks like a slip.
    private func groups(of faces: [Outlined]) -> [[Twin]] {
        faces.indices.reduce(into: []) { groups, index in
            for (number, group) in groups.enumerated() {
                guard let place = Self.match(faces[group[0].index].corners, faces[index].corners) else { continue }
                return groups[number].append(Twin(index: index, place: place))
            }
            groups.append([Twin(index: index, place: { $0 })])
        }
    }

    /// How the first shape has to move to lie on the second: mirrored, or as it is. Nil when it cannot.
    private static func match(_ first: [CGPoint], _ second: [CGPoint]) -> ((CGPoint) -> CGPoint)? {
        guard first.count == second.count else { return nil }
        let (a, b) = (middle(of: first), middle(of: second))
        let ways = [CGPoint(x: -1, y: 1), CGPoint(x: 1, y: -1), CGPoint(x: 1, y: 1)]
        return ways.lazy.map { way in { (point: CGPoint) in CGPoint(x: b.x + (point.x - a.x) * way.x, y: b.y + (point.y - a.y) * way.y) } }.first { place in
            first.allSatisfy { corner in second.contains { (place(corner) - $0).norm < tolerance } }
        }
    }

    // MARK: Signs

    private typealias Spot = (point: CGPoint, room: CGFloat, score: CGFloat)

    /// The places in the first face that are inside, the best ones close to its middle. `others` are signs to keep away from.
    private func spots(in outline: [CGPoint], besides others: [LaidOutDiagram.Face.Badge]) -> [Spot] {
        let (bounds, middle) = (outline.bounds, Self.centroid(of: outline))
        let steps = (0 ... Self.samples).map { CGFloat($0) / CGFloat(Self.samples) }
        let grid = steps.flatMap { x in steps.map { CGPoint(x: bounds.minX + x * bounds.width, y: bounds.minY + $0 * bounds.height) } }
        return ([middle] + grid).filter(outline.encloses).map { point in spot(point, middle: middle, besides: others) }
    }

    private func spot(_ point: CGPoint, middle: CGPoint, besides others: [LaidOutDiagram.Face.Badge]) -> Spot {
        let enough = DiagramMetrics.badge + DiagramMetrics.clearance
        let room = min(room(around: point), others.map { ($0.center - point).norm - $0.radius }.min() ?? .infinity)
        return (point, room, min(room, enough) - 0.04 * (point - middle).norm)
    }

    /// One place for all signs of a group, the best that is clear in every face. Nil when there is none, or for a single face.
    private func shared(_ group: [Twin], _ faces: [Outlined], besides others: [LaidOutDiagram.Face.Badge]) -> [Int: LaidOutDiagram.Face.Badge]? {
        guard group.count > 1 else { return nil }
        let first = spots(in: faces[group[0].index].outline, besides: others)
        let centers = group.map { Self.centroid(of: faces[$0.index].outline) }
        let best = first.compactMap { candidate -> Spot? in
            let all = zip(group, centers).map { spot($0.place(candidate.point), middle: $1, besides: others) }
            guard zip(group, all).allSatisfy({ faces[$0.index].outline.encloses($1.point) }) else { return nil }
            return (candidate.point, all.map(\.room).min() ?? 0, all.map(\.score).min() ?? 0)
        }.max { $0.score < $1.score }
        guard let best, let badge = Self.badge(at: best) else { return nil }
        return group.reduce(into: [:]) { $0[$1.index] = LaidOutDiagram.Face.Badge(center: $1.place(badge.center), radius: badge.radius) }
    }

    /// As close to the middle of the face as there is room for a whole sign.
    private func badge(in outline: [CGPoint], besides others: [LaidOutDiagram.Face.Badge]) -> LaidOutDiagram.Face.Badge? {
        spots(in: outline, besides: others).max { $0.score < $1.score }.flatMap(Self.badge)
    }

    private static func badge(at spot: Spot) -> LaidOutDiagram.Face.Badge? {
        let radius = min(DiagramMetrics.badge, spot.room - DiagramMetrics.clearance)
        return radius >= DiagramMetrics.smallestBadge ? .init(center: spot.point, radius: radius) : nil
    }

    private func room(around point: CGPoint) -> CGFloat {
        let lines = obstacles.reduce(CGFloat.infinity) { min($0, $1.separation(from: point)) }
        return boxes.reduce(lines) { min($0, $1.separation(from: point)) }
    }

    private static func middle(of points: [CGPoint]) -> CGPoint { points.reduce(.zero, +) * (1 / CGFloat(max(points.count, 1))) }

    private static func centroid(of outline: [CGPoint]) -> CGPoint {
        let sides = zip(outline, outline.dropFirst() + outline.prefix(1))
        let sum = sides.reduce(CGPoint.zero) { $0 + ($1.0 + $1.1) * $1.0.cross($1.1) }
        return sum * (1 / (6 * outline.signedArea))
    }
}
