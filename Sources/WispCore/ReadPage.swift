import CoreGraphics
import Foundation

/// A word on a screen, as it was read off a picture.
public struct ReadWord: Equatable, Sendable {
    public let text: String
    public let frame: CGRect

    public init(_ text: String, _ frame: CGRect) { (self.text, self.frame) = (text, frame) }
}

/// What can be read on a picture of a screen: its lines from the top, each with its words from the left. Places are pixels of the picture.
public struct ReadPage: Equatable, Sendable {
    public let size: CGSize
    public let lines: [[ReadWord]]

    /// A picture is about this wide for all distances in `WordAim`.
    static let usualWidth: CGFloat = 1600
    /// How many pixels a point of such a picture has here.
    var scale: CGFloat { size.width / Self.usualWidth }

    public init(size: CGSize, lines: [[ReadWord]]) {
        (self.size, self.lines) = (size, lines.filter { !$0.isEmpty }.sorted { $0[0].frame.midY < $1[0].frame.midY })
    }

    /// The words that lie in a place by at least half.
    public func words(in place: CGRect) -> [ReadWord] {
        lines.joined().filter { word in
            let shared = word.frame.intersection(place)
            return !shared.isNull && shared.width * shared.height * 2 >= min(word.frame.width, place.width) * min(word.frame.height, place.height)
        }
    }

    /// The one place where these words stand, on one line and in this order. Capitals and the signs around a word do not count. Nil if they stand nowhere,
    /// or more than once.
    public func onlyPlace(of words: String) -> CGRect? {
        let wanted = words.split(whereSeparator: \.isWhitespace).map { Self.plain(String($0)) }.filter { !$0.isEmpty }
        guard !wanted.isEmpty else { return nil }
        let places = lines.flatMap { line -> [CGRect] in
            let known = line.map { (text: Self.plain($0.text), word: $0) }.filter { !$0.text.isEmpty }
            guard known.count >= wanted.count else { return [] }
            return (0 ... known.count - wanted.count).compactMap { start in
                let part = known[start ..< start + wanted.count]
                return part.map(\.text) == wanted ? part.map(\.word).frame : nil
            }
        }
        return places.count == 1 ? places[0] : nil
    }

    private static func plain(_ word: String) -> String { word.lowercased().trimmingCharacters(in: .alphanumerics.inverted) }
}

extension [ReadWord] {
    var frame: CGRect { reduce(.null) { $0.union($1.frame) } }
}
