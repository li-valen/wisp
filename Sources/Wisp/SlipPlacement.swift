import AppKit

/// Finds the place of the slip: under the companion's label, or beside the last mark if the companion went nowhere. Everything is
/// in AppKit global coordinates.
enum SlipPlacement {
    private static let gap: CGFloat = 6
    private static let margin: CGFloat = 8
    /// The companion, and the very spot it points at.
    private static let ember: CGFloat = 32, spot: CGFloat = 20

    /// Always inside the part of the display that has no menu bar and no Dock. Nil when the display is gone.
    static func frame(for marks: [ShownMark], on displays: [Display], clearOf others: [CGRect]) -> CGRect? {
        guard let mark = marks.last(where: { $0.kind == .point }) ?? marks.last,
              let display = displays.first(where: { NSMouseInRect(CGPoint(x: mark.area.midX, y: mark.area.midY), $0.frame, false) })
        else { return nil }
        let (wishes, own) = mark.kind == .point ? underLabel(of: mark, on: display) : beside(mark.area)
        let room = display.visibleFrame.insetBy(dx: margin, dy: margin)
        let places = wishes.map { CGRect(origin: $0, size: HandoverSlip.size).moved(inside: room) }
        let rest = marks.filter { $0 != mark }.map(\.area) + others
        // What it belongs to comes first: it must not hide that, even if there is no place without anything else.
        return places.first { covered(by: $0, own + rest) == 0 }
            ?? places.min { (covered(by: $0, own), covered(by: $0, rest)) < (covered(by: $1, own), covered(by: $1, rest)) }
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
        let left = isRight ? center.x + CompanionMetrics.bubbleGap : center.x - CompanionMetrics.bubbleGap - size.width
        return CGRect(origin: CGPoint(x: left, y: bottom), size: size)
    }

    // MARK: - Wishes, best first, with what they belong to

    private static func underLabel(of mark: ShownMark, on display: Display) -> ([CGPoint], own: [CGRect]) {
        let target = CGPoint(x: mark.area.midX, y: mark.area.midY)
        let perch = Perch(target: target, label: mark.label, screen: display.frame)
        let label = label(of: perch), size = HandoverSlip.size
        let isRight = perch.placement.side == .right
        let left = isRight ? label.minX : label.maxX - size.width
        let wishes = [
            CGPoint(x: left, y: label.minY - gap - size.height), CGPoint(x: left, y: label.maxY + gap),
            CGPoint(x: isRight ? label.maxX + gap : label.minX - gap - size.width, y: label.midY - size.height / 2),
            CGPoint(x: isRight ? target.x - ember - size.width : target.x + ember, y: target.y - size.height / 2),
        ]
        let own = [label, square(ember, around: perch.center), square(spot, around: target)]
        return (wishes, own)
    }

    private static func beside(_ area: CGRect) -> ([CGPoint], own: [CGRect]) {
        let size = HandoverSlip.size
        let (across, up) = (area.midX - size.width / 2, area.midY - size.height / 2)
        // The area has room for a label around the mark already.
        let wishes = [
            CGPoint(x: across, y: area.minY - size.height), CGPoint(x: across, y: area.maxY), CGPoint(x: area.maxX, y: up),
            CGPoint(x: area.minX - size.width, y: up),
        ]
        return (wishes, [area])
    }

    // MARK: - Measures

    private static let labelFont: NSFont = {
        let base = NSFont.systemFont(ofSize: 13, weight: .medium)
        return base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 13) } ?? base
    }()

    private static func labelSize(_ text: String) -> CGSize {
        guard !text.isEmpty else { return .zero }
        let padding = CGSize(width: 20, height: 12)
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
