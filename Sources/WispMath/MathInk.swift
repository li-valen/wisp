import AppKit
import SwiftMath

/// One piece of LaTeX, typeset by SwiftMath once and drawn at any size as outlines.
///
/// SwiftMath rounds sizes up to whole points and sets small type differently, so everything is set at 1000 points for
/// one em and scaled down. Sizes here are in em. SwiftMath's own state is only touched behind one lock.
final class MathInk: @unchecked Sendable {
    /// KpMath Light: a warm book face with well spaced scripts, as strong as the pen that draws around it. It goes with the
    /// serif of the engine's titles and notes.
    static let font = MathFont.kpMathLightFont
    private static let em: CGFloat = 1000
    /// Extra weight is the same ink put down twice, half the weight to either side. Outlining the type would be the obvious
    /// way, but the context of a SwiftUI canvas gets the width of such outlines wrong. More copies would harden the edges, so
    /// there is a third one only where two would leave a gap between them.
    static func offsets(_ weight: CGFloat) -> [CGFloat] {
        weight <= 0 ? [0] : weight < widestPair ? [-weight / 2, weight / 2] : [-weight / 2, 0, weight / 2]
    }

    /// A little less than the thinnest stem of the font.
    private static let widestPair: CGFloat = 0.055
    private static let typesetter = NSLock()
    private static let known = MathInkCache()
    static func exclusively<T>(_ body: () throws -> T) rethrows -> T { try typesetter.withLock(body) }
    /// Fractions and limits as in TeX. Must be set before anything is typeset.
    private static let conventions: Void = { MTLayoutConventions.current = .tex }()

    let width: CGFloat
    let ascent: CGFloat
    let descent: CGFloat

    /// What SwiftMath thinks, which decides where it puts the baseline.
    private let said: (ascent: CGFloat, descent: CGFloat)

    private typealias Drawer = (NSRect) -> Bool
    private let latex: String
    private let isDisplay: Bool
    private let lock = NSLock()
    /// Colors are part of what SwiftMath sets, so there is one drawer for each.
    private var drawers: [MathTint: Drawer]

    /// The same piece of LaTeX is typeset once. Matrices are made of the same few digits and letters over and over.
    static func set(_ latex: String, isDisplay: Bool) throws -> MathInk {
        try known.ink(MathInkCache.Key(latex: latex, isDisplay: isDisplay)) { try MathInk(latex, isDisplay: isDisplay) }
    }

    /// `latex` must come from `LaTeXWriter`. Takes about a millisecond, once the font is loaded.
    init(_ latex: String, isDisplay: Bool, tint: MathTint = MathTint(0x2A1A2E)) throws {
        let (drawer, info, width) = try Self.typeset(latex, isDisplay: isDisplay, tint: tint)
        self.latex = latex
        self.isDisplay = isDisplay
        self.width = width / Self.em
        ascent = info.ascent / Self.em
        descent = (Self.isTooDeep(latex) ? drawer.flatMap { Self.depth(of: $0, width: width, info) } : nil) ?? info.descent / Self.em
        said = (info.ascent, info.descent)
        drawers = drawer.map { [tint: $0] } ?? [:]
    }

    /// Typesets in a color ahead of time, so that drawing in it costs nothing more.
    @discardableResult
    func prepare(_ tint: MathTint) -> Bool { drawer(for: tint) != nil }

    /// Draws with the baseline on y = 0, in a context whose y axis points up and where one em is one unit.
    /// `weight` is how much thicker than the font, in em.
    func draw(in cg: CGContext, _ tint: MathTint, weight: CGFloat) {
        guard let drawer = drawer(for: tint) else { return }
        cg.saveGState()
        cg.scaleBy(x: 1 / Self.em, y: 1 / Self.em)
        cg.translateBy(x: 0, y: -Self.baseline(said.ascent, said.descent))
        // Fraction bars go through AppKit, which draws into the current context of the thread.
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: false)
        // Type at exact places, so that the copies below line up smoothly.
        cg.setAllowsFontSubpixelQuantization(false)
        let box = NSRect(x: 0, y: 0, width: width * Self.em, height: said.ascent + said.descent)
        for offset in Self.offsets(weight) {
            cg.saveGState()
            cg.translateBy(x: offset * Self.em, y: 0)
            cg.textMatrix = .identity
            _ = drawer(box)
            cg.restoreGState()
        }
        NSGraphicsContext.restoreGraphicsState()
        cg.restoreGState()
    }

    /// Where SwiftMath puts the baseline in its picture, from the bottom.
    private static func baseline(_ ascent: CGFloat, _ descent: CGFloat) -> CGFloat {
        let height = ascent + descent
        return (height.rounded(.up) - max(height, em / 2)) / 2 + descent
    }

    // MARK: Integrals

    /// SwiftMath says that an integral with limits beside it hangs down half an em further than it does.
    private static func isTooDeep(_ latex: String) -> Bool { latex.contains(#/\\[a-z]*int[a-z]* *[_^]/#) }

    /// How far the ink really goes below the baseline, in em, from a small picture of it.
    private static func depth(of drawer: Drawer, width: CGFloat, _ info: MathImage.LayoutInfo) -> CGFloat? {
        let scale: CGFloat = 0.05
        let below = Int((info.descent * scale).rounded(.up)) + 2
        let (wide, tall) = (Int(width * scale) + 2, below + 1)
        guard wide < 4_000, tall < 2_000, let cg = CGContext(
            data: nil, width: wide, height: tall, bitsPerComponent: 8, bytesPerRow: wide, space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue
        ), let data = cg.data else { return nil }
        cg.translateBy(x: 0, y: CGFloat(below))
        cg.scaleBy(x: scale, y: scale)
        cg.translateBy(x: 0, y: -baseline(info.ascent, info.descent))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: false)
        _ = drawer(NSRect(x: 0, y: 0, width: width, height: info.ascent + info.descent))
        NSGraphicsContext.restoreGraphicsState()
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        // Rows are stored from the top down, and the baseline is on the first one.
        let last = (0..<tall).last { row in (0..<wide).contains { bytes[row * wide + $0] > 20 } } ?? 0
        return CGFloat(max(last, 0)) / scale / em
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
        return try exclusively {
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

/// Pieces that were typeset before, for any thread.
private final class MathInkCache: @unchecked Sendable {
    struct Key: Hashable {
        let latex: String
        let isDisplay: Bool
    }

    private static let limit = 2_000
    private let lock = NSLock()
    private var inks: [Key: MathInk] = [:]

    func ink(_ key: Key, _ make: () throws -> MathInk) throws -> MathInk {
        if let known = lock.withLock({ inks[key] }) { return known }
        let ink = try make()
        lock.withLock {
            if inks.count >= Self.limit { inks = [:] }
            inks[key] = ink
        }
        return ink
    }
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
