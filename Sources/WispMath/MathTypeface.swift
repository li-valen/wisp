import AppKit
import CoreText

/// The type of the words around inline math. The math takes its size and its strength from them.
public struct MathTypeface: Hashable, Sendable {
    /// The heights of a lowercase x and of a capital in the math font, in em.
    private static let mathHeights = (x: CGFloat(0.442), capital: CGFloat(0.67))

    /// Fonts never change after they are made, which is what makes this safe to share.
    public nonisolated(unsafe) let font: NSFont
    /// From one baseline to the next where no math is tall.
    public let rowHeight: CGFloat
    /// How much thicker than its font the math is drawn, in em, or nil for what suits the font.
    private let boldness: CGFloat?
    /// The size of the math, where 1 is that of the words.
    private let mathScale: CGFloat

    public init(font: CTFont, rowHeight: CGFloat? = nil, boldness: CGFloat? = nil, mathScale: CGFloat = 1) {
        self.init(font as NSFont, rowHeight: rowHeight, boldness: boldness, mathScale: mathScale)
    }

    private init(_ font: NSFont, rowHeight: CGFloat?, boldness: CGFloat?, mathScale: CGFloat) {
        self.font = font
        self.boldness = boldness
        self.mathScale = mathScale
        self.rowHeight = rowHeight ?? ((font.ascender - font.descender) * 1.17).rounded(.up)
    }

    /// The size of the math. Small letters and capitals cannot both be as tall as those of the words, so it is halfway.
    var em: CGFloat {
        mathScale * (font.xHeight / (Self.mathHeights.x + weight) + font.capHeight / (Self.mathHeights.capital + weight)) / 2
    }

    /// How much thicker than its font math is drawn next to these words, in em. Never thinner than they are.
    var weight: CGFloat {
        if let boldness { return boldness }
        let traits = CTFontCopyTraits(font) as? [CFString: Any]
        let strength = traits?[kCTFontWeightTrait] as? CGFloat ?? 0
        return max(0, min(0.07, strength * 0.13))
    }

    /// The baseline in a row, from its top.
    var baseline: CGFloat { (rowHeight - (font.ascender - font.descender)) / 2 + font.ascender }

    /// The color comes from the context, so one line serves every color.
    static func attributes(_ font: NSFont) -> [NSAttributedString.Key: Any] {
        [.font: font, NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true]
    }
}
