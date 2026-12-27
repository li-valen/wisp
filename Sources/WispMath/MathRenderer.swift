import CoreGraphics
import Foundation

/// Sets LaTeX as math, from any thread.
///
///     await MathRenderer.warmUp()                                        // once, when the app starts
///     let line = MathRenderer.drawing(#"\ker T = 0"#, size: 40, color: ink)
///     line.draw(in: cg, at: CGPoint(x: 20, y: 20))
///
/// Each formula is typeset once and kept, whatever its size. The first use loads a font, which takes tens of
/// milliseconds: that never happens on the main thread, which gets readable plain text until the font is there.
public enum MathRenderer {
    /// Loads the font and tables in the background. Calling it again costs nothing.
    public static func warmUp() async { await MathEngine.shared.warmUp() }

    /// Whether formulas are set as math on the main thread already.
    public static var isWarm: Bool { MathEngine.shared.isWarm }

    /// A formula in display style, or in the smaller text style for use among words. LaTeX that cannot be read becomes
    /// readable plain text. `weight` is how much thicker than its font it is drawn, in em.
    public static func drawing(
        _ latex: String, size: CGFloat, color: MathTint, isDisplay: Bool = true, weight: CGFloat = standardWeight
    ) -> MathDrawing {
        let formula = MathEngine.shared.formula(latex, isDisplay: isDisplay)
        formula.whole.prepare(color)
        return MathDrawing(formula.whole, size: size, color: color, weight: weight, relation: formula.relation, isPlain: formula.isPlain)
    }

    /// The formula as ordinary text, such as "T² = 0". For VoiceOver, and for what cannot be set.
    public static func readable(_ latex: String) -> String { PlainMath.text(latex) }

    /// Sturdy enough to hold its own next to bold type.
    public static let standardWeight: CGFloat = 0.042

    /// Why a formula is shown as plain text, or nil.
    static func reason(for latex: String) -> String? {
        do {
            _ = try MathFormula(latex, isDisplay: true)
            return nil
        } catch { return "\(error)" }
    }
}

/// A formula ready to draw in one size and color. Outlines, so it stays sharp at any scale.
public struct MathDrawing: Sendable {
    /// Holds all of its ink.
    public let size: CGSize
    /// From the top.
    public let baseline: CGFloat
    /// The left side of the relation at which lines can be aligned.
    public let relation: CGFloat?
    /// Whether the LaTeX could not be read, and this is plain text.
    public let isPlain: Bool

    let layout: MathLayout
    let em: CGFloat
    let color: MathTint
    let weight: CGFloat

    init(_ layout: MathLayout, size em: CGFloat, color: MathTint, weight: CGFloat, relation: CGFloat? = nil, isPlain: Bool = false) {
        // The extra weight goes around every letter, half of it outside.
        size = CGSize(width: (layout.width + weight) * em, height: (layout.ascent + layout.descent + weight) * em)
        baseline = (layout.ascent + weight / 2) * em
        self.relation = relation.map { ($0 + weight / 2) * em }
        self.isPlain = isPlain
        self.layout = layout
        self.em = em
        self.color = color
        self.weight = weight
    }

    /// The height of a minus sign, from the top. Arrows and brackets center on it.
    public var axis: CGFloat { baseline - MathComposer.Metrics.axis * em }
    public var ascent: CGFloat { baseline }
    public var descent: CGFloat { size.height - baseline }

    /// Draws from its top left corner in a context whose y axis points down, as on screen.
    public func draw(in cg: CGContext, at corner: CGPoint) {
        cg.saveGState()
        cg.translateBy(x: corner.x + weight / 2 * em, y: corner.y + baseline)
        cg.scaleBy(x: em, y: -em)
        layout.draw(in: cg, color, weight: weight)
        cg.restoreGState()
    }

    /// Typesets the color now, so that drawing in it later takes no time.
    public func colored(_ color: MathTint) -> MathDrawing {
        layout.prepare(color)
        return MathDrawing(layout, size: em, color: color, weight: weight, relation: relation.map { $0 / em - weight / 2 }, isPlain: isPlain)
    }
}
