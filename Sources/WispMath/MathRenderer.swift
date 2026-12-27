import CoreGraphics
import Foundation

/// Sets LaTeX as math, from any thread.
///
///     await MathRenderer.warmUp()                                        // once, when the app starts
///     let line = MathRenderer.drawing(#"\ker T = 0"#, size: 24, color: ink)
///     line.draw(in: cg, at: CGPoint(x: 20, y: 20))
///
/// Each formula is typeset once and kept, whatever its size. The first one also loads the font, which takes 5 to 20
/// milliseconds. `warmUp` does that in the background, so that no board ever waits for it.
public enum MathRenderer {
    /// How much thicker than its font a displayed formula is drawn, in em. It goes with the engine's pen.
    public static let displayWeight: CGFloat = 0.02
    /// The space on either side of a relation, in em.
    public static let relationGap: CGFloat = MathComposer.Metrics.relationGap
    /// The height of a minus sign above the baseline, in em. Arrows, brackets and rows of a diagram center on it.
    public static let axis: CGFloat = MathComposer.Metrics.axis

    /// Loads the font and tables in the background. Calling it again costs next to nothing.
    public static func warmUp() async { await MathEngine.shared.warmUp() }

    /// A formula in display style, or in the smaller text style for use among words. LaTeX that cannot be read becomes
    /// readable plain text. `arrowWidth` makes an arrow with a label that a part starts with at least that long, in em.
    public static func formula(_ latex: String, isDisplay: Bool = true, arrowWidth: CGFloat = 0) -> MathFormula {
        MathEngine.shared.formula(latex, isDisplay: isDisplay, arrowWidth: arrowWidth)
    }

    /// The same, ready to draw.
    public static func drawing(
        _ latex: String, size: CGFloat, color: MathTint, isDisplay: Bool = true, weight: CGFloat = displayWeight
    ) -> MathDrawing {
        let formula = formula(latex, isDisplay: isDisplay)
        return MathDrawing(formula.whole, size: size, color: color, weight: weight, relation: formula.relation, isPlain: formula.isPlain)
    }

    /// The formula as ordinary text, such as "T² = 0". For VoiceOver, and for what cannot be set.
    public static func readable(_ latex: String) -> String { PlainMath.text(latex) }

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

    private let layout: MathLayout
    private let em: CGFloat
    private let color: MathTint
    private let weight: CGFloat

    public init(_ layout: MathLayout, size em: CGFloat, color: MathTint, weight: CGFloat, relation: CGFloat? = nil, isPlain: Bool = false) {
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

    /// The height of a minus sign, from the top.
    public var axis: CGFloat { baseline - MathRenderer.axis * em }

    /// Draws from its top left corner in a context whose y axis points down, as on screen.
    public func draw(in cg: CGContext, at corner: CGPoint) {
        cg.saveGState()
        cg.translateBy(x: corner.x + weight / 2 * em, y: corner.y + baseline)
        cg.scaleBy(x: em, y: -em)
        layout.drawAsOne(in: cg, color, weight: weight)
        cg.restoreGState()
    }
}
