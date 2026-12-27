import AppKit
import CoreText

/// Pieces of a formula in their places. Sizes are in em, y points up and the baseline is at 0.
public struct MathLayout: Sendable {
    /// Paths never change after they are made, so they can be shared.
    enum Shape: @unchecked Sendable {
        case ink(MathInk)
        case rule(CGRect)
        case words(PlainLine)
        /// A filled shape, and which part of the extra weight of the type it gets.
        case path(CGPath, boldness: CGFloat)
    }

    struct Piece: Sendable {
        let shape: Shape
        let origin: CGPoint
        let scale: CGFloat
    }

    public let width: CGFloat
    public let ascent: CGFloat
    public let descent: CGFloat
    let pieces: [Piece]

    static let empty = MathLayout(width: 0, ascent: 0, descent: 0, pieces: [])

    init(width: CGFloat, ascent: CGFloat, descent: CGFloat, pieces: [Piece]) {
        self.width = width
        self.ascent = ascent
        self.descent = descent
        self.pieces = pieces
    }

    init(_ ink: MathInk) {
        self.init(width: ink.width, ascent: ink.ascent, descent: ink.descent, pieces: [Piece(shape: .ink(ink), origin: .zero, scale: 1)])
    }

    init(_ words: PlainLine) {
        self.init(width: words.width, ascent: words.ascent, descent: words.descent, pieces: [Piece(shape: .words(words), origin: .zero, scale: 1)])
    }

    init(_ outline: CGPath, width: CGFloat, ascent: CGFloat, descent: CGFloat, boldness: CGFloat = 1) {
        self.init(width: width, ascent: ascent, descent: descent, pieces: [Piece(shape: .path(outline, boldness: boldness), origin: .zero, scale: 1)])
    }

    /// Around what `others` say, with all their pieces. They must already be in place.
    init(_ others: [MathLayout], width: CGFloat) {
        self.init(
            width: width, ascent: others.map(\.ascent).max() ?? 0, descent: others.map(\.descent).max() ?? 0, pieces: others.flatMap(\.pieces)
        )
    }

    func moved(x: CGFloat = 0, y: CGFloat = 0) -> MathLayout {
        MathLayout(width: width, ascent: ascent + y, descent: descent - y, pieces: pieces.map {
            Piece(shape: $0.shape, origin: CGPoint(x: $0.origin.x + x, y: $0.origin.y + y), scale: $0.scale)
        })
    }

    func widened(by extra: CGFloat) -> MathLayout { MathLayout(width: width + extra, ascent: ascent, descent: descent, pieces: pieces) }

    func scaled(by scale: CGFloat) -> MathLayout {
        MathLayout(width: width * scale, ascent: ascent * scale, descent: descent * scale, pieces: pieces.map {
            Piece(shape: $0.shape, origin: CGPoint(x: $0.origin.x * scale, y: $0.origin.y * scale), scale: $0.scale * scale)
        })
    }

    func adding(rules: [CGRect]) -> MathLayout {
        MathLayout(width: width, ascent: ascent, descent: descent, pieces: pieces + rules.map { Piece(shape: .rule($0), origin: .zero, scale: 1) })
    }

    /// Side by side on one baseline. `gap` separates neighbours that are not empty.
    static func row(_ parts: [MathLayout], gap: CGFloat = 0) -> MathLayout {
        var (placed, x): ([MathLayout], CGFloat) = ([], 0)
        for part in parts where part.width > 0 || !part.pieces.isEmpty {
            if !placed.isEmpty { x += gap }
            placed.append(part.moved(x: x))
            x += part.width
        }
        return MathLayout(placed, width: x)
    }

    func prepare(_ tint: MathTint) {
        for case let .ink(ink) in pieces.map(\.shape) { ink.prepare(tint) }
    }

    /// The same as `draw`, for a context that may be half transparent. Extra weight is ink on top of ink, which would show
    /// while something fades in, so it is all put down in a layer of its own.
    func drawAsOne(in cg: CGContext, _ tint: MathTint, weight: CGFloat) {
        guard !pieces.isEmpty else { return }
        let edge = weight / 2 + Self.softEdge
        cg.saveGState()
        cg.clip(to: CGRect(x: -edge, y: -descent - edge, width: width + edge * 2, height: ascent + descent + edge * 2))
        cg.beginTransparencyLayer(auxiliaryInfo: nil)
        draw(in: cg, tint, weight: weight)
        cg.endTransparencyLayer()
        cg.restoreGState()
    }

    /// Slanted letters reach a little out of their box.
    private static let softEdge: CGFloat = 0.12

    /// Into a context whose y axis points up and where one em is one unit.
    func draw(in cg: CGContext, _ tint: MathTint, weight: CGFloat) {
        for piece in pieces {
            cg.saveGState()
            cg.translateBy(x: piece.origin.x, y: piece.origin.y)
            cg.scaleBy(x: piece.scale, y: piece.scale)
            // Small letters need their extra weight more than large ones, so it is not made smaller with them.
            let weight = weight / piece.scale
            switch piece.shape {
            case let .ink(ink): ink.draw(in: cg, tint, weight: weight)
            case let .rule(rect):
                cg.setFillColor(tint.cgColor)
                cg.fill(rect)
            case let .words(words): words.draw(in: cg, tint)
            case let .path(path, boldness):
                cg.setFillColor(tint.cgColor)
                for offset in MathInk.offsets(weight * boldness) {
                    cg.saveGState()
                    cg.translateBy(x: offset, y: 0)
                    cg.addPath(path)
                    cg.fillPath()
                    cg.restoreGState()
                }
            }
            cg.restoreGState()
        }
    }
}

/// One line of ordinary type, for formulas that could not be read.
final class PlainLine: @unchecked Sendable {
    private static let em: CGFloat = 100
    /// A little smaller than math, whose letters are smaller for their size.
    private static let size: CGFloat = 0.85
    let width: CGFloat
    let ascent: CGFloat
    let descent: CGFloat
    private let line: CTLine

    init(_ text: String) {
        // The system's sans has every sign that plain text may need, down to small digits. Its serif does not.
        let font = NSFont.systemFont(ofSize: Self.em * Self.size, weight: .medium)
        line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: MathTypeface.attributes(font)))
        width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) / Self.em
        ascent = font.ascender / Self.em
        descent = -font.descender / Self.em
    }

    func draw(in cg: CGContext, _ tint: MathTint) {
        cg.scaleBy(x: 1 / Self.em, y: 1 / Self.em)
        cg.textMatrix = .identity
        cg.setFillColor(tint.cgColor)
        cg.textPosition = .zero
        CTLineDraw(line, cg)
    }
}
