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

    func laidOut() -> [LaidOutDiagram.Face] {
        let places = Dictionary(objects.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        return faces.reduce(into: []) { result, face in
            let corners = face.ids.reduce(into: [Int]()) { corners, id in
                if let index = places[id], !corners.contains(index) { corners.append(index) }
            }
            guard corners.count >= 3 else { return }
            let outline = outline(around: corners)
            guard abs(outline.signedArea) > Self.smallestArea else { return }
            let badge = badge(in: outline, besides: result.compactMap(\.badge))
            let tile = badge.map { tile(in: outline, around: $0) } ?? []
            result.append(LaidOutDiagram.Face(id: face.id, ids: face.ids, outline: outline, tile: tile, badge: badge))
        }
    }

    // MARK: Outline

    /// The corners may come in any order. The best one follows the most maps: the given order, or the one around the middle.
    private func outline(around corners: [Int]) -> [CGPoint] {
        let middle = corners.map { middles[$0] }.reduce(.zero, +) * (1 / CGFloat(corners.count))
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

    // MARK: Badge

    /// As close to the middle of the face as there is room for a whole sign.
    private func badge(in outline: [CGPoint], besides others: [LaidOutDiagram.Face.Badge]) -> LaidOutDiagram.Face.Badge? {
        let bounds = outline.bounds
        let middle = Self.centroid(of: outline)
        let steps = (0 ... Self.samples).map { CGFloat($0) / CGFloat(Self.samples) }
        let grid = steps.flatMap { x in steps.map { CGPoint(x: bounds.minX + x * bounds.width, y: bounds.minY + $0 * bounds.height) } }
        let enough = DiagramMetrics.badge + DiagramMetrics.clearance
        let best = ([middle] + grid).filter(outline.encloses).map { point in
            let room = min(room(around: point), others.map { ($0.center - point).norm - $0.radius }.min() ?? .infinity)
            return (point: point, room: room, score: min(room, enough) - 0.04 * (point - middle).norm)
        }.max { $0.score < $1.score }
        guard let best, best.room - DiagramMetrics.clearance >= DiagramMetrics.smallestBadge else { return nil }
        return LaidOutDiagram.Face.Badge(center: best.point, radius: min(DiagramMetrics.badge, best.room - DiagramMetrics.clearance))
    }

    // MARK: Tile

    /// The largest tile that keeps its distance from everything and still holds the whole sign, or nothing.
    private func tile(in outline: [CGPoint], around badge: LaidOutDiagram.Face.Badge) -> [CGPoint] {
        let (corner, gap) = (DiagramMetrics.tileCorner, DiagramMetrics.tileGap)
        let border = badge.radius + gap / 2 - corner
        return stride(from: gap, through: 60, by: 3).lazy.map { outline.inset(by: $0 + corner) }.first { tile in
            guard tile.count > 2 else { return true }
            let edge = DiagramObstacle(tile + tile.prefix(1), radius: corner)
            return !boxes.contains { tile.encloses(CGPoint(x: $0.midX, y: $0.midY)) || edge.separation(from: $0, limit: gap) < gap }
                && !obstacles.contains { line in line.points.contains(where: tile.encloses) || line.comesClose(to: edge, limit: gap * 0.8) }
        }.flatMap { tile in
            let isWide = tile.count > 2 && tile.encloses(badge.center)
                && DiagramObstacle(tile + tile.prefix(1), radius: 0).separation(from: badge.center) >= border
            return isWide ? tile : nil
        } ?? []
    }

    private func room(around point: CGPoint) -> CGFloat {
        let lines = obstacles.reduce(CGFloat.infinity) { min($0, $1.separation(from: point)) }
        return boxes.reduce(lines) { min($0, $1.separation(from: point)) }
    }

    private static func centroid(of outline: [CGPoint]) -> CGPoint {
        let sides = zip(outline, outline.dropFirst() + outline.prefix(1))
        let sum = sides.reduce(CGPoint.zero) { $0 + ($1.0 + $1.1) * $1.0.cross($1.1) }
        return sum * (1 / (6 * outline.signedArea))
    }
}
