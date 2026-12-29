import Foundation

/// A pattern for the words of a question. Compiling one takes longer than searching with it, so keep it in a constant.
public struct WordPattern: @unchecked Sendable {  // NSRegularExpression never changes and may be used from any thread
    private let expression: NSRegularExpression

    /// Only for patterns written in the code. One that cannot be read is a mistake there, which the first test to use it finds.
    public init(_ pattern: String) {
        do {
            expression = try NSRegularExpression(pattern: pattern)
        } catch {
            preconditionFailure("Not a pattern: \(pattern)")
        }
    }

    public func matches(_ text: String) -> Bool { expression.firstMatch(in: text, range: Self.whole(text)) != nil }

    public func replacing(in text: String, with replacement: String) -> String {
        expression.stringByReplacingMatches(in: text, range: Self.whole(text), withTemplate: replacement)
    }

    /// What its groups have found, "" for one that is not there. Nil without a match.
    func parts(of text: String) -> [String]? {
        expression.firstMatch(in: text, range: Self.whole(text)).map { match in
            (1..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
        }
    }

    private static func whole(_ text: String) -> NSRange { NSRange(location: 0, length: text.utf16.count) }
}
