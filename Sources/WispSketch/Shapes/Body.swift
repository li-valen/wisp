import CoreGraphics
import Foundation
import WispCanvas
import WispVisuals

/// How much room a thing takes around its place, so that an arrow to it can stop at its edge.
struct Body {
    private enum Extent {
        case boxes([CGRect])
        case disc(CGFloat)
        case ring(CGPath)
    }

    /// Air between a thing and an arrow.
    private static let air: CGFloat = 7
    static let dotRadius: CGFloat = 5.5

    private let extent: Extent
    /// Above the place, for a loop that starts and ends here.
    let top: CGFloat

    /// Nil for what has no body, such as a number or a line.
    init?(_ figure: Figure, _ room: StageRoom) {
        guard let place = figure.form.place else { return nil }
        let middle = room.point(place)
        switch figure.form {
        case .dot: extent = .disc(Self.dotRadius + 4)
        case .text:
            let size = NameSpots(figure.label, room).size
            extent = .boxes([CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height).insetBy(dx: -Self.air, dy: -4)])
        case let .stamp(name, _, size, _): extent = .boxes(Self.boxes(name, figure.label, size * room.scale.height, room))
        case .polygon, .blob, .oval, .outline(_, true): extent = .ring(CGPath.ring(SketchShapes.ring(figure.form, room).map { CGPoint(x: $0.x - middle.x, y: $0.y - middle.y) }))
        default: return nil
        }
        top = switch extent {
        case let .boxes(boxes): -(boxes.first?.minY ?? 0)
        case let .disc(radius): radius
        case let .ring(path): -path.boundingBoxOfPath.minY + Self.air
        }
    }

    /// The drawing and the name under it.
    private static func boxes(_ name: String, _ label: String, _ height: CGFloat, _ room: StageRoom) -> [CGRect] {
        let size = StampInk.size(of: name, label: label, height: height)
        let drawing = CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height).insetBy(dx: -air, dy: -air)
        guard !label.isEmpty, StampInk.hasNameBelow(name) else { return [drawing] }
        let words = NameSpots(label, room).size
        return [drawing, CGRect(x: -words.width / 2 - 4, y: size.height / 2, width: words.width + 8, height: StampInk.nameGap + words.height + 3)]
    }

    /// Whether a point is clear of a thing that stands at `place`.
    func isClear(_ point: CGPoint, of place: CGPoint) -> Bool {
        let way = CGPoint(x: point.x - place.x, y: point.y - place.y)
        switch extent {
        case let .boxes(boxes): return !boxes.contains { $0.contains(way) }
        case let .disc(radius): return hypot(way.x, way.y) > radius
        case let .ring(path):
            let length = max(hypot(way.x, way.y), 0.001)
            // A point that is still inside when it goes back by the air is too close.
            let back = max(0, length - Self.air) / length
            return !path.contains(CGPoint(x: way.x * back, y: way.y * back))
        }
    }
}
