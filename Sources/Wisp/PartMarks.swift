import CoreGraphics
import LiveWatchCore
import WispCanvas
import WispVisuals

extension ScreenNote {
    func onWholeScreen(_ parts: [Int: PartOrigin]) -> ScreenNote {
        guard let part = parts[screen] else { return self }
        return moved(by: CGVector(dx: CGFloat(part.x), dy: CGFloat(part.y)), onto: part.screen)
    }
}

extension DrawCommand {
    /// Claude may have got only a part of a screen, which has a number of its own. What it marks there belongs on the whole
    /// screen, that much further right and down. Anything else stays as it is.
    func onWholeScreen(_ parts: [Int: PartOrigin]) -> DrawCommand {
        guard let number = screen, let part = parts[number] else { return self }
        let (x, y, screen) = (CGFloat(part.x), CGFloat(part.y), part.screen)
        let moved = { (point: CGPoint) in CGPoint(x: point.x + x, y: point.y + y) }
        switch self {
        case let .point(at, label, _): return .point(at: moved(at), label: label, screen: screen)
        case let .circle(area, label, _): return .circle(around: area.offsetBy(dx: x, dy: y), label: label, screen: screen)
        case let .box(area, label, _): return .box(around: area.offsetBy(dx: x, dy: y), label: label, screen: screen)
        case let .arrow(from, to, label, _): return .arrow(from: moved(from), to: moved(to), label: label, screen: screen)
        case let .underline(at, width, label, _):
            return .underline(at: moved(at), width: width, label: label, screen: screen)
        case let .step(number, at, label, _): return .step(number: number, at: moved(at), label: label, screen: screen)
        case let .pen(places, label, _): return .pen(through: places.map(moved), label: label, screen: screen)
        case let .marker(area, label, _): return .marker(over: area.offsetBy(dx: x, dy: y), label: label, screen: screen)
        case .board, .node, .edge, .group, .bar, .dot, .axis, .col, .item, .focus, .clear: return self
        }
    }
}
