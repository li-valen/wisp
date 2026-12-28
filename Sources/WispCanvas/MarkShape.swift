import CoreGraphics

/// Where one mark is on the screen, in points, and the way its pen runs.
struct MarkShape {
    enum Kind: Equatable {
        /// A loose loop around a few words, and a neat one around a small button.
        case loop, ring
        /// A tinted picture, chart or card.
        case area
        /// A line down the side of a paragraph.
        case margin
        case line, arrow, pin(Int), spot, pen, marker

        /// It goes around something, and may start on either side of it.
        var isRound: Bool { self == .loop || self == .ring }

        /// It lies on a line of text.
        var isOnWords: Bool { self == .line || self == .marker }
        var isPin: Bool { if case .pin = self { true } else { false } }
    }

    let index: Int
    let kind: Kind
    /// The center line of its strokes, each a line of text for a highlighter.
    let routes: [[CGPoint]]
    /// What its label goes next to.
    let anchor: CGRect
    /// What no label may cover: the mark and the thing it marks.
    let zones: [CGRect]
    let label: String
    /// The way that a line runs where it ends. Its label stands beyond that.
    let away: CGVector?
    /// A loop or a circle that is drawn from below, because the companion rests there.
    private(set) var isFromBelow = false

    static let pinRadius: CGFloat = 12.5
    static let pinReach: CGFloat = 23
    static let spotRadius: CGFloat = 14

    /// `ground` is what is already on the screen, for marks that can choose where to sit.
    /// Nil for a highlighter that has no words under it, and for a line on a board.
    /// - Parameter isControl: It was sent for a button or a row whose frame is known, and is right on it.
    init?(_ command: DrawCommand, index: Int, scale: CGSize, ground: MarkGround, isControl: Bool = false) {
        func point(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * scale.width, y: point.y * scale.height) }
        func rect(_ rect: CGRect) -> CGRect {
            CGRect(origin: point(rect.origin), size: CGSize(width: rect.width * scale.width, height: rect.height * scale.height)).standardized
        }
        switch command {
        case let .circle(around, label, _):
            guard let shape = Self.around(rect(around), isFrame: false, isControl: isControl, index, label, ground) else { return nil }
            self = shape
        case let .box(around, label, _):
            guard let shape = Self.around(rect(around), isFrame: true, isControl: isControl, index, label, ground) else { return nil }
            self = shape
        case let .arrow(from, to, label, _): self = Self.arrow(point(from), point(to), index, label)
        case let .underline(at, width, label, _):
            let width = width * scale.width
            self = Self.underline(ground.underline(point(at), width: width), width, index, label)
        case let .step(number, at, label, _): self = Self.pin(number, point(at), index, label, ground)
        case let .point(at, label, _): self = Self.spot(point(at), index, label)
        case let .pen(places, _, _) where places.count < 2: return nil
        case let .pen(places, label, _): self = Self.pen(places.map(point), index, label)
        case let .marker(over, label, _):
            let area = rect(over), isPicture = ground.isPicture(area)
            guard let shape = isPicture ? Self.around(area, isFrame: true, isControl: isControl, index, label, ground) : Self.highlight(over: area, index, label, ground) else { return nil }
            self = shape
        case .board, .node, .edge, .group, .bar, .dot, .axis, .col, .item, .focus, .clear: return nil
        }
    }

    init(_ kind: Kind, _ index: Int, _ label: String, routes: [[CGPoint]], anchor: CGRect, zones: [CGRect], away: CGVector? = nil) {
        self.kind = kind
        self.index = index
        self.label = label
        self.routes = routes
        self.anchor = anchor
        self.zones = zones
        self.away = away
    }

    var fromBelow: MarkShape {
        var next = self
        next.isFromBelow = true
        return next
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
        let head = CGRect(center: to, size: CGSize(width: 40, height: 40))
        return MarkShape(.arrow, index, label, routes: [route], anchor: head, zones: zones + [head], away: along)
    }

    /// - Parameter height: Of the words above it.
    static func underline(_ at: CGPoint, _ width: CGFloat, _ index: Int, _ label: String, height: CGFloat = 20) -> MarkShape {
        let route = (0 ... 12).map { step -> CGPoint in
            let part = CGFloat(step) / 12
            return CGPoint(x: at.x - 2 + (width + 4) * part, y: at.y + 1 - sin(part * .pi) * 1.4 - part)
        }
        let words = CGRect(x: at.x - 4, y: at.y - height - 4, width: width + 8, height: height + 8.5)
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

    /// A small ring at a place that the companion pointed at.
    private static func spot(_ at: CGPoint, _ index: Int, _ label: String) -> MarkShape {
        let side = spotRadius * 2, ring = CGRect(center: at, size: CGSize(width: side, height: side))
        let zone = ring.insetBy(dx: -4, dy: -4)
        return MarkShape(.spot, index, label, routes: [round(at, spotRadius, spotRadius)], anchor: zone, zones: [zone])
    }

    static func round(_ center: CGPoint, _ a: CGFloat, _ b: CGFloat, steps: Int = 72) -> [CGPoint] {
        (0 ..< steps).map { step in
            let angle = CGFloat(step) / CGFloat(steps) * 2 * .pi
            return CGPoint(x: center.x + cos(angle) * a, y: center.y + sin(angle) * b)
        }
    }
}
