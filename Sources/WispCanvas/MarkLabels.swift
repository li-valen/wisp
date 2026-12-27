import CoreGraphics

/// A slip of paper with a few words, next to the mark it belongs to.
struct MarkTag {
    let index: Int
    let text: InkText
    let frame: CGRect
    /// The two ends of the thin line to its mark, when the nearest quiet place is some way off.
    let leader: (from: CGPoint, to: CGPoint)?
}

/// Finds room for every label: on the screen, off the things that are marked, off each other, and off whatever can be read
/// on the screen below.
struct MarkLabels {
    static let padding = CGSize(width: 10, height: 4)
    private static let widest: CGFloat = 230
    private static let gap: CGFloat = 6
    private static let edge: CGFloat = 10
    /// How far away a quiet place may be, and how closely the search looks.
    private static let reach = CGSize(width: 250, height: 130)
    private static let step = CGSize(width: 8, height: 3)
    /// What each edge below a label costs. A letter has about ten.
    private static let edgeCost: CGFloat = 4
    /// What it costs to be a point further away.
    private static let distanceCost: CGFloat = 2.6
    /// A label this near needs no line to its mark.
    private static let shortestLeader: CGFloat = 9
    private static let leaderCost: CGFloat = 40
    /// How wide a leader is with its rim, and a little air.
    private static let leaderWidth: CGFloat = 9

    let bounds: CGRect
    var texture: ScreenTexture?

    /// In order of arrival, so that a new label works around the ones that are there.
    func placed(_ shapes: [MarkShape]) -> [MarkTag] {
        let zones = shapes.flatMap(\.zones)
        return shapes.filter { !$0.label.isEmpty }.reduce(into: []) { tags, shape in
            let width = min(Self.widest, max(bounds.width - (Self.edge + Self.padding.width) * 2, 40))
            let text = InkText(shape.label, type: .mark, width: width, isCentered: true)
            let size = CGSize(width: text.size.width + Self.padding.width * 2, height: text.size.height + Self.padding.height * 2)
            let taken = tags.map { $0.frame.insetBy(dx: -4, dy: -4) }
            let frame = best(options(around: shape, size: size) + wideOptions(around: shape, size: size), for: shape, avoiding: zones, taken)
            tags.append(MarkTag(index: shape.index, text: text, frame: frame, leader: leader(from: shape, to: frame)))
        }
    }

    /// Places right beside the mark, best first.
    private func options(around shape: MarkShape, size: CGSize) -> [CGRect] {
        let (box, gap) = (shape.anchor, Self.gap)
        func at(_ x: CGFloat, _ y: CGFloat) -> CGRect { CGRect(origin: CGPoint(x: x, y: y), size: size) }
        let (centerX, centerY) = (box.midX - size.width / 2, box.midY - size.height / 2)
        let right = at(box.maxX + gap, centerY)
        let left = at(box.minX - gap - size.width, centerY)
        let below = [at(centerX, box.maxY + gap), at(box.minX, box.maxY + gap), at(box.maxX - size.width, box.maxY + gap)]
        let top = box.minY - gap - size.height
        let above = [at(centerX, top), at(box.minX, top), at(box.maxX - size.width, top)]
        // For when marks crowd together.
        let step = size.height + gap
        let further = [2, 3].flatMap { times in
            [right, left, below[0], above[0]].flatMap { [$0.offsetBy(dx: 0, dy: step * (times - 1)), $0.offsetBy(dx: 0, dy: -step * (times - 1))] }
        }
        switch shape.kind {
        case .pin: return [right, left] + below + above + further
        case .loop, .line, .sparks: return below + above + [right, left] + further
        case .arrow:
            let away = shape.away ?? CGVector(dx: 0, dy: 1)
            let sides = [(right, away.dx), (left, -away.dx), (below[0], away.dy), (above[0], -away.dy)]
            return sides.sorted { $0.1 > $1.1 }.map(\.0) + below + above + further
        }
    }

    /// Places all around the mark. Only a picture of the screen can tell which of them are worth it.
    private func wideOptions(around shape: MarkShape, size: CGSize) -> [CGRect] {
        guard texture != nil else { return [] }
        let area = shape.anchor.insetBy(dx: -Self.reach.width, dy: -Self.reach.height)
        return stride(from: area.minY - size.height, through: area.maxY, by: Self.step.height).flatMap { y in
            stride(from: area.minX - size.width, through: area.maxX, by: Self.step.width).map { CGRect(origin: CGPoint(x: $0, y: y), size: size) }
        }
    }

    /// The place that covers least and is near.
    private func best(_ options: [CGRect], for shape: MarkShape, avoiding zones: [CGRect], _ tags: [CGRect]) -> CGRect {
        let room = bounds.insetBy(dx: Self.edge, dy: Self.edge)
        var best: (frame: CGRect, cost: CGFloat) = (options.first ?? .zero, .infinity)
        for (rank, option) in options.enumerated() {
            let frame = option.pushed(into: room)
            var cost = max(0, frame.distance(to: shape.anchor) - Self.gap) * Self.distanceCost + CGFloat(min(rank, 24))
            if texture != nil, needsLeader(frame, to: shape) { cost += Self.leaderCost }
            guard cost < best.cost else { continue }
            for zone in zones { cost += frame.overlap(with: zone) * 4 }
            for tag in tags { cost += frame.overlap(with: tag) * 32 }
            guard cost < best.cost else { continue }
            if let texture { cost += texture.edges(in: frame.insetBy(dx: -1, dy: -1)) * Self.edgeCost }
            guard cost < best.cost else { continue }
            if let texture { cost += hidden(by: leader(from: shape, to: frame), texture, tags) }
            if cost < best.cost { best = (frame, cost) }
        }
        return best.frame
    }

    // MARK: Leaders

    /// A label that is some way off, or off a corner, seems to belong to nothing in particular.
    private func needsLeader(_ frame: CGRect, to shape: MarkShape) -> Bool {
        frame.distance(to: shape.anchor) > Self.shortestLeader || frame.isOffCorner(of: shape.anchor)
    }

    /// The shortest way from a mark to a label.
    private func leader(from shape: MarkShape, to frame: CGRect) -> (from: CGPoint, to: CGPoint)? {
        guard needsLeader(frame, to: shape) else { return nil }
        let points = shape.routes.flatMap { $0 }
        guard let near = points.min(by: { frame.distance(to: $0) < frame.distance(to: $1) }) else { return nil }
        let end = frame.nearestPoint(to: near, inset: 8)
        let length = max(near.distance(to: end), 0.001)
        return (near.moved(toward: end, by: min(6 / length, 0.4)), end)
    }

    /// What a leader would run over.
    private func hidden(by leader: (from: CGPoint, to: CGPoint)?, _ texture: ScreenTexture, _ tags: [CGRect]) -> CGFloat {
        guard let leader else { return 0 }
        let count = max(1, Int(leader.from.distance(to: leader.to) / 6))
        return (0 ... count).reduce(0) { sum, step in
            let point = leader.from.moved(toward: leader.to, by: CGFloat(step) / CGFloat(count))
            let spot = CGRect(center: point, size: CGSize(width: Self.leaderWidth, height: Self.leaderWidth))
            return sum + texture.edges(in: spot) * Self.edgeCost + (tags.contains { $0.intersects(spot) } ? 60 : 0)
        }
    }
}

extension CGRect {
    func pushed(into room: CGRect) -> CGRect {
        CGRect(
            x: Swift.max(room.minX, Swift.min(minX, room.maxX - width)), y: Swift.max(room.minY, Swift.min(minY, room.maxY - height)),
            width: width, height: height
        )
    }

    func overlap(with other: CGRect) -> CGFloat {
        let (width, height) = (Swift.min(maxX, other.maxX) - Swift.max(minX, other.minX), Swift.min(maxY, other.maxY) - Swift.max(minY, other.minY))
        return width > 0 && height > 0 ? width * height : 0
    }

    /// The gap between two rectangles, and 0 when they touch.
    func distance(to other: CGRect) -> CGFloat {
        hypot(Swift.max(0, other.minX - maxX, minX - other.maxX), Swift.max(0, other.minY - maxY, minY - other.maxY))
    }

    func distance(to point: CGPoint) -> CGFloat { distance(to: CGRect(origin: point, size: .zero)) }

    /// True when it is neither beside nor above or below the other one.
    func isOffCorner(of other: CGRect) -> Bool {
        (minX > other.maxX || maxX < other.minX) && (minY > other.maxY || maxY < other.minY)
    }

    /// The point on or in the rectangle that is nearest to another, away from the corners.
    func nearestPoint(to point: CGPoint, inset: CGFloat) -> CGPoint {
        let (dx, dy) = (Swift.min(inset, width / 2), Swift.min(inset, height / 2))
        let isBeside = point.x < minX || point.x > maxX
        return CGPoint(
            x: point.x <= minX ? minX : point.x >= maxX ? maxX : Swift.max(minX + dx, Swift.min(maxX - dx, point.x)),
            y: isBeside ? Swift.max(minY + dy, Swift.min(maxY - dy, point.y)) : point.y < minY ? minY : maxY
        )
    }
}
