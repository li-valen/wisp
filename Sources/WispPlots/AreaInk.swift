import CoreGraphics
import WispCanvas
import WispVisuals

/// The marker between two curves, or between a curve and the axis. The pen sweeps over it from left to right.
struct AreaInk {
    private enum Metrics {
        /// Points between two samples.
        static let spacing = 1.5
        static let mostSamples = 420.0
        static let side = StageStroke.Grip(weight: 1.5, wobble: 0.2, entry: 0.9, exit: 0.9)
        /// A side shorter than this is only a corner.
        static let shortest: CGFloat = 4
        /// The marker stops under the middle of the lines around it, so that it does not lighten one that was there before.
        static let inset: CGFloat = 1.1
    }

    private struct Strip {
        let x: CGFloat, top: CGFloat, bottom: CGFloat
    }

    private let figure: Figure
    private let brush: Brush

    init(_ figure: Figure, _ brush: Brush) { (self.figure, self.brush) = (figure, brush) }

    func marks(_ top: Graph, _ bottom: Graph?) -> [InkMark] {
        let runs = strips(top, bottom).filter { $0.count > 1 }
        guard !runs.isEmpty else { return [] }
        let path = CGMutablePath()
        for run in runs.map(inset) {
            path.addLines(between: run.map { CGPoint(x: $0.x, y: $0.top) } + run.reversed().map { CGPoint(x: $0.x, y: $0.bottom) })
            path.closeSubpath()
        }
        let sides = [runs.first?.first, runs.last?.last].compactMap { $0 }.filter { abs($0.top - $0.bottom) > Metrics.shortest && isInside($0.x) }
        let uprights = sides.map { [CGPoint(x: $0.x, y: $0.bottom), CGPoint(x: $0.x, y: $0.top)] }
        let levels = runs.flatMap { run in [level(run, \.top), level(run, \.bottom)].compactMap { $0 } }
        return [.fill(path, brush.wash(figure))] + (uprights + levels).map { .pen(.line($0, Metrics.side, seed: figure.id), brush.ink(figure).opacity(0.7)) }
    }

    /// An edge that is as high everywhere has no curve on it that shows where the area ends. The axis is there already, and so is the edge of the paper.
    private func level(_ run: [Strip], _ edge: KeyPath<Strip, CGFloat>) -> [CGPoint]? {
        guard let first = run.first, let last = run.last, run.allSatisfy({ abs($0[keyPath: edge] - first[keyPath: edge]) < 0.05 }) else { return nil }
        let (y, room) = (first[keyPath: edge], brush.room)
        guard y > room.area.minY + 1, y < room.area.maxY - 1, abs(y - room.point(.origin).y) > 1.5 else { return nil }
        return [CGPoint(x: first.x, y: y), CGPoint(x: last.x, y: y)]
    }

    private func inset(_ run: [Strip]) -> [Strip] {
        run.indices.map { index in
            let (strip, before, after) = (run[index], run[max(index - 1, 0)], run[min(index + 1, run.count - 1)])
            func moved(_ edge: KeyPath<Strip, CGFloat>, toward other: CGFloat) -> CGFloat {
                let slope = (after[keyPath: edge] - before[keyPath: edge]) / max(after.x - before.x, 0.01)
                let way = other - strip[keyPath: edge]
                return strip[keyPath: edge] + (way < 0 ? -1 : 1) * min(abs(way) / 2, Metrics.inset * hypot(1, slope))
            }
            return Strip(x: strip.x, top: moved(\.top, toward: strip.bottom), bottom: moved(\.bottom, toward: strip.top))
        }
    }

    /// An area that runs off the paper has no side there.
    private func isInside(_ x: CGFloat) -> Bool { x > brush.room.area.minX + 0.5 && x < brush.room.area.maxX - 0.5 }

    /// Upright strips from edge to edge, in runs without a gap. Cutting a strip at the edge of the paper cuts the area there exactly.
    private func strips(_ top: Graph, _ bottom: Graph?) -> [[Strip]] {
        let room = brush.room, box = room.reach
        let from = max(top.from ?? room.x.lowerBound, room.x.lowerBound)
        let end = min(top.to ?? room.x.upperBound, room.x.upperBound)
        let to = from + (end - from) * figure.reach
        guard from < to else { return [] }
        let count = max(1, min(Metrics.mostSamples, ((to - from) * room.scale.width / Metrics.spacing).rounded(.up)))
        let across = (0 ... Int(count)).map { from + (to - from) * Double($0) / count }
        let (first, second) = (top.heights(at: across), bottom?.heights(at: across) ?? across.map { _ in 0 })
        func up(_ height: Double) -> CGFloat { max(box.minY, min(box.maxY, room.point(Spot(0, height)).y)) }
        let strips = across.indices.map { index -> Strip? in
            guard !first[index].isNaN, !second[index].isNaN else { return nil }
            return Strip(x: room.point(Spot(across[index], 0)).x, top: up(first[index]), bottom: up(second[index]))
        }
        return strips.split { $0 == nil }.map { $0.compactMap { $0 } }
    }
}

/// The bars under a curve: one line along all their tops, thinner ones between them, and the marker inside.
struct BarInk {
    private enum Metrics {
        static let skyline = StageStroke.Grip(weight: 2, wobble: 0.25, entry: 0.9, exit: 0.9)
        static let divider: CGFloat = 1.3
        /// Thin bars have thinner lines between them, so that very many become an area.
        static let dividerShare: CGFloat = 0.12
        /// More bars than this are one area with a fine edge.
        static let mostDivided = 100
    }

    /// Drawn once, and laid between two ends for each bar. More than one, or all bars would sway alike.
    private static let hands = (0 ..< 7).map { InkLine(length: 44, weight: Metrics.divider, seed: "bar \($0)") }

    private let figure: Figure
    private let brush: Brush

    init(_ figure: Figure, _ brush: Brush) { (self.figure, self.brush) = (figure, brush) }

    func marks(_ bars: [StageForm.Bar]) -> [InkMark] {
        let bars = swept(bars)
        guard let first = bars.first, let last = bars.last else { return [] }
        let (room, inside, dividers) = (brush.room, CGMutablePath(), CGMutablePath())
        for bar in bars {
            let corners = brush.room.visible(ring: room.points([Spot(bar.from, 0), Spot(bar.from, bar.height), Spot(bar.to, bar.height), Spot(bar.to, 0)]))
            guard corners.count > 2 else { continue }
            inside.addLines(between: corners)
            inside.closeSubpath()
        }
        let width = abs(first.to - first.from) * room.scale.width
        for (index, (left, right)) in zip(bars, bars.dropFirst()).enumerated() where left.height * right.height > 0 && bars.count <= Metrics.mostDivided {
            let height = abs(left.height) < abs(right.height) ? left.height : right.height
            Self.hands[index % Self.hands.count].add(
                to: dividers, from: room.point(Spot(right.from, 0)), to: room.point(Spot(right.from, height)), within: room.reach,
                thickness: min(1, width * Metrics.dividerShare / Metrics.divider)
            )
        }
        let skyline = [Spot(first.from, 0)] + bars.flatMap { [Spot($0.from, $0.height), Spot($0.to, $0.height)] } + [Spot(last.to, 0)]
        let ink = brush.ink(figure)
        return [.fill(inside, brush.wash(figure)), .fill(dividers, ink.opacity(0.75))]
            + room.visible(room.points(skyline)).map { .pen(.line($0, Metrics.skyline, seed: figure.id), ink) }
    }

    /// Those that the pen has passed, the last one as far as it has come.
    private func swept(_ bars: [StageForm.Bar]) -> [StageForm.Bar] {
        guard figure.reach < 1, let first = bars.first, let last = bars.last else { return bars }
        let end = first.from + (last.to - first.from) * figure.reach
        return bars.filter { $0.from < end }
    }
}
