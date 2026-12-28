import CoreGraphics

// Wisp's own: whole words, and the room between them and what stands beside them.

/// Words on one line, and how far away the next thing is on each side.
struct FoundWords {
    let frame: CGRect
    let left: CGFloat
    let right: CGFloat
    var above: CGFloat = .infinity
    var below: CGFloat = .infinity

    /// Closer than this there is no room for the line of a loop.
    private static let leastSide: CGFloat = 8, leastRow: CGFloat = 3

    /// They are in the middle of a text, and do not stand alone.
    var isCrowded: Bool { isCrowded(within: Self.leastSide) }
    func isCrowded(within side: CGFloat) -> Bool { min(left, right) < side || min(above, below) < Self.leastRow }
}

extension MarkGround {
    /// How wide the gap between two words is at least, as a part of the height of their line and in points. Between letters there is less.
    private static let wordGap: CGFloat = 0.18, leastWordGap: CGFloat = 3
    /// In some fonts it is less, and then letters touch each other. From one word to the next it is at least this far, as a part of the height.
    private static let narrowGap: CGFloat = 2, wordStep: CGFloat = 2.2
    /// As a part of the height of its line. Something longer is no word.
    private static let longestWord: CGFloat = 14
    /// So much of a word has to be meant.
    private static let meantPart: CGFloat = 0.5
    /// How far a word may reach out of the place that was sent, as a part of its width and at least. Something that goes on is a line or a picture.
    private static let sentPart: CGFloat = 0.5, sentReach: CGFloat = 34
    /// Of a letter, as a part of the height of its line.
    private static let longestTail: CGFloat = 0.45
    /// Further away nothing is in the way.
    private static let sideRoom: CGFloat = 26
    /// Edges along one row of letters, for each part of its width that is as long as it is high. A bar or a frame has fewer.
    private static let letterEdges: CGFloat = 1.1
    /// What may be left over in a place that holds nothing but some words, as a part of the edges in them and at least.
    private static let restPart: CGFloat = 0.05, leastRest: CGFloat = 8

    /// The lines of text that somebody means who goes around `rect`, each with its words whole. Empty if there is something else, or more than that.
    func text(in rect: CGRect) -> [FoundWords] {
        guard let texture else { return [] }
        let lines = lines(around: rect, texture).filter { min($0.upperBound, rect.maxY) - max($0.lowerBound, rect.minY) >= $0.length / 2 }
        let spans = lines.compactMap { words(on: $0, from: rect.minX, to: rect.maxX, texture) }
        guard let highest = lines.map(\.length).max(), spans.count == lines.count, spans.allSatisfy({ isText($0.frame, texture) }) else { return [] }
        let found = spans.reduce(CGRect.null) { $0.union($1.frame) }, reach = max(rect.width * Self.sentPart, Self.sentReach)
        guard found.minX > rect.minX - reach, found.maxX < rect.maxX + reach else { return [] }
        // Some words in a button or a card are not all of it. Around one word, a letter beside it counts for more, and in the middle of a text all
        // the rest is other words.
        let isWide = found.width > min(rect.width * 0.75, rect.width - 10) || spans.count == 1 && spans[0].isCrowded
        let isMost = isWide && found.height > rect.height * 0.35 && rect.height < found.height + highest * 1.6
        return isMost || isAlone(found, in: rect, texture) ? spans.map { whole($0, texture) } : []
    }

    /// With the tails of its letters, and with the room above and below.
    private func whole(_ words: FoundWords, _ texture: ScreenTexture) -> FoundWords {
        let found = words.frame, tails = tails(under: found, limit: found.height * Self.longestTail, texture)
        let frame = CGRect(x: found.minX - 1, y: found.minY - 2, width: found.width + 2, height: found.height + tails + 4)
        return FoundWords(
            frame: frame, left: words.left - 1, right: words.right - 1, above: room(from: frame, down: false, texture), below: room(from: frame, down: true, texture)
        )
    }

    /// Letters are full of edges, and a bar in a chart only has two ends.
    private func isText(_ words: CGRect, _ texture: ScreenTexture) -> Bool {
        let middle = CGRect(x: words.minX, y: words.midY - words.height / 4, width: words.width, height: words.height / 2)
        return texture.edges(in: middle) / max(middle.height, 1) >= Self.letterEdges * words.width / max(words.height, 1)
    }

    /// Around the words there is nothing but empty paper.
    private func isAlone(_ words: CGRect, in rect: CGRect, _ texture: ScreenTexture) -> Bool {
        let inside = texture.edges(in: words.intersection(rect)), tails = CGRect(x: words.minX, y: words.maxY, width: words.width, height: words.height * Self.longestTail)
        let rest = texture.edges(in: rect) - inside - texture.edges(in: tails.intersection(rect))
        return rest < max(Self.leastRest, inside * Self.restPart)
    }

    /// From the start of the first word to the end of the last one. One that is cut by an end counts as a whole, or not at all if most of it is outside.
    func words(on line: ClosedRange<CGFloat>, from left: CGFloat, to right: CGFloat, _ texture: ScreenTexture) -> FoundWords? {
        let reach = line.length * Self.longestWord, search = left - reach ... right + reach
        let all = runs(on: line, in: search, texture)
        func meant(_ run: ClosedRange<CGFloat>) -> CGFloat {
            (min(run.upperBound, right) - max(run.lowerBound, left)) / max(min(run.length, right - left), 1)
        }
        let met = all.indices.filter { meant(all[$0]) > 0 }, most = met.map { meant(all[$0]) }.max() ?? 0
        let whole = met.filter { meant(all[$0]) >= min(Self.meantPart, most) }
        guard let first = whole.first, let last = whole.last else { return nil }
        // What goes on to the end of the search is a picture or the edge of a window. It stays cut where it was sent.
        let start = all[first].lowerBound <= search.lowerBound + 1 ? max(left, all[first].lowerBound) : all[first].lowerBound
        let end = all[last].upperBound >= search.upperBound - 1 ? min(right, all[last].upperBound) : all[last].upperBound
        return FoundWords(
            frame: CGRect(x: start, y: line.lowerBound, width: end - start, height: line.length),
            left: first > 0 ? start - all[first - 1].upperBound : .infinity, right: last + 1 < all.count ? all[last + 1].lowerBound - end : .infinity
        )
    }

    /// Where there is something on a line, cut at every gap that is as wide as one between two words.
    private func runs(on line: ClosedRange<CGFloat>, in search: ClosedRange<CGFloat>, _ texture: ScreenTexture) -> [ClosedRange<CGFloat>] {
        let inked = stride(from: search.lowerBound, to: search.upperBound, by: 1).filter {
            texture.edges(in: CGRect(x: $0, y: line.lowerBound, width: 1, height: line.length)) >= 1
        }
        let narrow = Self.runs(of: inked, cutAt: Self.narrowGap)
        guard let first = narrow.first, let last = narrow.last, narrow.count > 2 else { return Self.runs(of: inked, cutAt: max(Self.leastWordGap, line.length * Self.wordGap)) }
        let isWords = last.upperBound - first.lowerBound > CGFloat(narrow.count) * line.length * Self.wordStep
        return isWords ? narrow : Self.runs(of: inked, cutAt: max(Self.leastWordGap, line.length * Self.wordGap))
    }

    private static func runs(of inked: [CGFloat], cutAt gap: CGFloat) -> [ClosedRange<CGFloat>] {
        // An edge is counted at the point before it, so something starts a point later.
        inked.reduce(into: [ClosedRange<CGFloat>]()) { runs, x in
            guard let last = runs.last, x - last.upperBound < gap else { return runs.append(x + 1 ... x + 1) }
            runs[runs.count - 1] = last.lowerBound ... max(x + 1, last.upperBound)
        }
    }

    /// How far some letters of these words hang down below their line, as in a heading. If that has no end, it is something else.
    private func tails(under words: CGRect, limit: CGFloat, _ texture: ScreenTexture) -> CGFloat {
        let end = stride(from: 0, through: limit, by: 1).first { texture.edges(in: CGRect(x: words.minX, y: words.maxY + $0, width: words.width, height: 1)) < 1 }
        return end ?? 0
    }

    /// How far the next line above or below some words is, the tails of its letters included.
    private func room(from frame: CGRect, down: Bool, _ texture: ScreenTexture) -> CGFloat {
        let middle = frame.insetBy(dx: frame.width * 0.12, dy: 0)
        return stride(from: 0, to: Self.sideRoom, by: 1).first {
            texture.edges(in: CGRect(x: middle.minX, y: down ? middle.maxY + $0 : middle.minY - $0 - 1, width: middle.width, height: 1)) >= 2
        } ?? .infinity
    }
}

extension ClosedRange<CGFloat> {
    var length: CGFloat { upperBound - lowerBound }
}
