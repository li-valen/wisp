import CoreGraphics

extension BoardLayout {
    private static let rowHeights: ClosedRange<CGFloat> = 28 ... 46
    private static let rowGap: CGFloat = 8
    private static let smallestPlot = CGSize(width: 280, height: 200)
    private static let chartGap: CGFloat = 28
    /// How much wider bold words are.
    private static let boldness: CGFloat = 1.08

    /// Bars in rows, dots on two axes, or bars above dots when a board has both.
    static func chartDrawing(of board: Board, area: CGSize, measure: Measure) -> Drawing {
        let rows = CGFloat(board.bars.count)
        let plotRoom = board.dots.isEmpty ? 0 : smallestPlot.height + (rows > 0 ? chartGap : 0)
        // A name on several lines needs a higher row, or it would run into the next one.
        let tallest = board.bars.map { name($0.label, width: area.width * 0.3, measure: measure).size.height }.max() ?? 0
        let least = max(rowHeights.lowerBound, tallest + rowGap)
        // Too many rows are laid out in a larger area, which is then scaled down.
        let shrink = min(1, area.height / (rows * least + plotRoom), area.width / smallestPlot.width)
        let room = CGSize(width: area.width / shrink, height: area.height / shrink)
        let rowHeight = max(least, min(rowHeights.upperBound, (room.height - plotRoom) / max(rows, 1)))
        let bars = placedBars(board.bars, width: room.width, rowHeight: rowHeight, measure: measure)
        guard !board.dots.isEmpty else { return Drawing(bars: bars) }
        let top = rows > 0 ? rows * rowHeight + chartGap : 0
        let frame = CGRect(x: 0, y: top, width: min(room.width, (room.height - top) * 1.9), height: room.height - top)
        return Drawing(bars: bars, plot: PlotLayout(board, area: frame, measure: measure).plot)
    }

    /// With room to set it in bold, since the bar that counts most can be any of them.
    private static func name(_ label: String, width: CGFloat, measure: Measure) -> SizedLabel {
        let name = text(label, .note, width: width, measure: measure)
        return SizedLabel(text: label, size: CGSize(width: name.size.width * boldness, height: name.size.height))
    }

    /// The value that counts most is set as large as a heading. Digits are all as wide as a zero.
    private static func figure(_ number: String, width: CGFloat, measure: Measure) -> SizedLabel {
        let zeros = String(number.map { $0.isNumber ? "0" : $0 })
        let size = heading(zeros, width: width, measure: measure).size
        return SizedLabel(text: number, size: CGSize(width: size.width + CGFloat(number.count) * InkType.loudFigure.tracking, height: size.height))
    }

    private static func placedBars(_ bars: [Board.Bar], width: CGFloat, rowHeight: CGFloat, measure: Measure) -> [LaidOutBoard.Bar] {
        let names = bars.map { name($0.label, width: width * 0.3, measure: measure) }
        let values = ChartNumber.series(bars.map(\.value)).map { figure($0, width: width * 0.3, measure: measure) }
        let valueRoom = (values.map(\.size.width).max() ?? 0) + 8
        let nameRoom = names.map(\.size.width).max().map { $0 > 0 ? $0 + 12 : 0 } ?? 0
        let lengths = bars.map { CGFloat(ChartNumber.limited($0.value)) }
        let (most, least) = (max(lengths.max() ?? 0, 0), min(lengths.min() ?? 0, 0))
        let negativeRoom = least < 0 ? valueRoom : 0
        // The longest bar changes in steps, so that most new rows leave the others as they are.
        let (up, down) = (CGFloat(ChartNumber.ceiling(Double(most))), CGFloat(ChartNumber.ceiling(Double(-least))))
        let unit = up + down > 0 ? max(width - nameRoom - negativeRoom - valueRoom, 20) / (up + down) : 0
        let zero = nameRoom + negativeRoom + down * unit
        return bars.indices.map { index in
            let middle = (CGFloat(index) + 0.5) * rowHeight
            let (length, isNegative) = (abs(lengths[index]) * unit, lengths[index] < 0)
            let frame = CGRect(x: isNegative ? zero - length : zero, y: middle - rowHeight * 0.31, width: length, height: rowHeight * 0.62)
            let value = values[index]
            let valueStart = isNegative ? frame.minX - 8 - value.size.width : frame.maxX + 8
            return LaidOutBoard.Bar(
                label: names[index].label(at: CGPoint(x: 0, y: middle - names[index].size.height / 2)), value: bars[index].value,
                valueLabel: value.label(at: CGPoint(x: valueStart, y: middle - value.size.height / 2)), frame: frame
            )
        }
    }
}

private struct PlotLayout {
    private static let dotRadius: CGFloat = 5
    private static let labelGap: CGFloat = 6
    private static let tickGap: CGFloat = 8
    private static let nameGap: CGFloat = 5

    let plot: LaidOutBoard.Plot

    init(_ board: Board, area whole: CGRect, measure: BoardLayout.Measure) {
        let dots = board.dots
        let names = [board.xAxis, board.yAxis].map { BoardLayout.smallText($0, width: whole.width * 0.7, measure: measure) }
        // The name of the upright axis goes above it, and that of the level one below its end.
        let area = whole.inset(top: Self.room(for: names[1]), bottom: Self.room(for: names[0]))
        let (xScale, yScale) = (ChartScale(dots.map(\.x)), ChartScale(dots.map(\.y)))
        func sized(_ scale: ChartScale) -> [SizedLabel] {
            scale.ticks.map { BoardLayout.text(scale.text($0), .note, width: 90, measure: measure) }
        }
        let (xLabels, yLabels) = (sized(xScale), sized(yScale))
        let left = (yLabels.map(\.size.width).max() ?? 0) + Self.tickGap
        let right = (xLabels.last?.size.width ?? 0) / 2
        let (top, bottom) = ((yLabels.last?.size.height ?? 0) / 2, (xLabels.map(\.size.height).max() ?? 0) + Self.tickGap)
        let frame = CGRect(
            x: area.minX + left, y: area.minY + top, width: max(area.width - left - right, 20), height: max(area.height - top - bottom, 20)
        )
        func x(_ value: Double) -> CGFloat { frame.minX + frame.width * CGFloat(xScale.part(value)) }
        func y(_ value: Double) -> CGFloat { frame.maxY - frame.height * CGFloat(yScale.part(value)) }
        let centers = dots.map { CGPoint(x: x($0.x), y: y($0.y)) }
        let dotNames = dots.map { BoardLayout.smallText($0.label, width: 110, measure: measure) }
        plot = LaidOutBoard.Plot(
            frame: frame,
            xTicks: zip(xScale.ticks, xLabels).map { value, label in
                .init(position: CGPoint(x: x(value), y: frame.maxY), label: label.label(at: CGPoint(
                    x: x(value) - label.size.width / 2, y: frame.maxY + Self.tickGap
                )))
            },
            yTicks: zip(yScale.ticks, yLabels).map { value, label in
                .init(position: CGPoint(x: frame.minX, y: y(value)), label: label.label(at: CGPoint(
                    x: frame.minX - Self.tickGap - label.size.width, y: y(value) - label.size.height / 2
                )))
            },
            dotRadius: Self.dotRadius,
            dots: zip(centers, Self.labels(dotNames, at: centers, in: frame)).map { .init(center: $0, label: $1) },
            xName: names[0].map { $0.label(at: CGPoint(x: frame.maxX + right - $0.size.width, y: whole.maxY - $0.size.height)) },
            yName: names[1].map { $0.label(at: whole.origin) }
        )
    }

    private static func room(for name: SizedLabel?) -> CGFloat { name.map { $0.size.height + nameGap } ?? 0 }

    /// Puts each label on a free side of its dot: right, left, above, below. Without a free side it is left out.
    private static func labels(_ names: [SizedLabel?], at centers: [CGPoint], in frame: CGRect) -> [LaidOutBoard.Label?] {
        let marks = centers.map { CGRect(center: $0, size: CGSize(width: dotRadius * 2 + 4, height: dotRadius * 2 + 4)) }
        var taken: [CGRect] = []
        return zip(names, centers).map { name, center in
            guard let name else { return nil }
            let (dx, dy) = (dotRadius + labelGap + name.size.width / 2, dotRadius + labelGap / 2 + name.size.height / 2)
            let sides = [(dx, 0), (-dx, 0), (0, -dy), (0, dy)].map { side in
                name.label(centeredAt: CGPoint(x: center.x + side.0, y: center.y + side.1))
            }
            let free = sides.first { side in
                frame.contains(side.frame) && !marks.contains(where: side.frame.intersects) && !taken.contains(where: side.frame.intersects)
            }
            if let free { taken.append(free.frame) }
            return free
        }
    }
}

private extension CGRect {
    func inset(top: CGFloat, bottom: CGFloat) -> CGRect {
        CGRect(x: minX, y: minY + top, width: width, height: Swift.max(height - top - bottom, 0))
    }
}
