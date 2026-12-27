import Foundation

/// One line on a board of text. How a line becomes a heading, a step or a point is adapted from Freefall (MIT, see THIRD_PARTY.md).
public struct TextLine: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case heading, paragraph, point, code
        /// With the number that it was written with.
        case step(Int)
    }

    public let kind: Kind
    /// Without the sign at its start. It may hold `**bold**`, `` `code` ``, `$math$` and line breaks, but code is just what it says.
    public let text: String

    public init(_ kind: Kind, _ text: String) { (self.kind, self.text) = (kind, text) }

    /// Reads the sign at the start: "## ", "- " or "1. ".
    public init(reading text: String) {
        if let match = text.prefixMatch(of: #/#{1,3}\s+/#) {
            self.init(.heading, String(text[match.range.upperBound...]))
        } else if let match = text.prefixMatch(of: #/[-*•]\s+/#) {
            self.init(.point, String(text[match.range.upperBound...]))
        } else if let match = text.prefixMatch(of: #/(\d{1,3})[.)]\s+/#), let number = Int(match.output.1) {
            self.init(.step(number), String(text[match.range.upperBound...]))
        } else {
            self.init(.paragraph, text)
        }
    }

    /// With its sign, as `init(reading:)` reads it.
    var written: String {
        switch kind {
        case .heading: "## " + text
        case .point: "- " + text
        case let .step(number): "\(number). " + text
        case .paragraph, .code: text
        }
    }
}

public enum TextLimits {
    /// On one board.
    public static let lines = 60
    /// In one answer without another `@board`: a long text goes on on the next board.
    public static let linesOfAnswer = 180
    /// Lines are counted through all boards of a text, and more can be added later.
    static let highestNumber = 999
    /// Characters in a line. A longer one is cut where everybody can see it, because nobody would miss a line that is not there.
    public static let lineLength = 1000
}
