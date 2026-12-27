import Foundation

/// A formula in em: what comes before its main relation, and the parts that start with one.
public struct MathFormula: Sendable {
    public let lead: MathLayout
    public let tail: [MathLayout]
    /// Whether the LaTeX could not be read, and this is plain text.
    public let isPlain: Bool
    public let whole: MathLayout
    /// The left side of the main relation, at which lines can be aligned.
    public let relation: CGFloat?
    /// How long the arrow is that the main relation is, when it is one that carries a label. Else nil.
    public let arrow: CGFloat?

    /// `arrowWidth` is the least length of an arrow with a label where a part starts with one.
    init(_ latex: String, isDisplay: Bool, arrowWidth: CGFloat = 0) throws {
        guard MathResources.isAvailable else { throw LaTeXError("the math fonts are missing") }
        let nodes = try LaTeXParser.parse(latex)
        let (lead, tail) = MathRelations.split(nodes)
        let matrices = try MathMatrices(in: nodes, cell: MathComposer.cell(isDisplay: false))
        let composer = MathComposer(isDisplay: isDisplay, matrices: matrices, arrowWidth: arrowWidth)
        self.init(
            lead: try composer.layout(lead), tail: try tail.map { try composer.layout($0) }, isPlain: false,
            arrow: try tail.first.flatMap { try MathComposer.leadingArrow(of: $0) }
        )
    }

    init(plain latex: String) {
        self.init(lead: MathLayout(PlainLine(PlainMath.styled(latex))), tail: [], isPlain: true, arrow: nil)
    }

    private init(lead: MathLayout, tail: [MathLayout], isPlain: Bool, arrow: CGFloat?) {
        self.lead = lead
        self.tail = tail
        self.isPlain = isPlain
        self.arrow = arrow
        let gap = MathRenderer.relationGap
        whole = .row([lead] + tail, gap: gap)
        relation = tail.isEmpty ? nil : lead.width > 0 ? lead.width + gap : 0
    }
}

/// Keeps what was typeset, and loads the typesetter.
final class MathEngine: @unchecked Sendable {
    static let shared = MathEngine()
    private static let limit = 1_000
    /// Uses the font, its large sizes and its symbol tables.
    private static let sample = #"\left(\sum_{i=1}^{n}\frac{\alpha_i}{\sqrt{2}}\right) \cong \begin{pmatrix} a & b \\ c & d \end{pmatrix} \to \mathbb{R}"#

    private struct Key: Hashable {
        let latex: String
        let isDisplay: Bool
        let arrowWidth: CGFloat
    }

    private let lock = NSLock()
    private var formulas: [Key: MathFormula] = [:]

    func warmUp() async {
        await Task.detached(priority: .userInitiated) { [self] in _ = formula(Self.sample, isDisplay: true) }.value
    }

    func formula(_ latex: String, isDisplay: Bool, arrowWidth: CGFloat = 0) -> MathFormula {
        let key = Key(latex: latex, isDisplay: isDisplay, arrowWidth: arrowWidth)
        if let known = lock.withLock({ formulas[key] }) { return known }
        let formula = (try? MathFormula(latex, isDisplay: isDisplay, arrowWidth: arrowWidth)) ?? MathFormula(plain: latex)
        lock.withLock {
            if formulas.count >= Self.limit { formulas = [:] }
            formulas[key] = formula
        }
        return formula
    }
}
