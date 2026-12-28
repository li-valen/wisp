import CoreGraphics

/// Where one mark is on the screen, in points, and the way its pen runs.
struct MarkShape {
    enum Kind: Equatable {
        case loop, line, arrow, pin(Int), sparks, pen, marker

        /// It lies on a line of text.
        var isOnWords: Bool { self == .line || self == .marker }
    }

    let index: Int
    let kind: Kind
    /// The center line of its strokes: one, except for the three sparks at a point.
    let routes: [[CGPoint]]
    /// What its label goes next to.
    let anchor: CGRect
    /// What no label may cover: the mark and the thing it marks.
    let zones: [CGRect]
    let label: String
    /// True when a label reads best on the side the arrow comes from.
    let away: CGVector?
    /// True for a mark that runs through dense text, where a finer pen hides less.
    let isFine: Bool

    static let pinRadius: CGFloat = 12.5
    static let pinReach: CGFloat = 23
    /// Half the width of a spark with its rim.
    private static let sparkRoom: CGFloat = 5

    /// `ground` is what is already on the screen, for marks that can choose where to sit.
    init?(_ command: DrawCommand, index: Int, scale: CGSize, ground: MarkGround) {
        func point(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * scale.width, y: point.y * scale.height) }
        func rect(_ rect: CGRect) -> CGRect {
            CGRect(origin: point(rect.origin), size: CGSize(width: rect.width * scale.width, height: rect.height * scale.height)).standardized
        }
        switch command {
        case let .circle(around, label, _): self = Self.ring(rect(around), index, label, ground)
        case let .box(around, label, _):
            let isFine = ground.isCrowded(rect(around))
            self = Self.box(ground.fitted(rect(around), isFine: isFine), isFine: isFine, index, label)
        case let .arrow(from, to, label, _): self = Self.arrow(point(from), point(to), index, label)
        case let .underline(at, width, label, _):
            let width = width * scale.width
            self = Self.underline(ground.underline(point(at), width: width), width, index, label)
        case let .step(number, at, label, _): self = Self.pin(number, point(at), index, label, ground)
        case let .point(at, label, _): self = Self.sparks(point(at), index, label, in: ground.bounds)
        case let .pen(places, _, _) where places.count < 2: return nil
        case let .pen(places, label, _): self = Self.pen(places.map(point), index, label)
        case let .marker(over, label, _): self = Self.marker(ground.bands(over: rect(over)), index, label)
        case .board, .node, .edge, .group, .bar, .dot, .axis, .col, .item, .focus, .clear: return nil
        }
    }

    init(
        _ kind: Kind, _ index: Int, _ label: String, routes: [[CGPoint]], anchor: CGRect, zones: [CGRect], away: CGVector? = nil,
        isFine: Bool = false
    ) {
        self.kind = kind
        self.index = index
        self.label = label
        self.routes = routes
        self.anchor = anchor
        self.zones = zones
        self.away = away
        self.isFine = isFine
    }

    /// A loop that keeps clear of the corners without running far past the sides of a wide element.
    private static func ring(_ rect: CGRect, _ index: Int, _ label: String, _ ground: MarkGround) -> MarkShape {
        let (across, down) = (9 + min(rect.width * 0.04, 10), 8 + min(rect.height * 0.06, 10))
        let less = ground.ringTightness(rect, across: across, down: down)
        let (a, b) = (rect.width / 2 + across - less, rect.height / 2 + down - less)
        let corner = 2 - less * 0.2
        let power = stride(from: 2.1, through: 9, by: 0.2).first { power in
            pow((rect.width / 2 + corner) / a, power) + pow((rect.height / 2 + corner) / b, power) <= 1
        } ?? 9
        let route = (0 ..< 72).map { step -> CGPoint in
            let angle = CGFloat(step) / 72 * 2 * .pi
            let (x, y) = (cos(angle), sin(angle))
            return CGPoint(
                x: rect.midX + a * (x < 0 ? -1 : 1) * pow(abs(x), 2 / power), y: rect.midY + b * (y < 0 ? -1 : 1) * pow(abs(y), 2 / power)
            )
        }
        let outer = CGRect(center: rect.center, size: CGSize(width: a * 2 + 8, height: b * 2 + 8))
        return MarkShape(.loop, index, label, routes: [route], anchor: outer, zones: [outer])
    }

    /// `frame` is where the line runs.
    private static func box(_ frame: CGRect, isFine: Bool, _ index: Int, _ label: String) -> MarkShape {
        let route = NodeShape.rounded(radius: 9).path(in: frame).corners
        let outer = frame.insetBy(dx: -4, dy: -4)
        return MarkShape(.loop, index, label, routes: [route], anchor: outer, zones: [outer], isFine: isFine)
    }

    /// Bows a little, so that it reads as drawn by hand and not as part of the app under it.
    private static func arrow(_ from: CGPoint, _ to: CGPoint, _ index: Int, _ label: String) -> MarkShape {
        let length = max(from.distance(to: to), 0.001)
        let along = CGVector(dx: (to.x - from.x) / length, dy: (to.y - from.y) / length)
        let bow = min(length * 0.15, 46) * (along.dx >= 0 ? 1 : -1)
        let middle = from.moved(toward: to, by: 0.5)
        let control = CGPoint(x: middle.x + along.dy * bow, y: middle.y - along.dx * bow)
        let route = (0 ... 32).map { step -> CGPoint in
            let part = CGFloat(step) / 32
            return from.moved(toward: control, by: part).moved(toward: control.moved(toward: to, by: part), by: part)
        }
        let zones = route.enumerated().filter { $0.offset % 3 == 0 }.map { CGRect(center: $0.element, size: CGSize(width: 18, height: 18)) }
        let tail = CGRect(center: from, size: CGSize(width: 10, height: 10))
        return MarkShape(
            .arrow, index, label, routes: [route], anchor: tail, zones: zones + [CGRect(center: to, size: CGSize(width: 40, height: 40))],
            away: CGVector(dx: -along.dx, dy: -along.dy)
        )
    }

    private static func underline(_ at: CGPoint, _ width: CGFloat, _ index: Int, _ label: String) -> MarkShape {
        let route = (0 ... 12).map { step -> CGPoint in
            let part = CGFloat(step) / 12
            return CGPoint(x: at.x - 2 + (width + 4) * part, y: at.y + 1 - sin(part * .pi) * 1.4 - part)
        }
        let words = CGRect(x: at.x - 4, y: at.y - 24, width: width + 8, height: 28.5)
        return MarkShape(.line, index, label, routes: [route], anchor: words, zones: [words])
    }

    /// A numbered pin that points at a spot from the side that hides least. It stops short of the spot, since that is the
    /// middle of a button or a word that should stay in view.
    private static func pin(_ number: Int, _ spot: CGPoint, _ index: Int, _ label: String, _ ground: MarkGround) -> MarkShape {
        // How big the thing at the tip is, nobody knows. This is about a word.
        let target = CGRect(center: spot, size: CGSize(width: 88, height: 24))
        let (center, tip) = ground.pin(at: spot, on: target, label: label)
        // The sides of the tip touch the circle.
        let open = acos(pinRadius / pinReach)
        let toTip = atan2(tip.y - center.y, tip.x - center.x)
        let round = (0 ... 40).map { step -> CGPoint in
            let angle = toTip + open + (2 * .pi - open * 2) * CGFloat(step) / 40
            return CGPoint(x: center.x + cos(angle) * pinRadius, y: center.y + sin(angle) * pinRadius)
        }
        let disc = disc(around: center)
        return MarkShape(.pin(number), index, label, routes: [round + [tip]], anchor: disc, zones: [disc.including(tip), target])
    }

    /// The round part of a pin with its rim.
    static func disc(around center: CGPoint) -> CGRect {
        CGRect(center: center, size: CGSize(width: pinRadius * 2 + 6, height: pinRadius * 2 + 6))
    }

    /// Three short strokes around a point, for a spot that the companion flies to. They stand above it, and at an edge of the screen they turn
    /// to the side where all three can be seen.
    private static func sparks(_ at: CGPoint, _ index: Int, _ label: String, in screen: CGRect) -> MarkShape {
        func strokes(turned turn: CGFloat) -> [[CGPoint]] {
            [-2.36, -1.57, -0.78].map { angle in
                [15, 25].map { CGPoint(x: at.x + cos(angle + turn) * $0, y: at.y + sin(angle + turn) * $0) }
            }
        }
        let inside = screen.insetBy(dx: sparkRoom, dy: sparkRoom)
        func lost(_ strokes: [[CGPoint]]) -> CGFloat { strokes.joined().reduce(0) { $0 + inside.distance(to: $1) } }
        // In a corner one of them has to be a little cut off.
        let routes = [1, -1, 2, -2, 3, -3, 4].map { strokes(turned: $0 * .pi / 4) }
            .reduce(strokes(turned: 0)) { lost($1) < lost($0) - 0.5 ? $1 : $0 }
        let zone = CGRect(center: at, size: CGSize(width: 56, height: 56))
        return MarkShape(.sparks, index, label, routes: routes, anchor: zone, zones: [zone])
    }
}
