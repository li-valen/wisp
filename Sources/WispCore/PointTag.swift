import Foundation

/// A place on a screenshot that the companion should fly to, in that image's pixels (top-left origin).
public struct PointTarget: Equatable, Sendable {
    public let x: Double
    public let y: Double
    public let label: String
    /// 1-based position of the screenshot in the request. Nil when the reply did not name a screen.
    public let screen: Int?

    public init(x: Double, y: Double, label: String, screen: Int?) {
        self.x = x
        self.y = y
        self.label = label
        self.screen = screen
    }
}

public struct ParsedReply: Equatable, Sendable {
    /// The reply with every tag removed, ready to speak or show.
    public let spoken: String
    public let target: PointTarget?

    public init(spoken: String, target: PointTarget?) {
        self.spoken = spoken
        self.target = target
    }
}

/// Reads the tag that ends a reply: `[POINT:x,y:label]`, `[POINT:x,y:label:screenN]` or `[POINT:none]`.
///
/// Every tag is removed from the spoken text, wherever it is and however broken it is. Only the last tag can
/// point, and only when it is well formed and no words follow it.
public enum PointTagParser {
    public static func parse(_ text: String) -> ParsedReply {
        let tags = findTags(in: text)
        let lead = String(text[..<(tags.first?.start ?? text.endIndex)])
        let spoken = tags.reduce(lead) { joined(droppingTagStub($0), $1.textAfter) }
        return ParsedReply(
            spoken: droppingTagStub(spoken).trimmingCharacters(in: .whitespacesAndNewlines),
            target: tags.last.flatMap(target)
        )
    }

    // MARK: - Finding tags

    private struct Tag {
        let start: String.Index
        /// The tag itself, or nil when it was never closed.
        let body: Substring?
        /// What follows the tag, up to the next one.
        let textAfter: Substring
    }

    /// "[POINT" in any case. "[pointer]" and "[Points: 5]" are ordinary text. Matching by scalar means a combining
    /// mark attached to a bracket cannot hide the tag.
    private static var opener: Regex<Substring> {
        #/\[[\s\p{M}\p{Cf}]*POINT(?:(?=none)|(?!\p{L}))/#.ignoresCase().matchingSemantics(.unicodeScalar)
    }

    private static func findTags(in text: String) -> [Tag] {
        let starts = text.matches(of: opener).map(\.range.lowerBound)
        let ends = starts.dropFirst() + [text.endIndex]
        return zip(starts, ends).map { start, end in tag(in: text[start..<end]) }
    }

    /// `region` starts at a tag and stops before the next one. An unclosed tag takes the whole region: losing a few
    /// words is better than reading half a tag aloud.
    private static func tag(in region: Substring) -> Tag {
        guard let (close, end) = closingBrackets(in: region) else {
            return Tag(start: region.startIndex, body: nil, textAfter: region[region.endIndex...])
        }
        let isOnlyDoubled = region[close..<end].allSatisfy { $0 == "]" || $0.isWhitespace }
        return Tag(
            start: region.startIndex,
            body: region[..<(isOnlyDoubled ? close : end)],
            textAfter: region[end...]
        )
    }

    /// Where the tag's brackets first balance, and where the last stray "]" after that ends, so a label such as
    /// "row[3]" or "close ] button" stays in one piece. A new "[" after the balance point is ordinary text.
    private static func closingBrackets(in region: Substring) -> (close: String.Index, end: String.Index)? {
        let scalars = region.unicodeScalars
        var depth = 0
        var found: (close: String.Index, end: String.Index)?
        for index in scalars.indices {
            switch scalars[index] {
            case "[":
                if found != nil { return found }
                depth += 1
            case "]":
                depth -= 1
                guard depth <= 0 else { continue }
                let next = scalars.index(after: index)
                found = (found?.close ?? next, next)
            default:
                continue
            }
        }
        return found
    }

    // MARK: - Reading the target

    /// Coordinates are limited to six digits, far beyond any screenshot, so they are always finite. The screen may also
    /// be written the way the pictures are captioned, as in "Screen 2 of 2".
    private static var pointForm: Regex<(Substring, Substring, Substring, Substring, Substring?)> {
        #/\[[\s\p{M}\p{Cf}]*POINT\s?:\s?([0-9]{1,6}(?:\.[0-9]{1,6})?)\s?,\s?([0-9]{1,6}(?:\.[0-9]{1,6})?)\s?:(.*?)(?:\s?:\s?screen\s?\#?([0-9]+)(?:\s?of\s?[0-9]+)?)?\s?\]/#
            .ignoresCase()
            .matchingSemantics(.unicodeScalar)
    }

    /// A last part that was meant as a screen but has no usable number, such as "screenN" or "screen two". Names like
    /// "Screen Time" are ordinary labels.
    private static var brokenScreen: Regex<Substring> {
        #/\s?screen(?:\s?(?:[0-9\#?\-].*|\p{L}|one|two|three|four))?/#.ignoresCase()
    }

    private static func target(of tag: Tag) -> PointTarget? {
        guard let body = tag.body, !tag.textAfter.hasLettersOrDigits else { return nil }
        let line = body.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard let match = line.wholeMatch(of: pointForm),
              let x = Double(match.1), let y = Double(match.2) else { return nil }
        let label = match.3.trimmingCharacters(in: .whitespaces)
        guard !label.isEmpty else { return nil }
        guard let number = match.4 else {
            // Without its screen, the point would be drawn on whichever screen has the pointer.
            return endsInBrokenScreen(label) ? nil : PointTarget(x: x, y: y, label: label, screen: nil)
        }
        guard let screen = Int(number), screen >= 1 else { return nil }
        return PointTarget(x: x, y: y, label: label, screen: screen)
    }

    private static func endsInBrokenScreen(_ label: String) -> Bool {
        guard let colon = label.lastIndex(of: ":") else { return false }
        return label[label.index(after: colon)...].wholeMatch(of: brokenScreen) != nil
    }

    // MARK: - Joining what is left

    private static let word = "POINT"

    /// Drops a tag that was cut off before its name was complete, such as "[" or "[POI", from the end of the text.
    /// Doing this before each join also means that removing one tag can never assemble another.
    private static func droppingTagStub(_ text: String) -> String {
        var kept = text[...]
        while let last = kept.unicodeScalars.lastIndex(where: { !canFollowBracket($0) }),
              kept.unicodeScalars[last] == "[" {
            let letters = kept.unicodeScalars[last...].dropFirst().filter(\.properties.isAlphabetic)
            guard word.hasPrefix(String(String.UnicodeScalarView(letters)).uppercased()) else { break }
            kept = kept[..<last]
        }
        return String(kept)
    }

    private static func canFollowBracket(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .nonspacingMark, .spacingMark, .enclosingMark, .format: return true
        default: return scalar.properties.isWhitespace || word.contains(scalar.properties.uppercaseMapping)
        }
    }

    /// Closes the gap a tag leaves: one space between words, none before punctuation, line breaks kept.
    private static func joined(_ left: String, _ right: Substring) -> String {
        let isSpace: (Character) -> Bool = { $0.isWhitespace && !$0.isNewline }
        let tail = right.drop(while: isSpace)
        guard let next = tail.first else { return left }
        let head = left[..<(left.lastIndex { !isSpace($0) }.map(left.index(after:)) ?? left.startIndex)]
        guard let previous = head.last else { return String(tail) }
        if !tail.hasLettersOrDigits, previous.endsSentence { return left }
        let needsSpace = !previous.isNewline && !next.isNewline && !",;:)".contains(next) && !next.endsSentence
        return head + (needsSpace ? " " : "") + tail
    }
}

extension StringProtocol {
    /// False for text that has nothing to say, such as leftover punctuation.
    var hasLettersOrDigits: Bool { contains { $0.isLetter || $0.isNumber } }
}

extension Character {
    /// Full-width marks (。！？) end a sentence without a space after them.
    var isFullWidthStop: Bool { "\u{3002}\u{FF01}\u{FF1F}".contains(self) }
    var endsSentence: Bool { ".!?\u{2026}".contains(self) || isFullWidthStop }

    /// Full-width marks (、，；：) make a pause without a space after them.
    var isFullWidthPause: Bool { "\u{3001}\u{FF0C}\u{FF1B}\u{FF1A}".contains(self) }
    var endsClause: Bool { ",;:".contains(self) || isFullWidthPause }
}
