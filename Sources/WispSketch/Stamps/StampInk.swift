import CoreGraphics
import Foundation
import WispCanvas
import WispVisuals

/// Lays a stamp on the paper: at its place, in its size, in the colors of its figure.
struct StampInk {
    let figure: Figure
    let brush: Brush
    let accent: Tint

    private enum Pen {
        /// For one point of height.
        static let share: CGFloat = 0.022
        static let weights: ClosedRange<CGFloat> = 1.35 ... 3
        static let wobble: CGFloat = 1.1
        /// Details come in over this many points, so that a stamp that grows never jumps.
        static let fade: CGFloat = 8
        static let shade = 0.13
        static let faint = 0.42
        /// The strength of the color in a dashed one, which is not really there.
        static let ghost = 0.22
    }

    init(_ figure: Figure, _ brush: Brush, accent: Tint) {
        (self.figure, self.brush) = (figure, brush)
        self.accent = figure.tint == .ink ? accent : figure.tint
    }

    /// `height` is in points, and `angle` runs counterclockwise.
    func marks(_ stamp: Stamp, at middle: CGPoint, height: CGFloat, angle: Double) -> [InkMark] {
        let scale = height / Stamp.height
        let place = CGAffineTransform(translationX: middle.x, y: middle.y).rotated(by: -angle).scaledBy(x: scale, y: scale)
            .translatedBy(x: -stamp.width / 2, y: -Stamp.height / 2)
        let half = hypot(stamp.width, Stamp.height) / 2 * scale
        let isWhole = brush.room.reach.contains(CGRect(x: middle.x - half, y: middle.y - half, width: half * 2, height: half * 2))
        return stamp.parts.enumerated().flatMap { index, part -> [InkMark] in
            let presence = part.least == 0 ? 1 : max(0, min(1, (height - part.least) / Pen.fade))
            guard presence > 0 else { return [] }
            let marks = self.marks(part, "\(figure.id) \(index)", place, height, isWhole: isWhole)
            return presence < 1 ? marks.map { $0.faded(presence) } : marks
        }
    }

    // MARK: - One part

    private func marks(_ part: Stamp.Part, _ seed: String, _ place: CGAffineTransform, _ height: CGFloat, isWhole: Bool) -> [InkMark] {
        let points = part.route.map { CGPoint(x: $0.x, y: $0.y).applying(place) }
        return fills(part, points, place, isWhole: isWhole) + lines(part, points, seed, height, isWhole: isWhole)
    }

    private func fills(_ part: Stamp.Part, _ points: [CGPoint], _ place: CGAffineTransform, isWhole: Bool) -> [InkMark] {
        guard let fill = part.fill else { return [] }
        var place = place
        let color = color(fill)
        let strength = figure.reach * (figure.isDashed ? Pen.ghost : 1)
        guard isWhole else {
            let ring = brush.room.visible(ring: points)
            return ring.count > 2 ? [InkMark.fill(CGPath.ring(ring), color).faded(strength)] : []
        }
        let layers = [(part.path, color), (part.shade, color.mixed(with: brush.theme.ink, by: Pen.shade))]
        return layers.compactMap { path, color in path?.copy(using: &place).map { InkMark.fill($0, color).faded(strength) } }
    }

    private func lines(_ part: Stamp.Part, _ points: [CGPoint], _ seed: String, _ height: CGFloat, isWhole: Bool) -> [InkMark] {
        guard part.weight > 0 else { return [] }
        let weight = max(Pen.weights.lowerBound, min(Pen.weights.upperBound, height * Pen.share)) * part.weight
        let ink = color(part.ink)
        let grip = StageStroke.Grip(weight: weight, wobble: Pen.wobble, entry: 0.75, exit: 0.65, taper: 8)
        if figure.isDashed {
            let route = part.isClosed ? points + points.prefix(1) : points
            let dashes = brush.room.visible(route).flatMap { StageStroke.dashes($0, grip, on: 5, off: 4.5, seed: seed) }
            return dashes.prefix(Int((Double(dashes.count) * figure.reach).rounded(.up))).map { .pen($0, ink) }
        }
        if part.isClosed, isWhole { return [.pen(.loop(points, grip, seed: seed), ink, upTo: figure.reach)] }
        let routes = isWhole ? [points] : brush.room.visible(part.isClosed ? points + points.prefix(1) : points)
        return routes.map { .pen(.line($0, grip, seed: seed), ink, upTo: figure.reach) }
    }

    private func color(_ color: Stamp.Color) -> InkColor {
        let theme = brush.theme
        let full: InkColor
        switch color {
        case .accent: full = brush.marker(accent).tint
        case let .tint(tint): full = tint == .ink ? theme.ink : brush.marker(tint).tint
        case .card: full = theme.card
        case .paper: full = theme.paper
        case .ink: full = theme.ink
        }
        return figure.isFaint ? theme.paper.mixed(with: full, by: Pen.faint) : full
    }
}

// MARK: - By name

extension StampInk {
    /// Between a drawing and its name.
    static let nameGap: CGFloat = 5
    /// Of the card of an unknown one.
    private static let corner: CGFloat = 9

    static func marks(_ name: String, _ figure: Figure, _ brush: Brush, at spot: Spot, size: Double, angle: Double) -> [InkMark] {
        let (middle, height) = (brush.room.point(spot), size * brush.room.scale.height)
        guard height > 2 else { return [] }
        if let way = Brace.ways[name] {
            let route = Brace.route(at: middle, length: height, way: way)
            return brush.room.visible(route).flatMap { brush.line($0, figure, StageStroke.Grip(weight: 2.4, wobble: 0.4)) }
        }
        if let stamp = StampBook.stamp(named: name) {
            return StampInk(figure, brush, accent: stamp.accent).marks(stamp, at: middle, height: height, angle: angle)
        }
        return card(name, figure, brush, at: middle, angle: angle)
    }

    /// A card with the word on it, for whatever has no drawing. When it has a name, that stands there instead. It is as large as its words need and not as
    /// large as it was asked to be, or an empty box would be the largest thing on the picture.
    private static func card(_ name: String, _ figure: Figure, _ brush: Brush, at middle: CGPoint, angle: Double) -> [InkMark] {
        let size = size(of: name, label: figure.label, height: 0)
        let scale = Stamp.height / size.height, color = figure.tint == .ink ? Tint.apricot : figure.tint
        let shape = Route.box(2, 2, size.width * scale - 4, 96, corner * scale)
        let card = StampInk(figure, brush, accent: color).marks(Stamp(size.width * scale, color, [.shape(shape, .card)]), at: middle, height: size.height, angle: angle)
        let tint = brush.marker(color).tint.opacity(figure.isDashed ? 0 : 0.5 * figure.reach)
        let frame = CGRect(x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width, height: size.height).insetBy(dx: 2, dy: 2)
        let wash = angle == 0 && brush.room.reach.contains(frame) ? [InkMark.fill(CGPath(roundedRect: frame, cornerWidth: corner, cornerHeight: corner, transform: nil), tint)] : []
        guard figure.label.isEmpty else { return card + wash }
        let words = StageLabel.words(name, on: figure.form, in: brush.room.kind)
        return card + wash + [.words(words, at: CGPoint(x: middle.x - words.size.width / 2, y: middle.y - words.size.height / 2), brush.nameInk(figure)).faded(figure.reach)]
    }

    // MARK: - How large it is

    /// In points. One without a drawing is as large as its words.
    static func size(of name: String, label: String, height: CGFloat) -> CGSize {
        if let way = Brace.ways[name] { return way.dx == 0 ? CGSize(width: height, height: Brace.depth) : CGSize(width: Brace.depth, height: height) }
        if let stamp = StampBook.stamp(named: name) { return CGSize(width: stamp.width / Stamp.height * height, height: height) }
        let words = StageLabel.size(label.isEmpty ? name : label, on: .stamp(name, .origin, size: 1, angle: 0), in: .sketch)
        return CGSize(width: words.width + 24, height: words.height + 18)
    }

    static func hasNameBelow(_ name: String) -> Bool { Brace.ways[name] == nil && StampBook.stamp(named: name) != nil }

    /// `drop` is how much lower the name stands because of a larger stamp beside this one.
    static func nameSpots(_ name: String, at middle: CGPoint, height: CGFloat, drop: CGFloat, _ names: NameSpots) -> [Spot] {
        if let way = Brace.ways[name] {
            let tip = Brace.tip(at: middle, length: height, way: way), back = CGVector(dx: -way.dx, dy: -way.dy)
            return names.centered(at: [names.beside(tip, toward: way), names.beside(tip, toward: back, air: Brace.depth + 5)], of: middle)
        }
        guard hasNameBelow(name) else { return names.centered(at: [middle], of: middle) }
        let size = size(of: name, label: "", height: height)
        let (below, above) = (middle.y + size.height / 2 + nameGap + names.size.height / 2, middle.y - size.height / 2 - nameGap - names.size.height / 2)
        let aside = size.width / 2 + nameGap + names.size.width / 2
        return names.centered(at: [
            CGPoint(x: middle.x, y: below + drop), CGPoint(x: middle.x, y: above), CGPoint(x: middle.x + aside, y: middle.y), CGPoint(x: middle.x - aside, y: middle.y),
        ], of: middle)
    }
}

extension CGPath {
    static func ring(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points)
        path.closeSubpath()
        return path
    }
}
