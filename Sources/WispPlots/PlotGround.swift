import CoreGraphics
import WispCanvas
import WispVisuals

/// The axes of a plot with their numbers, and a dot of the paper where two round numbers meet, so that a place can be read off.
///
/// It depends on the room and the names of the axes alone.
struct PlotGround {
    private enum Metrics {
        static let axis = StageStroke.Grip(weight: 1.7, wobble: 0.5, entry: 0.8, exit: 0.9)
        static let tick = StageStroke.Grip(weight: 1.4, wobble: 0, entry: 1, exit: 0.85)
        static let head: CGFloat = 9
        static let tickLength: CGFloat = 3.5
        static let numberGap: CGFloat = 5
        /// Numbers end this far from the edge of the sheet.
        static let margin: CGFloat = 8
        /// No tick stands closer to an arrowhead or to the corner of two axes, or right on the other end of an axis.
        static let clear: CGFloat = 13, end: CGFloat = 5
        static let dot: CGFloat = 1
        static let dotInk = 0.3
        static let nameWidth: CGFloat = 230
    }

    /// A number or a name with its place.
    private struct Placed {
        let words: InkWords
        let frame: CGRect
        /// Where a number can be as well, when a curve runs through it.
        var elsewhere: [CGPoint] = []

        init(_ words: InkWords, x: CGFloat, y: CGFloat) { (self.words, frame) = (words, CGRect(origin: CGPoint(x: x, y: y), size: words.size)) }

        /// On the other side of its axis, and then on both sides a little further out along it.
        func movable(across: CGFloat, outward way: CGVector) -> Placed {
            var next = self
            let (here, there) = (frame.origin, way.dx == 0 ? CGPoint(x: across, y: frame.minY) : CGPoint(x: frame.minX, y: across))
            let step = way.dx == 0 ? frame.height / 2 + 4 : frame.width / 2 + 6
            next.elsewhere = [there] + [here, there].map { CGPoint(x: $0.x + way.dx * step, y: $0.y + way.dy * step) }
            return next
        }
    }

    private let brush: Brush
    private let across: AxisTicks, up: AxisTicks
    /// Where the two axes cross. An axis whose zero cannot be seen runs along the edge.
    private let corner: CGPoint
    private let zero: CGPoint

    private var area: CGRect { brush.room.area }

    init(_ brush: Brush) {
        self.brush = brush
        let room = brush.room
        across = AxisTicks(room.x, length: room.area.width, isUpright: false, asked: room.view.x)
        up = AxisTicks(room.y, length: room.area.height, isUpright: true, asked: room.view.y)
        zero = room.point(.origin)
        corner = CGPoint(x: room.x.contains(0) ? zero.x : room.area.minX, y: room.y.contains(0) ? zero.y : room.area.maxY)
    }

    var marks: [InkMark] {
        let names = names
        func isClear(_ number: Placed) -> Bool { !names.contains { $0.frame.insetBy(dx: -6, dy: -2).intersects(number.frame) } }
        let words = names.map { ($0, brush.theme.ink) } + (numbersAcross + numbersUp + origin).filter(isClear).map { ($0, brush.theme.softInk) }
        return [dots] + axes + ticks + words.map { .words($0.0.words, at: $0.0.frame.origin, $0.1, or: $0.0.elsewhere) }
    }

    // MARK: - Lines

    private var axes: [InkMark] {
        let ends = [
            ("x axis", CGPoint(x: area.minX, y: corner.y), CGPoint(x: area.maxX, y: corner.y)),
            ("y axis", CGPoint(x: corner.x, y: area.maxY), CGPoint(x: corner.x, y: area.minY)),
        ]
        return ends.flatMap { seed, from, to -> [InkMark] in
            let head = StageStroke.head(at: to, from: from, length: Metrics.head, StageStroke.Grip(weight: 1.7, wobble: 0, exit: 0.6, taper: 5))
            return ([StageStroke.line([from, to], Metrics.axis, seed: seed)] + head).map { .pen($0, brush.theme.softInk) }
        }
    }

    /// The places of the round numbers on the axes, without those that would stand in the way of something.
    private var placesAcross: [(tick: AxisTicks.Tick, x: CGFloat)] {
        across.ticks.map { ($0, brush.room.point(Spot($0.value, 0)).x) }
            .filter { abs($0.x - corner.x) > Metrics.clear && $0.x < area.maxX - Metrics.clear && $0.x > area.minX + Metrics.end }
    }

    private var placesUp: [(tick: AxisTicks.Tick, y: CGFloat)] {
        up.ticks.map { ($0, brush.room.point(Spot(0, $0.value)).y) }
            .filter { abs($0.y - corner.y) > Metrics.clear && $0.y > area.minY + Metrics.clear && $0.y < area.maxY - Metrics.end }
    }

    private var ticks: [InkMark] {
        let half = Metrics.tickLength
        let ends = placesAcross.map { [CGPoint(x: $0.x, y: corner.y - half), CGPoint(x: $0.x, y: corner.y + half)] }
            + placesUp.map { [CGPoint(x: corner.x - half, y: $0.y), CGPoint(x: corner.x + half, y: $0.y)] }
        return ends.map { .pen(.line($0, Metrics.tick, seed: "tick"), brush.theme.softInk) }
    }

    private var dots: InkMark {
        let path = CGMutablePath()
        let columns = across.ticks.map { brush.room.point(Spot($0.value, 0)).x }.filter { abs($0 - corner.x) > 1 }
        let rows = up.ticks.map { brush.room.point(Spot(0, $0.value)).y }.filter { abs($0 - corner.y) > 1 }
        for x in columns {
            for y in rows { path.addPath(CurveInk.disc(CGPoint(x: x, y: y), Metrics.dot)) }
        }
        return .fill(path, brush.theme.paper.mixed(with: brush.theme.ink, by: Metrics.dotInk))
    }

    // MARK: - Numbers

    /// Under the axis, or over it when it runs along the bottom.
    private var isUnder: Bool {
        let height = across.ticks.map(\.words.size.height).max() ?? 0
        return corner.y + Metrics.numberGap + height <= brush.room.page.area.maxY + 5
    }

    /// Left of the axis, or right of it when that would leave the sheet.
    private var isLeft: Bool {
        let width = placesUp.map(\.tick.words.size.width).max() ?? 0
        return corner.x - Metrics.numberGap - Metrics.tickLength - width >= Metrics.margin
    }

    private func top(_ words: InkWords) -> CGFloat { isUnder ? corner.y + Metrics.numberGap : corner.y - Metrics.numberGap - words.size.height }

    private var numbersAcross: [Placed] {
        placesAcross.compactMap { tick, x in
            let words = tick.words
            let left = x - words.size.width / 2
            guard left >= Metrics.margin, left + words.size.width <= brush.room.page.size.width - Metrics.margin else { return nil }
            let other = isUnder ? corner.y - Metrics.numberGap - words.size.height : corner.y + Metrics.numberGap
            return Placed(words, x: left, y: top(words)).movable(across: other, outward: CGVector(dx: x < corner.x ? -1 : 1, dy: 0))
        }
    }

    private var numbersUp: [Placed] {
        let way = Metrics.numberGap + Metrics.tickLength
        return placesUp.compactMap { tick, y in
            let words = tick.words
            let top = y - words.size.height / 2
            // The lowest one stays out of the strip under the picture.
            guard top + words.size.height <= brush.room.page.area.maxY + 5 else { return nil }
            let right = corner.x + way, beside = corner.x - way - words.size.width
            // A long number has no other side when that one is off the sheet.
            let left = beside >= Metrics.margin ? beside : isLeft ? beside : right
            return Placed(words, x: isLeft ? left : right, y: top).movable(across: isLeft ? right : left, outward: CGVector(dx: 0, dy: y < corner.y ? -1 : 1))
        }
    }

    /// One zero for both axes, between them.
    private var origin: [Placed] {
        guard isUnder, isLeft, corner == zero else { return [] }
        let words = InkWords("0", .tick)
        var zero = Placed(words, x: corner.x - Metrics.numberGap - words.size.width, y: top(words))
        zero.elsewhere = [CGPoint(x: corner.x + Metrics.numberGap, y: top(words))]
        return [zero]
    }

    // MARK: - Names of the axes

    private var names: [Placed] {
        func words(_ name: String) -> InkWords? {
            // A single letter is math.
            let text = name.count == 1 && name.first?.isLetter == true ? "$\(name)$" : name
            return name.isEmpty ? nil : InkWords(text, .label, width: Metrics.nameWidth)
        }
        let right = words(brush.xName).map { words in
            Placed(words, x: area.maxX + 6 - words.size.width, y: corner.y - Metrics.numberGap - (isUnder ? 4 : 0) - words.size.height)
        }
        let above = words(brush.yName).map { words -> Placed in
            let hasRoom = corner.x + 12 + words.size.width <= area.maxX
            return Placed(words, x: hasRoom ? corner.x + 12 : corner.x - 12 - words.size.width, y: area.minY - 6)
        }
        return [right, above].compactMap { $0 }
    }
}
