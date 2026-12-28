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

    private struct Place {
        let frame: CGRect
        let cost: CGFloat
    }

    static let padding = CGSize(width: 10, height: 4)
    private static let widest: CGFloat = 230
    private static let gap: CGFloat = 6
    /// Under or over a line of text there is less room.
    private static let tightGap: CGFloat = 2
    private static let markerGap: CGFloat = 4
    private static let edge: CGFloat = 10
    /// How far away a quiet place may be, and how closely the search looks.
    private static let reach = CGSize(width: 250, height: 130)
    private static let step = CGSize(width: 8, height: 3)
    /// What each edge below a label costs. A letter has about ten.
    private static let edgeCost: CGFloat = 9
    /// A place with fewer edges than this has no words. One letter has about ten.
    private static let quietEdges: CGFloat = 6
    /// The rim and the shadow of a label hide what is right next to it.
    private static let rim: CGFloat = 2.5
    /// What it costs to be a point further away.
    private static let distanceCost: CGFloat = 2.6
    private static let beforeWords: CGFloat = 2.5
    private static let askewCost: CGFloat = 0.5
    private static let breakCost: CGFloat = 14
    /// Places right beside a mark are ranked. All others come after this many.
    private static let lastRank = 24
    /// A label this near needs no line to its mark.
    private static let shortestLeader: CGFloat = 9
    /// A line this short would look like one more spark.
    private static let sparksLeader: CGFloat = 20
    private static let leaderCost: CGFloat = 40
    /// A line shorter than this looks like a slip of the pen.
    private static let stub: CGFloat = 14
    /// How wide a leader is with its rim, and a little air.
    private static let leaderWidth: CGFloat = 9
    /// How near other words in the same row are when a label seems to be about them, and what each of their edges costs.
    private static let rowReach = CGSize(width: 24, height: 14)
    private static let rowCost: CGFloat = 2.5

    let bounds: CGRect
    var texture: ScreenTexture?

    /// In order of arrival, so that a new label works around the ones that are there.
    /// - Parameter kept: What was on the screen before all of them, and is not one of them.
    func placed(_ shapes: [MarkShape], avoiding kept: [CGRect] = []) -> [MarkTag] {
        // Only what was there before counts, so a label never jumps when another mark comes.
        shapes.enumerated().filter { !$0.element.label.isEmpty }.reduce(into: []) { tags, item in
            let (shape, zones) = (item.element, kept + shapes.prefix(item.offset + 1).flatMap(\.zones))
            let taken = tags.map { $0.frame.insetBy(dx: -4, dy: -4) }
            var best: (text: InkText, place: Place)?
            for slip in slips(for: shape.label) {
                let limit = best.map { $0.place.cost - slip.cost } ?? .infinity
                guard let place = place(slip.size, for: shape, avoiding: zones, taken, below: limit) else { continue }
                best = (slip.text, Place(frame: place.frame, cost: place.cost + slip.cost))
            }
            guard let best else { return }
            tags.append(MarkTag(index: shape.index, text: best.text, frame: best.place.frame, leader: leader(from: shape, to: best.place.frame)))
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

    // MARK: Before there is a mark

    /// How large the slip of a label can be. Empty when there is none.
    func sizes(of label: String) -> [CGSize] { label.isEmpty ? [] : slips(for: label).map(\.size) }

    /// Whether one of these slips has room level with a pin, on either side of it, where it covers nothing that can be read.
    func hasRoom(for slips: [CGSize], beside pin: CGRect, avoiding zones: [CGRect]) -> Bool {
        let room = bounds.insetBy(dx: Self.edge, dy: Self.edge)
        return slips.isEmpty || slips.contains { size in
            [pin.maxX + Self.gap, pin.minX - Self.gap - size.width].contains { x in
                let slip = CGRect(origin: CGPoint(x: x, y: pin.midY - size.height / 2), size: size)
                guard room.contains(slip), !zones.contains(where: { $0.intersects(slip) }) else { return false }
                return texture.map { $0.edges(in: slip) < Self.quietEdges } ?? true
            }
        }
    }

    /// Places right beside the mark, best first.
    private func options(around shape: MarkShape, size: CGSize) -> [CGRect] {
        let box = shape.anchor
        let gap = shape.kind == .line ? Self.tightGap : shape.kind == .marker ? Self.markerGap : Self.gap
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
        // A point or two decides whether it fits between two rows.
        let level = [0, -1, 1, -2, 2, -3, 3].flatMap { nudge in [right, left].map { $0.offsetBy(dx: 0, dy: nudge) } }
        switch shape.kind {
        case .pin: return level + below + above + further
        case .loop, .line, .marker, .sparks: return below + above + level + further
        case .arrow, .pen:
            let away = shape.away ?? CGVector(dx: 0, dy: 1)
            let sides = [(right, away.dx), (left, -away.dx), (below[0], away.dy), (above[0], -away.dy)]
            return sides.sorted { $0.1 > $1.1 }.map(\.0) + below + above + further
        }
    }

    /// The place that covers least and is near: right beside the mark, or anywhere around it when there is a picture of the
    /// screen to tell which places are worth it. Nil when none costs less than `limit`.
    private func place(
        _ size: CGSize, for shape: MarkShape, avoiding zones: [CGRect], _ tags: [CGRect], below limit: CGFloat
    ) -> Place? {
        let room = bounds.insetBy(dx: Self.edge, dy: Self.edge)
        var best: Place?
        func consider(_ option: CGRect, rank: Int) {
            let frame = option.pushed(into: room)
            let known = best?.cost ?? limit
            guard let cost = cost(of: frame, for: shape, avoiding: zones, tags, from: CGFloat(rank), below: known) else { return }
            best = Place(frame: frame, cost: cost)
        }
        for (rank, option) in options(around: shape, size: size).enumerated() { consider(option, rank: min(rank, Self.lastRank)) }
        guard texture != nil else { return best }
        let area = shape.anchor.insetBy(dx: -Self.reach.width, dy: -Self.reach.height)
        for y in stride(from: area.minY - size.height, through: area.maxY, by: Self.step.height) {
            // Most rows are too far away to be any better.
            let off = max(0, shape.anchor.minY - y - size.height, y - shape.anchor.maxY) - Self.gap
            guard off * Self.distanceCost + CGFloat(Self.lastRank) < best?.cost ?? limit else { continue }
            for x in stride(from: area.minX - size.width, through: area.maxX, by: Self.step.width) {
                consider(CGRect(origin: CGPoint(x: x, y: y), size: size), rank: Self.lastRank)
            }
        }
        return best
    }

    /// What a place costs, or nil as soon as that is more than `limit`.
    private func cost(
        of frame: CGRect, for shape: MarkShape, avoiding zones: [CGRect], _ tags: [CGRect], from start: CGFloat, below limit: CGFloat
    ) -> CGFloat? {
        var cost = start + way(from: shape, to: frame)
        guard cost < limit else { return nil }
        for zone in zones { cost += frame.overlap(with: zone) * 4 }
        for tag in tags { cost += frame.overlap(with: tag) * 32 }
        guard cost < limit, let texture else { return cost < limit ? cost : nil }
        cost += texture.edges(in: frame.insetBy(dx: -Self.rim, dy: -Self.rim)) * Self.edgeCost
        guard cost < limit else { return nil }
        cost += words(beside: frame, of: shape, texture) + words(between: frame, and: shape, texture)
        guard cost < limit else { return nil }
        cost += hidden(by: leader(from: shape, to: frame), texture, tags)
        return cost < limit ? cost : nil
    }

    /// What it costs to be this far away, to be neither level with the mark nor over its middle, and to need a line.
    private func way(from shape: MarkShape, to frame: CGRect) -> CGFloat {
        let (anchor, distance) = (shape.anchor, frame.distance(to: shape.anchor))
        // A note follows the words that it is about, so one before them has to be nearer.
        let isBeforeWords = shape.kind.isOnWords && frame.maxX < anchor.minX
        let far = max(0, distance - Self.gap) * Self.distanceCost * (isBeforeWords ? Self.beforeWords : 1)
        let askew = min(abs(frame.midX - anchor.midX), abs(frame.midY - anchor.midY)) * Self.askewCost
        guard needsLeader(frame, to: shape) else { return far + askew }
        return far + askew + Self.leaderCost + max(0, Self.stub - distance) * Self.distanceCost
    }

    /// What it costs to stand in a row with other words, which the label would then seem to be about. Right beside a pin it
    /// belongs to the pin, whatever comes after it.
    private func words(beside frame: CGRect, of shape: MarkShape, _ texture: ScreenTexture) -> CGFloat {
        if case .pin = shape.kind, !needsLeader(frame, to: shape) { return 0 }
        let (reach, y) = (Self.rowReach, frame.midY - Self.rowReach.height / 2)
        let strips = [frame.minX - reach.width, frame.maxX].map { CGRect(origin: CGPoint(x: $0, y: y), size: reach) }
        let foreign = strips.map { strip in
            texture.edges(in: strip) - shape.zones.map { texture.edges(in: $0.intersection(strip)) }.reduce(0, max)
        }
        // The border of a window or a button has as many edges as the strip is high, and is no word.
        return foreign.reduce(0) { $0 + max(0, $1 - reach.height * 1.2) } * Self.rowCost
    }

    /// What it costs to stand past another row of words, which the label would then seem to be about.
    private func words(between frame: CGRect, and shape: MarkShape, _ texture: ScreenTexture) -> CGFloat {
        let anchor = shape.anchor
        let (left, right) = (max(frame.minX, anchor.minX), min(frame.maxX, anchor.maxX))
        let (top, bottom) = frame.minY > anchor.maxY ? (anchor.maxY, frame.minY) : (frame.maxY, anchor.minY)
        guard left < right, top < bottom else { return 0 }
        return stride(from: top, to: bottom, by: 1).reduce(0) { sum, y in
            let edges = texture.edges(in: CGRect(x: left, y: y, width: right - left, height: 1))
            // One that runs all the way across is a line between two rows, and no word.
            return edges > (right - left) * 0.8 ? sum : sum + edges * Self.rowCost
        }
    }

    // MARK: Leaders

    /// A label belongs to its mark at a glance only right beside it: level with it, or above or below its middle. A pin already
    /// points one way, so above or below one a label seems to belong to the next thing on the screen.
    private func needsLeader(_ frame: CGRect, to shape: MarkShape) -> Bool {
        let anchor = shape.anchor
        guard frame.distance(to: anchor) <= (shape.kind == .sparks ? Self.sparksLeader : Self.shortestLeader) else { return true }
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
