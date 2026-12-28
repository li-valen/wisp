import CoreGraphics
import Foundation
import WispCanvas

/// The ink of one note: the light line with its glow and the labels that all marks have, in a color that can be seen there. Whatever is another
/// picture is on paper.
struct ScreenInk {
    let plan: ScreenPlan
    let seed: String
    var tint: (CGRect) -> MarkTint = { _ in .coral }

    private static let corner: CGFloat = 12

    private let theme = CanvasTheme.light

    func layers(_ image: CGImage?) -> [ScreenSheet.Layer] {
        shape(image) + plan.tags.flatMap(tag).map(ScreenSheet.Layer.ink)
    }

    private func shape(_ image: CGImage?) -> [ScreenSheet.Layer] {
        let target = plan.target
        switch plan.shape {
        case .spotlight:
            // Just outside of where the light ends, and dark is all that is around it.
            return glowing([Dimming.edge(of: target, wider: 2.6)], MarkLook.thinWeight, .coral, wobble: 0)
        case let .bracket(route): return glowing([route], MarkLook.weight, isClosed: false)
        case let .zoom(slip): return cone(slip) + glowing([ring(target, 7)], MarkLook.thinWeight) + print(image, slip)
        case let .before(slip): return glowing([ring(target, 9)], MarkLook.thinWeight) + print(image, slip) + arrow(from: slip, to: target)
        case let .split(x): return split(image, at: x)
        case let .after(slip, words):
            let paper = self.slip(slip, corner: Self.corner) + [.words(words, at: CGPoint(x: slip.minX + 14, y: slip.minY + 11), theme.ink)]
            return glowing([ring(target.insetBy(dx: -4, dy: -3), 8)], MarkLook.thinWeight) + arrow(from: target, to: slip) + paper.map(ScreenSheet.Layer.ink)
        }
    }

    // MARK: - Pieces

    private func ring(_ frame: CGRect, _ corner: CGFloat) -> [CGPoint] {
        let spots = Route.box(frame.minX, frame.minY, frame.width, frame.height, min(corner, frame.width / 2, frame.height / 2))
        return spots.map { CGPoint(x: $0.x, y: $0.y) }
    }

    /// All glow first and all lines last, so that lines that meet become one.
    private func glowing(_ routes: [[CGPoint]], _ weight: CGFloat, _ tint: MarkTint? = nil, isClosed: Bool = true, wobble: CGFloat = 0.7) -> [ScreenSheet.Layer] {
        let tint = tint ?? self.tint(routes.map { CGPath.ring($0).boundingBoxOfPath }.reduce(.null) { $0.union($1) })
        return MarkLook.layers(tint).flatMap { extra, strength in
            routes.map { route -> ScreenSheet.Layer in
                let grip = StageStroke.Grip(weight: weight + extra, wobble: wobble, entry: 0.6, exit: 0.5, taper: 14)
                return .ink(.pen(isClosed ? .loop(route, grip, seed: seed) : .line(route, grip, seed: seed), tint.ink.opacity(strength)))
            }
        }
    }

    /// A slip of paper with a rim, a shadow and an outline in ink.
    private func slip(_ frame: CGRect, corner: CGFloat, weight: CGFloat = 1.8) -> [InkMark] {
        let route = ring(frame, corner)
        let grip = StageStroke.Grip(weight: weight, wobble: 0.8, entry: 0.7, exit: 0.5)
        let shadow = CGPath.ring(route.map { CGPoint(x: $0.x + 2, y: $0.y + 3) })
        return [
            .pen(.loop(route, StageStroke.Grip(weight: weight + 4, wobble: 0.8, entry: 1, exit: 1), seed: seed), theme.paper),
            InkMark.fill(shadow, theme.ink).faded(0.45), .fill(CGPath.ring(route), theme.paper), .pen(.loop(route, grip, seed: seed), theme.ink),
        ]
    }

    /// A picture on a slip, like a print with a border.
    private func print(_ image: CGImage?, _ frame: CGRect) -> [ScreenSheet.Layer] {
        let picture = image.map { [ScreenSheet.Layer.picture($0, frame, corner: Self.corner - 3)] } ?? []
        let line = InkMark.pen(.loop(ring(frame, Self.corner - 3), StageStroke.Grip(weight: 1, wobble: 0.5), seed: seed + " print"), theme.ink)
        return slip(frame.insetBy(dx: -5, dy: -5), corner: Self.corner).map(ScreenSheet.Layer.ink) + picture + [.ink(line)]
    }

    /// The light that widens from the small area to the large one, between the two sides that face each other.
    private func cone(_ slip: CGRect) -> [ScreenSheet.Layer] {
        let target = plan.target.insetBy(dx: -3, dy: -3)
        let isAside = slip.minX >= target.maxX || slip.maxX <= target.minX
        let sides: [[CGPoint]] = if isAside {
            [(target.minY + 4, slip.minY + 6), (target.maxY - 4, slip.maxY - 6)].map { near, far in
                let isRight = slip.minX >= target.maxX
                return [CGPoint(x: isRight ? target.maxX : target.minX, y: near), CGPoint(x: isRight ? slip.minX : slip.maxX, y: far)]
            }
        } else {
            [(target.minX + 4, slip.minX + 6), (target.maxX - 4, slip.maxX - 6)].map { near, far in
                let isBelow = slip.minY >= target.maxY
                return [CGPoint(x: near, y: isBelow ? target.maxY : target.minY), CGPoint(x: far, y: isBelow ? slip.minY : slip.maxY)]
            }
        }
        let light = InkMark.fill(CGPath.ring(sides[0] + sides[1].reversed()), theme.paper).faded(0.6)
        return [.ink(light)] + sides.enumerated().map { index, side in
            .ink(InkMark.pen(.line(side, StageStroke.Grip(weight: 1.6, wobble: 0.5), seed: "\(seed) side \(index)"), theme.ink))
        }
    }

    /// The earlier picture over the left part, and a line where the two meet.
    private func split(_ image: CGImage?, at x: CGFloat) -> [ScreenSheet.Layer] {
        let target = plan.target
        let part = (x - target.minX) / max(target.width, 1)
        let left = image.flatMap { $0.cropping(to: CGRect(x: 0, y: 0, width: CGFloat($0.width) * part, height: CGFloat($0.height))) }
        let frame = CGRect(x: target.minX, y: target.minY, width: x - target.minX, height: target.height)
        return (left.map { [.picture($0, frame, corner: 0)] } ?? [])
            + glowing([[CGPoint(x: x, y: target.minY), CGPoint(x: x, y: target.maxY)]], MarkLook.weight, isClosed: false)
    }

    private func arrow(from: CGRect, to: CGRect) -> [ScreenSheet.Layer] {
        let route = Self.way(from: from.insetBy(dx: -12, dy: -12), to: to.insetBy(dx: -12, dy: -12))
        guard let tip = route.last, route.count > 8 else { return [] }
        let head = StageStroke.head(at: tip, from: route[route.count - 6], length: 13).map(\.course).compactMap { course in
            course.last.map { [tip, $0] }
        }
        return glowing([route] + head, 2.8, isClosed: false)
    }

    private func tag(_ tag: ScreenPlan.Tag) -> [InkMark] {
        let tint = tint(tag.frame)
        return MarkLook.labelLayers(tint).map { extra, strength in
            let frame = tag.frame.insetBy(dx: -extra, dy: -extra), corner = min(MarkLook.labelRadius + extra, frame.height / 2)
            return .fill(CGPath(roundedRect: frame, cornerWidth: corner, cornerHeight: corner, transform: nil), tint.ink.opacity(strength))
        } + [.words(tag.words, at: CGPoint(x: tag.frame.minX + ScreenPlan.pad.width, y: tag.frame.minY + ScreenPlan.pad.height), tint.words)]
    }

    // MARK: - Lines between frames

    /// The part of a slightly bowed line between two middles that is outside of both frames.
    private static func way(from first: CGRect, to last: CGRect) -> [CGPoint] {
        let (start, end) = (CGPoint(x: first.midX, y: first.midY), CGPoint(x: last.midX, y: last.midY))
        let length = max(hypot(end.x - start.x, end.y - start.y), 0.001)
        let gap = max(0, max(last.minX - first.maxX, first.minX - last.maxX), max(last.minY - first.maxY, first.minY - last.maxY))
        let bow = min(gap * 0.12, 14)
        let side = CGVector(dx: (end.y - start.y) / length * bow, dy: -(end.x - start.x) / length * bow)
        return (0 ... 200).map { step -> CGPoint in
            let part = CGFloat(step) / 200, lift = sin(part * .pi)
            return CGPoint(x: start.x + (end.x - start.x) * part + side.dx * lift, y: start.y + (end.y - start.y) * part + side.dy * lift)
        }.filter { !first.contains($0) && !last.contains($0) }
    }
}
