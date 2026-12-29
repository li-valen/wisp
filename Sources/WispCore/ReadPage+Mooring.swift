import CoreGraphics

/// A few words by which a place on a page is found again, once that was scrolled.
extension ReadPage {
    public struct Mooring: Equatable, Sendable {
        public let text: String
        /// Where they are, in pixels.
        public let place: CGRect
    }

    private static let mostWords = 8, mostOptions = 3, linesAround = 6
    /// In pixels of a usual picture. What is farther away can scroll by itself.
    private static let reach: CGFloat = 160

    /// The words in this place, and the lines that they are in: if none of these is in view any more, neither is the place. Without any words in it, the lines
    /// that are nearest. Only what stands on the page once.
    public func moorings(for place: CGRect) -> [Mooring] {
        let nearest = lines.filter { $0.frame.gap(to: place) <= Self.reach * scale }.sorted { $0.frame.gap(to: place) < $1.frame.gap(to: place) }.prefix(Self.linesAround)
        let own = nearest.map { line in (all: Array(line), inside: line.filter { place.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }) }.filter { !$0.inside.isEmpty }
        let found = (own.isEmpty ? nearest.map { Array($0) } : own.map(\.inside) + own.map(\.all)).compactMap { words -> Mooring? in
            let few = Array(words.prefix(Self.mostWords)), text = few.map(\.text).joined(separator: " ")
            return onlyPlace(of: text).map { Mooring(text: text, place: $0) }
        }
        return Array(found.reduce(into: [Mooring]()) { all, next in if !all.contains(next) { all += [next] } }.prefix(Self.mostOptions))
    }
}

private extension CGRect {
    /// 0 if they touch.
    func gap(to other: CGRect) -> CGFloat {
        let across = max(0, other.minX - maxX, minX - other.maxX), down = max(0, other.minY - maxY, minY - other.maxY)
        return hypot(across, down)
    }
}
