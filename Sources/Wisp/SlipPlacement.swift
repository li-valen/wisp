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
    /// So much to read may be covered before the next best place is taken. A short word has about 150.
    private static let rankCost: CGFloat = 25
    /// A numbered pin marks a spot. What it stands on is mostly this large, such as a button.
    private static let smallestMark: CGFloat = 32

    /// Always inside the part of the display that has no menu bar and no Dock, and never under the pointer or on anything that is shown:
    /// the control that it is about, a mark, a label, the companion. Nil when that leaves no place, or when the display is gone.
    /// - Parameters:
    ///   - others: What it only covers if there is no other place, such as boards.
    ///   - companion: Where it rests beside a mark, with its label.
    ///   - ink: How much of an area is covered by what is drawn.
    ///   - words: How much there is to read in an area. It covers as little of that as it can.
    static func frame(
        for marks: [ShownMark], on displays: [Display], clearOf others: [CGRect], pointer: CGPoint, companion resting: CGRect? = nil,
        ink: (CGRect) -> CGFloat = { _ in 0 }, words: (CGRect) -> CGFloat = { _ in 0 }
    ) -> CGRect? {
        guard let mark = marks.last(where: { $0.kind == .point }) ?? marks.last(where: { $0.kind == .mark }) ?? marks.last,
              let display = displays.first(where: { $0.holds(CGPoint(x: mark.area.midX, y: mark.area.midY)) }) else { return nil }
        let (wishes, companion) = mark.kind == .point ? underLabel(of: mark, on: display) : (beside(mark.whole), [])
        let room = display.visibleFrame.insetBy(dx: margin, dy: margin)
        let taken = companion + [resting].compactMap { $0 } + marks.map(\.covered) + [square(handRoom, around: pointer)]
        let places = wishes.map { CGRect(origin: $0, size: HandoverSlip.size).moved(inside: room) }.filter { place in
            !taken.contains { $0.intersects(place) } && ink(place) == 0
        }
        let costs = places.enumerated().map { rank, place in
            (place: place, others: covered(by: place, others), words: words(place) + CGFloat(rank) * rankCost)
        }
        return costs.min { ($0.others, $0.words) < ($1.others, $1.words) }?.place
    }

    /// The name of what the companion points at, as `CompanionView` draws it: clear of the words beside that place.
    static func label(of perch: Perch) -> CGRect {
        let isAbove = perch.spot.map { $0.y < perch.center.y } ?? (cos(perch.rotation) < 0), away = CompanionMetrics.labelClearance
        return frame(of: size(of: perch.label, in: nameFont, CGSize(width: 10, height: 5)), at: perch.placement, beside: perch.center, gap: CompanionMetrics.labelGap)
            .offsetBy(dx: 0, dy: isAbove ? away : -away)
    }

    /// The same for a message.
    static func label(_ text: String, at placement: BubblePlacement, beside center: CGPoint) -> CGRect {
        frame(of: size(of: text, in: messageFont, PaperSlip.padding), at: placement, beside: center, gap: CompanionMetrics.bubbleGap)
    }

    private static func frame(of size: CGSize, at placement: BubblePlacement, beside center: CGPoint, gap: CGFloat) -> CGRect {
        let isRight = placement.side == .right
        let bottom: CGFloat
        switch placement.lift {
        case .level: bottom = center.y - size.height / 2
        case .raised: bottom = center.y - CompanionMetrics.bubbleOverlap
        case .lowered: bottom = center.y + CompanionMetrics.bubbleOverlap - size.height
        }
        return CGRect(origin: CGPoint(x: isRight ? center.x + gap : center.x - gap - size.width, y: bottom), size: size)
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

    /// The same as in `markLabel(_:)`, and as `Theme.labelFont`.
    private static let nameFont = NSFont.systemFont(ofSize: 14, weight: .bold), messageFont = NSFont.systemFont(ofSize: 14, weight: .semibold)

    private static func size(of text: String, in font: NSFont, _ side: CGSize) -> CGSize {
        guard !text.isEmpty else { return .zero }
        let padding = CGSize(width: side.width * 2, height: side.height * 2)
        let line = ceil(font.ascender - font.descender + font.leading)
        let room = CGSize(width: CompanionMetrics.bubbleMaxWidth - padding.width, height: line * CGFloat(CompanionMetrics.bubbleMaxLines))
        let size = (text as NSString).boundingRect(
            with: room, options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font]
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
