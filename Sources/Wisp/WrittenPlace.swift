import AppKit

/// Finds the place of a written slip beside the ember: on the screen, off every label, and where it hides least of what is pointed at, the
/// pointer, marks, boards and the panel. Everything is in AppKit global coordinates.
struct WrittenPlace {
    enum Side { case right, left, middle }

    /// Where the slip goes, and by how much its middle is right of the ember's and below it.
    struct Spot: Equatable {
        let side: Side
        let offset: CGSize

        /// On the same side, and up or down as well. One line beside the ember is neither.
        func isLike(_ other: Spot) -> Bool { side == other.side && offset.height * other.offset.height >= 0 }
    }

    private enum Layout {
        /// Between a slip and the edge of the screen, and between two slips.
        static let margin: CGFloat = 5
        static let gap: CGFloat = 6
        /// From the middle of the ember to the slip, past the strokes that it has while it talks. A label is a little closer, and there are none.
        static let reach = CompanionMetrics.bubbleGap + 2
        /// The first line is as high as the ember.
        static let besideEmber: CGFloat = 13
        /// Below the line of text that the ember points at.
        static let clearOfTarget: CGFloat = 1
        /// What is pointed at is mostly not larger, such as a button.
        static let target = CGSize(width: 90, height: 30)
        static let pointer = CGSize(width: 40, height: 26)
    }

    private let center: CGPoint
    private let screen: CGRect
    /// The names and notices that stand there already.
    private let labels: [CGRect]
    /// Where they are, or nil if there is none.
    private let labelSide: Side?
    /// What should stay in sight most of all, and then the rest.
    private let spared: [CGRect]
    private let papers: [CGRect]
    private let rooms: [CGRect]
    private let pages: [WrittenGround.Page]
    /// Whether the slip hangs down from the ember, away from what that is about.
    private let hangs: Bool
    private let isPointing: Bool
    private let last: Spot?

    /// Beside a thing that the ember points at, or is flying to.
    /// - Parameters:
    ///   - words: A notice that stands there instead of the name.
    ///   - last: The place of the slip that is there. It stays there as long as that is not much worse.
    init(beside perch: Perch, saying words: String?, pointer: CGPoint, in screen: CGRect, on ground: WrittenGround = WrittenGround(), keeping last: Spot? = nil) {
        (center, self.screen, self.last, isPointing) = (perch.center, screen, last, true)
        let name = perch.label.isEmpty ? perch.markLabel : SlipPlacement.label(of: perch)
        labels = [name, words.map { SlipPlacement.label($0, at: perch.placement(in: screen), beside: perch.center) }].compactMap { $0 }
        labelSide = labels.first.map { $0.midX > perch.center.x ? .right : .left }
        // What was drawn is on the ground already, with its real size.
        let target = perch.isAfterDrawing ? [] : [Self.box(Layout.target, around: perch.target)]
        spared = target + [Self.box(Layout.pointer, around: pointer)] + ground.marks
        (papers, rooms, pages) = (ground.papers, ground.rooms, ground.pages)
        hangs = perch.target.y >= perch.center.y
    }

    /// Beside an ember that keeps up with the pointer.
    init(
        following center: CGPoint, saying words: String?, pointer: CGPoint, in screen: CGRect, on ground: WrittenGround = WrittenGround(), keeping last: Spot? = nil
    ) {
        (self.center, self.screen, self.last, isPointing) = (center, screen, last, false)
        let placement = BubblePlacement(beside: center, in: screen)
        labels = [words].compactMap { $0 }.map { SlipPlacement.label($0, at: placement, beside: center) }
        labelSide = labels.isEmpty ? nil : placement.side == .right ? .right : .left
        spared = [Self.box(Layout.pointer, around: pointer)] + ground.marks
        (papers, rooms, pages) = (ground.papers, ground.rooms, ground.pages)
        hangs = pointer.y >= center.y
    }

    func spot(for size: CGSize) -> Spot {
        let places = places(for: size)
        let best = places.min { cost(of: $0) < cost(of: $1) } ?? places[0]  // the first one of several that are equally good
        let kept = places.first { last?.isLike(spot(at: $0)) == true }
        return spot(at: kept.flatMap { mayStay(at: $0, insteadOf: best) ? $0 : nil } ?? best)
    }

    /// Or it would hop to and fro while the pointer moves along a mark. An edge of a mark or a board is no reason to go, and neither is a place
    /// that is only a little better.
    private func mayStay(at kept: Place, insteadOf best: Place) -> Bool {
        let (now, then) = (cost(of: kept), cost(of: best))
        guard now.outside == then.outside, now.onLabel == then.onLabel else { return false }
        return now.area <= kept.frame.area * Self.edge || then.weight >= now.weight / 2
    }

    private func spot(at place: Place) -> Spot {
        let middle = CGPoint(x: place.frame.midX - center.x, y: center.y - place.frame.midY)
        return Spot(side: place.side, offset: CGSize(width: middle.x.rounded(), height: middle.y.rounded()))
    }

    // MARK: - Places, best first

    private typealias Place = (side: Side, frame: CGRect)

    private func places(for size: CGSize) -> [Place] {
        let sides = [Side.right, .left].sorted { rank($0) < rank($1) }
        let beside = [hangs, !hangs].flatMap { down in sides.map { place($0, size, down: down) } }
        let atLabels = labelSide.map { side in [hangs, !hangs].map { past(labels, on: side, size, down: $0) } } ?? []
        let beyondLabel = labelSide.map { [beyond(labels, on: $0, size)] } ?? []
        return beside + atLabels + [hangs, !hangs].map { straight(size, down: $0) } + beside.map(insideAcross) + atLabels.map(insideAlong) + beyondLabel
    }

    /// Where the screen ends to the side, as far that way as it can stand there. The label and the ember are above it or below.
    private func insideAlong(_ place: Place) -> Place {
        let room = screen.insetBy(dx: Layout.margin, dy: Layout.margin), x = max(room.minX, min(place.frame.minX, room.maxX - place.frame.width))
        return (place.side, CGRect(origin: CGPoint(x: x, y: place.frame.minY), size: place.frame.size))
    }

    /// Where the screen ends above or below, as high as it can stand there: between a mark at the edge and that edge there may be just enough room.
    private func insideAcross(_ place: Place) -> Place {
        let room = screen.insetBy(dx: Layout.margin, dy: Layout.margin), y = max(room.minY, min(place.frame.minY, room.maxY - place.frame.height))
        return (place.side, CGRect(origin: CGPoint(x: place.frame.minX, y: y), size: place.frame.size))
    }

    /// Not where a label is, then where the last slip was, then to the right.
    private func rank(_ side: Side) -> Int { side == labelSide ? 2 : side == last?.side ? 0 : 1 }

    private func place(_ side: Side, _ size: CGSize, down: Bool) -> Place {
        // What is pointed at goes on to that side, so the slip keeps off its line of text.
        let edge = isPointing && down == hangs ? -Layout.clearOfTarget : Layout.besideEmber
        let y = down ? center.y + edge - size.height : center.y - edge
        return (side, CGRect(origin: CGPoint(x: left(side, size, isPointing ? CompanionMetrics.bubbleGap : Layout.reach), y: y), size: size))
    }

    /// Under a label or on top of it, if there is no room on the other side of the ember.
    private func past(_ labels: [CGRect], on side: Side, _ size: CGSize, down: Bool) -> Place {
        let all = labels.reduce(CGRect.null) { $0.union($1) }
        let y = down ? all.minY - Layout.gap - size.height : all.maxY + Layout.gap
        return (side, CGRect(origin: CGPoint(x: left(side, size, CompanionMetrics.bubbleGap), y: y), size: size))
    }

    /// In one line with the ember and the label, where there are words above and below them.
    private func beyond(_ labels: [CGRect], on side: Side, _ size: CGSize) -> Place {
        let all = labels.reduce(CGRect.null) { $0.union($1) }
        let x = side == .right ? all.maxX + Layout.gap : all.minX - Layout.gap - size.width
        return (side, CGRect(origin: CGPoint(x: x, y: all.midY - size.height / 2), size: size))
    }

    /// Right under the ember or above it, such as between a board and a mark.
    private func straight(_ size: CGSize, down: Bool) -> Place {
        let y = down ? center.y - Layout.reach - size.height : center.y + Layout.reach
        return (.middle, CGRect(origin: CGPoint(x: center.x - size.width / 2, y: y), size: size))
    }

    private func left(_ side: Side, _ size: CGSize, _ gap: CGFloat) -> CGFloat { side == .right ? center.x + gap : center.x - gap - size.width }

    // MARK: - Measures

    /// The first one counts before the second, and so on. `area` is how much of all of it is hidden.
    private typealias Cost = (outside: Int, onLabel: Int, weight: CGFloat, area: CGFloat)

    /// A mark is small beside a board, but a slip on it hides what the sentence is about.
    private static let weightOfMarks: CGFloat = 20
    /// This much of a slip may lie on something before it goes elsewhere.
    private static let edge: CGFloat = 0.1

    private func cost(of place: Place) -> Cost {
        let frame = place.frame
        func hidden(_ areas: [CGRect]) -> CGFloat { areas.reduce(0) { $0 + $1.intersection(frame).area } }
        let isInside = screen.insetBy(dx: Layout.margin, dy: Layout.margin).contains(frame) && isOnStage(frame)
        let isOnLabel = labels.contains { $0.intersects(frame) }
        let (marks, papers) = (hidden(spared), hidden(papers))
        // What the page says counts after all that is Wisp's own, and only so much that a slip rather stands on blank paper. The room around a
        // mark may have an older label in it.
        let words = pages.reduce(0) { $0 + min($1.words(in: frame), frame.area) } + hidden(rooms)
        return (isInside ? 0 : 1, isOnLabel ? 1 : 0, marks * Self.weightOfMarks + papers + words, marks + papers)
    }

    /// The view that it is drawn in has an end.
    private func isOnStage(_ frame: CGRect) -> Bool {
        let reach = CompanionMetrics.stageSize.width / 2 - Layout.margin
        return frame.minX >= center.x - reach && frame.maxX <= center.x + reach
    }

    private static func box(_ size: CGSize, around middle: CGPoint) -> CGRect {
        CGRect(x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width, height: size.height)
    }
}

extension CompanionMotion {
    /// Where it is going, or is.
    /// - Parameter home: Its place beside the pointer.
    func goal(home: CGPoint) -> CGPoint {
        switch mode {
        case let .flying(_, perch, _), let .perched(perch): perch.inTheEnd.center
        case let .drawing(job, _): job.rest
        case .following, .returning: home
        }
    }

    /// A slip beside it, in the place that is right where it comes to rest, so that it does not change sides on the way.
    /// - Parameters:
    ///   - words: What the label beside the ember says now.
    ///   - last: The slip that is there.
    func look(
        of slip: WrittenVoice.Slip, saying words: String?, home: CGPoint, in screen: CGRect, on ground: WrittenGround, after last: WrittenSlip.Look?,
        pointer: CGPoint = NSEvent.mouseLocation
    ) -> WrittenSlip.Look {
        let place = switch mode {
        case let .flying(_, perch, _), let .perched(perch):
            WrittenPlace(beside: perch.inTheEnd, saying: words, pointer: pointer, in: screen, on: ground, keeping: last?.spot)
        case let .drawing(job, _):
            WrittenPlace(beside: Perch(resting: job), saying: words, pointer: pointer, in: screen, on: ground, keeping: last?.spot)
        case .following, .returning:
            WrittenPlace(following: home, saying: words, pointer: pointer, in: screen, on: ground, keeping: last?.spot)
        }
        return WrittenSlip.Look(slip: slip, spot: place.spot(for: slip.text.size))
    }
}

extension Perch {
    /// Where it rests once it has drawn what it draws from here.
    var inTheEnd: Perch { job.map(Perch.init(resting:)) ?? self }

    /// Where a message hangs. Beside a mark that is on the side where its label is not, if there is room.
    func placement(in screen: CGRect) -> BubblePlacement {
        guard label.isEmpty else { return placement }
        let side: BubblePlacement.Side? = markLabel.map { $0.midX > center.x ? .left : .right }, reach = CompanionMetrics.bubbleReach
        let hasRoom = side == .left ? center.x - reach >= screen.minX : center.x + reach <= screen.maxX
        return BubblePlacement(beside: center, in: screen, side: hasRoom ? side : nil)
    }

    /// What it points at. The tip of the ember is turned to it.
    var target: CGPoint {
        CGPoint(x: center.x + (sin(rotation) < 0 ? -Self.offset : Self.offset), y: center.y + (cos(rotation) > 0 ? Self.offset : -Self.offset))
    }
}
