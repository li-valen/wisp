import CoreGraphics

// Wisp's own: puts the highlighter on lines of text, and rings between things that stand close together.

extension MarkGround {
    /// How far from where it was sent a line of text may be, at least and as a part of the height of the place, and at most.
    private static let lineReach: CGFloat = 9, reachPart: CGFloat = 0.4, longestReach: CGFloat = 40
    /// More than this is no single line.
    private static let highestLine: CGFloat = 170
    /// The upper or lower edge of a button with round corners is at most this high, and goes on over most of its width.
    private static let highestEdge: CGFloat = 6, edgeShare: CGFloat = 0.7
    /// How much of the paper around the words the highlighter takes, as a part of their height and at least.
    private static let markerMargin: CGFloat = 0.26, leastMargin: CGFloat = 3
    /// How far the ink of the highlighter runs past the words, and what it leaves free before the next one.
    private static let markerEnd: CGFloat = MarkShape.markerAir + 2.5, markerGap: CGFloat = 0.5
    /// Fewer edges than this are no words, and half of what stays free between two strokes.
    private static let leastInk: CGFloat = 6, strokeGap: CGFloat = 0.4
    /// What a text to read looks like: how high its letters are, how far apart its lines, and how full.
    private static let highestLetters: CGFloat = 48, widestStep: CGFloat = 2.4, filledPart: CGFloat = 0.6, fullLine: CGFloat = 0.5
    private static let longestTighter = 5
    /// A highlighter goes over a line of text, or over a few. What is higher and has little to read in it is a picture.
    private static let highestStroke: CGFloat = 64, leastFilled: CGFloat = 0.15
    /// The part of a side along which a ring runs straight.
    private static let straightPart: CGFloat = 0.5

    // MARK: The highlighter

    /// One band for each line of text that `rect` is about, from its first word to its last. None if there is nothing to highlight, and
    /// `rect` itself when there is no picture, or one in which no line can be told from the rest.
    func bands(over rect: CGRect) -> [CGRect] {
        guard let texture else { return [rect] }
        let unread = texture.edges(in: rect) < Self.leastInk ? [] : [rect]
        let lines = lines(around: rect, texture)
        func shared(_ line: ClosedRange<CGFloat>) -> CGFloat { min(line.upperBound, rect.maxY) - max(line.lowerBound, rect.minY) }
        guard let nearest = lines.max(by: { shared($0) < shared($1) }), shared(nearest) > 0 else { return unread }
        let isOne = rect.height < nearest.length * 2
        let meant = isOne ? [nearest] : lines.filter { shared($0) >= $0.length / 2 }
        let bands = meant.compactMap { line -> CGRect? in
            guard let words = words(on: line, from: rect.minX, to: rect.maxX, texture) else { return nil }
            let height = Self.height(of: line, among: meant)
            let margin = max(Self.leastMargin, (height * Self.markerMargin).rounded())
            // Between two words there is less room than its ends take.
            let (start, end) = (max(0, Self.markerEnd + Self.markerGap - words.left), max(0, Self.markerEnd + Self.markerGap - words.right))
            return CGRect(x: words.frame.minX + start, y: line.lowerBound - margin, width: words.frame.width - start - end, height: height + margin * 2)
        }
        return bands.isEmpty ? unread : Self.apart(bands)
    }

    /// Whether an area for the highlighter is something else than words: much higher than a line, and what looks like lines in it fills hardly any of it. A
    /// triangle with a letter at its side got two crooked bars.
    func isPicture(_ rect: CGRect) -> Bool {
        guard texture != nil, rect.height > Self.highestStroke else { return false }
        let bands = bands(over: rect)
        guard !bands.isEmpty, bands != [rect] else { return !bands.isEmpty }
        let filled = bands.reduce(0) { $0 + $1.width * $1.height } / max(rect.width * rect.height, 1)
        return filled < Self.leastFilled && !bands.contains { $0.width > rect.width / 2 }
    }

    /// Two strokes that lie on each other would show a darker stripe, so each ends in the middle between them.
    private static func apart(_ bands: [CGRect]) -> [CGRect] {
        bands.indices.map { index in
            let band = bands[index]
            let top = index > 0 ? max(band.minY, (bands[index - 1].maxY + band.minY) / 2 + strokeGap) : band.minY
            let bottom = index + 1 < bands.count ? min(band.maxY, (band.maxY + bands[index + 1].minY) / 2 - strokeGap) : band.maxY
            return CGRect(x: band.minX, y: top, width: band.width, height: bottom - top)
        }
    }

    /// The strokes over a paragraph are all as high as the one over its highest line. Whether a letter hangs down does not show.
    private static func height(of line: ClosedRange<CGFloat>, among lines: [ClosedRange<CGFloat>]) -> CGFloat {
        lines.map(\.length).filter { $0 <= line.length * 1.5 }.max() ?? line.length
    }

    /// The lines of text in and near an area, from the top. What runs over the edge of the search is none, and neither is a picture.
    func lines(around rect: CGRect, _ texture: ScreenTexture) -> [ClosedRange<CGFloat>] {
        let reach = max(Self.lineReach, min(rect.height * Self.reachPart, Self.longestReach))
        let (top, bottom) = ((rect.minY - reach).rounded(.down), (rect.maxY + reach).rounded(.up))
        let rows = stride(from: top, to: bottom, by: 1).map { texture.edges(in: CGRect(x: rect.minX, y: $0, width: rect.width, height: 1)) }
        // Fewer are the tails that hang down from a line, or dirt. Most of a wide area can be empty, so its fullest row counts, too.
        let least = max(min(rect.width / 20, (rows.max() ?? 0) / 5), 1)
        let cores = rows.indices.split { rows[$0] < least }.map { $0.startIndex ..< $0.endIndex }.filter { row in
            row.count > Int(Self.highestEdge) || !row.contains { rows[$0] > rect.width * Self.edgeShare }
        }
        return Self.joined(cores, rows).map { top + CGFloat($0.lowerBound) ... top + CGFloat($0.upperBound) }
            .filter { $0.lowerBound > top && $0.upperBound < bottom && $0.length >= 4 && $0.length <= Self.highestLine }
    }

    /// In large letters, few rows between the tops of the high ones and all the others have ink, but none is empty.
    private static func joined(_ cores: [Range<Int>], _ rows: [CGFloat]) -> [Range<Int>] {
        cores.reversed().reduce(into: [Range<Int>]()) { lines, tops in
            guard let line = lines.last, tops.count * 2 < line.count, line.upperBound - tops.lowerBound < line.count * 3,
                  rows[tops.upperBound ..< line.lowerBound].allSatisfy({ $0 >= 1 }) else { return lines.append(tops) }
            lines[lines.count - 1] = tops.lowerBound ..< line.upperBound
        }.reversed()
    }

    // MARK: Paragraphs

    enum Paragraph: Equatable {
        case none
        /// Two lines, and one of three or more. Where the text is.
        case short(CGRect), long(CGRect)
    }

    /// Whether an area holds a text to read and nothing else, a heading over it included. The rows of a list or a table stand further apart
    /// than lines do, and the frame of a card or a picture is higher than any line.
    func paragraph(in rect: CGRect) -> Paragraph {
        guard let texture else { return .none }
        let lines = lines(around: rect, texture).filter { $0.upperBound > rect.minY && $0.lowerBound < rect.maxY }
        guard lines.count > 1, let first = lines.first, let last = lines.last, lines.allSatisfy({ $0.length <= Self.highestLetters }) else { return .none }
        // The sides of a card run through the gaps between its lines.
        let gaps = zip(lines, lines.dropFirst()).map { CGRect(x: rect.minX, y: ($0.upperBound + $1.lowerBound) / 2 - 0.5, width: rect.width, height: 1) }
        guard gaps.count(where: { texture.edges(in: $0) > 1 }) * 4 <= gaps.count else { return .none }
        let steps = zip(lines, lines.dropFirst()).map { $1.lowerBound - $0.lowerBound }.sorted(), heights = lines.map(\.length).sorted()
        guard steps[0] < heights[heights.count / 2] * Self.widestStep,
              last.upperBound - first.lowerBound > rect.height * Self.filledPart else { return .none }
        let spans = lines.compactMap { words(on: $0, from: rect.minX, to: rect.maxX, texture) }
        guard let left = spans.map(\.frame.minX).min(), let right = spans.map(\.frame.maxX).max(), spans.count == lines.count else { return .none }
        let full = spans.filter { $0.frame.width > (right - left) * Self.fullLine }
        // A heading and the last line of each paragraph are short, and all begin on the left.
        guard full.count * 3 >= spans.count, spans.allSatisfy({ $0.frame.minX - left < (right - left) * 0.12 }) else { return .none }
        let text = CGRect(x: left, y: first.lowerBound - 3, width: right - left, height: last.upperBound - first.lowerBound + 6)
        return lines.count == 2 ? .short(text) : .long(text)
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
