import CoreGraphics
import WispMath

/// What a formula in a diagram is for.
enum DiagramTextRole: Hashable, Sendable {
    case object
    /// The label on a map.
    case map
    /// The wave next to an isomorphism.
    case sign
}

/// The size of a label at scale 1, measured from its math axis, the height at which a minus sign sits.
///
/// The objects of a row share their axis, and an arrow between them runs along it.
struct DiagramLabelSize: Equatable, Sendable {
    let width: CGFloat
    /// From the axis up to the top of the ink.
    let ascent: CGFloat
    /// From the axis down to the bottom of the ink.
    let descent: CGFloat

    var height: CGFloat { ascent + descent }
}

/// Measures the labels of a diagram. The layout knows nothing else about LaTeX, so tests can give it plain boxes.
protocol DiagramTypesetter: Sendable {
    /// Tight sizes look best, since arrows stop a fixed distance from them. Called often, so keep the results.
    func measure(_ latex: String, as role: DiagramTextRole) -> DiagramLabelSize
}

extension DiagramTypesetter {
    /// The measured size with odd numbers replaced, so that no typesetter can break the layout.
    func safeSize(_ latex: String, as role: DiagramTextRole) -> DiagramLabelSize {
        let size = measure(latex, as: role)
        func safe(_ value: CGFloat) -> CGFloat { value.isFinite ? max(0, min(4000, value)) : 0 }
        return DiagramLabelSize(width: safe(size.width), ascent: safe(size.ascent), descent: safe(size.descent))
    }
}

/// Real math. LaTeX that does not parse comes back as readable text.
struct MathTypesetter: DiagramTypesetter {
    func measure(_ latex: String, as role: DiagramTextRole) -> DiagramLabelSize {
        let em = Self.em(role)
        let formula = MathDrawing(Self.layout(latex, role), size: em, color: .black, weight: MathRenderer.displayWeight)
        return DiagramLabelSize(width: formula.size.width, ascent: formula.axis, descent: formula.size.height - formula.axis)
    }

    static func label(_ latex: String, as role: DiagramTextRole) -> LabelText { LabelText(layout(latex, role), em: em(role)) }

    /// Whether the LaTeX could not be read.
    static func isPlain(_ latex: String, as role: DiagramTextRole) -> Bool { formula(latex, role).isPlain }

    private static func em(_ role: DiagramTextRole) -> CGFloat {
        switch role {
        case .object: return DiagramMetrics.objectType
        case .map: return DiagramMetrics.mapType
        case .sign: return DiagramMetrics.signType
        }
    }

    private static func layout(_ latex: String, _ role: DiagramTextRole) -> MathLayout { formula(latex, role).whole }
    private static func formula(_ latex: String, _ role: DiagramTextRole) -> MathFormula { MathRenderer.formula(latex, isDisplay: role == .object) }
}
