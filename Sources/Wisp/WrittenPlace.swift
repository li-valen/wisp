import AppKit

/// Finds the place of a written slip beside the ember: on the screen, off every label, and not on what is pointed at, the pointer or what
/// was circled if there is any other place. Everything is in AppKit global coordinates.
struct WrittenPlace {
    enum Side: CaseIterable { case right, left }

    /// Where the slip goes, and by how much its middle is right of the ember's and below it.
    struct Spot: Equatable {
        let side: Side
        let offset: CGSize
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
    /// What should stay in sight.
    private let spared: [CGRect]
    /// Whether the slip hangs down from the ember, away from what that is about.
    private let hangs: Bool
    private let isPointing: Bool
    private let last: Side?

    /// Beside a thing that the ember points at, or is flying to.
    /// - Parameters:
    ///   - words: A notice that stands there instead of the name.
    ///   - last: The side of the slip that is there. It stays there as long as that is no worse.
    init(beside perch: Perch, saying words: String?, pointer: CGPoint, in screen: CGRect, sparing others: [CGRect] = [], keeping last: Side? = nil) {
        (center, self.screen, self.last, isPointing) = (perch.center, screen, last, true)
        let texts = [perch.label, words].compactMap { $0 }.filter { !$0.isEmpty }
        labels = texts.map { SlipPlacement.label($0, at: perch.placement, beside: perch.center) }
        labelSide = texts.isEmpty ? nil : perch.placement.side == .right ? .right : .left
        spared = [Self.box(Layout.target, around: perch.target), Self.box(Layout.pointer, around: pointer)] + others
        hangs = perch.target.y >= perch.center.y
    }

    /// Beside an ember that keeps up with the pointer.
    init(
        following center: CGPoint, saying words: String?, pointer: CGPoint, in screen: CGRect, sparing others: [CGRect] = [], keeping last: Side? = nil
    ) {
        (self.center, self.screen, self.last, isPointing) = (center, screen, last, false)
        let placement = BubblePlacement(beside: center, in: screen)
        labels = [words].compactMap { $0 }.map { SlipPlacement.label($0, at: placement, beside: center) }
        labelSide = labels.isEmpty ? nil : placement.side == .right ? .right : .left
        spared = [Self.box(Layout.pointer, around: pointer)] + others
        hangs = pointer.y >= center.y
    }

    func spot(for size: CGSize) -> Spot {
        let places = places(for: size)
        let best = places.min { cost(of: $0) < cost(of: $1) } ?? places[0]  // the first one of several that are equally good
        let middle = CGPoint(x: best.frame.midX - center.x, y: center.y - best.frame.midY)
        return Spot(side: best.side, offset: CGSize(width: middle.x.rounded(), height: middle.y.rounded()))
    }

    // MARK: - Places, best first

    private typealias Place = (side: Side, frame: CGRect)

    private func places(for size: CGSize) -> [Place] {
        let sides = Side.allCases.sorted { rank($0) < rank($1) }
        let beside = [hangs, !hangs].flatMap { down in sides.map { place($0, size, down: down) } }
        let atLabels = labelSide.map { side in [hangs, !hangs].map { past(labels, on: side, size, down: $0) } } ?? []
        return beside + atLabels
    }

    /// Not where a label is, then where the last slip was, then to the right.
    private func rank(_ side: Side) -> Int { side == labelSide ? 2 : side == last ? 0 : 1 }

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

    private func left(_ side: Side, _ size: CGSize, _ gap: CGFloat) -> CGFloat { side == .right ? center.x + gap : center.x - gap - size.width }

    // MARK: - Measures

    private enum Cost {
        static let beyondScreen: CGFloat = 1_000_000_000
        static let onLabel: CGFloat = 1_000_000
    }

    private func cost(of place: Place) -> CGFloat {
        let frame = place.frame
        let isInside = screen.insetBy(dx: Layout.margin, dy: Layout.margin).contains(frame)
        let hidden = spared.reduce(0) { $0 + $1.intersection(frame).size.area }
        return (isInside ? 0 : Cost.beyondScreen) + (labels.contains { $0.intersects(frame) } ? Cost.onLabel : 0) + hidden
    }

    private static func box(_ size: CGSize, around middle: CGPoint) -> CGRect {
        CGRect(x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width, height: size.height)
    }
}

private extension CGSize {
    var area: CGFloat { width * height }
}

extension CompanionMotion {
    /// Where it is, or will be at the end of its flight.
    var goal: CGPoint {
        switch mode {
        case let .flying(_, perch, _), let .perched(perch): perch.center
        case .following, .returning: position
        }
    }

    /// On a flight it is the place at its end, so that the slip does not change sides when the name appears there.
    /// - Parameter words: What the label beside the ember says now.
    func placeForWords(
        saying words: String?, in screen: CGRect, sparing others: [CGRect], keeping last: WrittenPlace.Side?, pointer: CGPoint = NSEvent.mouseLocation
    ) -> WrittenPlace {
        switch mode {
        case let .flying(_, perch, _), let .perched(perch):
            WrittenPlace(beside: perch, saying: words, pointer: pointer, in: screen, sparing: others, keeping: last)
        case .following, .returning:
            WrittenPlace(following: position, saying: words, pointer: pointer, in: screen, sparing: others, keeping: last)
        }
    }
}

extension Perch {
    /// What it points at. The tip of the ember is turned to it.
    var target: CGPoint {
        CGPoint(x: center.x + (sin(rotation) < 0 ? -Self.offset : Self.offset), y: center.y + (cos(rotation) > 0 ? Self.offset : -Self.offset))
    }
}
