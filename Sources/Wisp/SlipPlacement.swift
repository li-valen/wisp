import AppKit

/// Finds the place of the slip: under the companion's label, or beside the last mark if the companion went nowhere. Never on
/// something that is shown. Everything is in AppKit global coordinates.
enum SlipPlacement {
    /// Between two windows. Around the paper there is some more.
    private static let gap: CGFloat = 3
    private static let margin: CGFloat = 8
    private static let ember: CGFloat = 32
    /// What the companion points at is mostly not larger, such as a button. The user may still click it.
    fileprivate static let control = CGSize(width: 90, height: 30)
    /// Around the pointer, with the companion that rests beside it. A click that was meant for the app must not hit the slip.
    private static let handRoom: CGFloat = 90
    /// How far from a mark, nearest first. The label of the mark can be on any side of it.
    private static let distances: [CGFloat] = [14, 48, 82]
    /// A numbered pin marks a spot. What it stands on is mostly this large, such as a button.
    private static let smallestMark: CGFloat = 32

    /// Always inside the part of the display that has no menu bar and no Dock, and never under the pointer or on anything that is shown:
    /// the control that it is about, a mark, a label, the companion. Nil when that leaves no place, or when the display is gone.
    /// - Parameters:
    ///   - others: What it only covers if there is no other place, such as boards.
    ///   - companion: Where it rests beside a mark, with its label.
    ///   - ink: How much of an area is covered by what is drawn.
    static func frame(
        for marks: [ShownMark], on displays: [Display], clearOf others: [CGRect], pointer: CGPoint, companion resting: CGRect? = nil, ink: (CGRect) -> CGFloat = { _ in 0 }
    ) -> CGRect? {
        guard let mark = marks.last(where: { $0.kind == .point }) ?? marks.last(where: { $0.kind == .mark }) ?? marks.last,
              let display = displays.first(where: { $0.holds(CGPoint(x: mark.area.midX, y: mark.area.midY)) }) else { return nil }
        let (wishes, companion) = mark.kind == .point ? underLabel(of: mark, on: display) : (beside(mark.whole), [])
        let room = display.visibleFrame.insetBy(dx: margin, dy: margin)
        let taken = companion + [resting].compactMap { $0 } + marks.map(\.covered) + [square(handRoom, around: pointer)]
        let places = wishes.map { CGRect(origin: $0, size: HandoverSlip.size).moved(inside: room) }.filter { place in
            !taken.contains { $0.intersects(place) } && ink(place) == 0
        }
        // The first one of several that are equally good.
        return places.min { covered(by: $0, others) < covered(by: $1, others) }
    }

    /// The companion's label bubble, as `CompanionView` draws it.
    static func label(of perch: Perch) -> CGRect {
        let size = labelSize(perch.label), center = perch.center
        let isRight = perch.placement.side == .right
        let bottom: CGFloat
        switch perch.placement.lift {
        case .level: bottom = center.y - size.height / 2
        case .raised: bottom = center.y - CompanionMetrics.bubbleOverlap
        case .lowered: bottom = center.y + CompanionMetrics.bubbleOverlap - size.height
        }
        let left = isRight ? center.x + CompanionMetrics.labelGap : center.x - CompanionMetrics.labelGap - size.width
        let isAbove = perch.spot.map { $0.y < center.y } ?? (cos(perch.rotation) < 0), away = CompanionMetrics.labelClearance
        return CGRect(origin: CGPoint(x: left, y: bottom + (isAbove ? away : -away)), size: size)
    }

    // MARK: - Wishes, best first

    /// With what the companion covers there.
    private static func underLabel(of mark: ShownMark, on display: Display) -> ([CGPoint], [CGRect]) {
        let target = CGPoint(x: mark.area.midX, y: mark.area.midY)
        let perch = Perch(target: target, label: mark.label, screen: display.frame)
        let label = label(of: perch), size = HandoverSlip.size
        let isRight = perch.placement.side == .right
        // The paper lines up with the label, not its window.
        let left = isRight ? label.minX - HandoverSlip.edges.left : label.maxX - size.width + HandoverSlip.edges.right
        let wishes = [
            CGPoint(x: left, y: label.minY - gap - size.height), CGPoint(x: left, y: label.maxY + gap),
            CGPoint(x: isRight ? label.maxX + gap : label.minX - gap - size.width, y: label.midY - size.height / 2),
        ] + underAndAbove(target, awayFrom: isRight)
        return (wishes, [label, square(ember, around: perch.center)])
    }

    /// On the side where the label is not.
    private static func underAndAbove(_ target: CGPoint, awayFrom isRight: Bool) -> [CGPoint] {
        let (size, near) = (HandoverSlip.size, ember / 2)
        let left = isRight ? target.x + near - size.width : target.x - near
        return distances.flatMap { distance in [
            CGPoint(x: left, y: target.y - control.height / 2 - distance - size.height),
            CGPoint(x: left, y: target.y + control.height / 2 + distance),
        ] }
    }

    private static func beside(_ place: CGRect) -> [CGPoint] {
        let size = HandoverSlip.size
        let mark = place.union(square(smallestMark, around: CGPoint(x: place.midX, y: place.midY)))
        let (across, up) = (mark.midX - size.width / 2, mark.midY - size.height / 2)
        return distances.flatMap { distance in [
            CGPoint(x: across, y: mark.minY - distance - size.height), CGPoint(x: mark.maxX + distance, y: up),
            CGPoint(x: across, y: mark.maxY + distance), CGPoint(x: mark.minX - distance - size.width, y: up),
        ] }
    }

    // MARK: - Measures

    /// The same as in `markLabel(_:)`.
    private static let labelFont = NSFont.systemFont(ofSize: 14, weight: .bold)

    private static func labelSize(_ text: String) -> CGSize {
        guard !text.isEmpty else { return .zero }
        let padding = CGSize(width: 20, height: 10)
        let line = ceil(labelFont.ascender - labelFont.descender + labelFont.leading)
        let room = CGSize(width: CompanionMetrics.bubbleMaxWidth - padding.width, height: line * CGFloat(CompanionMetrics.bubbleMaxLines))
        let size = (text as NSString).boundingRect(
            with: room, options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: labelFont]
        ).size
        return CGSize(width: ceil(size.width) + padding.width, height: min(ceil(size.height), room.height) + padding.height)
    }

    private static func square(_ side: CGFloat, around center: CGPoint) -> CGRect {
        CGRect(center: CGRect(origin: center, size: .zero), size: CGSize(width: side, height: side))
    }

    private static func covered(by frame: CGRect, _ areas: [CGRect]) -> CGFloat {
        areas.reduce(0) { $0 + $1.intersection(frame).area }
    }
}

private extension ShownMark {
    /// Larger than this it is no button or field but a page or a text, and what counts is the spot in it.
    static let highestControl: CGFloat = 120

    var lowControl: CGRect? { control.flatMap { $0.height <= Self.highestControl ? $0 : nil } }
    /// The mark and the control that it is on.
    var whole: CGRect { place.union(lowControl ?? .null) }
    /// What the slip must stay off. A mark that is only a spot stands on something, also when no list knows it.
    var covered: CGRect { place.isEmpty ? whole.union(CGRect(center: place, size: SlipPlacement.control)) : whole }
}

private extension Display {
    /// Also a spot on its outermost edge.
    func holds(_ spot: CGPoint) -> Bool { frame.contains(spot) || NSMouseInRect(spot, frame, false) }
}
