import CoreGraphics

/// A bracket or bar of any height, always with the same weight of line.
///
/// SwiftMath has some sizes of each and puts together the larger ones, where the pieces show and hang too low. Here square
/// brackets are one drawn shape. Round and curly ones are glyphs, stretched a little to the exact height, and above the
/// largest glyph they are put together so that their stems run on without a step.
struct MathDelimiter {
    private enum Shape {
        case bars(Int)
        /// `hasTop` and `hasBottom` say which feet it has.
        case square(isLeft: Bool, hasTop: Bool, hasBottom: Bool)
        case glyph(String, Pieces?)
    }

    /// The characters for the bottom, the straight stretch, the middle of a brace, and the top.
    private struct Pieces {
        let bottom: Character
        let middle: Character?
        let top: Character

        init(_ bottom: Character, _ top: Character, middle: Character? = nil) { (self.bottom, self.middle, self.top) = (bottom, middle, top) }
    }

    private enum Metrics {
        static let bar: CGFloat = 0.06
        static let doubleBar: CGFloat = 0.17
        static let besideBar: CGFloat = 0.06
        /// Before the extra weight of the type.
        static let stem: CGFloat = 0.052
        static let foot: CGFloat = 0.05
        static let footLength: CGFloat = 0.21
        static let besideStem: CGFloat = 0.1
        static let besideFoot: CGFloat = 0.03
        /// A glyph may be stretched by this much, and pressed by the rest of the way to the next smaller one.
        static let stretch: CGFloat = 1.09
        /// How far a stem runs into the pieces at its ends.
        static let overlap: CGFloat = 0.03
    }

    private static let shapes: [String: Shape] = [
        "|": .bars(1), #"\|"#: .bars(2),
        "[": .square(isLeft: true, hasTop: true, hasBottom: true), "]": .square(isLeft: false, hasTop: true, hasBottom: true),
        #"\lfloor"#: .square(isLeft: true, hasTop: false, hasBottom: true), #"\rfloor"#: .square(isLeft: false, hasTop: false, hasBottom: true),
        #"\lceil"#: .square(isLeft: true, hasTop: true, hasBottom: false), #"\rceil"#: .square(isLeft: false, hasTop: true, hasBottom: false),
        "(": .glyph("lparen", Pieces("⎝", "⎛")), ")": .glyph("rparen", Pieces("⎠", "⎞")),
        #"\{"#: .glyph("lbrace", Pieces("⎩", "⎧", middle: "⎨")), #"\}"#: .glyph("rbrace", Pieces("⎭", "⎫", middle: "⎬")),
        #"\langle"#: .glyph("langle", nil), #"\rangle"#: .glyph("rangle", nil), "<": .glyph("langle", nil), ">": .glyph("rangle", nil),
    ]
    private static let longNames = [
        #"\lbrace"#: #"\{"#, #"\rbrace"#: #"\}"#, #"\lbrack"#: "[", #"\rbrack"#: "]", #"\vert"#: "|", #"\lvert"#: "|", #"\rvert"#: "|",
        #"\Vert"#: #"\|"#, #"\lVert"#: #"\|"#, #"\rVert"#: #"\|"#,
    ]

    private let shape: Shape

    /// Nil for a delimiter that is left to SwiftMath, such as an arrow.
    init?(_ name: String) {
        guard let shape = Self.shapes[Self.longNames[name] ?? name] else { return nil }
        self.shape = shape
    }

    /// The space between it and what it holds. Straight lines need more than curved ones to keep clear of letters.
    var inside: CGFloat {
        switch shape {
        case .bars: return 0.18
        case .square, .glyph(_, .some): return 0.1
        case .glyph: return 0.12
        }
    }

    /// Reaches `half` above and below the axis. Nil when the font lacks a glyph for it.
    func layout(half: CGFloat, axis: CGFloat) -> MathLayout? {
        let (low, high) = (axis - half, axis + half)
        switch shape {
        case let .bars(count): return Self.bars(count, from: low, to: high)
        case let .square(isLeft, hasTop, hasBottom): return Self.square(isLeft: isLeft, hasTop: hasTop, hasBottom: hasBottom, from: low, to: high)
        case let .glyph(name, pieces): return Self.glyph(name, pieces, from: low, to: high)
        }
    }

    // MARK: Bars and square brackets

    private static func bars(_ count: Int, from low: CGFloat, to high: CGFloat) -> MathLayout {
        let rules = (0 ..< count).map { index in
            CGRect(x: Metrics.besideBar + CGFloat(index) * Metrics.doubleBar, y: low, width: Metrics.bar, height: high - low)
        }
        let width = Metrics.besideBar * 2 + Metrics.bar + CGFloat(count - 1) * Metrics.doubleBar
        return MathLayout(width: width, ascent: high, descent: -low, pieces: []).adding(rules: rules)
    }

    private static func square(isLeft: Bool, hasTop: Bool, hasBottom: Bool, from low: CGFloat, to high: CGFloat) -> MathLayout {
        let (stem, foot, end) = (Metrics.besideStem + Metrics.stem, Metrics.foot, Metrics.besideStem + Metrics.footLength)
        let width = end + Metrics.besideFoot
        let bottom = hasBottom ? [CGPoint(x: end, y: low), CGPoint(x: end, y: low + foot), CGPoint(x: stem, y: low + foot)] : [CGPoint(x: stem, y: low)]
        let top = hasTop ? [CGPoint(x: stem, y: high - foot), CGPoint(x: end, y: high - foot), CGPoint(x: end, y: high)] : [CGPoint(x: stem, y: high)]
        let corners = [CGPoint(x: Metrics.besideStem, y: low)] + bottom + top + [CGPoint(x: Metrics.besideStem, y: high)]
        let path = CGMutablePath()
        path.addLines(between: corners.map { CGPoint(x: isLeft ? $0.x : width - $0.x, y: $0.y) })
        path.closeSubpath()
        return MathLayout(path, width: width, ascent: high, descent: -low)
    }

    // MARK: Glyphs

    private static func glyph(_ name: String, _ pieces: Pieces?, from low: CGFloat, to high: CGFloat) -> MathLayout? {
        let height = high - low
        let sizes = ([name] + (1 ... 7).map { "\(name).v\($0)" }).lazy.compactMap { MathGlyphs.glyph(named: $0) }
        if let fit = sizes.first(where: { $0.box.height * Metrics.stretch >= height }) { return stretched(fit, from: low, to: high) }
        if let pieces { return assembled(pieces, from: low, to: high) }
        return Array(sizes).last.map { stretched($0, from: low, to: high) }
    }

    /// The smallest size is never pressed, since a bracket around one letter looks wrong when it is lower than usual.
    private static func stretched(_ glyph: MathGlyphs.Glyph, from low: CGFloat, to high: CGFloat) -> MathLayout {
        let extra = max(0, min(glyph.box.height, 0.97) - (high - low)) / 2
        return MathLayout(glyph.outline.stretched(from: low - extra, to: high + extra), width: glyph.advance, ascent: high + extra, descent: extra - low)
    }

    private static func assembled(_ pieces: Pieces, from low: CGFloat, to high: CGFloat) -> MathLayout? {
        guard let bottom = MathGlyphs.glyph(pieces.bottom), let top = MathGlyphs.glyph(pieces.top) else { return nil }
        let middle = pieces.middle.flatMap { MathGlyphs.glyph($0) }
        // Between the largest glyph and the least that the pieces make together, they are pressed a little.
        let natural = [bottom, top, middle].compactMap { $0?.box.height }.reduce(0, +)
        let part = min(1, (high - low) / natural)
        let center = (low + high) / 2
        let placed = [
            bottom.outline.stretched(from: low, to: low + bottom.box.height * part),
            middle.map { $0.outline.stretched(from: center - $0.box.height * part / 2, to: center + $0.box.height * part / 2) },
            top.outline.stretched(from: high - top.box.height * part, to: high),
        ].compactMap { $0 }
        let whole = zip(placed, placed.dropFirst()).reduce(placed[0]) { path, pair in
            path.union(stem(from: pair.0, to: pair.1)).union(pair.1)
        }
        return MathLayout(whole, width: top.advance, ascent: high, descent: -low)
    }

    /// The straight piece between two others. Its sides start and end exactly where theirs do.
    private static func stem(from lower: CGPath, to upper: CGPath) -> CGPath {
        let (start, end) = (sides(of: lower, atTop: true), sides(of: upper, atTop: false))
        let (bottom, top) = (lower.boundingBoxOfPath.maxY - Metrics.overlap, upper.boundingBoxOfPath.minY + Metrics.overlap)
        let path = CGMutablePath()
        path.addLines(between: [
            CGPoint(x: start.left, y: bottom), CGPoint(x: start.right, y: bottom), CGPoint(x: end.right, y: top), CGPoint(x: end.left, y: top),
        ])
        path.closeSubpath()
        return path
    }

    /// Where the flat end of a piece starts and stops.
    private static func sides(of path: CGPath, atTop: Bool) -> (left: CGFloat, right: CGFloat) {
        let box = path.boundingBoxOfPath
        let edge = atTop ? box.maxY : box.minY
        var ends: [CGFloat] = []
        path.applyWithBlock { element in
            // Where the last point of each kind of element is.
            let last: [CGPathElementType: Int] = [.moveToPoint: 0, .addLineToPoint: 0, .addQuadCurveToPoint: 1, .addCurveToPoint: 2]
            guard let index = last[element.pointee.type], case let point = element.pointee.points[index] else { return }
            if abs(point.y - edge) < 0.002 { ends.append(point.x) }
        }
        return (ends.min() ?? box.minX, ends.max() ?? box.maxX)
    }
}
