import CoreGraphics
import WispCanvas
import WispCore

/// Marks that sit on the words that are said with them, see `WordAim`. This happens once, right before a mark is drawn.
extension DrawCommand {
    /// The words or the thing that it goes around or over, in pixels of its picture.
    var place: CGRect? {
        switch self {
        case let .circle(around, _, _), let .box(around, _, _), let .marker(around, _, _): return around
        default: return nil
        }
    }

    /// Whether other words may be meant than the ones it was sent for. Arrows, lines and numbers are about a place.
    var mayBeAimed: Bool { place != nil }

    /// The same mark on the words that are meant, or nil when it is right where it is.
    func aimed(at page: ReadPage, saying words: String) -> DrawCommand? {
        let aim = WordAim(page)
        switch self {
        case let .circle(around, label, screen):
            let better = aim.menu(for: around, saying: label + " " + words) ?? aim.text(for: around, saying: words, isHighlighter: false)
                ?? aim.neighbor(for: around, saying: label + " " + words)
            return better.map { .circle(around: $0, label: label, screen: screen) }
        case let .marker(over, label, screen):
            let better = aim.text(for: over, saying: words, isHighlighter: true) ?? aim.neighbor(for: over, saying: label + " " + words)
            return better.map { .marker(over: $0, label: label, screen: screen) }
        case let .box(around, label, screen): return aim.rows(for: around, saying: label + " " + words).map { .box(around: $0, label: label, screen: screen) }
        // While the companion is hidden, a mark stands where it would point.
        case let .point(at, label, screen):
            return aim.menu(for: at.spot, saying: label + " " + words).map { .point(at: CGPoint(x: $0.midX, y: $0.midY), label: label, screen: screen) }
        default: return nil
        }
    }
}

extension CGPoint {
    /// A small area around it.
    var spot: CGRect { CGRect(x: x - 2, y: y - 2, width: 4, height: 4) }
}
