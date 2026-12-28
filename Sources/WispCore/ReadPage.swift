import CoreGraphics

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
}

extension [ReadWord] {
    var frame: CGRect { reduce(.null) { $0.union($1.frame) } }
}
