import AppKit
import CoreText

/// Shows labels as plain text, until a real math renderer takes its place. Also good for tests.
public struct PlainTypesetter: DiagramTypesetter {
    public init() {}

    public func measure(_ latex: String, as role: DiagramTextRole) -> DiagramLabelSize { PlainLine.make(latex, role).size }

    public func draw(_ latex: String, as role: DiagramTextRole, in cg: CGContext, color: CGColor) {
        let text = PlainLine.make(latex, role)
        cg.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        cg.setFillColor(color)
        cg.textPosition = text.origin
        CTLineDraw(text.line, cg)
    }
}

/// One line of text and its tight box. Core Text both measures and draws it, so the two always agree.
private final class PlainLine: @unchecked Sendable {
    let line: CTLine
    let size: DiagramLabelSize
    /// The start of the baseline, seen from the top left of the box.
    let origin: CGPoint

    static func make(_ latex: String, _ role: DiagramTextRole) -> PlainLine {
        let key = PlainLineCache.Key(latex: latex, role: role)
        if let known = PlainLineCache.shared[key] { return known }
        let text = PlainLine(latex, role)
        PlainLineCache.shared[key] = text
        return text
    }

    private init(_ latex: String, _ role: DiagramTextRole) {
        let font = Self.font(role)
        let text = NSAttributedString(string: PlainLatex.readable(latex), attributes: [
            .font: font, NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
        ])
        line = CTLineCreateWithAttributedString(text)
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let bounds = ink.isNull || ink.width <= 0 ? .zero : ink
        // Every label is as tall as a capital, so those of a row line up. Taller and deeper letters add their own part.
        let (top, bottom) = (max(font.capHeight, bounds.maxY), min(0, bounds.minY))
        let axis = font.capHeight / 2
        size = DiagramLabelSize(width: bounds.width, ascent: top - axis, descent: axis - bottom)
        origin = CGPoint(x: -bounds.minX, y: top)
    }

    private static func font(_ role: DiagramTextRole) -> NSFont {
        switch role {
        case .object: return .systemFont(ofSize: 40, weight: .bold, width: .condensed)
        case .map: return .systemFont(ofSize: 25, weight: .bold, width: .condensed)
        case .title: return .systemFont(ofSize: 46, weight: .black, width: .condensed)
        }
    }
}

/// Lines by what they say. Shared by the layout and the drawing, on any thread.
private final class PlainLineCache: @unchecked Sendable {
    struct Key: Hashable {
        let latex: String
        let role: DiagramTextRole
    }

    static let shared = PlainLineCache()
    private static let limit = 1000

    private let lock = NSLock()
    private var lines: [Key: PlainLine] = [:]

    subscript(key: Key) -> PlainLine? {
        get { lock.withLock { lines[key] } }
        set {
            lock.withLock {
                if lines.count >= Self.limit { lines = [:] }
                lines[key] = newValue
            }
        }
    }
}
