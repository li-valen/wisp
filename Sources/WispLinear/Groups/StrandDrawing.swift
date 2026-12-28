import CoreGraphics
import WispCanvas
import WispVisuals

/// A permutation as ribbons from where each number starts to where it goes. Those of one cycle have one color. A product of cycles that share
/// numbers is done one after the other, from the top down, and there each number has a color, so that one can follow it all the way.
struct StrandDrawing: WrittenDrawing {
    private enum Metrics {
        static let gap: ClosedRange<CGFloat> = 48 ... 92
        static let step: ClosedRange<CGFloat> = 62 ... 210
        static let ribbon: CGFloat = 7
        /// Paper on both sides of a ribbon, so that one sees which of two is on top.
        static let casing: CGFloat = 3
        static let seat: CGFloat = 2.6
        static let seatNumber: CGFloat = 26
        static let factorGap: CGFloat = 26
        static let samples = 40
    }

    let size: CGSize
    private let steps: [Permutation]
    /// For each number its places from the top to the bottom.
    private let ways: [[Int]]
    /// By its cycle or by itself. Nil for a number that nothing moves.
    private let colors: [Int?]
    private let gap: CGFloat
    private let step: CGFloat
    private let factorWidth: CGFloat

    init(_ word: CycleWord, in box: CGSize) {
        steps = word.steps
        let (count, cycles) = (word.count, word.product.cycles)
        ways = (0 ..< count).map { number in word.steps.reduce(into: [number]) { $0.append($1.images[$0[$0.count - 1]]) } }
        let moved = Set(word.factors.flatMap { $0.cycles.flatMap { $0 } }).sorted()
        colors = (0 ..< count).map { number in word.steps.count > 1 ? moved.firstIndex(of: number) : cycles.firstIndex { $0.contains(number) } }
        let widest = word.steps.count > 1 ? word.steps.map { InkShelf.words($0.name, .tick).size.width }.max() ?? 0 : 0
        factorWidth = widest > 0 ? widest + Metrics.factorGap : 0
        gap = ((box.width - factorWidth * 2 - Token.radius * 2) / CGFloat(max(count - 1, 1))).clamped(to: Metrics.gap)
        let ends = Token.radius * 2 + Metrics.seatNumber
        step = ((box.height - ends) / CGFloat(word.steps.count)).clamped(to: Metrics.step)
        size = CGSize(width: gap * CGFloat(count - 1) + Token.radius * 2 + factorWidth * 2, height: step * CGFloat(word.steps.count) + ends)
    }

    func marks(around middle: CGPoint, _ figure: Figure, _ brush: Brush) -> [InkMark] {
        let top = CGPoint(x: middle.x - gap * CGFloat(ways.count - 1) / 2, y: middle.y - size.height / 2 + Token.radius)
        let done = figure.reach * Double(steps.count)
        // Those that stay lie below all others.
        let order = ways.indices.sorted { (colors[$0] == nil ? 0 : 1, $0) < (colors[$1] == nil ? 0 : 1, $1) }
        return seats(top, brush) + order.flatMap { ribbon($0, top, done, figure, brush) } + order.flatMap { tokens($0, top, done, figure, brush) }
    }

    private func place(_ top: CGPoint, _ column: CGFloat, _ row: Double) -> CGPoint { CGPoint(x: top.x + gap * column, y: top.y + step * CGFloat(row)) }

    /// Where a number is after some of the steps.
    private func place(of number: Int, _ top: CGPoint, after done: Double) -> CGPoint {
        let row = min(Int(done), steps.count - 1)
        let part = Ease.smooth((done - Double(row)).clamped(to: 0 ... 1))
        let (from, to) = (CGFloat(ways[number][row]), CGFloat(ways[number][row + 1]))
        return place(top, from + (to - from) * CGFloat(part), done)
    }

    private func ribbon(_ number: Int, _ top: CGPoint, _ done: Double, _ figure: Figure, _ brush: Brush) -> [InkMark] {
        guard done > 0.01 else { return [] }
        let count = Metrics.samples * steps.count
        let route = (0 ... count).map { place(of: number, top, after: done * Double($0) / Double(count)) }
        func stroke(_ weight: CGFloat) -> StageStroke { .line(route, StageStroke.Grip(weight: weight, wobble: 0.3, entry: 1, exit: 1), seed: "\(figure.id) \(number)") }
        guard let color = colors[number] else { return [.pen(stroke(2), brush.theme.hairline)] }
        return [.pen(stroke(Metrics.ribbon + Metrics.casing * 2), brush.theme.paper), .pen(stroke(Metrics.ribbon), Hue.number(color, brush.theme).tint)]
    }

    private func tokens(_ number: Int, _ top: CGPoint, _ done: Double, _ figure: Figure, _ brush: Brush) -> [InkMark] {
        let fill = colors[number].map { Hue.number($0, brush.theme).tint } ?? brush.theme.card
        let token = Token(words: InkShelf.words(String(number + 1), .strong), fill: fill, ink: brush.theme.ink, seed: "token \(number)")
        let walking = done > 0.01 ? token.marks(at: place(of: number, top, after: done)) : []
        return token.marks(at: place(top, CGFloat(number), 0)) + walking
    }

    /// The places at the bottom with their numbers, the ones on the way as dots, and what is done in each step.
    private func seats(_ top: CGPoint, _ brush: Brush) -> [InkMark] {
        let path = CGMutablePath()
        for row in 1 ... steps.count { for column in ways.indices { path.addPath(.disc(place(top, CGFloat(column), Double(row)), Metrics.seat)) } }
        let bottom = Double(steps.count)
        let numbers = ways.indices.map { column -> InkMark in
            let seat = place(top, CGFloat(column), bottom)
            return InkShelf.words(String(column + 1), .tick).mark(at: CGPoint(x: seat.x, y: seat.y + Token.radius + 13), brush.theme.softInk)
        }
        guard steps.count > 1 else { return [.fill(path, brush.theme.hairline)] + numbers }
        let right = top.x + gap * CGFloat(ways.count - 1) + Token.radius + Metrics.factorGap / 2 + 4
        let names = steps.enumerated().map { index, step -> InkMark in
            let words = InkShelf.words(step.name, .tick)
            return .words(words, at: CGPoint(x: right, y: top.y + self.step * (CGFloat(index) + 0.5) - words.size.height / 2), brush.theme.softInk)
        }
        return [.fill(path, brush.theme.hairline)] + numbers + names
    }
}

extension CGFloat {
    func clamped(to range: ClosedRange<CGFloat>) -> CGFloat { Swift.min(Swift.max(self, range.lowerBound), range.upperBound) }
}
