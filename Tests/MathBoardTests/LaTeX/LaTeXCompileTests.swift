import XCTest
@testable import WispCanvas
@testable import WispMath

/// Hands what Wisp copies to a real TeX. Without tectonic these are skipped.
final class LaTeXCompileTests: XCTestCase {
    private func compile(_ formulas: [String]) throws {
        let body = formulas.map { "$\($0)$" }.joined(separator: "\n\n")
        XCTAssertEqual(try Tectonic.set(Tectonic.document(body), asPDF: false).log, "")
    }

    private func paper(_ latex: String) throws -> String { try XCTUnwrap(PaperLaTeX(latex), latex).formula }

    // MARK: Names

    func testEveryOperatorNameCompiles() throws {
        let names = MathSymbols.operators.keys.sorted()
        XCTAssertGreaterThan(names.count, 60)
        let formulas = try names.map { try paper(#"\#($0)_k(V) = \#($0) T"#.replacing($0, with: "\\" + $0)) }
        XCTAssertTrue(zip(names, formulas).allSatisfy { $1.contains(#"\operatorname"#) || $0.hasSuffix("jlim") }, "\(formulas)")
        try compile(formulas)
    }

    func testEverySignThatTheTypesetterKnowsCompilesOrIsRefused() throws {
        let names = Set(KnownCommands.typesetter + MathSymbols.table.keys + MathSymbols.aliases.keys)
            .filter { PaperSigns.missing.contains($0) == false && MathVocabulary.ignored[$0] == nil }.sorted()
        for name in names where MathSymbols.aliases[name] == nil && MathSymbols.table[name] == nil {
            XCTAssertTrue(MathVocabulary.isKnown(name), "\(name) is not a command of the typesetter any more")
        }
        try compile(try names.map { try paper(#"a \\#($0) b"#) })
        for name in PaperSigns.missing where MathVocabulary.isKnown(name) { XCTAssertNil(PaperLaTeX(#"a \\#(name) b"#), name) }
    }

    /// Fonts of LaTeX itself and of amssymb that tectonic would have to fetch first.
    private static let notCached: Set<String> = ["mathsf", "mathtt", "mathit", "mathfrak", "textsf", "textsl", "textit", "emph", "textbf", "texttt"]

    func testEveryCommandWithArgumentsCompiles() throws {
        let one = MathVocabulary.oneArgument.union(MathVocabulary.fonts.keys).union(MathVocabulary.texts.keys).subtracting(Self.notCached).sorted().map { #"\\#($0){A}"# }
        let two = MathVocabulary.twoArguments.sorted().map { #"\\#($0){a}{b}"# }
        let arrows = MathVocabulary.growingArrows.keys.sorted().flatMap { [#"A \\#($0){f} B"#, #"A \\#($0)[g]{} B"#] }
        let tables = MathVocabulary.environments.sorted().map { name in
            let columns = name == "array" ? "{c|c}" : name.hasPrefix("alignat") || name == "alignedat" ? "{2}" : ""
            return #"\begin{\#(name)}\#(columns) [a] & b \\ [c] & * \end{\#(name)}"#
        }
        let sizes = MathVocabulary.sizes.sorted().flatMap { [#"\\#($0)( x"#, #"\\#($0)\langle x"#] }
        try compile(try (one + two + arrows + tables + sizes).map(paper))
    }

    func testEveryNegationAndTypedSignCompiles() throws {
        let negations = ["=", "<", ">", "\\in", "\\ni", "\\subset", "\\supset", "\\approx", "\\equiv", "\\le", "\\geq", "\\mid", "\\exists"]
            + MathSymbols.negated.keys.sorted().map { "\\" + $0 }
        let typed = "⟨u,v⟩·w…⋯−’′‖x‖∣∗⊲⊴⊵⊳≔⋬⋪□⇝∈∉∋⊂⊆⊇∪∩∧∨¬∀∃∅∞∂∇≤≥≠≡≈≅≃∼→←↔⇒⇐⇔↦↪↠↣⊕⊗×÷±∘•∑∏∫αβγδεζηθικλμνξπρσςτυφχψωΓΔΘΛΞΠΣΦΨΩϕϵϑℝℂℤℚℕℍℙ𝔽𝟙𝕜x²x₁⁻ⁿ°éℓℏ"
        try compile(try negations.map { try paper("a \\not\($0) b") } + typed.map { try paper("x \($0) y") })
        let words = try XCTUnwrap(PaperLaTeX.words("“50% & #1_a” – {x} — λ ≤ 2 \\ | < > ~ ^ … é \"so\" it’s"))
        try compile([#"\text{\#(words)}"#])
    }

    // MARK: Boards

    func testTheSixBoardsCompile() throws {
        for (name, stream) in LaTeXBoards.lines {
            let source = try XCTUnwrap(live(stream).latex?.source, name)
            XCTAssertEqual(try Tectonic.set(Tectonic.document(LaTeXBoards.pasted(source))).log, "", name)
        }
    }

    func testTheLinesOfTheCourseCompile() throws {
        let lines = [
            #"\varinjlim_{n} \mathbb{Z}/p^n = \varprojlim A_i"#, #"\sum_{\substack{i < j \\ i + j = n}} x_i x_j"#, #"\left. V \middle/ U \right."#,
            #"\left\{ v \in V \middle| Tv = 0 \right\}"#, #"\left\langle \frac{u}{2} \,\middle|\, v \right\rangle"#, #"a \equiv b \pmod{n}, a \bmod n"#,
            #"a &= b \\ &= c"#, #"\begin{pmatrix*}[r] 1 & -2 \\ -30 & 4 \end{pmatrix*}"#, #"\left.\frac{df}{dt}\right|_{t=0}"#, #"f''^2 {}^t A"#,
        ]
        try compile(try lines.map(paper))
    }
}
