import AppKit
import CoreText

/// The type for formulas that could not be read: the letters of the math font, a little smaller, in ordinary lines.
enum PlainType {
    /// The size, where 1 is that of a formula.
    static let size: CGFloat = 0.85
    private static let small: CGFloat = 0.72
    private static let raise = (up: CGFloat(0.36), down: CGFloat(-0.14))

    /// Core Text takes what the math font lacks from other fonts, so any text can be set in it.
    static func font(_ size: CGFloat) -> NSFont {
        guard MathResources.isAvailable else { return NSFont.systemFont(ofSize: size) }
        return MathInk.font.ctFont(withSize: size) as NSFont
    }

    /// `text` comes from `PlainMath`. Its small digits, which the font does not have, are ordinary ones that are made small.
    static func attributed(_ text: String, _ em: CGFloat) -> NSAttributedString {
        let whole = NSMutableAttributedString()
        for character in text {
            guard let small = PlainSigns.smallDigits[character] else {
                whole.append(NSAttributedString(string: String(character), attributes: MathTypeface.attributes(font(em))))
                continue
            }
            var attributes = MathTypeface.attributes(font(em * Self.small))
            attributes[NSAttributedString.Key(kCTBaselineOffsetAttributeName as String)] = em * (small.isRaised ? raise.up : raise.down)
            whole.append(NSAttributedString(string: String(small.digit), attributes: attributes))
        }
        return whole
    }
}

/// One line of it.
final class PlainLine: @unchecked Sendable {
    private static let em: CGFloat = 100
    let width: CGFloat
    let ascent: CGFloat = 0.72 * PlainType.size
    let descent: CGFloat = 0.26 * PlainType.size
    private let line: CTLine

    init(_ text: String) {
        line = CTLineCreateWithAttributedString(PlainType.attributed(text, Self.em * PlainType.size))
        width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) / Self.em
    }

    func draw(in cg: CGContext, _ tint: MathTint) {
        cg.scaleBy(x: 1 / Self.em, y: 1 / Self.em)
        cg.textMatrix = .identity
        cg.setFillColor(tint.cgColor)
        cg.textPosition = .zero
        CTLineDraw(line, cg)
    }
}

extension MathText {
    /// A formula that could not be read, in lines no wider than `width`, for a board where formulas are `em` points large.
    public static func plain(_ latex: String, em: CGFloat, width: CGFloat) -> MathTextBlock {
        let size = em * PlainType.size
        let text = PlainType.attributed(PlainMath.styled(latex), size)
        let typesetter = CTTypesetterCreateWithAttributedString(text)
        var (lines, start): ([MathTextBlock.Line], Int) = ([], 0)
        while start < text.length {
            let count = max(1, CTTypesetterSuggestLineBreak(typesetter, start, Double(max(width, 1))))
            let line = CTTypesetterCreateLine(typesetter, CFRange(location: start, length: min(count, text.length - start)))
            let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line))
            lines.append(.init(line: line, width: width, math: [], above: size * 0.95, below: size * 0.4))
            start += count
        }
        return MathTextBlock(lines)
    }
}
