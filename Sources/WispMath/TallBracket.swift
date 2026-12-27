import CoreText

/// A bracket taller than any single glyph, put together from the pieces the font has for it.
///
/// SwiftMath does the same, but takes for granted that each piece stands on the baseline. In this font they hang below it,
/// and its large brackets come out too low.
struct TallBracket {
    /// The characters for the bottom, the straight stretch, the middle of a brace, and the top. Two of them may be missing.
    private struct Pieces {
        let bottom: Character?
        let stretch: Character
        let middle: Character?
        let top: Character?

        init(_ bottom: Character?, _ stretch: Character, _ top: Character?, middle: Character? = nil) {
            (self.bottom, self.stretch, self.middle, self.top) = (bottom, stretch, middle, top)
        }
    }

    private static let pieces: [String: Pieces] = [
        "(": Pieces("⎝", "⎜", "⎛"), ")": Pieces("⎠", "⎟", "⎞"), "[": Pieces("⎣", "⎢", "⎡"), "]": Pieces("⎦", "⎥", "⎤"),
        #"\{"#: Pieces("⎩", "⎪", "⎧", middle: "⎨"), #"\}"#: Pieces("⎭", "⎪", "⎫", middle: "⎬"),
        #"\lfloor"#: Pieces("⎣", "⎢", nil), #"\rfloor"#: Pieces("⎦", "⎥", nil), #"\lceil"#: Pieces(nil, "⎢", "⎡"), #"\rceil"#: Pieces(nil, "⎥", "⎤"),
    ]
    private static let em: CGFloat = 1000
    /// How far pieces run into each other, so that no seam shows.
    private static let overlap: CGFloat = 0.05
    private static let font = MathInk.font.ctFont(withSize: em)

    private let pieces: Pieces

    /// Nil for a delimiter that is no bracket.
    init?(_ name: String) {
        guard let pieces = Self.pieces[name] else { return nil }
        self.pieces = pieces
    }

    /// Reaches `half` above and below the axis. Nil when the font lacks a piece.
    func layout(half: CGFloat, axis: CGFloat) -> MathLayout? {
        let (low, high) = (axis - half, axis + half)
        guard let stretch = Self.outline(pieces.stretch) else { return nil }
        let bottom = pieces.bottom.flatMap(Self.outline).map { $0.moved(y: low - $0.boundingBoxOfPath.minY) }
        let top = pieces.top.flatMap(Self.outline).map { $0.moved(y: high - $0.boundingBoxOfPath.maxY) }
        let middle = pieces.middle.flatMap(Self.outline).map { $0.moved(y: axis - $0.boundingBoxOfPath.midY) }
        // The straight stretches fill what the other pieces leave open.
        let solid = [bottom, middle, top].compactMap { $0?.boundingBoxOfPath }
        let starts = [bottom == nil ? low : nil].compactMap { $0 } + solid.map(\.maxY)
        let ends = solid.map(\.minY) + [top == nil ? high : nil].compactMap { $0 }
        let gaps = zip(starts, ends.dropFirst(bottom == nil ? 0 : 1)).filter { $1 > $0 }
        let whole = CGMutablePath()
        for piece in [bottom, middle, top].compactMap({ $0 }) { whole.addPath(piece) }
        for (start, end) in gaps {
            whole.addPath(stretch.stretched(from: max(low, start - Self.overlap), to: min(high, end + Self.overlap)))
        }
        guard let width = Self.advance(pieces.top ?? pieces.bottom ?? pieces.stretch) else { return nil }
        return MathLayout(width: width, ascent: high, descent: -low, pieces: [.init(shape: .path(whole), origin: .zero, scale: 1)])
    }

    private static func glyph(_ character: Character) -> CGGlyph? {
        let units = Array(String(character).utf16)
        var glyphs = [CGGlyph](repeating: 0, count: units.count)
        return CTFontGetGlyphsForCharacters(font, units, &glyphs, units.count) ? glyphs.first : nil
    }

    /// In em.
    private static func outline(_ character: Character) -> CGPath? {
        var scale = CGAffineTransform(scaleX: 1 / em, y: 1 / em)
        return glyph(character).flatMap { CTFontCreatePathForGlyph(font, $0, &scale) }
    }

    private static func advance(_ character: Character) -> CGFloat? {
        glyph(character).map { glyph in
            withUnsafePointer(to: glyph) { CGFloat(CTFontGetAdvancesForGlyphs(font, .horizontal, $0, nil, 1)) / em }
        }
    }
}

private extension CGPath {
    func moved(y: CGFloat) -> CGPath {
        var move = CGAffineTransform(translationX: 0, y: y)
        return copy(using: &move) ?? self
    }

    /// Made as tall as the space between two heights. Only for upright strokes, which that does not distort.
    func stretched(from low: CGFloat, to high: CGFloat) -> CGPath {
        let box = boundingBoxOfPath
        guard box.height > 0 else { return self }
        let scale = (high - low) / box.height
        var change = CGAffineTransform(a: 1, b: 0, c: 0, d: scale, tx: 0, ty: low - box.minY * scale)
        return copy(using: &change) ?? self
    }
}
