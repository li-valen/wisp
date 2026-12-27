import CoreGraphics

extension BoardLayout {
    private static let columnWidths: ClosedRange<CGFloat> = 150 ... 380
    private static let columnGap: CGFloat = 16
    private static let columnPadding: CGFloat = 12
    private static let rowGap: CGFloat = 8
    private static let cellPadding = CGSize(width: 12, height: 9)

    /// Columns of one width with rows that line up, so that items next to each other can be compared.
    static func columnsDrawing(of columns: [Board.Column], area: CGSize, measure: Measure) -> Drawing {
        let count = CGFloat(columns.count)
        let fair = (area.width - columnGap * (count - 1)) / max(count, 1)
        let width = max(columnWidths.lowerBound, min(columnWidths.upperBound, fair))
        let cellWidth = width - columnPadding * 2
        let textWidth = cellWidth - cellPadding.width * 2
        let titles = columns.map { $0.title.isEmpty ? nil : text($0.title, .start, width: textWidth, measure: measure) }
        let texts = columns.map { $0.items.map { text($0, .step, width: textWidth, measure: measure) } }
        let titleHeight = titles.compactMap { $0?.size.height }.max().map { $0 + rowGap + 4 } ?? 0
        let rowHeights = (0 ..< (texts.map(\.count).max() ?? 0)).map { row in
            (texts.compactMap { row < $0.count ? $0[row].size.height : nil }.max() ?? 0) + cellPadding.height * 2
        }
        let rowStarts = rowHeights.reduce(into: [columnPadding + titleHeight]) { $0.append($0[$0.count - 1] + $1 + rowGap) }
        let height = rowHeights.isEmpty ? rowStarts[0] : rowStarts[rowHeights.count] - rowGap + columnPadding

        let placed = columns.indices.map { index -> LaidOutBoard.Column in
            let left = CGFloat(index) * (width + columnGap)
            let items = texts[index].enumerated().map { row, text -> LaidOutBoard.Column.Item in
                let frame = CGRect(x: left + columnPadding, y: rowStarts[row], width: cellWidth, height: rowHeights[row])
                return .init(frame: frame, label: text.leading(in: frame.insetBy(dx: cellPadding.width, dy: 0)))
            }
            let titleFrame = CGRect(
                x: left + columnPadding + cellPadding.width, y: columnPadding, width: textWidth, height: max(titleHeight - rowGap, 0)
            )
            return .init(
                frame: CGRect(x: left, y: 0, width: width, height: height), title: titles[index]?.leading(in: titleFrame), items: items
            )
        }
        return Drawing(columns: placed)
    }
}

private extension SizedLabel {
    /// At the leading side and halfway down, no wider than the frame.
    func leading(in frame: CGRect) -> LaidOutBoard.Label {
        LaidOutBoard.Label(text: text, frame: CGRect(
            x: frame.minX, y: frame.midY - size.height / 2, width: min(size.width, frame.width), height: size.height
        ))
    }
}
