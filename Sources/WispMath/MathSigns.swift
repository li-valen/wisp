import CoreGraphics

/// Signs that the font has in a form that does not work on a board: arrows that grow with their labels, `\not` through a
/// triangle, and calligraphic capitals.
enum MathSigns {
    // MARK: Arrows

    private enum Arrow {
        /// On either side of the label, where the head is.
        static let besideLabel: CGFloat = 0.32
        static let shortest: CGFloat = 1.3
        static let labelGap: CGFloat = 0.13
        static let above: CGFloat = 0.08
    }

    private static let arrows: [String: Character] = [
        "xrightarrow": "→", "xleftarrow": "←", "xleftrightarrow": "↔", "xRightarrow": "⇒", "xLeftarrow": "⇐", "xLeftrightarrow": "⇔",
        "xmapsto": "↦", "xhookrightarrow": "↪", "xhookleftarrow": "↩", "xtwoheadrightarrow": "↠", "xrightarrowtail": "↣", "xlongequal": "=",
    ]

    static func isArrow(_ name: String) -> Bool { arrows[name] != nil }

    /// How long an arrow is with these labels.
    static func arrowWidth(_ labels: [MathLayout]) -> CGFloat { max(Arrow.shortest, (labels.map(\.width).max() ?? 0) + Arrow.besideLabel * 2) }

    /// The arrow glyph of the font, made longer in its middle, with its labels centered over and under it.
    static func arrow(_ name: String, above: MathLayout, below: MathLayout?, width least: CGFloat, axis: CGFloat) -> MathLayout? {
        guard let glyph = arrows[name].flatMap({ MathGlyphs.glyph($0) }) else { return nil }
        let width = max(least, arrowWidth([above, below].compactMap { $0 }))
        let (box, side) = (glyph.box, (glyph.advance - glyph.box.width) / 2)
        // Heads and hooks are at the ends, so there is nothing but the line itself in the middle.
        let path = glyph.outline.lengthened(by: max(0, width - glyph.advance), at: box.midX)
        let line = MathLayout(path, width: max(width, glyph.advance), ascent: box.maxY, descent: -box.minY).moved(x: side - box.minX)
        func centered(_ label: MathLayout) -> CGFloat { (line.width - label.width) / 2 }
        let over = above.moved(x: centered(above), y: axis + Arrow.above + Arrow.labelGap + above.descent)
        let under = below.map { $0.moved(x: centered($0), y: axis - Arrow.above - Arrow.labelGap - $0.ascent) }
        return MathLayout([line, over] + (under.map { [$0] } ?? []), width: line.width)
    }

    // MARK: Struck triangles

    private enum Slash {
        static let reach: CGFloat = 0.12
        static let weight: CGFloat = 0.045
        static let slope: CGFloat = 1.9
        /// The empty edge on either side of the stroke, which keeps the inside of the triangle open.
        static let air: CGFloat = 0.03
    }

    private static let struck: [Character: Character] = ["⋬": "⊴", "⋪": "⊲", "⋭": "⊵", "⋫": "⊳"]

    /// The struck triangle that a symbol of the tree stands for, or nil for any other symbol.
    static func struckTriangle(_ symbol: String) -> Character? {
        guard symbol.hasPrefix("\\") else { return nil }
        let name = symbol.dropFirst()
        let negated = name.hasPrefix("not ") ? MathSymbols.negated[name.dropFirst(4).filter(\.isLetter)] : nil
        let character = negated.flatMap(\.first) ?? MathSymbols.table[String(name)]?.character.first
        return character.flatMap { struck[$0] == nil ? nil : $0 }
    }

    /// The triangle with a stroke that reaches past it at both ends. In the font the stroke ends at the corners of the triangle,
    /// where the two run together into a blot.
    static func struckTriangle(_ character: Character) -> MathLayout? {
        guard let glyph = struck[character].flatMap({ MathGlyphs.glyph($0) }) else { return nil }
        let (box, half) = (glyph.box, glyph.box.height / 2 + Slash.reach)
        func stroke(_ weight: CGFloat, half: CGFloat) -> CGPath {
            let line = CGMutablePath()
            line.addLines(between: [-1, 1].map { CGPoint(x: box.midX + $0 * half / Slash.slope, y: box.midY + $0 * half) })
            return line.copy(strokingWithWidth: weight, lineCap: .butt, lineJoin: .miter, miterLimit: 2)
        }
        let triangle = glyph.outline.subtracting(stroke(Slash.weight + Slash.air * 2, half: half * 1.2))
        let sign = triangle.union(stroke(Slash.weight, half: half))
        return MathLayout(sign, width: glyph.advance, ascent: box.midY + half, descent: half - box.midY, boldness: 0.5)
    }

    // MARK: Calligraphic capitals

    /// Whether `\mathcal` holds nothing but capitals, which the font has in a plain calligraphic form too. Its script
    /// form, which is all that SwiftMath knows, has hairlines that vanish in a subscript.
    static func isCalligraphic(_ name: String, _ arguments: [[LaTeXNode]]) -> Bool {
        name == "mathcal" && arguments.first.map { !$0.isEmpty && $0.allSatisfy { capital($0) != nil } } ?? false
    }

    static func calligraphic(_ letters: [LaTeXNode]) -> MathLayout? {
        let glyphs = letters.compactMap { capital($0).flatMap { MathGlyphs.glyph(named: "mcal\($0)") } }
        guard glyphs.count == letters.count else { return nil }
        return .row(glyphs.map { MathLayout($0.outline, width: $0.advance, ascent: $0.box.maxY, descent: -$0.box.minY) })
    }

    private static func capital(_ node: LaTeXNode) -> Character? {
        guard case let .symbol(symbol) = node, let letter = symbol.first, symbol.count == 1, letter.isASCII, letter.isUppercase else { return nil }
        return letter
    }
}
