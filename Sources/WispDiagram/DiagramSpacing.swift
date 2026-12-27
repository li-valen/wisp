import CoreGraphics

/// Finds the middle of every row and column, from the real sizes of what goes into them.
struct DiagramSpacing {
    /// Room added to the gaps after an attempt in which something had no clear place.
    struct Extra: Equatable {
        let rows: [CGFloat]
        let cols: [CGFloat]
    }

    /// Two tracks whose middles have to be at least `length` apart.
    private struct Need {
        let from: Int
        let to: Int
        let length: CGFloat

        init(_ a: Int, _ b: Int, _ length: CGFloat) {
            (from, to) = (min(a, b), max(a, b))
            self.length = length
        }
    }

    /// How far a track reaches to either side of its middle.
    private struct Track {
        let before: CGFloat
        let after: CGFloat
    }

    let grid: DiagramCells
    let sizes: [DiagramLabelSize]
    let links: [DiagramLink]
    let extra: Extra

    /// The middle of each object, on its math axis. The first row and column are always at the same place.
    func middles() -> [CGPoint] {
        let cols = positions(columnTracks, gap: DiagramMetrics.columnGap, extra: extra.cols, needs: columnNeeds())
        let rows = positions(rowTracks, gap: DiagramMetrics.rowGap, extra: extra.rows, needs: rowNeeds())
        return grid.cells.map { CGPoint(x: cols[$0.col], y: rows[$0.row]) }
    }

    private var columnTracks: [Track] {
        (0 ..< grid.cols).map { col in
            let widest = zip(grid.cells, sizes).filter { $0.0.col == col }.map(\.1.width).max() ?? 0
            let half = max(widest, DiagramMetrics.smallestColumn) / 2
            return Track(before: half, after: half)
        }
    }

    private var rowTracks: [Track] {
        (0 ..< grid.rows).map { row in
            let own = zip(grid.cells, sizes).filter { $0.0.row == row }.map(\.1)
            let least = DiagramMetrics.smallestHalfRow
            return Track(before: max(own.map(\.ascent).max() ?? 0, least), after: max(own.map(\.descent).max() ?? 0, least))
        }
    }

    private func positions(_ tracks: [Track], gap: CGFloat, extra: [CGFloat], needs: [Need]) -> [CGFloat] {
        guard let first = tracks.first else { return [] }
        func spread(_ gaps: [CGFloat]) -> [CGFloat] {
            gaps.indices.reduce([first.before]) { $0 + [$0[$1] + tracks[$1].after + gaps[$1] + tracks[$1 + 1].before] }
        }
        let start = (0 ..< tracks.count - 1).map { gap + ($0 < extra.count ? extra[$0] : 0) }
        // Neighbors first. A map over several tracks then shares what is still missing evenly between their gaps.
        let gaps = needs.sorted { $0.to - $0.from < $1.to - $1.from }.reduce(start) { gaps, need in
            let now = spread(gaps)
            let missing = need.length - (now[need.to] - now[need.from])
            guard missing > 0, need.to > need.from else { return gaps }
            let share = missing / CGFloat(need.to - need.from)
            return gaps.indices.map { (need.from ..< need.to).contains($0) ? gaps[$0] + share : gaps[$0] }
        }
        return spread(gaps)
    }

    // MARK: Needs

    private func columnNeeds() -> [Need] {
        let room = 2 * DiagramMetrics.objectRoom
        let across = links.compactMap { link -> Need? in
            let (a, b) = (grid.cells[link.from], grid.cells[link.to])
            guard a.row == b.row, a.col != b.col else { return nil }
            let heads = DiagramMetrics.headsLength(link.map.kind) + (link.map.kind == .mono ? DiagramMetrics.tailLength : 0)
            let shaft = max(DiagramMetrics.shortestArrow, (link.label?.width ?? 0) + heads + 12)
            return Need(a.col, b.col, (sizes[link.from].width + sizes[link.to].width) / 2 + room + shaft)
        }
        return across + besideNeeds() + loopNeeds(before: .left, after: .right)
    }

    /// Labels beside upright arrows need room in the gap between two columns.
    private func besideNeeds() -> [Need] {
        guard grid.cols > 1 else { return [] }
        func widest(in col: Int, onTheRight: Bool) -> CGFloat {
            links.filter { link in
                let (a, b) = (grid.cells[link.from], grid.cells[link.to])
                return a.col == col && b.col == col && a.row != b.row && (link.side > 0) == ((b.row > a.row) == onTheRight)
            }.compactMap(\.label?.width).max() ?? 0
        }
        return (0 ..< grid.cols - 1).compactMap { col in
            let (right, left) = (widest(in: col, onTheRight: true), widest(in: col + 1, onTheRight: false))
            guard right + left > 0 else { return nil }
            return Need(col, col + 1, right + left + 4 * (DiagramMetrics.labelGap + DiagramMetrics.line) + DiagramMetrics.clearance)
        }
    }

    private func rowNeeds() -> [Need] {
        let room = 2 * DiagramMetrics.objectRoom
        let upright = links.compactMap { link -> Need? in
            let (a, b) = (grid.cells[link.from], grid.cells[link.to])
            guard a.col == b.col, a.row != b.row else { return nil }
            let (top, bottom) = a.row < b.row ? (link.from, link.to) : (link.to, link.from)
            let shaft = max(DiagramMetrics.shortestArrow, (link.label?.height ?? 0) + DiagramMetrics.headsLength(link.map.kind))
            return Need(a.row, b.row, sizes[top].descent + sizes[bottom].ascent + room + shaft)
        }
        return upright + connectingNeeds() + loopNeeds(before: .top, after: .bottom)
    }

    /// The gap that a connecting map runs through also holds the labels of the upright arrows it crosses.
    private func connectingNeeds() -> [Need] {
        links.filter { $0.path == .connecting }.map { link in
            let gap = DiagramRouter.connectingGap(from: grid.cells[link.from].row, to: grid.cells[link.to].row)
            let crossed = links.filter {
                let rows = [grid.cells[$0.from].row, grid.cells[$0.to].row]
                return $0.path == .direct && rows.contains(where: { $0 <= gap }) && rows.contains(where: { $0 > gap })
            }
            let tallest = crossed.compactMap(\.label?.height).max() ?? 0
            let half = tallest + 2 * DiagramMetrics.clearance + DiagramMetrics.line + DiagramMetrics.headLength
            return Need(gap, gap + 1, rowTracks[gap].after + rowTracks[gap + 1].before + 2 * (half + DiagramMetrics.objectRoom))
        }
    }

    private func loopNeeds(before: LoopSide, after: LoopSide) -> [Need] {
        let isUpright = before == .top
        let count = isUpright ? grid.rows : grid.cols
        return links.compactMap { link -> Need? in
            guard case let .loop(side, level) = link.path, side == before || side == after else { return nil }
            let cell = grid.cells[link.from]
            let track = isUpright ? cell.row : cell.col
            let next = side == before ? track - 1 : track + 1
            guard (0 ..< count).contains(next) else { return nil }
            let own = isUpright ? max(sizes[link.from].ascent, sizes[link.from].descent) : sizes[link.from].width / 2
            let tracks = isUpright ? rowTracks : columnTracks
            let other = side == before ? tracks[next].after : tracks[next].before
            let label = (isUpright ? link.label?.height : link.label?.width) ?? 0
            let reach = DiagramRouter.loopReach(level: level) + DiagramMetrics.objectRoom + DiagramMetrics.labelGap + label
            return Need(track, next, own + reach + other + 3 * DiagramMetrics.clearance)
        }
    }
}
