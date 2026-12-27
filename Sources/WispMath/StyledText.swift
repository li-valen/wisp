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
        pieces(of: text, keeping: text.matches(of: #/`[^`]+`/#).map(\.range)).flatMap { part, isCode in
            isCode ? [StyledRun(.text(String(part.dropFirst().dropLast())), .code)] : pieces(of: part, keeping: boldParts(of: part)).flatMap { words, isBold in
                isBold ? styled(String(words.dropFirst(2).dropLast(2)), .bold) : styled(words, .plain)
            }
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
            isCode ? part : pieces(of: part, keeping: InlineMath.ranges(in: part).filter { !isPath($0, in: part) }).map { $1 ? $0 : change($0) }.joined()
        }.joined()
    }

    private static func pieces(of text: String, keeping ranges: [Range<String.Index>]) -> [(String, isKept: Bool)] {
        let ends = [text.startIndex] + ranges.map(\.upperBound)
        let between = zip(ends, ranges.map(\.lowerBound) + [text.endIndex]).map { (String(text[$0 ..< $1]), isKept: false) }
        return (zip(between, ranges).flatMap { [$0, (String(text[$1]), isKept: true)] } + between.suffix(1)).filter { !$0.0.isEmpty }
    }

    // MARK: - What only looks like a mark

    /// `$HOME/bin:$PATH` is no formula. This text gets pasted, so a lost dollar sign counts more here than on a label.
    private static func isPath(_ formula: Range<String.Index>, in text: String) -> Bool {
        text[formula.upperBound...].first.map { $0.isUppercase || $0 == "_" } ?? false
    }

    /// Where `**bold**` is, with its marks. They stand at the edges of words, and `2**10` is a power. Chinese has no blanks between words.
    private static func boldParts(of text: String) -> [Range<String.Index>] {
        func isInWord(_ letter: Character?) -> Bool { letter.map { $0.isCased || ($0.isASCII && $0.isNumber) } ?? false }
        var (parts, start) = ([Range<String.Index>](), text.startIndex)
        while let part = text[start...].firstMatch(of: #/\*\*\S(?:.*?\S)?\*\*/#)?.range {
            let isBold = !isInWord(text[..<part.lowerBound].last) && !isInWord(text[part.upperBound...].first)
            parts += isBold ? [part] : []
            start = isBold ? part.upperBound : text.index(part.lowerBound, offsetBy: 2)
        }
        return parts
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

    private static func styled(_ text: String, _ style: StyledRun.Style) -> [StyledRun] {
        let paths = InlineMath.ranges(in: text).filter { isPath($0, in: text) }
        let words = paths.isEmpty ? text : pieces(of: text, keeping: paths).map { $1 ? $0.replacing("$", with: "\\$") : $0 }.joined()
        return MathText.runs(in: words).map { StyledRun($0, style) }
    }
}
