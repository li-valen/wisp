import CoreGraphics
import WispCanvas

/// A note over the person's screen that is more than a line: `@spotlight x y w h "label"`, and in the same way `@bracket`, `@zoom`, `@before`
/// and `@after`. The places are pixels of the screenshot, as in every other mark.
public struct ScreenNote: Equatable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        /// Dims everything around an area.
        case spotlight
        /// A brace along an area, with its label at the tip.
        case bracket
        /// A small area again, larger, right beside it.
        case zoom
        /// An area as it is, beside a picture of how it was. The app has that picture, not Claude.
        case before
        /// An area as it is, beside the words that would stand there instead: the label.
        case after
    }

    public let kind: Kind
    public let area: CGRect
    /// "" for none.
    public let label: String
    /// Counted from 1.
    public let screen: Int

    /// What Claude is told of, behind `@box` in the line of the prompt that it is in: "as do", and these three. The names say what they do. `after`
    /// and `before` can be read as well, but are for the app to start.
    public static let taught = ["@spotlight", "@bracket", "@zoom"]

    /// For whoever looks for draw lines in the middle of a sentence.
    public static let names = Set(Kind.allCases.map(\.rawValue))

    /// Whether a line is meant to be one, also if it cannot be read.
    static func isNote(_ line: String) -> Bool {
        guard let name = line.split(maxSplits: 1, whereSeparator: \.isWhitespace).first, name.first == "@" else { return false }
        return names.contains(String(name.dropFirst()))
    }

    static let form = "it takes x y w h, a label in quotes and the screen, s2"

    /// The same note for a screen of which only a part was seen: that much further right and down.
    public func moved(by way: CGVector, onto screen: Int) -> ScreenNote {
        ScreenNote(kind, area.offsetBy(dx: way.dx, dy: way.dy), label: label, screen: screen)
    }

    private static let pixels = -100_000.0 ... 100_000
    private static let screens = 1 ... 16

    public init(_ kind: Kind, _ area: CGRect, label: String = "", screen: Int = 1) {
        (self.kind, self.area, self.label, self.screen) = (kind, area.standardized, label, screen)
    }

    /// Nil for another line, and for one with anything wrong in it, as for all marks.
    public init?(line: String) {
        guard var tokens = LineToken.tokens(in: line)?[...], case let .word(name)? = tokens.popFirst(), name.first == "@",
              let kind = Kind(rawValue: String(name.dropFirst())) else { return nil }
        var numbers: [Double] = []
        while numbers.count < 4, case let .word(word)? = tokens.popFirst() {
            guard word.allSatisfy({ $0.isASCII && ($0.isNumber || "+-.".contains($0)) }), let number = Double(word), Self.pixels.contains(number) else { return nil }
            numbers.append(number)
        }
        guard numbers.count == 4, numbers[2] > 0, numbers[3] > 0 else { return nil }
        var (label, screen) = ("", 1)
        if case let .text(text)? = tokens.first {
            label = text
            tokens = tokens.dropFirst()
        }
        if let last = tokens.popFirst() {
            guard case let .word(word) = last, word.first == "s", let number = Int(word.dropFirst()), Self.screens.contains(number) else { return nil }
            screen = number
        }
        // Without its words there is nothing after.
        guard tokens.isEmpty, kind != .after || !label.isEmpty else { return nil }
        self.init(kind, CGRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3]), label: label, screen: screen)
    }
}
