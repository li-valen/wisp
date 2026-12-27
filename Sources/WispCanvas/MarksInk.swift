import CoreGraphics

/// The marks on one screen.
struct MarkSheet: InkSource {
    let marks: [DrawCommand]
    let size: CGSize
    /// The size of the screenshot that the marks are measured in.
    let screenshot: CGSize
    let screen: Int
    var texture: ScreenTexture?

    private var bounds: CGRect { CGRect(origin: .zero, size: size) }

    /// In order of arrival, so that a new mark works around the ones that are there.
    var shapes: [MarkShape] {
        let scale = CGSize(width: size.width / max(screenshot.width, 1), height: size.height / max(screenshot.height, 1))
        return marks.enumerated().reduce(into: []) { shapes, mark in
            guard mark.element.screen == screen else { return }
            let ground = MarkGround(bounds: bounds, texture: texture, taken: shapes.flatMap(\.zones))
            if let shape = MarkShape(mark.element, index: mark.offset, scale: scale, ground: ground) { shapes.append(shape) }
        }
    }

    func elements(_: CanvasTheme) -> [InkElement] {
        let shapes = shapes
        let ink = MarkInk()
        return shapes.map(ink.mark) + MarkLabels(bounds: bounds, texture: texture).placed(shapes).map(ink.tag)
    }
}

/// Coral ink with a plum edge and a cream rim. One of the three stands out on any background, light, dark or busy.
private struct MarkInk {
    private static let weight: CGFloat = 3.8
    private static let edge: CGFloat = 2.4
    private static let rim: CGFloat = 5
    private let core = CanvasTheme.brandCoral
    private let plum = CanvasTheme.brandPlum
    private let cream = CanvasTheme.brandCream

    func mark(_ shape: MarkShape) -> InkElement {
        let seed = inkSeed("mark\(shape.index)")
        let parts: [InkElement.Part]
        switch shape.kind {
        case .loop:
            let pen = InkPen(weight: Self.weight, wobble: 1.5, entry: 0.4, exit: 0.3, taper: 26)
            parts = cased([(.loop(shape.routes[0], pen: pen, overshoot: 26, drift: 4, seed: seed), 0 ... 1)])
        case .line:
            let pen = InkPen(weight: Self.weight, wobble: 0.6, entry: 0.6, exit: 0.35, taper: 22)
            parts = cased([(.line(shape.routes[0], pen: pen, seed: seed), 0 ... 1)])
        case .sparks:
            let pen = InkPen(weight: Self.weight, wobble: 0, entry: 0.7, exit: 0.8, taper: 6)
            parts = cased(shape.routes.map { (.line($0, pen: pen, seed: seed), 0 ... 1) })
        case .arrow: parts = cased(arrow(shape.routes[0], seed: seed))
        case let .pin(number): parts = pin(number, shape.routes[0], center: shape.anchor.center, seed: seed)
        }
        let isPin = if case .pin = shape.kind { true } else { false }
        return InkElement(key: .mark(shape.index), frame: shape.anchor, settles: isPin, parts: parts)
    }

    func tag(_ tag: MarkTag) -> InkElement {
        let path = NodeShape.rounded(radius: 9).path(in: tag.frame)
        var down = CGAffineTransform(translationX: 1.5, y: 2.5)
        let pen = InkPen(weight: 1.6, wobble: 0.7, entry: 0.6, exit: 0.4)
        let outline = InkStroke.loop(path.corners, pen: pen, seed: inkSeed("tag\(tag.index)"))
        let origin = CGPoint(x: tag.frame.minX + MarkLabels.padding.width, y: tag.frame.minY + MarkLabels.padding.height)
        let leader = tag.leader.map { leader -> [InkElement.Part] in
            let pen = InkPen(weight: 1.8, wobble: 0.8, entry: 0.7, exit: 0.9)
            return cased([(.line([leader.from, leader.to], pen: pen, seed: inkSeed("leader\(tag.index)")), 0 ... 0.7)])
        }
        return InkElement(key: .tag(tag.index), frame: tag.frame, settles: true, parts: (leader ?? []) + [
            .fill(path.copy(using: &down) ?? path, plum.opacity(0.5)), .fill(path, cream), .pen(outline, plum),
            .text(tag.text, at: origin, scale: 1, plum),
        ])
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
    private func cased(_ strokes: [(stroke: InkStroke, window: ClosedRange<CGFloat>)]) -> [InkElement.Part] {
        [(Self.rim, cream.opacity(0.92)), (Self.edge, plum), (0, core)].flatMap { extra, color in
            strokes.map { .pen($0.stroke.widened(by: extra), color, during: $0.window) }
        }
    }
}
