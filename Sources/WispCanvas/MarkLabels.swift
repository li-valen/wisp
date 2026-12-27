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
/// on the screen below. A label goes right beside its mark, or gets a thin line to it.
struct MarkLabels {
    /// The words of a label in one of the ways they can be set.
    private struct Slip {
        let text: InkText
        let size: CGSize
        /// What it costs to break words that fit on one line.
        let cost: CGFloat
    }

    static let padding = CGSize(width: 10, height: 4)
    private static let widest: CGFloat = 230
    private static let gap: CGFloat = 6
    /// Under or over a line of text there is less room.
    private static let tightGap: CGFloat = 2
    private static let edge: CGFloat = 10
    /// How far away a quiet place may be, and how closely the search looks.
    private static let reach = CGSize(width: 250, height: 130)
    private static let step = CGSize(width: 8, height: 3)
    /// What each edge below a label costs. A letter has about ten.
    private static let edgeCost: CGFloat = 9
    /// The rim and the shadow of a label hide what is right next to it.
    private static let rim: CGFloat = 2.5
    /// What it costs to be a point further away.
    private static let distanceCost: CGFloat = 2.6
    private static let breakCost: CGFloat = 14
    /// A label this near needs no line to its mark.
    private static let shortestLeader: CGFloat = 9
    private static let leaderCost: CGFloat = 40
    /// A line shorter than this looks like a slip of the pen.
    private static let stub: CGFloat = 14
    /// How wide a leader is with its rim, and a little air.
    private static let leaderWidth: CGFloat = 9
    /// How near other words in the same row are when a label seems to be about them, and what each of their edges costs.
    private static let rowReach = CGSize(width: 24, height: 14)
    private static let rowCost: CGFloat = 2

    let bounds: CGRect
    var texture: ScreenTexture?

    /// In order of arrival, so that a new label works around the ones that are there.
    func placed(_ shapes: [MarkShape]) -> [MarkTag] {
        let zones = shapes.flatMap(\.zones)
        return shapes.filter { !$0.label.isEmpty }.reduce(into: []) { tags, shape in
            let taken = tags.map { $0.frame.insetBy(dx: -4, dy: -4) }
            let choices = slips(for: shape.label).map { slip in
                let places = options(around: shape, size: slip.size) + wideOptions(around: shape, size: slip.size)
                return (slip: slip, place: best(places, for: shape, avoiding: zones, taken))
            }
            guard let best = choices.min(by: { $0.place.cost + $0.slip.cost < $1.place.cost + $1.slip.cost }) else { return }
            let frame = best.place.frame
            tags.append(MarkTag(index: shape.index, text: best.slip.text, frame: frame, leader: leader(from: shape, to: frame)))
        }
    }

    /// On as few lines as fit, and on one more, which is narrow enough for some places where the first is not.
    private func slips(for label: String) -> [Slip] {
        let width = min(Self.widest, max(bounds.width - (Self.edge + Self.padding.width) * 2, 40))
        func slip(_ width: CGFloat, cost: CGFloat) -> Slip {
            let text = InkText(label, type: .mark, width: width, isCentered: true)
            let size = CGSize(width: text.size.width + Self.padding.width * 2, height: text.size.height + Self.padding.height * 2)
            return Slip(text: text, size: size, cost: cost)
        }
        let whole = slip(width, cost: 0)
        let words = label.split(separator: " ")
        guard words.count > 1 else { return [whole] }
        let longest = words.map { InkTextSizes.shared.size(of: String($0), in: .mark, width: .greatestFiniteMagnitude).width }.max() ?? 0
        let broken = slip(max(longest, whole.text.size.width * 0.6) + 1, cost: Self.breakCost)
        return broken.size.width < whole.size.width ? [whole, broken] : [whole]
    }

    /// Places right beside the mark, best first.
    private func options(around shape: MarkShape, size: CGSize) -> [CGRect] {
        let box = shape.anchor
        let gap = shape.kind == .line ? Self.tightGap : Self.gap
        func at(_ x: CGFloat, _ y: CGFloat) -> CGRect { CGRect(origin: CGPoint(x: x, y: y), size: size) }
        let (centerX, centerY) = (box.midX - size.width / 2, box.midY - size.height / 2)
        let right = at(box.maxX + Self.gap, centerY)
        let left = at(box.minX - Self.gap - size.width, centerY)
        let below = [at(centerX, box.maxY + gap), at(box.minX, box.maxY + gap), at(box.maxX - size.width, box.maxY + gap)]
        let top = box.minY - gap - size.height
        let above = [at(centerX, top), at(box.minX, top), at(box.maxX - size.width, top)]
        // For when marks crowd together.
        let step = size.height + Self.gap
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
    private func best(
        _ options: [CGRect], for shape: MarkShape, avoiding zones: [CGRect], _ tags: [CGRect]
    ) -> (frame: CGRect, cost: CGFloat) {
        let room = bounds.insetBy(dx: Self.edge, dy: Self.edge)
        var best: (frame: CGRect, cost: CGFloat) = (options.first ?? .zero, .infinity)
        for (rank, option) in options.enumerated() {
            let frame = option.pushed(into: room)
            var cost = way(from: shape, to: frame) + CGFloat(min(rank, 24))
            guard cost < best.cost else { continue }
            for zone in zones { cost += frame.overlap(with: zone) * 4 }
            for tag in tags { cost += frame.overlap(with: tag) * 32 }
            guard cost < best.cost else { continue }
            if let texture { cost += texture.edges(in: frame.insetBy(dx: -Self.rim, dy: -Self.rim)) * Self.edgeCost }
            guard cost < best.cost else { continue }
            if let texture { cost += words(beside: frame, of: shape, texture) + hidden(by: leader(from: shape, to: frame), texture, tags) }
            if cost < best.cost { best = (frame, cost) }
        }
        return best
    }

    /// What it costs to be this far away, and to need a line.
    private func way(from shape: MarkShape, to frame: CGRect) -> CGFloat {
        let distance = frame.distance(to: shape.anchor)
        let far = max(0, distance - Self.gap) * Self.distanceCost
        guard needsLeader(frame, to: shape) else { return far }
        return far + Self.leaderCost + max(0, Self.stub - distance) * Self.distanceCost
    }

    /// What it costs to stand in a row with other words, which the label would then seem to be about.
    private func words(beside frame: CGRect, of shape: MarkShape, _ texture: ScreenTexture) -> CGFloat {
        let (reach, y) = (Self.rowReach, frame.midY - Self.rowReach.height / 2)
        let strips = [frame.minX - reach.width, frame.maxX].map { CGRect(origin: CGPoint(x: $0, y: y), size: reach) }
        let foreign = strips.map { strip in
            texture.edges(in: strip) - shape.zones.map { texture.edges(in: $0.intersection(strip)) }.reduce(0, max)
        }
        return foreign.reduce(0) { $0 + max(0, $1) } * Self.rowCost
    }

    // MARK: Leaders

    /// A label belongs to its mark at a glance only right beside it: level with it, or above or below its middle. A pin already
    /// points one way, so above or below one a label seems to belong to the next thing on the screen.
    private func needsLeader(_ frame: CGRect, to shape: MarkShape) -> Bool {
        let anchor = shape.anchor
        guard frame.distance(to: anchor) <= Self.shortestLeader else { return true }
        let isBeside = frame.minX >= anchor.maxX || frame.maxX <= anchor.minX
        if isBeside { return frame.midY < anchor.minY || frame.midY > anchor.maxY }
        if case .pin = shape.kind { return true }
        let isOver = (frame.minX ... frame.maxX).contains(anchor.midX) || (anchor.minX ... anchor.maxX).contains(frame.midX)
        return !isOver
    }

    /// The shortest way from the ink of a mark to a label.
    private func leader(from shape: MarkShape, to frame: CGRect) -> (from: CGPoint, to: CGPoint)? {
        guard needsLeader(frame, to: shape) else { return nil }
        let points = shape.routes.flatMap { $0 }
        guard let near = points.min(by: { frame.distance(to: $0) < frame.distance(to: $1) }) else { return nil }
        return (near, frame.nearestPoint(to: near, inset: 8))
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
