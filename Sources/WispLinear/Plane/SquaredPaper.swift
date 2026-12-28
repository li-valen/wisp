import CoreGraphics
import Foundation
import WispCanvas
import WispVisuals

/// Squared paper: the squares as they were, and the same ones as the matrices of the board have moved them. In the inks of Wisp's plane.
enum SquaredPaper {
    /// How much ink there is in the lines, next to the bare paper.
    private enum Shade {
        static let start = 0.15, startAxis = 0.27
        static let moved = 0.37, movedAxis = 0.62
    }

    private enum Metrics {
        static let line: CGFloat = 1.15
        static let axis: CGFloat = 1.7
        static let origin: CGFloat = 3
        static let numberGap: CGFloat = 5
    }

    /// The pen has drawn every line once, much longer than the paper is wide. A frame only lays them between two new ends.
    private static let hands = (0 ..< 26).map { InkLine(length: 15000, sight: 900, weight: Metrics.line, seed: "squares \($0)") }
    private static let axes = (0 ..< 2).map { InkLine(length: 15000, sight: 900, weight: Metrics.axis, seed: "axis \($0)") }

    /// What is there before anything else, and stays.
    static func ground(_ brush: Brush) -> [InkMark] {
        let paths = paths(.identity, brush.room)
        let origin = brush.room.point(.origin)
        let dot = brush.room.reach.contains(origin) ? [InkMark.fill(.disc(origin, Metrics.origin), shade(brush, Shade.moved))] : []
        return [.fill(paths.cells, shade(brush, Shade.start)), .fill(paths.axes, shade(brush, Shade.startAxis))] + dot + numbers(brush) + names(brush)
    }

    /// The squares after a map. A color of their own is for a second basis.
    static func moved(_ map: LinearMap, _ figure: Figure, _ brush: Brush) -> [InkMark] {
        let paths = paths(map, brush.room)
        let ink = figure.tint == .ink ? brush.theme.ink : brush.marker(figure.tint).ink
        let strength = figure.isFaint ? 0.5 : 1
        return [
            .fill(paths.cells, brush.theme.paper.mixed(with: ink, by: Shade.moved * strength)).faded(figure.reach),
            .fill(paths.axes, brush.theme.paper.mixed(with: ink, by: Shade.movedAxis * strength)).faded(figure.reach),
        ]
    }

    private static func shade(_ brush: Brush, _ part: Double) -> InkColor { brush.theme.paper.mixed(with: brush.theme.ink, by: part) }

    private static func paths(_ map: LinearMap, _ room: StageRoom) -> (cells: CGPath, axes: CGPath) {
        let (cells, middle) = (CGMutablePath(), CGMutablePath())
        for line in MovedGrid(map, in: room).lines where line.thickness > 0 {
            let (from, to) = (room.point(map(line.from)), room.point(map(line.to)))
            let hand = line.offset == 0 ? axes[line.isUpright ? 1 : 0] : hands[((line.offset * 2 + (line.isUpright ? 1 : 0)) % hands.count + hands.count) % hands.count]
            hand.add(to: line.offset == 0 ? middle : cells, from: from, to: to, within: room.reach, thickness: line.thickness)
        }
        return (cells, middle)
    }

    // MARK: - Words

    /// Where a square is one step nobody needs a number. Otherwise the last line in sight on each axis says how far it is.
    private static func numbers(_ brush: Brush) -> [InkMark] {
        let room = brush.room
        guard !MovedGrid.showsEveryStep(in: room), room.x.contains(0), room.y.contains(0) else { return [] }
        func last(_ range: ClosedRange<Double>) -> Double {
            let power = pow(10, floor(log10(max(range.upperBound, 1e-9))))
            return (range.upperBound * 0.97 / power).rounded(.down) * power
        }
        let (x, y) = (last(room.x), last(room.y))
        let across = InkShelf.words(StageNumber.short(x), .tick), up = InkShelf.words(StageNumber.short(y), .tick)
        let (right, top) = (room.point(Spot(x, 0)), room.point(Spot(0, y)))
        return [
            .words(across, at: CGPoint(x: right.x - across.size.width / 2, y: right.y + Metrics.numberGap), brush.theme.softInk),
            .words(up, at: CGPoint(x: top.x - up.size.width - Metrics.numberGap, y: top.y - up.size.height / 2), brush.theme.softInk),
        ]
    }

    /// The names of the axes at their ends, inside of the paper.
    private static func names(_ brush: Brush) -> [InkMark] {
        let room = brush.room
        guard room.x.contains(0), room.y.contains(0) else { return [] }
        func words(_ name: String) -> InkWords? { name.isEmpty ? nil : InkShelf.words(name, .label) }
        let (origin, area) = (room.point(.origin), room.area)
        let across = words(brush.xName).map { InkMark.words($0, at: CGPoint(x: area.maxX - $0.size.width, y: origin.y - $0.size.height - 4), brush.theme.softInk) }
        let up = words(brush.yName).map { InkMark.words($0, at: CGPoint(x: origin.x + 8, y: area.minY), brush.theme.softInk) }
        return [across, up].compactMap { $0 }
    }
}

extension CGPath {
    static func disc(_ center: CGPoint, _ radius: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2), transform: nil)
    }

    static func ring(_ spots: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        guard spots.count > 2 else { return path }
        path.addLines(between: spots)
        path.closeSubpath()
        return path
    }
}
