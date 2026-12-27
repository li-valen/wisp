import Foundation

/// A formula in em: what comes before its main relation, and the parts that start with one.
struct MathFormula: Sendable {
    let lead: MathLayout
    let tail: [MathLayout]
    let isPlain: Bool
    /// Plain only because the font is still loading. Ask again after `warmUp`.
    let isProvisional: Bool

    let whole: MathLayout
    let relation: CGFloat?

    init(_ latex: String, isDisplay: Bool) throws {
        let composer = MathComposer(isDisplay: isDisplay)
        let (lead, tail) = MathRelations.split(try LaTeXParser.parse(latex))
        self.init(lead: try composer.layout(lead), tail: try tail.map { try composer.layout($0) })
    }

    init(plain latex: String, isProvisional: Bool = false) {
        self.init(lead: MathLayout(PlainLine(PlainMath.text(latex))), tail: [], isPlain: true, isProvisional: isProvisional)
    }

    private init(lead: MathLayout, tail: [MathLayout], isPlain: Bool = false, isProvisional: Bool = false) {
        self.lead = lead
        self.tail = tail
        self.isPlain = isPlain
        self.isProvisional = isProvisional
        let gap = MathComposer.Metrics.relationGap
        whole = .row([lead] + tail, gap: gap)
        relation = tail.isEmpty ? nil : lead.width > 0 ? lead.width + gap : 0
    }
}

/// Keeps what was typeset, and loads the typesetter off the main thread.
final class MathEngine: @unchecked Sendable {
    static let shared = MathEngine()
    private static let limit = 1_000
    /// Uses the font, its large sizes and its symbol tables.
    private static let sample = #"\left(\sum_{i=1}^{n}\frac{\alpha_i}{\sqrt{2}}\right) \cong \begin{pmatrix} a & b \\ c & d \end{pmatrix} \to \mathbb{R}"#

    private struct Key: Hashable {
        let latex: String
        let isDisplay: Bool
    }

    private let lock = NSLock()
    private var formulas: [Key: MathFormula] = [:]
    private var isReady = false
    private var warming: Task<Void, Never>?

    var isWarm: Bool { lock.withLock { isReady } }

    func warmUp() async { await startWarming().value }

    func formula(_ latex: String, isDisplay: Bool) -> MathFormula {
        let key = Key(latex: latex, isDisplay: isDisplay)
        let (known, isReady) = lock.withLock { (formulas[key], self.isReady) }
        if let known { return known }
        guard isReady || !Thread.isMainThread else {
            startWarming()
            return MathFormula(plain: latex, isProvisional: true)
        }
        let formula = (try? MathFormula(latex, isDisplay: isDisplay)) ?? MathFormula(plain: latex)
        lock.withLock {
            if formulas.count >= Self.limit { formulas = [:] }
            formulas[key] = formula
        }
        return formula
    }

    @discardableResult
    private func startWarming() -> Task<Void, Never> {
        lock.withLock {
            if let warming { return warming }
            let task = Task.detached(priority: .userInitiated) { [self] in
                _ = formula(Self.sample, isDisplay: true)
                // The faces of the words, which take as long the first time.
                for weight in [MathTypeface.Weight.semibold, .bold, .heavy, .black] { _ = PlainLine("Ag", weight: weight) }
                lock.withLock { isReady = true }
            }
            warming = task
            return task
        }
    }
}
