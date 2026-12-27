import CoreGraphics

/// A slip of paper with a few words, next to the mark it belongs to.
struct MarkTag {
    let index: Int
    let text: InkText
    let frame: CGRect
}

/// Finds room for every label: on the screen, off the things that are marked, and off each other.
struct MarkLabels {
    static let padding = CGSize(width: 11, height: 6)
    private static let widest: CGFloat = 230
    private static let gap: CGFloat = 6
    private static let edge: CGFloat = 10

    let bounds: CGRect

    /// In order of arrival, so that a new label works around the ones that are there.
    func placed(_ shapes: [MarkShape]) -> [MarkTag] {
        let zones = shapes.flatMap(\.zones)
        return shapes.filter { !$0.label.isEmpty }.reduce(into: []) { tags, shape in
            let width = min(Self.widest, max(bounds.width - (Self.edge + Self.padding.width) * 2, 40))
            let text = InkText(shape.label, type: .mark, width: width, isCentered: true)
            let size = CGSize(width: text.size.width + Self.padding.width * 2, height: text.size.height + Self.padding.height * 2)
            let frame = best(options(around: shape, size: size), avoiding: zones, tags.map { $0.frame.insetBy(dx: -4, dy: -4) })
            tags.append(MarkTag(index: shape.index, text: text, frame: frame))
        }
    }

    /// Places around the mark, best first.
    private func options(around shape: MarkShape, size: CGSize) -> [CGRect] {
        let (box, gap) = (shape.anchor, Self.gap)
        func at(_ x: CGFloat, _ y: CGFloat) -> CGRect { CGRect(origin: CGPoint(x: x, y: y), size: size) }
        let (centerX, centerY) = (box.midX - size.width / 2, box.midY - size.height / 2)
        let right = at(box.maxX + gap, centerY)
        let left = at(box.minX - gap - size.width, centerY)
        let below = [at(centerX, box.maxY + gap), at(box.minX, box.maxY + gap), at(box.maxX - size.width, box.maxY + gap)]
        let above = [at(centerX, box.minY - gap - size.height), at(box.minX, box.minY - gap - size.height), at(box.maxX - size.width, box.minY - gap - size.height)]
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

    /// The first place that is free, or the one that covers the least.
    private func best(_ options: [CGRect], avoiding zones: [CGRect], _ tags: [CGRect]) -> CGRect {
        let room = bounds.insetBy(dx: Self.edge, dy: Self.edge)
        let scored = options.enumerated().map { rank, option -> (frame: CGRect, cost: CGFloat) in
            let frame = option.pushed(into: room)
            let covered = (zones.map { frame.overlap(with: $0) } + tags.map { frame.overlap(with: $0) * 8 }).reduce(0, +)
            let moved = abs(frame.minX - option.minX) + abs(frame.minY - option.minY)
            return (frame, covered * 4 + moved * 0.5 + CGFloat(rank))
        }
        return scored.min { $0.cost < $1.cost }?.frame ?? .zero
    }
}

private extension CGRect {
    func pushed(into room: CGRect) -> CGRect {
        CGRect(
            x: Swift.max(room.minX, Swift.min(minX, room.maxX - width)), y: Swift.max(room.minY, Swift.min(minY, room.maxY - height)),
            width: width, height: height
        )
    }

    func overlap(with other: CGRect) -> CGFloat {
        let shared = intersection(other)
        return shared.isNull ? 0 : shared.width * shared.height
    }
}
