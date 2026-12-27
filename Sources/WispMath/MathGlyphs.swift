import CoreText

/// Outlines from the math font, in em, for the signs that are drawn here and not by SwiftMath.
enum MathGlyphs {
    private static let em: CGFloat = 1000
    /// SwiftMath stops the app when its fonts are missing, so nothing asks it for one before they were found.
    private static let font: CTFont? = MathResources.isAvailable ? MathInk.font.ctFont(withSize: em) : nil

    struct Glyph: @unchecked Sendable {
        /// Paths never change after they are made.
        let outline: CGPath
        let advance: CGFloat

        var box: CGRect { outline.boundingBoxOfPath }
    }

    static func glyph(_ character: Character) -> Glyph? {
        let units = Array(String(character).utf16)
        var glyphs = [CGGlyph](repeating: 0, count: units.count)
        guard let font, CTFontGetGlyphsForCharacters(font, units, &glyphs, units.count) else { return nil }
        return glyphs.first.flatMap(glyph)
    }

    /// Some glyphs have no character of their own, such as the larger sizes of a bracket.
    static func glyph(named name: String) -> Glyph? { font.flatMap { glyph(CTFontGetGlyphWithName($0, name as CFString)) } }

    private static func glyph(_ index: CGGlyph) -> Glyph? {
        var scale = CGAffineTransform(scaleX: 1 / em, y: 1 / em)
        guard index != 0, let font, let outline = CTFontCreatePathForGlyph(font, index, &scale) else { return nil }
        let advance = withUnsafePointer(to: index) { CGFloat(CTFontGetAdvancesForGlyphs(font, .horizontal, $0, nil, 1)) / em }
        return Glyph(outline: outline, advance: advance)
    }
}

extension CGPath {
    /// Made as tall as the space between two heights. Its width stays.
    func stretched(from low: CGFloat, to high: CGFloat) -> CGPath {
        let box = boundingBoxOfPath
        guard box.height > 0 else { return self }
        let scale = (high - low) / box.height
        var change = CGAffineTransform(a: 1, b: 0, c: 0, d: scale, tx: 0, ty: low - box.minY * scale)
        return copy(using: &change) ?? self
    }

    /// Where an arrow has nothing but its line, between its heads, hooks and tails: the middle of the widest stretch without a corner.
    var middleOfLongestLine: CGFloat {
        var places: [CGFloat] = []
        applyWithBlock { element in
            let count: [CGPathElementType: Int] = [.moveToPoint: 1, .addLineToPoint: 1, .addQuadCurveToPoint: 2, .addCurveToPoint: 3]
            places += (0 ..< (count[element.pointee.type] ?? 0)).map { element.pointee.points[$0].x }
        }
        let sorted = places.sorted()
        return zip(sorted, sorted.dropFirst()).max { $0.1 - $0.0 < $1.1 - $1.0 }.map { ($0 + $1) / 2 } ?? boundingBoxOfPath.midX
    }

    /// Longer by `extra`, all of it added at `cut`, where only level lines may pass. So a line of the font gets longer and
    /// keeps its thickness and its ends, without a joint.
    func lengthened(by extra: CGFloat, at cut: CGFloat) -> CGPath {
        func moved(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x > cut ? point.x + extra : point.x, y: point.y) }
        let path = CGMutablePath()
        applyWithBlock { element in
            let points = element.pointee.points
            switch element.pointee.type {
            case .moveToPoint: path.move(to: moved(points[0]))
            case .addLineToPoint: path.addLine(to: moved(points[0]))
            case .addQuadCurveToPoint: path.addQuadCurve(to: moved(points[1]), control: moved(points[0]))
            case .addCurveToPoint: path.addCurve(to: moved(points[2]), control1: moved(points[0]), control2: moved(points[1]))
            case .closeSubpath: path.closeSubpath()
            @unknown default: break
            }
        }
        return path
    }
}
