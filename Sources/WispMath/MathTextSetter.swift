import AppKit
import CoreText

/// One paragraph with its formulas typeset, before it is broken into lines.
struct MathTextParts {
    let runs: [LabelRun]
    let formulas: [MathFormula?]
    let face: MathTypeface
    /// One for each run.
    let fonts: [NSFont]

    init(_ runs: [LabelRun], _ face: MathTypeface) { self.init(runs, face, fonts: runs.map { _ in face.font }) }

    init(_ styled: [StyledRun], _ face: MathTypeface, bold: CTFont, code: CTFont) {
        self.init(styled.map(\.run), face, fonts: styled.map { $0.style == .plain ? face.font : ($0.style == .bold ? bold : code) as NSFont })
    }

    private init(_ runs: [LabelRun], _ face: MathTypeface, fonts: [NSFont]) {
        self.runs = runs
        self.face = face
        self.fonts = fonts
        formulas = runs.map { run in
            guard case let .math(latex) = run else { return nil }
            let formula = MathRenderer.formula(latex, isDisplay: false)
            // Math that cannot be read becomes words like the others.
            return formula.isPlain ? nil : formula
        }
    }

    var widestFormula: CGFloat { formulas.compactMap { $0.map { width(of: $0.whole) } }.max() ?? 0 }

    func width(of layout: MathLayout) -> CGFloat { (layout.width + face.weight) * face.em }

    func words(_ run: LabelRun) -> String {
        switch run {
        case let .text(words): return words
        case let .math(latex): return PlainMath.text(latex)
        }
    }

    /// The widest thing that cannot be broken.
    var longest: CGFloat {
        let words = zip(runs, formulas).filter { $1 == nil }.flatMap { words($0.0).split(separator: " ") }
        let widths = words.map { NSAttributedString(string: String($0), attributes: MathTypeface.attributes(face.font)).size().width }
        return max(widths.max() ?? 0, widestFormula)
    }
}

/// Breaks one paragraph into lines.
struct MathTextSetter {
    private static let placeholder = "\u{FFFC}"
    /// Between tall math and the line above or below it, in em of the words.
    private static let airAroundMath: CGFloat = 0.08

    private struct Inline {
        let layout: MathLayout
        let index: Int
        let em: CGFloat
    }

    private let typesetter: CTTypesetter
    private let length: Int
    private let inlines: [Inline]
    private let face: MathTypeface
    private let width: CGFloat
    private let longest: CGFloat

    init(_ parts: MathTextParts, width: CGFloat) {
        let text = NSMutableAttributedString()
        var inlines: [Inline] = []
        for (run, (formula, font)) in zip(parts.runs, zip(parts.formulas, parts.fonts)) {
            guard let layout = formula?.whole else {
                text.append(NSAttributedString(string: parts.words(run), attributes: MathTypeface.attributes(font)))
                continue
            }
            let natural = parts.width(of: layout)
            let fit = natural > width ? width / natural * 0.999 : 1
            inlines.append(Inline(layout: layout, index: text.length, em: parts.face.em * fit))
            text.append(Self.space(natural * fit, parts.face.font))
        }
        typesetter = CTTypesetterCreateWithAttributedString(text)
        (length, longest) = (text.length, min(parts.longest, width))
        (face, self.width, self.inlines) = (parts.face, width, inlines)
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
            let count = max(1, CTTypesetterSuggestLineBreak(typesetter, start, Double(width) + 0.01))
            ranges.append(CFRange(location: start, length: min(count, length - start)))
            start += count
        }
        return ranges
    }

    private func line(_ range: CFRange) -> MathTextBlock.Line {
        let line = CTTypesetterCreateLine(typesetter, range)
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line))
        let math = inlines.filter { $0.index >= range.location && $0.index < range.location + range.length }
        let edge = face.weight / 2
        let air = math.isEmpty ? 0 : face.font.pointSize * Self.airAroundMath
        return MathTextBlock.Line(
            line: line, width: width,
            math: math.map {
                let x = CGFloat(CTLineGetOffsetForStringIndex(line, $0.index, nil)) + edge * $0.em
                return .init(layout: $0.layout, x: x, em: $0.em, weight: face.weight)
            },
            above: max(face.baseline, (math.map { ($0.layout.ascent + edge) * $0.em }.max() ?? 0) + air),
            below: max(face.rowHeight - face.baseline, (math.map { ($0.layout.descent + edge) * $0.em }.max() ?? 0) + air)
        )
    }

    /// One character that is as wide as a formula and draws nothing.
    private static func space(_ width: CGFloat, _ font: NSFont) -> NSAttributedString {
        let box = Unmanaged.passRetained(InlineWidth(width))
        var callbacks = CTRunDelegateCallbacks(
            version: kCTRunDelegateVersion1, dealloc: { Unmanaged<InlineWidth>.fromOpaque($0).release() }, getAscent: { _ in 0 }, getDescent: { _ in 0 },
            getWidth: { Unmanaged<InlineWidth>.fromOpaque($0).takeUnretainedValue().value }
        )
        guard let delegate = CTRunDelegateCreate(&callbacks, box.toOpaque()) else {
            box.release()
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
