import CoreGraphics

/// Where the companion rests beside its mark, and the label beside the companion.
struct MarkTag {
    let index: Int
    /// Nil for a mark without a label. Then only the companion has a place.
    let text: InkText?
    /// The label itself, or the place of the companion if there is none.
    let frame: CGRect
    /// The middle of the companion.
    let ember: CGPoint
}

/// Finds room for the companion and its label: close to the mark, on the screen, never on what is being talked about, and off whatever else
/// can be read as far as that is possible.
struct MarkLabels {
    /// The companion and the words of a label in one of the ways they can be set.
    struct Slip {
        let text: InkText?
        let size: CGSize
        /// What it costs to break words that fit on one line.
        let cost: CGFloat
    }

    private struct Place {
        let frame: CGRect
        /// Left of its mark, the companion is on the right side of the label, so that it is always next to the mark.
        let isMirrored: Bool
        let cost: CGFloat
    }

    static let padding = CGSize(width: 10, height: 4)
    /// The room that the companion takes, also while it leans.
    static let ember = CGSize(width: 24, height: 28)
    private static let emberGap: CGFloat = 4
    private static let widest: CGFloat = 230
    private static let gap: CGFloat = 6
    /// Under or over a line of text there is less room.
    private static let tightGap: CGFloat = 3
    private static let edge: CGFloat = 8
    private static let smallMark: CGFloat = 110
    /// The menu bar and the notch. A label may only go there if nothing else is free.
    private static let menuBar: CGFloat = 38
    private static let menuBarCost: CGFloat = 70
    /// How far away a quiet place may be, and how closely the search looks. Further away it would seem to be about something else.
    private static let reach = CGSize(width: 90, height: 46)
    private static let step = CGSize(width: 8, height: 3)
    /// What each edge below a label costs. A letter has about ten.
    private static let edgeCost: CGFloat = 3
    /// A place with fewer edges than this has no words. One letter has about ten.
    private static let quietEdges: CGFloat = 6
    /// What it costs to be a point further away on the same line, on another one, and a point further from where the pen ends.
    private static let sideCost: CGFloat = 1.15, distanceCost: CGFloat = 3.8
    private static let penCost: CGFloat = 0.16
    /// The second one for the companion without a label, which stays where its pen ended.
    private static let aloneCost: CGFloat = 0.5
    private static let breakCost: CGFloat = 170
    /// So much around a label belongs to it. Words closer than this would touch it.
    private static let halo: CGFloat = 1.5
    /// One reads on from a mark to its label, so that is better on the right.
    private static let beforeCost: CGFloat = 12
    /// For each square point of what is being talked about, of an area that is large enough for a label inside, and of other marks.
    private static let ownCost: CGFloat = 60, areaCost: CGFloat = 0.5, otherCost: CGFloat = 4, tagCost: CGFloat = 60
    /// Beyond this, the companion does not stand beside its mark any more.
    private static let furthest: CGFloat = 64
    /// A label with more edges below it covers some letters.
    private static let mostCovered: CGFloat = 24
    /// Further than this above or below its mark, a label is on another line, and what stands so near beside it there seems to be meant.
    private static let ownLine: CGFloat = 12, neighborReach: CGFloat = 60
    /// The edges of a word or two. The side of a card has fewer.
    private static let neighborWords: CGFloat = 60, wordReach: CGFloat = 24
    /// Places right beside a mark are ranked. All others come after this many.
    private static let lastRank = 18

    let bounds: CGRect
    var texture: ScreenTexture?

    /// - Parameters:
    ///   - end: Where the pen leaves the mark.
    ///   - zones: What other marks cover.
    ///   - tags: The labels that are shown at the same time.
    func tag(for shape: MarkShape, end: CGPoint, avoiding zones: [CGRect] = [], _ tags: [CGRect] = []) -> MarkTag {
        let taken = tags.map { $0.insetBy(dx: -4, dy: -4) }, slips = slips(for: shape.label)
        // The nearest place can be in line with something else. Then one on the line of the mark itself may do, with all words on one line.
        for isLevel in [false, true] {
            guard let best = best(of: isLevel ? Array(slips.prefix(1)) : slips, for: shape, end: end, avoiding: zones, taken, isLevel: isLevel) else { continue }
            if best.slip.text == nil || !isAstray(best.place.frame, from: shape) { return tag(of: best.slip, at: best.place, shape.index) }
        }
        return alone(at: end, beside: shape)
    }

    private func best(of slips: [Slip], for shape: MarkShape, end: CGPoint, avoiding zones: [CGRect], _ tags: [CGRect], isLevel: Bool) -> (slip: Slip, place: Place)? {
        slips.reduce(nil) { best, slip in
            let limit = best.map { $0.place.cost - slip.cost } ?? .infinity
            guard let place = place(slip.size, for: shape, end: end, avoiding: zones, tags, isLevel: isLevel, below: limit) else { return best }
            return (slip, Place(frame: place.frame, isMirrored: place.isMirrored, cost: place.cost + slip.cost))
        }
    }

    /// The voice says it anyway. A label that covers words, or stands in line with something else, is worse than none.
    private func isAstray(_ frame: CGRect, from shape: MarkShape) -> Bool {
        guard let texture, shape.kind != .area, !shape.kind.isPin else { return false }
        if texture.edges(in: frame) > Self.mostCovered || frame.distance(to: shape.anchor) > Self.furthest { return true }
        let off = max(shape.anchor.minY - frame.maxY, frame.minY - shape.anchor.maxY)
        if isOnAnotherLine(frame, than: shape.anchor), wordsBeside(frame, texture) > Self.neighborWords / 2 { return true }
        if off > 0, texture.edges(in: gap(between: frame, and: shape.anchor)) > Self.neighborWords { return true }
        let beside = [frame.minX - Self.neighborReach, frame.maxX].map { texture.edges(in: CGRect(x: $0, y: frame.minY, width: Self.neighborReach, height: frame.height)) }
        return off > Self.ownLine && beside.contains { $0 > Self.neighborWords }
    }

    private func isOnAnotherLine(_ frame: CGRect, than anchor: CGRect) -> Bool { frame.midY < anchor.minY || frame.midY > anchor.maxY }

    /// How much of another item of a list stands right beside a label on its line. The label would seem to be about that.
    private func wordsBeside(_ frame: CGRect, _ texture: ScreenTexture) -> CGFloat {
        [frame.minX - Self.wordReach, frame.maxX].map { texture.edges(in: CGRect(x: $0, y: frame.minY + 2, width: Self.wordReach, height: frame.height - 4)) }.max() ?? 0
    }

    /// What lies between a label and its mark, above or below it.
    private func gap(between frame: CGRect, and anchor: CGRect) -> CGRect {
        let (top, bottom) = frame.minY > anchor.maxY ? (anchor.maxY, frame.minY) : (frame.maxY, anchor.minY)
        // Where both are, or all the way from one to the other.
        let (left, right) = (max(frame.minX, anchor.minX), min(frame.maxX, anchor.maxX))
        return CGRect(x: min(left, right), y: top, width: max(abs(right - left), Self.ember.width), height: max(bottom - top, 0))
    }

    /// The companion without a label, right where its pen ended.
    private func alone(at end: CGPoint, beside shape: MarkShape) -> MarkTag {
        let room = bounds.insetBy(dx: Self.edge, dy: Self.edge)
        let around = (0 ..< 60).map { step -> CGPoint in
            let angle = CGFloat(step % 12) / 12 * 2 * .pi, away = Self.ember.height / 2 + 2 + CGFloat(step / 12) * 8
            return CGPoint(x: end.x + cos(angle) * away, y: end.y + sin(angle) * away)
        }
        let aside = Self.ember.width / 2 + 1, sides = [shape.anchor.maxX + aside, shape.anchor.minX - aside].map { CGPoint(x: $0, y: shape.anchor.midY) }
        let options = (around + sides).map { place -> (frame: CGRect, cost: CGFloat) in
            let frame = CGRect(center: place, size: Self.ember).pushed(into: room), covered = texture?.edges(in: frame.insetBy(dx: 2, dy: 2)) ?? 0
            return (frame, frame.center.distance(to: end) * Self.aloneCost + covered + shape.zones.reduce(0) { $0 + $1.overlap(with: frame) } * Self.ownCost)
        }
        let best = options.min { $0.cost < $1.cost }?.frame ?? CGRect(center: end, size: Self.ember)
        return MarkTag(index: shape.index, text: nil, frame: best, ember: best.center)
    }

    private func tag(of slip: Slip, at place: Place, _ index: Int) -> MarkTag {
        let (frame, half) = (place.frame, Self.ember.width / 2)
        let ember = CGPoint(x: place.isMirrored ? frame.maxX - half : frame.minX + half, y: frame.midY)
        guard let text = slip.text else { return MarkTag(index: index, text: nil, frame: frame, ember: ember) }
        let size = Self.pill(around: text), left = place.isMirrored ? frame.minX : frame.maxX - size.width
        return MarkTag(index: index, text: text, frame: CGRect(x: left, y: frame.midY - size.height / 2, width: size.width, height: size.height), ember: ember)
    }

    private static func pill(around text: InkText) -> CGSize {
        CGSize(width: text.size.width + padding.width * 2, height: text.size.height + padding.height * 2)
    }

    /// On as few lines as fit, and on one more, which is narrow enough for some places where the first is not.
    private func slips(for label: String) -> [Slip] {
        guard !label.isEmpty else { return [Slip(text: nil, size: Self.ember, cost: 0)] }
        let beside = Self.ember.width + Self.emberGap
        let width = min(Self.widest, max(bounds.width - (Self.edge + Self.padding.width) * 2 - beside, 40))
        func slip(_ width: CGFloat, cost: CGFloat) -> (slip: Slip, width: CGFloat) {
            let text = InkText(label, type: .pill, width: width, isCentered: true), pill = Self.pill(around: text)
            return (Slip(text: text, size: CGSize(width: beside + pill.width, height: max(pill.height, Self.ember.height)), cost: cost), text.size.width)
        }
        let whole = slip(width, cost: 0)
        let words = label.split(separator: " ")
        guard words.count > 1 else { return [whole.slip] }
        let longest = words.map { InkTextSizes.shared.size(of: String($0), in: .pill, width: .greatestFiniteMagnitude).width }.max() ?? 0
        // Never on more than one line more.
        let row = InkText("A", type: .pill, width: 100).size.height, highest = max(whole.slip.size.height, Self.ember.height) + row
        let broken = [0.52, 0.62, 0.72, 0.85].lazy.map { slip(max(longest, whole.width * $0) + 1, cost: Self.breakCost) }.first { $0.slip.size.height <= highest }
        guard let broken, broken.width < whole.width else { return [whole.slip] }
        return [whole.slip, broken.slip]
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

    // MARK: Places

    /// Places right beside the mark, best first. Below a mark, the companion stands under the end of the pen.
    private func options(around shape: MarkShape, size: CGSize, end: CGPoint) -> [CGRect] {
        let box = shape.anchor, gap = shape.kind.isOnWords ? Self.tightGap : Self.gap
        func at(_ x: CGFloat, _ y: CGFloat) -> CGRect { CGRect(origin: CGPoint(x: x, y: y), size: size) }
        let centerY = box.midY - size.height / 2
        let right = at(box.maxX + Self.gap, centerY), left = at(box.minX - Self.gap - size.width, centerY)
        // A small mark has the label right under it, which also says whose it is once the companion has left.
        let beside = Self.ember.width + Self.emberGap, underMark = box.midX - (size.width - beside) / 2 - beside
        let underPen = max(box.minX, min(end.x - Self.ember.width / 2, box.maxX - Self.ember.width))
        let isSmall = box.width < Self.smallMark && size.width > beside
        let starts = [isSmall ? underMark : underPen, isSmall ? underPen : box.midX - size.width / 2, box.minX, box.maxX - size.width]
        let below = starts.map { at($0, box.maxY + gap) }, above = starts.map { at($0, box.minY - gap - size.height) }
        let level = [0, -1, 1, -2, 2, -3, 3].flatMap { nudge in [right, left].map { $0.offsetBy(dx: 0, dy: nudge) } }
        switch shape.kind {
        case .pin: return level + below + above
        case .loop, .ring, .line, .marker, .spot, .margin: return below + level + above
        case .area: return below + above + level + inside(box, size)
        case .arrow, .pen:
            let away = shape.away ?? CGVector(dx: 0, dy: 1)
            let sides = [(right, away.dx), (left, -away.dx), (below[1], away.dy), (above[1], -away.dy)]
            return sides.sorted { $0.1 > $1.1 }.map(\.0) + below + above
        }
    }

    /// For an area that fills the screen.
    private func inside(_ box: CGRect, _ size: CGSize) -> [CGRect] {
        let room = box.insetBy(dx: Self.gap * 2, dy: Self.gap * 2)
        guard room.width > size.width, room.height > size.height else { return [] }
        return [room.maxY - size.height, room.minY].flatMap { y in
            [room.maxX - size.width, room.midX - size.width / 2, room.minX].map { CGRect(origin: CGPoint(x: $0, y: y), size: size) }
        }
    }

    /// The place that covers least and is near: right beside the mark, or close to it when there is a picture of the screen to tell which
    /// places are worth it. Nil when none costs less than `limit`. `isLevel` only looks on the line of the mark.
    private func place(
        _ size: CGSize, for shape: MarkShape, end: CGPoint, avoiding zones: [CGRect], _ tags: [CGRect], isLevel: Bool, below limit: CGFloat
    ) -> Place? {
        let room = bounds.insetBy(dx: Self.edge, dy: Self.edge)
        var best: Place?
        func consider(_ option: CGRect, rank: Int) {
            let frame = option.pushed(into: room), isMirrored = frame.maxX <= shape.anchor.minX
            if isLevel, isOnAnotherLine(frame, than: shape.anchor) { return }
            let ember = CGPoint(x: isMirrored ? frame.maxX - Self.ember.width / 2 : frame.minX + Self.ember.width / 2, y: frame.midY)
            let start = CGFloat(rank) + (isMirrored ? Self.beforeCost : 0) + (shape.kind.isPin ? 0 : ember.distance(to: end) * Self.penCost)
            guard let cost = cost(of: frame, for: shape, avoiding: zones, tags, from: start, below: best?.cost ?? limit) else { return }
            best = Place(frame: frame, isMirrored: isMirrored, cost: cost)
        }
        let options = options(around: shape, size: size, end: end)
        for (rank, option) in options.enumerated() { consider(option, rank: min(rank, Self.lastRank)) }
        // For when several labels crowd together.
        if !tags.isEmpty {
            for (option, away) in options.flatMap({ option in [-2, -1, 1, 2].map { (option, $0) } }) {
                consider(option.offsetBy(dx: 0, dy: (size.height + Self.gap) * CGFloat(away)), rank: Self.lastRank)
            }
        }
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
        var cost = start + way(from: shape.anchor, to: frame)
        if frame.minY < bounds.minY + Self.menuBar { cost += Self.menuBarCost }
        guard cost < limit else { return nil }
        let own = shape.kind == .area ? Self.areaCost : Self.ownCost
        for zone in shape.zones { cost += frame.overlap(with: zone) * own }
        for zone in zones { cost += frame.overlap(with: zone) * Self.otherCost }
        for tag in tags { cost += frame.overlap(with: tag) * Self.tagCost }
        guard cost < limit, let texture else { return cost < limit ? cost : nil }
        cost += texture.edges(in: frame.insetBy(dx: -Self.halo, dy: -Self.halo)) * Self.edgeCost
        if cost < limit, isOnAnotherLine(frame, than: shape.anchor) { cost += min(wordsBeside(frame, texture), Self.neighborWords) }
        return cost < limit ? cost : nil
    }

    private func way(from anchor: CGRect, to frame: CGRect) -> CGFloat {
        let aside = max(0, anchor.minX - frame.maxX - Self.gap, frame.minX - anchor.maxX - Self.gap)
        let off = max(0, anchor.minY - frame.maxY - Self.gap, frame.minY - anchor.maxY - Self.gap)
        return hypot(aside * Self.sideCost, off * Self.distanceCost)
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

    /// The point on or in the rectangle that is nearest to another.
    func nearestPoint(to point: CGPoint) -> CGPoint {
        CGPoint(x: Swift.max(minX, Swift.min(maxX, point.x)), y: Swift.max(minY, Swift.min(maxY, point.y)))
    }
}
