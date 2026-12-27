import CoreGraphics

// Wisp's own: puts the highlighter on lines of text, and rings between things that stand close together.

extension MarkGround {
    /// How far from where it was sent a line of text may be.
    private static let lineReach: CGFloat = 9
    /// More than this is no single line.
    private static let highestLine: CGFloat = 90
    /// How much of the paper around the words the highlighter takes, as a part of their height and at least.
    private static let markerMargin: CGFloat = 0.26, leastMargin: CGFloat = 3
    /// How far an end may move to stand between two words, and what is no longer a gap between two letters.
    private static let wordReach: CGFloat = 12, wordGap: CGFloat = 3
    private static let longestTighter = 5
    /// The part of a side along which a ring runs straight.
    private static let straightPart: CGFloat = 0.5

    // MARK: The highlighter

    /// One band for each line of text that `rect` is about, from its first word to its last, or `rect` itself when there is no picture
    /// or no such line.
    func bands(over rect: CGRect) -> [CGRect] {
        guard let texture else { return [rect] }
        let lines = lines(around: rect, texture)
        func shared(_ line: ClosedRange<CGFloat>) -> CGFloat { min(line.upperBound, rect.maxY) - max(line.lowerBound, rect.minY) }
        guard let nearest = lines.max(by: { shared($0) < shared($1) }), shared(nearest) > 0 else { return [rect] }
        let isOne = rect.height < nearest.length * 2
        let meant = isOne ? [nearest] : lines.filter { shared($0) >= $0.length / 2 }
        let bands = meant.compactMap { line -> CGRect? in
            guard let words = words(on: line, from: rect.minX, to: rect.maxX, texture) else { return nil }
            let height = Self.height(of: line, among: meant)
            let margin = max(Self.leastMargin, (height * Self.markerMargin).rounded())
            return CGRect(x: words.lowerBound, y: line.lowerBound - margin, width: words.length, height: height + margin * 2)
        }
        return bands.isEmpty ? [rect] : bands
    }

    /// The strokes over a paragraph are all as high as the one over its highest line. Whether a letter hangs down does not show.
    private static func height(of line: ClosedRange<CGFloat>, among lines: [ClosedRange<CGFloat>]) -> CGFloat {
        lines.map(\.length).filter { $0 <= line.length * 1.5 }.max() ?? line.length
    }

    /// The lines of text in and near an area, from the top. What runs over the edge of the search is none, and neither is a picture.
    private func lines(around rect: CGRect, _ texture: ScreenTexture) -> [ClosedRange<CGFloat>] {
        let (top, bottom) = ((rect.minY - Self.lineReach).rounded(.down), (rect.maxY + Self.lineReach).rounded(.up))
        let rows = stride(from: top, to: bottom, by: 1).map { texture.edges(in: CGRect(x: rect.minX, y: $0, width: rect.width, height: 1)) }
        // Fewer are the tails that hang down from a line, or dirt. Most of a wide area can be empty, so its fullest row counts, too.
        let least = max(min(rect.width / 20, (rows.max() ?? 0) / 5), 1)
        return rows.indices.split { rows[$0] < least }.map { top + CGFloat($0.startIndex) ... top + CGFloat($0.endIndex) }
            .filter { $0.lowerBound > top && $0.upperBound < bottom && $0.length >= 4 && $0.length <= Self.highestLine }
    }

    /// From the start of the first word to the end of the last one. A word that is cut by an end counts as a whole if little of it is missing.
    private func words(on line: ClosedRange<CGFloat>, from left: CGFloat, to right: CGFloat, _ texture: ScreenTexture) -> ClosedRange<CGFloat>? {
        func isEmpty(_ x: CGFloat, _ width: CGFloat = 1) -> Bool {
            texture.edges(in: CGRect(x: x, y: line.lowerBound, width: width, height: line.length)) < 1
        }
        let inked = stride(from: left, to: right, by: 1).filter { !isEmpty($0) }
        guard let first = inked.first, let last = inked.last else { return nil }
        let steps = stride(from: 0, through: Self.wordReach, by: 1)
        let start = steps.first { isEmpty(first - $0 - Self.wordGap, Self.wordGap) } ?? 0
        let end = steps.first { isEmpty(last + 1 + $0, Self.wordGap) } ?? 0
        // An edge is counted at the point before it, so all of this is one point too far to the left.
        return first - start + 1 ... last + 2 + end
    }

    // MARK: Rings

    /// How much tighter than usual a ring has to be to run between an element and its neighbors, in points. 0 where there is room.
    func ringTightness(_ rect: CGRect, across: CGFloat, down: CGFloat) -> CGFloat {
        guard let texture else { return 0 }
        let (width, height) = (rect.width * Self.straightPart, rect.height * Self.straightPart)
        let line: CGFloat = 9
        func hidden(_ less: CGFloat) -> CGFloat {
            let (x, y) = (rect.width / 2 + across - less, rect.height / 2 + down - less)
            let sides = [-x, x].map { CGRect(center: CGPoint(x: rect.midX + $0, y: rect.midY), size: CGSize(width: line, height: height)) }
                + [-y, y].map { CGRect(center: CGPoint(x: rect.midX, y: rect.midY + $0), size: CGSize(width: width, height: line)) }
            return sides.reduce(0) { $0 + texture.edges(in: $1) } + less * 2
        }
        return (0 ... Self.longestTighter).map(CGFloat.init).min { hidden($0) < hidden($1) } ?? 0
    }
}

private extension ClosedRange<CGFloat> {
    var length: CGFloat { upperBound - lowerBound }
}
