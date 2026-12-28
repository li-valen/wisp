import CoreGraphics
import Foundation
import WispCanvas
import WispVisuals

/// How much room a thing takes around its place, so that an arrow to it can stop at its edge.
struct Body {
    /// Air between a thing and an arrow.
    private static let air: CGFloat = 8
    static let dotRadius: CGFloat = 5.5

    /// Its outline, measured from its place.
    private let outline: CGPath
    private let air: CGFloat
    /// Its name, where that stands under it.
    private let name: CGRect?

    /// Nil for what has no body, such as a number or a line.
    init?(_ figure: Figure, _ room: StageRoom, _ plan: SketchPlan) {
        guard let place = figure.form.place else { return nil }
        let middle = room.point(place)
        if let frame = plan.drawn(figure, room) {
            (outline, air, name) = (Self.box(frame.size), Self.air, nil)
            return
        }
        switch figure.form {
        case .dot: (outline, air, name) = (Self.box(CGSize(width: Self.dotRadius * 2, height: Self.dotRadius * 2), corner: Self.dotRadius), 4, nil)
        case .text: (outline, air, name) = (Self.box(NameSpots(figure.label, on: figure.form, room).size), Self.air, nil)
        case let .stamp(stamp, _, size, _):
            let height = size * room.scale.height
            (outline, air, name) = (Self.outline(of: stamp, figure.label, height), Self.air, Self.name(under: stamp, figure, height, plan.drop(figure.id, room), room))
        case .polygon, .blob, .oval, .outline(_, true):
            let ring = SketchShapes.ring(figure.form, room).map { CGPoint(x: $0.x - middle.x, y: $0.y - middle.y) }
            (outline, air, name) = (CGPath.ring(ring), Self.air, nil)
        default: return nil
        }
    }

    /// The middle of what is drawn, which is where arrows to it are heading.
    static func middle(of figure: Figure, _ room: StageRoom, _ plan: SketchPlan) -> CGPoint? {
        plan.drawn(figure, room).map { CGPoint(x: $0.midX, y: $0.midY) } ?? figure.form.place.map(room.point)
    }

    /// All of it with its name, measured from its place.
    var frame: CGRect { name.map { outline.boundingBoxOfPath.union($0) } ?? outline.boundingBoxOfPath }

    /// Where a loop that starts and ends here can sit, above the place.
    var top: CGFloat { -outline.boundingBoxOfPath.minY + air }

    /// Whether a point is clear of a thing that stands at `place`.
    func isClear(_ point: CGPoint, of place: CGPoint) -> Bool {
        let way = CGPoint(x: point.x - place.x, y: point.y - place.y)
        if let name, name.contains(way) { return false }
        // A point that is inside when it goes back by the air is too close.
        let length = max(hypot(way.x, way.y), 0.001), back = max(0, length - air) / length
        return !outline.contains(CGPoint(x: way.x * back, y: way.y * back))
    }

    private static func box(_ size: CGSize, corner: CGFloat = 4) -> CGPath {
        NodeShape.rounded(radius: corner).path(in: CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height))
    }

    private static func outline(of name: String, _ label: String, _ height: CGFloat) -> CGPath {
        guard let stamp = StampBook.stamp(named: name) else { return box(StampInk.size(of: name, label: label, height: height)) }
        let scale = height / Stamp.height
        return CGPath.ring(stamp.hull.map { CGPoint(x: ($0.x - stamp.width / 2) * scale, y: ($0.y - Stamp.height / 2) * scale) })
    }

    private static func name(under stamp: String, _ figure: Figure, _ height: CGFloat, _ drop: CGFloat, _ room: StageRoom) -> CGRect? {
        guard !figure.label.isEmpty, StampInk.hasNameBelow(stamp) else { return nil }
        let words = NameSpots(figure.label, on: figure.form, room).size
        return CGRect(x: -words.width / 2 - 6, y: height / 2, width: words.width + 12, height: drop + StampInk.nameGap + words.height + 4)
    }
}
