import CoreGraphics

/// The boards that are not made of nodes and arrows.
extension BoardInk {
    // MARK: Timeline

    var axis: [InkElement] {
        guard let timeline = board.timeline else { return [] }
        let direction = CGVector(dx: timeline.end.x > timeline.start.x ? 1 : 0, dy: timeline.end.x > timeline.start.x ? 0 : 1)
        let line = InkStroke.line(
            [timeline.start, timeline.end], pen: pen(3, wobble: 1, entry: 0.3, exit: 0.9, taper: 24), seed: inkSeed("axis")
        )
        let head = arrowhead(at: timeline.end, along: direction, length: 13 * board.scale, weight: 3)
        let frame = CGRect(origin: timeline.start, size: .zero).including(timeline.end)
        return [InkElement(
            key: .axis, frame: frame, isLine: true,
            parts: [.pen(line, theme.ink, during: 0 ... 0.9)] + head.map { .pen($0, theme.ink, during: 0.75 ... 1) }
        )]
    }

    var ticks: [InkElement] {
        guard let timeline = board.timeline else { return [] }
        return timeline.ticks.map { tick in
            let way = EdgeCurve(start: tick.center, segments: [.line(from: tick.center, to: tick.stemEnd)]).evenPoints(spacing: 1.5)
            let stem = InkStroke.line(
                outsideHalo(of: tick.id, way), pen: pen(1.8, wobble: 0.5, entry: 1, exit: 0.8), seed: inkSeed("stem" + tick.id)
            )
            let frame = CGRect(origin: tick.center, size: .zero).including(tick.stemEnd)
            return InkElement(
                key: .tick(tick.id), frame: frame,
                parts: [.pen(stem, theme.softInk)] + disc(at: tick.center, radius: timeline.tickRadius, fill: theme.accent, seed: tick.id)
            )
        }
    }

    /// A dot with an inked rim.
    private func disc(at center: CGPoint, radius: CGFloat, fill: InkColor, seed: String) -> [InkElement.Part] {
        let path = CGPath(ellipseIn: CGRect(center: center, size: CGSize(width: radius * 2, height: radius * 2)), transform: nil)
        let rim = InkStroke.loop(path.corners, pen: pen(1.5, wobble: 0.35, entry: 0.7, exit: 0.4, taper: 5), overshoot: 5, drift: 0.7, seed: inkSeed(seed))
        return [.fill(path, theme.paper), .fill(path, fill), .pen(rim, theme.ink)]
    }

    // MARK: Columns

    func column(_ column: LaidOutBoard.Column, index: Int) -> [InkElement] {
        let (marker, scale) = (theme.columnMarker(index), board.scale)
        let path = NodeShape.rounded(radius: 14 * scale).path(in: column.frame)
        let outline = InkStroke.loop(path.corners, pen: pen(1.6, wobble: 1.1, entry: 0.5, exit: 0.35), overshoot: 14, seed: inkSeed("column\(index)"))
        let heading = column.title.map { highlighted($0, marker) } ?? []
        let card = InkElement(
            key: .column(index), frame: column.frame, settles: true,
            parts: [.fill(path, theme.card), .pen(outline, theme.ink)] + heading
        )
        return [card] + column.items.enumerated().map { row, item in self.item(item, key: .item(index, row), isFirst: row == 0) }
    }

    /// The title of a column over a stroke of its marker.
    private func highlighted(_ title: LaidOutBoard.Label, _ marker: CanvasTheme.Marker) -> [InkElement.Part] {
        let (scale, frame, isBroad) = (board.scale, title.frame, theme.isHighlightBroad)
        let y = isBroad ? frame.midY : frame.maxY - 6 * scale
        let swash = InkStroke.line(
            [CGPoint(x: frame.minX - (isBroad ? 1 : 5) * scale, y: y + 0.8), CGPoint(x: frame.maxX + (isBroad ? 1 : 7) * scale, y: y - 0.8)],
            pen: InkPen(weight: isBroad ? frame.height + 2 * scale : 10 * scale, wobble: 0.8, entry: 0.94, exit: 0.86, taper: 34), seed: inkSeed(title.text)
        )
        return [
            .pen(swash, marker.tint, during: 0 ... 0.7), .label(title, .heading, scale: scale, color: isBroad ? theme.onTint : theme.ink),
        ]
    }

    private func item(_ item: LaidOutBoard.Column.Item, key: InkElement.Key, isFirst: Bool) -> InkElement {
        let y = item.frame.minY - 4 * board.scale
        let rule = InkStroke.line(
            [CGPoint(x: item.label.frame.minX, y: y), CGPoint(x: item.frame.maxX - 12 * board.scale, y: y)],
            pen: pen(1.2, wobble: 0.6, entry: 0.5, exit: 0.4), seed: inkSeed(item.label.text)
        )
        let text = InkElement.Part.label(item.label, .node(.step), scale: board.scale, color: theme.ink)
        return InkElement(key: key, frame: item.frame, parts: (isFirst ? [] : [.pen(rule, theme.hairline)]) + [text])
    }

    // MARK: Charts

    var chart: [InkElement] {
        board.bars.map(bar) + baseline + (board.plot.map { [grid($0)] + dots($0) } ?? [])
    }

    /// The bar that the voice is at, or else the longest one. All others step back, so that the eye has a place to start.
    private func isEmphasized(_ bar: LaidOutBoard.Bar) -> Bool {
        if let focused = board.bars.first(where: { $0.isNamed(board.focusedID) }) { return bar.id == focused.id }
        return abs(bar.value) == board.bars.map { abs($0.value) }.max()
    }

    /// A bar ends exactly at its value: the marker fills its outline and does not slip, as it may elsewhere.
    private func bar(_ bar: LaidOutBoard.Bar) -> InkElement {
        let (frame, isNegative, scale, isLoud) = (bar.frame, bar.value < 0, board.scale, isEmphasized(bar))
        let outer = barOutline(frame, isNegative: isNegative)
        let shape = CGMutablePath()
        shape.addLines(between: outer)
        shape.closeSubpath()
        let marker = isNegative ? theme.lilac : isLoud ? theme.coral : theme.apricot
        let tint = isLoud ? marker.tint : theme.paper.mixed(with: marker.tint, by: theme.quietBarStrength)
        let outline = InkStroke.line(outer, pen: pen(isLoud ? 1.9 : 1.2, wobble: 0.35), seed: inkSeed(bar.id))
        let marks: [InkElement.Part] = frame.width > 0.5 ? [.fill(shape, tint), .pen(outline, isLoud ? theme.ink : marker.ink)] : []
        return InkElement(key: .bar(bar.id), frame: frame.union(bar.label.frame), parts: marks + [
            .label(bar.label, isLoud ? .loudName : .node(.note), scale: scale, color: theme.ink), value(of: bar, isLoud: isLoud),
        ])
    }

    /// Next to the end of the bar, on whichever side that is.
    private func value(of bar: LaidOutBoard.Bar, isLoud: Bool) -> InkElement.Part {
        let (frame, scale) = (bar.valueLabel.frame, board.scale)
        let text = InkText(bar.valueLabel.text, type: isLoud ? .loudFigure : .figure, width: .greatestFiniteMagnitude)
        let x = bar.value < 0 ? frame.maxX - text.size.width * scale : frame.minX
        return .text(text, at: CGPoint(x: x, y: frame.midY - text.size.height * scale / 2), scale: scale, theme.ink)
    }

    /// From the zero line out to the value and back, with round corners at the value.
    private func barOutline(_ frame: CGRect, isNegative: Bool) -> [CGPoint] {
        let (zero, end) = isNegative ? (frame.maxX, frame.minX) : (frame.minX, frame.maxX)
        let radius = min(5 * board.scale, frame.width / 2, frame.height / 2)
        let corners = [(zero, frame.minY), (end, frame.minY), (end, frame.maxY), (zero, frame.maxY)].map { CGPoint(x: $0.0, y: $0.1) }
        return EdgeCurve.rounded(through: corners, corner: radius).evenPoints(spacing: 1.5)
    }

    private var baseline: [InkElement] {
        guard let first = board.bars.first, let last = board.bars.last else { return [] }
        let x = first.value < 0 ? first.frame.maxX : first.frame.minX
        // Level with the first bar, since the underline of the title is right above.
        let (top, bottom) = (first.frame.minY, last.frame.maxY + 7 * board.scale)
        let line = InkStroke.line([CGPoint(x: x, y: top), CGPoint(x: x, y: bottom)], pen: pen(1.8, wobble: 0.5, entry: 0.6, exit: 0.4), seed: 5)
        return [InkElement(key: .axis, frame: CGRect(x: x, y: top, width: 0, height: bottom - top), isLine: true, parts: [.pen(line, theme.ink)])]
    }

    private func grid(_ plot: LaidOutBoard.Plot) -> InkElement {
        let (frame, scale) = (plot.frame, board.scale)
        let names = plot.dots.compactMap { $0.label?.frame.insetBy(dx: -4 * scale, dy: 3 * scale) }
        let rows = plot.yTicks.flatMap { tick in
            stretches(frame.minX ... frame.maxX, without: names.filter { $0.minY < tick.position.y && $0.maxY > tick.position.y }.map { $0.minX ... $0.maxX })
                .map { [CGPoint(x: $0.lowerBound, y: tick.position.y), CGPoint(x: $0.upperBound, y: tick.position.y)] }
        }
        let columns = plot.xTicks.flatMap { tick in
            stretches(frame.minY ... frame.maxY, without: names.filter { $0.minX < tick.position.x && $0.maxX > tick.position.x }.map { $0.minY ... $0.maxY })
                .map { [CGPoint(x: tick.position.x, y: $0.lowerBound), CGPoint(x: tick.position.x, y: $0.upperBound)] }
        }
        // The same pen as the axes, only lighter.
        let lines = (rows + columns).enumerated().map { index, line in
            InkElement.Part.pen(.line(line, pen: pen(1.1, wobble: 0.7, entry: 0.7, exit: 0.6), seed: inkSeed("grid\(index)")), theme.hairline)
        }
        let labels = ((plot.xTicks + plot.yTicks).map(\.label) + [plot.xName, plot.yName].compactMap { $0 }).map {
            InkElement.Part.label($0, .node(.note), scale: scale, color: theme.softInk)
        }
        let corner = CGPoint(x: frame.minX, y: frame.maxY)
        let axes = [CGPoint(x: frame.minX, y: frame.minY - 6 * scale), CGPoint(x: frame.maxX + 6 * scale, y: frame.maxY)].map { end in
            InkElement.Part.pen(.line([corner, end], pen: pen(1.9, wobble: 0.9, exit: 0.4, taper: 18), seed: 9), theme.ink)
        }
        return InkElement(key: .plot, frame: frame, parts: lines + axes + labels)
    }

    /// What is left of a grid line that stops for the names of the dots.
    private func stretches(_ whole: ClosedRange<CGFloat>, without names: [ClosedRange<CGFloat>]) -> [ClosedRange<CGFloat>] {
        let cuts = names.sorted { $0.lowerBound < $1.lowerBound }
        let starts = [whole.lowerBound] + cuts.map(\.upperBound)
        let ends = cuts.map(\.lowerBound) + [whole.upperBound]
        return zip(starts, ends).filter { $0 < $1 }.map { $0 ... $1 }
    }

    private func dots(_ plot: LaidOutBoard.Plot) -> [InkElement] {
        plot.dots.enumerated().map { index, dot in
            let radius = plot.dotRadius * 1.15
            let label = dot.label.map { InkElement.Part.label($0, .node(.note), scale: board.scale, color: theme.ink) }
            return InkElement(
                key: .dot(index), frame: CGRect(center: dot.center, size: CGSize(width: radius * 2, height: radius * 2)), settles: true,
                parts: disc(at: dot.center, radius: radius, fill: theme.accent, seed: "dot\(index)") + (label.map { [$0] } ?? [])
            )
        }
    }
}
