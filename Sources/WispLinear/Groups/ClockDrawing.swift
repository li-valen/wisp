import CoreGraphics
import WispCanvas
import WispVisuals

/// The numbers modulo n around a clock. The numbers of one coset have one color and are joined by a shape, and all these shapes are the first one,
/// turned on by a step at a time. Next to it stands what is in each of them.
struct ClockDrawing: WrittenDrawing {
    private enum Metrics {
        static let radius: ClosedRange<CGFloat> = 74 ... 158
        static let token: ClosedRange<CGFloat> = 12.5 ... 15
        static let listGap: CGFloat = 40
        static let line: CGFloat = 27
        static let chip: CGFloat = 6
        static let chipGap: CGFloat = 12
        /// More than this many are written with dots.
        static let mostListed = 6
    }

    let size: CGSize
    private let count: Int
    private let cosets: [[Int]]
    private let list: [InkWords]
    private let radius: CGFloat
    private let token: CGFloat

    init(_ picture: GroupWord, count: Int, in box: CGSize) {
        self.count = count
        cosets = picture.cosets.map { $0.elements.map { $0.images[0] }.sorted() }
        list = cosets.enumerated().map { InkShelf.words(Self.text($1, number: $0), .label) }
        let listWidth = list.isEmpty ? 0 : (list.map(\.size.width).max() ?? 0) + Metrics.listGap + Metrics.chip * 2 + Metrics.chipGap
        let room = min(box.height, box.width - listWidth) / 2
        token = (.pi * (room - 14) / CGFloat(count) * 0.86).clamped(to: Metrics.token)
        // Two neighbours never touch.
        radius = max((room - token - 1).clamped(to: Metrics.radius), (token + 1.5) * CGFloat(count) / .pi)
        size = CGSize(width: (radius + token) * 2 + listWidth, height: max((radius + token) * 2, CGFloat(list.count) * Metrics.line))
    }

    private static func text(_ numbers: [Int], number: Int) -> String {
        let shown = numbers.count > Metrics.mostListed ? numbers.prefix(3).map(String.init) + ["\\dots", String(numbers[numbers.count - 1])] : numbers.map(String.init)
        return "$" + (number == 0 ? "H" : "\(number)+H") + "=\\{" + shown.joined(separator: ", ") + "\\}$"
    }

    func marks(around middle: CGPoint, _ figure: Figure, _ brush: Brush) -> [InkMark] {
        let center = CGPoint(x: middle.x - size.width / 2 + radius + token, y: middle.y)
        let ring = CGPath.disc(center, radius).copy(strokingWithWidth: 1.4, lineCap: .round, lineJoin: .round, miterLimit: 1)
        let shapes = cosets.indices.reversed().flatMap { shape($0, center, figure, brush) }
        return [.fill(ring, brush.theme.paper.mixed(with: brush.theme.ink, by: 0.27))] + shapes + numbers(center, figure, brush) + rows(middle, figure, brush)
    }

    /// How much of a coset is there. The first one is what one starts with, and each of the others comes after the one before it.
    private func part(of coset: Int, _ reach: Double) -> Double { coset == 0 ? 1 : Ease.smooth(reach * Double(cosets.count - 1) - Double(coset - 1)) }

    private func place(_ number: Double, _ center: CGPoint) -> CGPoint {
        let angle = CGFloat(number) / CGFloat(count) * 2 * .pi
        return CGPoint(x: center.x + radius * sin(angle), y: center.y - radius * cos(angle))
    }

    /// It turns out of the place of the one before.
    private func shape(_ coset: Int, _ center: CGPoint, _ figure: Figure, _ brush: Brush) -> [InkMark] {
        let part = part(of: coset, figure.reach)
        guard part > 0, cosets[coset].count > 1 else { return [] }
        let corners = cosets[coset].map { place(Double($0) - 1 + part, center) }
        let grip = StageStroke.Grip(weight: 2.4, wobble: 0.4, entry: 0.8, exit: 0.7)
        let marker = Hue.number(coset, brush.theme)
        guard corners.count > 2 else { return [.pen(.line(corners, grip, seed: "\(figure.id) \(coset)"), marker.ink)] }
        return [.fill(.ring(corners), marker.tint.opacity(0.13)), .pen(.loop(corners, grip, seed: "\(figure.id) \(coset)"), marker.ink)]
    }

    private func numbers(_ center: CGPoint, _ figure: Figure, _ brush: Brush) -> [InkMark] {
        (0 ..< count).flatMap { number -> [InkMark] in
            let coset = cosets.firstIndex { $0.contains(number) }
            let part = coset.map { part(of: $0, figure.reach) } ?? 1
            let tint = coset.map { Hue.number($0, brush.theme).tint } ?? brush.theme.apricot.tint
            let fill = brush.theme.card.mixed(with: tint, by: Ease.ramp(part, 0.75, 1))
            let words = InkShelf.words(String(number), .tick)
            return Token(words: words, fill: fill, ink: brush.theme.ink, radius: token, seed: "clock \(number)").marks(at: place(Double(number), center))
        }
    }

    private func rows(_ middle: CGPoint, _ figure: Figure, _ brush: Brush) -> [InkMark] {
        let left = middle.x - size.width / 2 + (radius + token) * 2 + Metrics.listGap
        let top = middle.y - Metrics.line * CGFloat(list.count - 1) / 2
        return list.enumerated().flatMap { index, words -> [InkMark] in
            let (y, marker) = (top + Metrics.line * CGFloat(index), Hue.number(index, brush.theme))
            let corner = CGPoint(x: left + Metrics.chip * 2 + Metrics.chipGap, y: y - words.size.height / 2)
            let part = part(of: index, figure.reach)
            return [.fill(.disc(CGPoint(x: left + Metrics.chip, y: y), Metrics.chip), marker.tint).faded(part), .words(words, at: corner, brush.theme.ink).faded(part)]
        }
    }
}
