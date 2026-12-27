import AppKit
import CoreText

/// Breaks one text into lines.
struct MathTextSetter {
    private static let smallestShrink: CGFloat = 0.55
    /// Lowercase math letters are as tall as those of the condensed words at this size.
    private static let mathScale: CGFloat = 1.04
    private static let placeholder = "\u{FFFC}"

    private struct Inline {
        let layout: MathLayout
        let index: Int
        let em: CGFloat
        let weight: CGFloat
        var width: CGFloat { (layout.width + weight) * em }
    }

    let isProvisional: Bool
    private let typesetter: CTTypesetter
    private let length: Int
    private let inlines: [Inline]
    private let font: NSFont
    private let width: CGFloat
    private let longest: CGFloat

    init(_ runs: [MathText.Run], _ face: MathTypeface, width: CGFloat) {
        let formulas = runs.map { run -> MathFormula? in
            guard case let .math(latex) = run else { return nil }
            return MathEngine.shared.formula(latex, isDisplay: false)
        }
        isProvisional = formulas.contains { $0?.isProvisional == true }
        let (font, longest) = Self.fitted(runs, formulas, face, width: width)
        let text = NSMutableAttributedString()
        var inlines: [Inline] = []
        for (run, formula) in zip(runs, formulas) {
            // Math that cannot be read becomes words like the others.
            if let formula, !formula.isPlain {
                let inline = Self.inline(formula.whole, at: text.length, face, font: font, width: width)
                text.append(Self.space(for: inline, font))
                inlines.append(inline)
            } else {
                text.append(NSAttributedString(string: Self.words(run), attributes: MathTypeface.attributes(font)))
            }
        }
        (self.font, self.longest, self.width, self.inlines, length) = (font, longest, width, inlines, text.length)
        typesetter = CTTypesetterCreateWithAttributedString(text)
    }

    func lines(isBalanced: Bool) -> [MathTextBlock.Line] {
        let widest = breaks(at: width)
        guard isBalanced, widest.count > 1 else { return widest.map(line) }
        var (low, high) = (longest, width)
        while high - low > 1 {
            let middle = (low + high) / 2
            if breaks(at: middle).count <= widest.count { high = middle } else { low = middle }
        }
        return breaks(at: high).map(line)
    }

    private func breaks(at width: CGFloat) -> [CFRange] {
        var ranges: [CFRange] = []
        var start = 0
        while start < length {
            let count = max(1, CTTypesetterSuggestLineBreak(typesetter, start, Double(width)))
            ranges.append(CFRange(location: start, length: count))
            start += count
        }
        return ranges
    }

    private func line(_ range: CFRange) -> MathTextBlock.Line {
        let line = CTTypesetterCreateLine(typesetter, range)
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line))
        let math = inlines.filter { $0.index >= range.location && $0.index < range.location + range.length }
        // Capitals sit in the middle of a line, so a block looks centered in its shape.
        let height = font.pointSize * 1.06
        let above = (height + font.capHeight) / 2
        let gap = font.pointSize * 0.08
        return MathTextBlock.Line(
            line: line, width: width,
            math: math.map {
                let x = CGFloat(CTLineGetOffsetForStringIndex(line, $0.index, nil)) + $0.weight / 2 * $0.em
                return .init(layout: $0.layout, x: x, em: $0.em, weight: $0.weight)
            },
            above: max(above, (math.map { ($0.layout.ascent + $0.weight / 2) * $0.em }.max() ?? 0) + (math.isEmpty ? 0 : gap)),
            below: max(height - above, (math.map { ($0.layout.descent + $0.weight / 2) * $0.em }.max() ?? 0) + (math.isEmpty ? 0 : gap))
        )
    }

    // MARK: Fitting

    /// The largest font, up to the one asked for, in which every word and formula fits.
    private static func fitted(_ runs: [MathText.Run], _ formulas: [MathFormula?], _ face: MathTypeface, width: CGFloat) -> (NSFont, CGFloat) {
        let words = zip(runs, formulas).flatMap { run, formula -> [String] in
            guard formula?.isPlain ?? true else { return [] }
            let text = Self.words(run)
            return text.split { $0 == " " || $0 == "-" }.map { String($0) + (text.contains("-") ? "-" : "") }
        }
        let math = formulas.compactMap { $0?.isPlain == false ? $0?.whole.width : nil }.max().map { ($0 + face.weight.ink) * mathScale } ?? 0
        func longest(_ font: NSFont) -> CGFloat {
            max(words.map { NSAttributedString(string: $0, attributes: MathTypeface.attributes(font)).size().width }.max() ?? 0, math * font.pointSize)
        }
        var font = face.font
        var word = longest(font)
        while word > width, font.pointSize > face.size * smallestShrink {
            font = face.resized(to: max(face.size * smallestShrink, font.pointSize * min(0.98, width / word))).font
            word = longest(font)
        }
        return (font, min(word, width))
    }

    private static func words(_ run: MathText.Run) -> String {
        switch run {
        case let .words(words): return words
        case let .math(latex): return PlainMath.text(latex)
        }
    }

    // MARK: Math among words

    private static func inline(_ layout: MathLayout, at index: Int, _ face: MathTypeface, font: NSFont, width: CGFloat) -> Inline {
        let em = font.pointSize * mathScale
        let natural = (layout.width + face.weight.ink) * em
        return Inline(layout: layout, index: index, em: natural > width ? em * width / natural * 0.999 : em, weight: face.weight.ink)
    }

    /// One character that is as wide as the formula and draws nothing.
    private static func space(for inline: Inline, _ font: NSFont) -> NSAttributedString {
        let width = Unmanaged.passRetained(InlineWidth(inline.width))
        var callbacks = CTRunDelegateCallbacks(
            version: kCTRunDelegateVersion1, dealloc: { Unmanaged<InlineWidth>.fromOpaque($0).release() }, getAscent: { _ in 0 }, getDescent: { _ in 0 },
            getWidth: { Unmanaged<InlineWidth>.fromOpaque($0).takeUnretainedValue().value }
        )
        guard let delegate = CTRunDelegateCreate(&callbacks, width.toOpaque()) else {
            width.release()
            return NSAttributedString()
        }
        var attributes = MathTypeface.attributes(font)
        attributes[NSAttributedString.Key(kCTRunDelegateAttributeName as String)] = delegate
        return NSAttributedString(string: placeholder, attributes: attributes)
    }
}

private final class InlineWidth {
    let value: CGFloat
    init(_ value: CGFloat) { self.value = value }
}
