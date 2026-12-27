import AppKit
import CoreText

/// Pieces of a formula in their places. Sizes are in em, y points up and the baseline is at 0.
struct MathLayout: Sendable {
    enum Shape: Sendable {
        case ink(MathInk)
        case rule(CGRect)
        /// A line through points, with its thickness.
        case line([CGPoint], CGFloat)
        case words(PlainLine)
    }

    struct Piece: Sendable {
        let shape: Shape
        let origin: CGPoint
        let scale: CGFloat
    }

    let width: CGFloat
    let ascent: CGFloat
    let descent: CGFloat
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

    /// Into a context whose y axis points up and where one em is one unit.
    func draw(in cg: CGContext, _ tint: MathTint, weight: CGFloat) {
        for piece in pieces {
            cg.saveGState()
            cg.translateBy(x: piece.origin.x, y: piece.origin.y)
            cg.scaleBy(x: piece.scale, y: piece.scale)
            switch piece.shape {
            case let .ink(ink): ink.draw(in: cg, tint, weight: weight)
            case let .rule(rect):
                cg.setFillColor(tint.cgColor)
                cg.fill(rect.insetBy(dx: -weight / 2, dy: -weight / 2))
            case let .line(points, thickness):
                cg.setStrokeColor(tint.cgColor)
                cg.setLineWidth(thickness + weight)
                cg.setLineJoin(.miter)
                cg.addLines(between: points)
                cg.strokePath()
            case let .words(words): words.draw(in: cg, tint)
            }
            cg.restoreGState()
        }
    }
}

/// One line of ordinary type, for formulas that could not be read.
final class PlainLine: @unchecked Sendable {
    private static let em: CGFloat = 100
    let width: CGFloat
    let ascent: CGFloat
    let descent: CGFloat
    private let line: CTLine

    init(_ text: String, weight: MathTypeface.Weight = .bold) {
        let font = MathTypeface(size: Self.em, weight: weight).font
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

/// The type of the words around math: the same condensed grotesque as the rest of the board.
public struct MathTypeface: Hashable, Sendable {
    public enum Weight: Sendable {
        case semibold, bold, heavy, black

        var font: NSFont.Weight {
            switch self {
            case .semibold: return .semibold
            case .bold: return .bold
            case .heavy: return .heavy
            case .black: return .black
            }
        }

        /// How much thicker than its font math is drawn next to these words, in em.
        var ink: CGFloat {
            switch self {
            case .semibold: return 0.03
            case .bold: return 0.042
            case .heavy, .black: return 0.052
            }
        }
    }

    public let size: CGFloat
    public let weight: Weight
    public let isCondensed: Bool

    public init(size: CGFloat, weight: Weight = .heavy, isCondensed: Bool = true) {
        self.size = size
        self.weight = weight
        self.isCondensed = isCondensed
    }

    var font: NSFont { NSFont.systemFont(ofSize: size, weight: weight.font, width: isCondensed ? .condensed : .standard) }

    func resized(to size: CGFloat) -> MathTypeface { MathTypeface(size: size, weight: weight, isCondensed: isCondensed) }

    /// The color comes from the context, so one line serves every color.
    static func attributes(_ font: NSFont) -> [NSAttributedString.Key: Any] {
        [.font: font, NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true]
    }
}
