import AppKit
import CoreText

/// A part of a paragraph on a board of text.
public struct StyledRun: Equatable, Sendable {
    public enum Style: Equatable, Sendable { case plain, bold, code }

    public let run: LabelRun
    public let style: Style

    init(_ run: LabelRun, _ style: Style = .plain) { (self.run, self.style) = (run, style) }
}

/// Text with the marks that Claude puts into it: `**bold**`, `` `code` `` and `$math$`. Wisp's own part of the math.
///
/// Code is read first, so that a `$` in it is a dollar sign.
public enum StyledText {
    public static func runs(in text: String) -> [StyledRun] {
        parts(of: text, #/`([^`]+)`/#) { [StyledRun(.text($0), .code)] } between: { words in
            parts(of: words, #/\*\*(\S(?:.*?\S)?)\*\*/#) { styled($0, .bold) } between: { styled($0, .plain) }
        }
    }

    /// The text as it is read or pasted: without its marks, and with formulas in letters.
    public static func plain(_ text: String) -> String {
        runs(in: text).map { run in
            switch run.run {
            case let .text(words): words
            case let .math(latex): PlainMath.text(latex)
            }
        }.joined()
    }

    public static func hasMath(_ text: String) -> Bool { runs(in: text).contains { if case .math = $0.run { true } else { false } } }

    /// Changes the words, and neither code nor formulas.
    public static func mapWords(of text: String, _ change: (String) -> String) -> String {
        pieces(of: text, keeping: text.matches(of: #/`[^`]+`/#).map(\.range)).map { part, isCode in
            isCode ? part : pieces(of: part, keeping: InlineMath.ranges(in: part)).map { $1 ? $0 : change($0) }.joined()
        }.joined()
    }

    private static func pieces(of text: String, keeping ranges: [Range<String.Index>]) -> [(String, isKept: Bool)] {
        let ends = [text.startIndex] + ranges.map(\.upperBound)
        let between = zip(ends, ranges.map(\.lowerBound) + [text.endIndex]).map { (String(text[$0 ..< $1]), isKept: false) }
        return zip(between, ranges).flatMap { [$0, (String(text[$1]), isKept: true)] } + between.suffix(1)
    }

    /// Broken into lines no wider than `width`. A line break in the text starts a new one.
    public static func block(_ text: String, _ face: MathTypeface, bold: CTFont, code: CTFont, width: CGFloat) -> MathTextBlock {
        MathTextBlock(text.split(separator: "\n", omittingEmptySubsequences: false).flatMap { line in
            MathTextSetter(MathTextParts(runs(in: String(line)), face, bold: bold, code: code), width: max(width, 1)).lines(isBalanced: false)
        })
    }

    /// A line of code, in which nothing has a meaning. What does not fit goes on below, `hanging` points narrower, so that it can stand
    /// further in and is not taken for the next line.
    public static func code(_ text: String, _ face: MathTypeface, width: CGFloat, hanging: CGFloat) -> (first: MathTextBlock, rest: MathTextBlock?) {
        func block(_ text: String, _ width: CGFloat) -> MathTextBlock {
            MathTextBlock(MathTextSetter(MathTextParts([.text(text)], face), width: max(width, 1)).lines(isBalanced: false))
        }
        let (whole, width) = (text as NSString, max(width, 1))
        let typesetter = CTTypesetterCreateWithAttributedString(NSAttributedString(string: text, attributes: MathTypeface.attributes(face.font)))
        let most = max(CTTypesetterSuggestClusterBreak(typesetter, 0, Double(width) + 0.01), 1)
        guard most < whole.length else { return (block(text, width), nil) }
        // Between two words, and not inside of a path or an address. A long word is broken where the room ends, or it would leave most of the
        // line empty.
        let blank = whole.rangeOfCharacter(from: .whitespaces, options: .backwards, range: NSRange(location: 0, length: most + 1))
        let count = blank.location != NSNotFound && blank.location > most / 2 ? min(blank.location + 1, whole.length) : most
        return (block(whole.substring(to: count), width), block(whole.substring(from: count), width - hanging))
    }

    private static func styled(_ text: String, _ style: StyledRun.Style) -> [StyledRun] { MathText.runs(in: text).map { StyledRun($0, style) } }

    private static func parts(
        of text: String, _ mark: Regex<(Substring, Substring)>, inside: (String) -> [StyledRun], between: (String) -> [StyledRun]
    ) -> [StyledRun] {
        var (runs, start) = ([StyledRun](), text.startIndex)
        for match in text.matches(of: mark) {
            runs += start < match.range.lowerBound ? between(String(text[start ..< match.range.lowerBound])) : []
            runs += inside(String(match.output.1))
            start = match.range.upperBound
        }
        return runs + (start < text.endIndex ? between(String(text[start...])) : [])
    }
}
