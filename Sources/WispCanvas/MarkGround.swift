import CoreGraphics

/// What marks are drawn on. It moves each a little, or turns it, so that its ink falls between the words and not on them.
struct MarkGround {
    let bounds: CGRect
    var texture: ScreenTexture?
    /// Where other marks are.
    var taken: [CGRect] = []

    /// How far outside an element its box runs, when nothing speaks against it.
    private static let boxAir: CGFloat = 5
    /// How wide a line is with its rim, and a fine one.
    private static let lineWidth: CGFloat = 8
    private static let fineWidth: CGFloat = 6
    /// Text this near a box touches its pen. The tail of one letter has more edges than this.
    private static let crowdedReach: CGFloat = 6
    private static let crowdedEdges: CGFloat = 4
    private static let pinGap: CGFloat = 8
    /// What it costs a pin when its label has no room beside it. Then it would hang from a line, next to something else.
    private static let homelessCost: CGFloat = 40

    // MARK: Boxes and lines

    /// The box around an element, with each side in the emptiest place near it.
    func fitted(_ rect: CGRect, isFine: Bool = false) -> CGRect {
        let half = (isFine ? Self.fineWidth : Self.lineWidth) / 2
        func air(_ band: (CGFloat) -> CGRect) -> CGFloat { quietest(-3 ... 9, near: Self.boxAir, band) }
        let left = air { CGRect(x: rect.minX - $0 - half, y: rect.minY, width: half * 2, height: rect.height) }
        let right = air { CGRect(x: rect.maxX + $0 - half, y: rect.minY, width: half * 2, height: rect.height) }
        let top = air { CGRect(x: rect.minX, y: rect.minY - $0 - half, width: rect.width, height: half * 2) }
        let bottom = air { CGRect(x: rect.minX, y: rect.maxY + $0 - half, width: rect.width, height: half * 2) }
        return CGRect(x: rect.minX - left, y: rect.minY - top, width: rect.width + left + right, height: rect.height + top + bottom)
    }

    /// Whether other text comes right up to the box around an element. The border of the element itself does not count.
    func isCrowded(_ rect: CGRect) -> Bool {
        guard let texture else { return false }
        let (line, reach) = (fitted(rect), Self.crowdedReach)
        let around = line.insetBy(dx: -reach, dy: -reach)
        return texture.edges(in: around) - texture.edges(in: line) > Self.crowdedEdges
    }

    /// Where a line under some words starts, between them and whatever comes below.
    func underline(_ at: CGPoint, width: CGFloat) -> CGPoint {
        let drop = quietest(1 ... 8, near: 4) { CGRect(x: at.x, y: at.y + $0 - 3.5, width: width, height: 7) }
        return CGPoint(x: at.x, y: at.y + drop)
    }

    private func quietest(_ range: ClosedRange<CGFloat>, near usual: CGFloat, _ band: (CGFloat) -> CGRect) -> CGFloat {
        guard let texture else { return usual }
        let offsets = stride(from: range.lowerBound, through: range.upperBound, by: 1)
        return offsets.map { (offset: $0, cost: texture.edges(in: band($0)) + abs($0 - usual) * 2) }.min { $0.cost < $1.cost }?.offset ?? usual
    }

    // MARK: Pins

    /// The middle of a pin and its tip. It comes from above where it can, and stays further off where there are words. `target`
    /// is the thing at its tip.
    func pin(at spot: CGPoint, on target: CGRect, label: String) -> (center: CGPoint, tip: CGPoint) {
        let ways = [CGVector(dx: 0, dy: -1), CGVector(dx: 0, dy: 1), CGVector(dx: 1, dy: 0), CGVector(dx: -1, dy: 0)]
        let labels = MarkLabels(bounds: bounds, texture: texture)
        let slips = labels.sizes(of: label)
        let gaps = texture == nil ? [Self.pinGap] : Array(stride(from: Self.pinGap, through: 80, by: 3))
        let options = ways.enumerated().flatMap { rank, way in
            gaps.map { gap -> (center: CGPoint, tip: CGPoint, cost: CGFloat) in
                func at(_ distance: CGFloat) -> CGPoint { CGPoint(x: spot.x + way.dx * distance, y: spot.y + way.dy * distance) }
                let (tip, center) = (at(gap), at(gap + MarkShape.pinReach))
                let cost = CGFloat(rank == 0 ? 0 : 12) + (gap - Self.pinGap) * 1.6 + cost(center: center, tip: tip) + skipped(from: spot, to: tip)
                let hasRoom = labels.hasRoom(for: slips, beside: MarkShape.disc(around: center), avoiding: taken + [target])
                return (center, tip, hasRoom ? cost : cost + Self.homelessCost)
            }
        }
        let best = options.min { $0.cost < $1.cost } ?? (spot, spot, 0)
        return (best.center, best.tip)
    }

    /// A pin that stands past another line of text seems to point at that one. Along its own line it may stand off.
    private func skipped(from spot: CGPoint, to tip: CGPoint) -> CGFloat {
        let ownLine: CGFloat = 9
        guard let texture, abs(tip.y - spot.y) > ownLine else { return 0 }
        let (near, far) = (spot.y + (tip.y > spot.y ? ownLine : -ownLine), tip.y)
        return texture.edges(in: CGRect(x: spot.x - 16, y: min(near, far), width: 32, height: abs(far - near))) * 6
    }

    private func cost(center: CGPoint, tip: CGPoint) -> CGFloat {
        let side = MarkShape.pinRadius * 2 + 5
        let disc = CGRect(center: center, size: CGSize(width: side, height: side))
        let point = CGRect(center: center.moved(toward: tip, by: 0.85), size: CGSize(width: 11, height: 11))
        let hidden = texture.map { $0.edges(in: disc) + $0.edges(in: point) * 2 } ?? 0
        let outside = bounds.insetBy(dx: 1, dy: 1).contains(disc) ? 0 : CGFloat(10_000)
        return hidden + outside + taken.reduce(0) { $0 + disc.overlap(with: $1) * 2 }
    }
}
