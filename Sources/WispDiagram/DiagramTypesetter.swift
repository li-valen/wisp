import CoreGraphics

/// What a text in a diagram is for.
public enum DiagramTextRole: Hashable, Sendable {
    /// LaTeX of an object.
    case object
    /// LaTeX of the label on a map.
    case map
    /// The title of the board: words, with inline math between dollar signs.
    case title
}

/// The size of a label at scale 1, measured from its math axis, the height at which a minus sign sits.
///
/// The objects of a row share their axis, and an arrow between them runs along it.
public struct DiagramLabelSize: Equatable, Sendable {
    public let width: CGFloat
    /// From the axis up to the top of the ink.
    public let ascent: CGFloat
    /// From the axis down to the bottom of the ink.
    public let descent: CGFloat

    public init(width: CGFloat, ascent: CGFloat, descent: CGFloat) {
        self.width = width
        self.ascent = ascent
        self.descent = descent
    }

    public var height: CGFloat { ascent + descent }
}

/// Measures and draws the labels of a diagram. The layout and the painter know nothing else about LaTeX.
///
/// Both calls come from any thread, and must agree on the size. LaTeX that does not parse is the typesetter's to show as
/// readable text. Neither call may fail.
public protocol DiagramTypesetter: Sendable {
    /// Tight sizes look best, since arrows stop a fixed distance from them. Called often, so keep the results.
    func measure(_ latex: String, as role: DiagramTextRole) -> DiagramLabelSize

    /// Draws at scale 1 with the top left of the measured box at the origin of `cg`, whose y axis points down. The
    /// painter has already moved and scaled `cg`, and restores it afterwards.
    func draw(_ latex: String, as role: DiagramTextRole, in cg: CGContext, color: CGColor)
}

extension DiagramTypesetter {
    /// The measured size with odd numbers replaced, so that no typesetter can break the layout.
    func safeSize(_ latex: String, as role: DiagramTextRole) -> DiagramLabelSize {
        let size = measure(latex, as: role)
        func safe(_ value: CGFloat) -> CGFloat { value.isFinite ? max(0, min(4000, value)) : 0 }
        return DiagramLabelSize(width: safe(size.width), ascent: safe(size.ascent), descent: safe(size.descent))
    }
}
