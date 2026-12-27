import AppKit
import SwiftMath

/// One piece of LaTeX, typeset by SwiftMath once and drawn at any size as outlines.
///
/// SwiftMath rounds sizes up to whole points and sets small type differently, so everything is set at 1000 points for
/// one em and scaled down. Sizes here are in em. SwiftMath's own state is only touched behind one lock.
final class MathInk: @unchecked Sendable {
    /// Lete Sans Math: a sans that is complete, and sturdy enough to stand next to heavy type.
    static let font = MathFont.leteSansFont
    private static let em: CGFloat = 1000
    private static let typesetter = NSLock()
    /// Fractions and limits as in TeX. Must be set before anything is typeset.
    private static let conventions: Void = { MTLayoutConventions.current = .tex }()

    let width: CGFloat
    let ascent: CGFloat
    let descent: CGFloat

    private typealias Drawer = (NSRect) -> Bool
    private let latex: String
    private let isDisplay: Bool
    /// Where to repeat the lines that are not type, in halves of the extra weight.
    private let rules: [CGSize]
    private let lock = NSLock()
    /// Colors are part of what SwiftMath sets, so there is one drawer for each.
    private var drawers: [MathTint: Drawer]

    /// `latex` must come from `LaTeXWriter`. Takes about a millisecond, once the font is loaded.
    init(_ latex: String, isDisplay: Bool, tint: MathTint = MathTint(0x2A1A2E)) throws {
        let (drawer, info, width) = try Self.typeset(latex, isDisplay: isDisplay, tint: tint)
        self.latex = latex
        self.isDisplay = isDisplay
        rules = Self.rules(in: latex)
        self.width = width / Self.em
        ascent = info.ascent / Self.em
        descent = info.descent / Self.em
        drawers = drawer.map { [tint: $0] } ?? [:]
    }

    /// Typesets in a color ahead of time, so that drawing in it costs nothing more.
    @discardableResult
    func prepare(_ tint: MathTint) -> Bool { drawer(for: tint) != nil }

    /// Draws with the baseline on y = 0, in a context whose y axis points up and where one em is one unit.
    /// `weight` is how much thicker than the font, in em.
    func draw(in cg: CGContext, _ tint: MathTint, weight: CGFloat) {
        guard let drawer = drawer(for: tint) else { return }
        let height = (ascent + descent) * Self.em
        // Where SwiftMath puts the baseline in its picture.
        let baseline = (height.rounded(.up) - max(height, Self.em / 2)) / 2 + descent * Self.em
        cg.saveGState()
        cg.scaleBy(x: 1 / Self.em, y: 1 / Self.em)
        cg.translateBy(x: 0, y: -baseline)
        cg.textMatrix = .identity
        cg.setTextDrawingMode(.fillStroke)
        cg.setStrokeColor(tint.cgColor)
        cg.setLineWidth(weight * Self.em)
        cg.setLineJoin(.round)
        // Fraction bars go through AppKit, which draws into the current context of the thread.
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: false)
        let box = NSRect(x: 0, y: 0, width: width * Self.em, height: height)
        _ = drawer(box)
        // Fraction bars and roots are not type, so they missed the extra weight. Once more, up and down, without the type.
        cg.setTextDrawingMode(.invisible)
        for offset in rules.map({ $0.scaled(by: weight * Self.em / 2) }) {
            cg.saveGState()
            cg.translateBy(x: offset.width, y: offset.height)
            _ = drawer(box)
            cg.restoreGState()
        }
        NSGraphicsContext.restoreGraphicsState()
        cg.restoreGState()
    }

    private static func rules(in latex: String) -> [CGSize] {
        if latex.contains("boxed") { return [(1, 1), (-1, 1), (1, -1), (-1, -1)].map { CGSize(width: $0.0, height: $0.1) } }
        let hasRules = ["frac", "sqrt", "line", "cancel"].contains(where: latex.contains)
        return hasRules ? [CGSize(width: 0, height: 1), CGSize(width: 0, height: -1)] : []
    }

    private func drawer(for tint: MathTint) -> Drawer? {
        lock.withLock {
            if let known = drawers[tint] { return known }
            guard !drawers.isEmpty else { return nil }
            drawers[tint] = try? Self.typeset(latex, isDisplay: isDisplay, tint: tint).0
            return drawers[tint]
        }
    }

    private static func typeset(_ latex: String, isDisplay: Bool, tint: MathTint) throws -> (Drawer?, MathImage.LayoutInfo, CGFloat) {
        guard MathResources.isAvailable else { throw LaTeXError("the math fonts are missing") }
        return try typesetter.withLock {
            _ = conventions
            let color = NSColor(srgbRed: tint.red, green: tint.green, blue: tint.blue, alpha: 1)
            var image = MathImage(latex: latex, fontSize: em, textColor: color, labelMode: isDisplay ? .display : .text, textAlignment: .left)
            image.font = font
            let (error, picture, info) = image.asImage()
            if let error { throw LaTeXError(error.localizedDescription) }
            // Nothing but spaces or style changes gives no picture.
            guard let picture, let info else { return (nil, MathImage.LayoutInfo(ascent: 0, descent: 0), 0) }
            guard let drawer = (picture.representations.first as? NSCustomImageRep)?.drawingHandler else {
                throw LaTeXError("the typesetter gave no drawing")
            }
            return (drawer, info, picture.size.width)
        }
    }
}

private extension CGSize {
    func scaled(by factor: CGFloat) -> CGSize { CGSize(width: width * factor, height: height * factor) }
}

/// SwiftMath stops the app when it cannot find its fonts, so this looks first, in the same places.
enum MathResources {
    private static let name = "SwiftMath_SwiftMath.bundle"

    static let isAvailable: Bool = isAvailable(in: [Bundle.main.resourceURL, Bundle(for: MTFont.self).resourceURL, Bundle.main.bundleURL])

    static func isAvailable(in folders: [URL?]) -> Bool {
        guard let bundle = folders.compactMap({ $0?.appendingPathComponent(name) }).compactMap(Bundle.init(url:)).first,
              let fonts = bundle.url(forResource: "mathFonts", withExtension: "bundle").flatMap(Bundle.init(url:))
        else { return false }
        return ["otf", "plist"].allSatisfy { fonts.url(forResource: MathInk.font.rawValue, withExtension: $0) != nil }
    }
}
