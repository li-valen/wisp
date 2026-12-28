import CoreGraphics

/// The marks on one screen.
struct MarkSheet: InkSource {
    let marks: [DrawCommand]
    let size: CGSize
    /// The size of the screenshot that the marks are measured in.
    let screenshot: CGSize
    let screen: Int
    var texture: ScreenTexture?
    /// Where something is that was there before all of these, such as marks of an earlier answer.
    var taken: [CGRect] = []
    /// The indices of marks that are not shown any more. The others still keep clear of them, so nothing moves.
    var erased: Set<Int> = []

    private var bounds: CGRect { CGRect(origin: .zero, size: size) }

    /// In order of arrival, so that a new mark works around the ones that are there.
    var shapes: [MarkShape] {
        let scale = CGSize(width: size.width / max(screenshot.width, 1), height: size.height / max(screenshot.height, 1))
        return marks.enumerated().reduce(into: []) { shapes, mark in
            guard mark.element.screen == screen else { return }
            let ground = MarkGround(bounds: bounds, texture: texture, taken: taken + shapes.flatMap(\.zones))
            if let shape = MarkShape(mark.element, index: mark.offset, scale: scale, ground: ground) { shapes.append(shape) }
        }
    }

    /// Clear enough for the words under it, light or dark.
    static let markerInk = CanvasTheme.brandCoral.opacity(0.3)

    /// Everything that these cover, labels included.
    var room: [CGRect] {
        let shapes = shapes
        let tags = MarkLabels(bounds: bounds, texture: texture).placed(shapes, avoiding: taken)
        return shapes.filter { !erased.contains($0.index) }.flatMap(\.zones) + tags.filter { !erased.contains($0.index) }.map(\.frame)
    }

    func elements(_: CanvasTheme) -> [InkElement] {
        let shapes = shapes
        let ink = MarkInk()
        let owners = Dictionary(shapes.map { ($0.index, $0) }, uniquingKeysWith: { first, _ in first })
        let tags = MarkLabels(bounds: bounds, texture: texture).placed(shapes, avoiding: taken)
        return shapes.filter { !erased.contains($0.index) }.map(ink.mark)
            + tags.filter { !erased.contains($0.index) }.compactMap { tag in owners[tag.index].map { ink.tag(tag, of: $0) } }
    }
}

/// Coral ink with a plum edge and a cream rim. One of the three stands out on any background, light, dark or busy.
private struct MarkInk {
    private static let weight: CGFloat = 3.8
    private static let edge: CGFloat = 2.4
    private static let rim: CGFloat = 5
    private static let fineWeight: CGFloat = 2.8
    private static let fineRim: CGFloat = 3.6
    /// Thin enough to see the line of a graph that it follows or touches.
    private static let penWeight: CGFloat = 3.2
    private static let leaderWeight: CGFloat = 1.8
    private let core = CanvasTheme.brandCoral
    private let plum = CanvasTheme.brandPlum
    private let cream = CanvasTheme.brandCream

    func mark(_ shape: MarkShape) -> InkElement {
        let seed = inkSeed("mark\(shape.index)")
        let parts: [InkElement.Part]
        switch shape.kind {
        case .loop:
            let isFine = shape.isFine
            let pen = InkPen(weight: isFine ? Self.fineWeight : Self.weight, wobble: isFine ? 0.7 : 1.5, entry: 0.4, exit: 0.3, taper: 26)
            // In dense text the end lies along the start, and not across the row above.
            let loop = InkStroke.loop(shape.routes[0], pen: pen, overshoot: isFine ? 14 : 26, drift: isFine ? 0.5 : 4, seed: seed)
            parts = cased([(loop, 0 ... 1)], rim: isFine ? Self.fineRim : Self.rim)
        case .line:
            let pen = InkPen(weight: Self.weight, wobble: 0.6, entry: 0.6, exit: 0.35, taper: 22)
            parts = cased([(.line(shape.routes[0], pen: pen, seed: seed), 0 ... 1)])
        case .sparks:
            let pen = InkPen(weight: Self.weight, wobble: 0, entry: 0.7, exit: 0.8, taper: 6)
            parts = cased(shape.routes.map { (.line($0, pen: pen, seed: seed), 0 ... 1) })
        case .pen:
            let pen = InkPen(weight: Self.penWeight, wobble: 0.6, entry: 0.5, exit: 0.45, taper: 24)
            parts = cased([(.line(shape.routes[0], pen: pen, seed: seed), 0 ... 1)], rim: Self.fineRim)
        case .marker:
            parts = marker(shape, seed: seed)
        case .arrow: parts = cased(arrow(shape.routes[0], seed: seed))
        case let .pin(number): parts = pin(number, shape.routes[0], center: shape.anchor.center, seed: seed)
        }
        let isPin = if case .pin = shape.kind { true } else { false }
        return InkElement(key: .mark(shape.index), frame: shape.anchor, settles: isPin, parts: parts)
    }

    /// The rim comes first, so that the slip has an edge on a dark screen too.
    func tag(_ tag: MarkTag, of shape: MarkShape) -> InkElement {
        let path = NodeShape.rounded(radius: 9).path(in: tag.frame)
        var down = CGAffineTransform(translationX: 1.5, y: 2.5)
        let pen = InkPen(weight: 1.6, wobble: 0.7, entry: 0.6, exit: 0.4)
        let outline = InkStroke.loop(path.corners, pen: pen, seed: inkSeed("tag\(tag.index)"))
        let origin = CGPoint(x: tag.frame.minX + MarkLabels.padding.width, y: tag.frame.minY + MarkLabels.padding.height)
        let leader = tag.leader.map { self.leader(from: $0.from, to: $0.to, of: shape) } ?? []
        return InkElement(key: .tag(tag.index), frame: tag.frame, settles: true, parts: leader + [
            .pen(outline.widened(by: 3), cream), .fill(path.copy(using: &down) ?? path, plum.opacity(0.5)), .fill(path, cream), .pen(outline, plum),
            .text(tag.text, at: origin, scale: 1, plum),
        ])
    }

    /// The thin line from a mark to its label. It starts on the outer edge of the ink of the mark, and its rim starts further
    /// out, so that it cuts nothing.
    private func leader(from start: CGPoint, to end: CGPoint, of shape: MarkShape) -> [InkElement.Part] {
        let pen = InkPen(weight: Self.leaderWeight, wobble: 0.8, entry: 0.8, exit: 0.9)
        let isPin = if case .pin = shape.kind { true } else { false }
        let inkEdge = isPin ? 0.9 : ((shape.isFine ? Self.fineWeight : Self.weight) + Self.edge) / 2
        let length = start.distance(to: end)
        func stroke(from distance: CGFloat) -> InkStroke {
            .line([start.moved(toward: end, by: min(distance / max(length, 0.001), 0.8)), end], pen: pen, seed: inkSeed("leader\(shape.index)"))
        }
        let (rim, line) = (stroke(from: inkEdge + (Self.leaderWeight + Self.rim) / 2), stroke(from: inkEdge + Self.leaderWeight / 2))
        return [(rim, Self.rim, cream.opacity(0.92)), (line, Self.edge, plum), (line, 0, core)].map { stroke, extra, color in
            .pen(stroke.widened(by: extra), color, during: 0 ... 0.7)
        }
    }

    private func arrow(_ route: [CGPoint], seed: UInt64) -> [(InkStroke, ClosedRange<CGFloat>)] {
        let (tip, before) = (route[route.count - 1], route[route.count - 3])
        let angle = atan2(tip.y - before.y, tip.x - before.x)
        let length = max(11, min(18, route[0].distance(to: tip) * 0.16))
        let shaft = InkStroke.line(route, pen: InkPen(weight: Self.weight, wobble: 1.2, entry: 0.45, taper: 40), seed: seed)
        let barbs = [-0.52, 0.5].map { side -> InkStroke in
            let end = CGPoint(x: tip.x - cos(angle + side) * length, y: tip.y - sin(angle + side) * length)
            return .line([tip, end], pen: InkPen(weight: Self.weight, wobble: 0, exit: 0.65, taper: 9), seed: seed)
        }
        return [(shaft, 0 ... 0.85)] + barbs.map { ($0, 0.7 ... 1) }
    }

    /// Line after line, as a hand would do it.
    private func marker(_ shape: MarkShape, seed: UInt64) -> [InkElement.Part] {
        let share = 1 / CGFloat(shape.routes.count)
        return zip(shape.routes, shape.zones).enumerated().map { index, line in
            let (route, band) = line
            // Both ends of a high one would slant with every sway of the hand.
            let pen = InkPen(weight: band.height, wobble: min(0.8, 14 / max(band.height, 1)))
            let stroke = InkStroke.line(route, pen: pen, seed: seed &+ UInt64(index)).flat
            return .pen(stroke, MarkSheet.markerInk, during: CGFloat(index) * share ... min(CGFloat(index + 1) * share, 1))
        }
    }

    private func pin(_ number: Int, _ route: [CGPoint], center: CGPoint, seed: UInt64) -> [InkElement.Part] {
        let path = CGMutablePath()
        path.addLines(between: route)
        path.closeSubpath()
        let outline = InkStroke.loop(route, pen: InkPen(weight: 1.8, wobble: 0.5, entry: 0.7, exit: 0.5), overshoot: 4, drift: 0.4, seed: seed)
        let text = InkText("\(number)", type: .number, width: 60)
        // Two digits and more are made to fit.
        let scale = min(1, MarkShape.pinRadius * 1.5 / max(text.size.width, 1))
        let origin = CGPoint(x: center.x - text.size.width * scale / 2, y: center.y - text.size.height * scale / 2)
        return [.pen(outline.widened(by: 3), cream), .fill(path, core), .pen(outline, plum), .text(text, at: origin, scale: scale, plum)]
    }

    /// All the rims first and all the cores last, so that strokes that meet become one.
    private func cased(_ strokes: [(stroke: InkStroke, window: ClosedRange<CGFloat>)], rim: CGFloat = rim) -> [InkElement.Part] {
        [(rim, cream.opacity(0.92)), (Self.edge, plum), (0, core)].flatMap { extra, color in
            strokes.map { .pen($0.stroke.widened(by: extra), color, during: $0.window) }
        }
    }
}
