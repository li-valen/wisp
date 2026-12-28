import CoreGraphics
import Foundation

/// The ink of marks: a light line with round ends and a soft glow of its own color, and one small label.
struct MarkBrush {
    var texture: ScreenTexture?

    static let weight: CGFloat = 3.1
    static let thinWeight: CGFloat = 2.6
    /// How much wider each layer under a line is, and how strong. Together they look like one soft glow.
    static let glow: [(extra: CGFloat, strength: Double)] = [(13, 0.045), (9, 0.06), (5.5, 0.085), (2.6, 0.13)]
    private static let markerStrength = 0.3, areaStrength = 0.11
    static let labelRadius: CGFloat = 9
    static let labelGlow: [(extra: CGFloat, strength: Double)] = [(4.5, 0.05), (3, 0.07), (1.5, 0.1)]
    static let labelTime: TimeInterval = 0.2
    /// The companion still hops from the end of its line to the place beside it. Its label comes when it is there.
    static let labelWait: TimeInterval = 0.14

    typealias Stroke = (stroke: InkStroke, window: ClosedRange<CGFloat>)

    // MARK: Marks

    func mark(_ shape: MarkShape, _ strokes: [Stroke], span: InkSpan?) -> InkElement {
        InkElement(key: .mark(shape.index), frame: shape.anchor, settles: shape.kind.isPin, span: span, parts: parts(of: shape, strokes))
    }

    private func parts(of shape: MarkShape, _ strokes: [Stroke]) -> [InkElement.Part] {
        switch shape.kind {
        case .area:
            let grounds = grounds(in: shape.anchor)
            let edge = tint(around: shape.anchor).ink
            return [.area(shape.anchor, radius: 12, wash: MarkTint.wash(on: grounds, strength: Self.areaStrength) ?? edge.opacity(0), edge: edge)]
        case .marker:
            let wash = MarkTint.wash(on: grounds(in: shape.anchor), strength: Self.markerStrength) ?? MarkTint.coral.ink.opacity(Self.markerStrength)
            return strokes.map { .pen($0.stroke, wash, during: $0.window) }
        case let .pin(number): return pin(number, shape, strokes)
        default: return glowing(strokes, tint(along: strokes))
        }
    }

    private func glowing(_ strokes: [Stroke], _ tint: MarkTint) -> [InkElement.Part] {
        // A dark glow is a shadow.
        ((tint == .plum ? [] : Self.glow) + [(0, 1)]).flatMap { extra, strength in
            strokes.map { .pen($0.stroke.widened(by: extra), tint.ink.opacity(strength), during: $0.window) }
        }
    }

    private func pin(_ number: Int, _ shape: MarkShape, _ strokes: [Stroke]) -> [InkElement.Part] {
        let path = CGMutablePath()
        path.addLines(between: shape.routes[0])
        path.closeSubpath()
        let tint = MarkTint.on(grounds(in: shape.anchor)), center = shape.anchor.center
        let text = InkText("\(number)", type: .pill, width: 60, isCentered: true)
        // Two digits and more are made to fit.
        let scale = min(1, MarkShape.pinRadius * 1.5 / max(text.size.width, 1))
        let origin = CGPoint(x: center.x - text.size.width * scale / 2, y: center.y - text.size.height * scale / 2)
        return glowing(strokes, tint) + [.fill(path, tint.ink), .text(text, at: origin, scale: scale, tint.words)]
    }

    // MARK: Strokes

    /// In the order in which a hand draws them.
    func strokes(of shape: MarkShape) -> [Stroke] {
        let seed = inkSeed("mark\(shape.index)")
        func line(_ wobble: CGFloat, weight: CGFloat = Self.weight) -> [Stroke] {
            [(.line(shape.routes[0], pen: InkPen(weight: weight, wobble: wobble, entry: 0.6, exit: 0.5, taper: 18), seed: seed), 0 ... 1)]
        }
        switch shape.kind {
        case .loop: return turned(line(1), shape)
        case .margin: return line(0.4)
        case .pen: return line(0.6)
        case .line: return lines(shape, seed: seed)
        case .ring, .spot: return turned(ring(shape.routes[0], overshoot: 12, drift: 2, seed: seed), shape)
        case .pin: return ring(shape.routes[0], overshoot: 4, drift: 0, seed: seed)
        case .area: return []
        case .arrow: return arrow(shape.routes[0], seed: seed)
        case .marker: return marker(shape, seed: seed)
        }
    }

    /// Upside down, so that it begins and ends below.
    private func turned(_ strokes: [Stroke], _ shape: MarkShape) -> [Stroke] {
        guard shape.isFromBelow else { return strokes }
        return strokes.map { ($0.stroke.mirrored(at: shape.anchor.midY), $0.window) }
    }

    private func ring(_ route: [CGPoint], overshoot: CGFloat, drift: CGFloat, seed: UInt64) -> [Stroke] {
        let pen = InkPen(weight: Self.thinWeight, wobble: 0.35, entry: 0.6, exit: 0.5, taper: 12)
        return [(.loop(route, pen: pen, overshoot: overshoot, drift: drift, seed: seed), 0 ... 1)]
    }

    private func arrow(_ route: [CGPoint], seed: UInt64) -> [Stroke] {
        let (tip, before) = (route[route.count - 1], route[route.count - 3])
        let angle = atan2(tip.y - before.y, tip.x - before.x)
        let length = max(11, min(18, route[0].distance(to: tip) * 0.16))
        let shaft = InkStroke.line(route, pen: InkPen(weight: Self.weight, wobble: 1.2, entry: 0.6, taper: 30), seed: seed)
        let barbs = [-0.52, 0.5].map { side -> InkStroke in
            let end = CGPoint(x: tip.x - cos(angle + side) * length, y: tip.y - sin(angle + side) * length)
            return .line([tip, end], pen: InkPen(weight: Self.weight, wobble: 0, exit: 0.7, taper: 9), seed: seed)
        }
        return [(shaft, 0 ... 0.8)] + barbs.map { ($0, 0.78 ... 1) }
    }

    private func marker(_ shape: MarkShape, seed: UInt64) -> [Stroke] {
        // Both ends of a high one would slant with every sway of the hand.
        rows(shape, seed: seed) { InkPen(weight: $0.height, wobble: min(0.8, 14 / max($0.height, 1))) }
    }

    private func lines(_ shape: MarkShape, seed: UInt64) -> [Stroke] {
        rows(shape, seed: seed) { _ in InkPen(weight: Self.weight, wobble: 0.6, entry: 0.6, exit: 0.5, taper: 18) }
    }

    /// Line after line, with a moment between them for the way back.
    private func rows(_ shape: MarkShape, seed: UInt64, _ pen: (CGRect) -> InkPen) -> [Stroke] {
        let share = 1 / CGFloat(shape.routes.count), way = shape.routes.count > 1 ? share * 0.25 : 0
        return zip(shape.routes, shape.zones).enumerated().map { index, line in
            let start = CGFloat(index) * share
            return (.line(line.0, pen: pen(line.1), seed: seed &+ UInt64(index)), start ... min(start + share - way, 1))
        }
    }

    /// The way of the pen along these strokes. It does not go into the head of an arrow, which is too small to follow.
    static func pen(for shape: MarkShape, _ strokes: [Stroke]) -> MarkPen {
        guard shape.kind != .area else { return MarkPen(legs: [.init(points: shape.routes[0], window: 0 ... 1)]) }
        let followed = shape.kind == .arrow ? Array(strokes.prefix(1)) : strokes
        return MarkPen(legs: followed.map { .init(points: $0.stroke.points, window: $0.window) })
    }

    // MARK: Labels

    func label(_ tag: MarkTag, span: InkSpan?) -> InkElement? {
        guard let text = tag.text else { return nil }
        let tint = MarkTint.on(grounds(in: tag.frame))
        let origin = CGPoint(x: tag.frame.minX + MarkLabels.padding.width, y: tag.frame.minY + (tag.frame.height - text.size.height) / 2)
        func pill(_ extra: CGFloat) -> CGPath {
            let frame = tag.frame.insetBy(dx: -extra, dy: -extra), corner = min(Self.labelRadius + extra, frame.height / 2)
            return CGPath(roundedRect: frame, cornerWidth: corner, cornerHeight: corner, transform: nil)
        }
        let glow = tint == .plum ? [] : Self.labelGlow.map { InkElement.Part.fill(pill($0.0), tint.ink.opacity($0.1)) }
        return InkElement(
            key: .tag(tag.index), frame: tag.frame, settles: true, span: span, source: tag.ember,
            parts: glow + [.fill(pill(0), tint.ink), .text(text, at: origin, scale: 1, tint.words)]
        )
    }

    // MARK: The screen below

    private func grounds(in area: CGRect) -> [InkColor] { texture?.colors(in: area) ?? [] }

    private func tint(along strokes: [Stroke]) -> MarkTint {
        MarkTint.on(strokes.flatMap { stroke in stride(from: 0, to: stroke.stroke.points.count, by: 2).compactMap { texture?.color(at: stroke.stroke.points[$0]) } })
    }

    private func tint(around area: CGRect) -> MarkTint {
        let corners = [area.origin, CGPoint(x: area.maxX, y: area.minY), CGPoint(x: area.maxX, y: area.maxY), CGPoint(x: area.minX, y: area.maxY)]
        let sides = zip(corners, corners.dropFirst() + corners.prefix(1)).flatMap { from, to in (0 ..< 12).map { from.moved(toward: to, by: CGFloat($0) / 12) } }
        return MarkTint.on(sides.compactMap { texture?.color(at: $0) })
    }
}
