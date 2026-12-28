import CoreGraphics
import WispCanvas
import WispVisuals

/// All products of a small group in squares. Every element has a color, so one sees at once whether it is the same on both sides of the diagonal, and
/// that each row has every element once.
struct ProductTable: WrittenDrawing {
    private enum Metrics {
        static let cell: ClosedRange<CGFloat> = 28 ... 54
        static let gap: CGFloat = 3
        static let corner: CGFloat = 6
        /// Between the elements at the edge and the products.
        static let air: CGFloat = 8
    }

    let size: CGSize
    private let group: FiniteGroup
    private let cell: CGFloat
    private let names: [InkWords]
    private let places: [Permutation: Int]

    init(_ group: FiniteGroup, in box: CGSize) {
        self.group = group
        let count = CGFloat(group.elements.count + 1)
        names = group.elements.map { InkShelf.words("$\(group.name($0))$", .label) }
        // The longest name has to fit. The whole table is made smaller where that takes too much room.
        cell = max(((min(box.width, box.height) - Metrics.air) / count).clamped(to: Metrics.cell), (names.map(\.size.width).max() ?? 0) + 8)
        size = CGSize(width: cell * count + Metrics.air, height: cell * count + Metrics.air)
        places = Dictionary(uniqueKeysWithValues: group.elements.enumerated().map { ($1, $0) })
    }

    /// What is first in the product stands on the left. The rows come one after the other.
    func marks(around middle: CGPoint, _ figure: Figure, _ brush: Brush) -> [InkMark] {
        let corner = CGPoint(x: middle.x - size.width / 2, y: middle.y - size.height / 2)
        func box(_ row: Int, _ column: Int) -> CGRect {
            func way(_ step: Int) -> CGFloat { CGFloat(step) * cell + (step > 0 ? Metrics.air : 0) }
            return CGRect(x: corner.x + way(column), y: corner.y + way(row), width: cell, height: cell).insetBy(dx: Metrics.gap / 2, dy: Metrics.gap / 2)
        }
        let edges = group.elements.indices.flatMap { index in square(index, box(0, index + 1), isEdge: true, brush) + square(index, box(index + 1, 0), isEdge: true, brush) }
        let products = group.elements.enumerated().flatMap { row, first -> [InkMark] in
            let part = Ease.smooth(figure.reach * Double(group.elements.count) - Double(row))
            guard part > 0 else { return [] }
            return group.elements.enumerated().flatMap { column, second in
                square(places[first.after(second)] ?? 0, box(row + 1, column + 1), isEdge: false, brush).map { $0.faded(part) }
            }
        }
        return edges + products
    }

    private func square(_ element: Int, _ box: CGRect, isEdge: Bool, _ brush: Brush) -> [InkMark] {
        let path = CGPath(roundedRect: box, cornerWidth: Metrics.corner, cornerHeight: Metrics.corner, transform: nil)
        let fill = isEdge ? brush.theme.card : brush.theme.card.mixed(with: color(element, brush.theme), by: 0.8)
        return [.fill(path, fill), names[element].mark(at: CGPoint(x: box.midX, y: box.midY), brush.theme.ink)]
    }

    /// An element and its negative have the same color, one of them pale.
    private func color(_ element: Int, _ theme: CanvasTheme) -> InkColor {
        guard group.kind == .quaternion else { return Hue.number(element, theme).tint }
        let tint = Hue.number(element / 2, theme).tint
        return element.isMultiple(of: 2) ? tint : tint.mixed(with: theme.paper, by: 0.55)
    }
}
