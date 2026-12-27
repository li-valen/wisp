import XCTest
@testable import WispMath

/// What Wisp's typesetter reads, written so that it compiles in a problem set with amsmath and amssymb alone.
final class PaperLaTeXTests: XCTestCase {
    private func paper(_ latex: String) throws -> String { try XCTUnwrap(PaperLaTeX(latex), latex).formula }

    private func check(_ pairs: [(String, String)], file: StaticString = #filePath, line: UInt = #line) throws {
        for (latex, expected) in pairs { XCTAssertEqual(try paper(latex), expected, latex, file: file, line: line) }
    }

    // MARK: Clean

    func testAFormulaReadsAsIfSomeoneHadTypedIt() throws {
        try check([
            (#"T(u+v)=T(u)+T(v)"#, "T(u + v) = T(u) + T(v)"),
            (#"\dim V=\dim\ker T+\dim\im T"#, #"\dim V = \dim \ker T + \dim \operatorname{im} T"#),
            (#"a_{ij}x^{n+1}"#, "a_{ij}x^{n+1}"),
            (#"(-1)^n = -1, x\in V"#, #"(-1)^n = -1, x \in V"#),
            (#"f'^2 + f_n''"#, "f'^2 + f_n''"),
            (#"V^*\otimes W"#, #"V^* \otimes W"#),
            (#"\sum_{i=1}^{n}x_i"#, #"\sum_{i=1}^n x_i"#),
            (#"G/\ker\varphi\cong H"#, #"G/\ker \varphi \cong H"#),
            (#"\frac12+\sqrt[3]{x}"#, #"\frac{1}{2} + \sqrt[3]{x}"#),
            (#"\begin{pmatrix}1&2\\0&1\end{pmatrix}v"#, #"\begin{pmatrix} 1 & 2 \\ 0 & 1 \end{pmatrix} v"#),
            (#"\left(\frac{a}{b}\right)^2"#, #"\left( \frac{a}{b} \right)^2"#),
            (#"\{x\mid x>0\}"#, #"\{x \mid x > 0\}"#),
            (#"a\equiv b\pmod{n}"#, #"a \equiv b \pmod{n}"#),
        ])
    }

    func testNamesThatLaTeXDoesNotKnowBecomeOperators() throws {
        try check([
            (#"\Hom(V,W)"#, #"\operatorname{Hom}(V, W)"#), (#"\coker f"#, #"\operatorname{coker} f"#),
            (#"\rank T"#, #"\operatorname{rank} T"#), (#"\colim_i X_i"#, #"\operatorname*{colim}_i X_i"#),
            (#"\ker T"#, #"\ker T"#), (#"\operatorname{Hom}_k"#, #"\operatorname{Hom}_k"#),
            (#"\projlim A_n"#, #"\projlim A_n"#), (#"\sech x"#, #"\operatorname{sech} x"#),
        ])
    }

    func testTypedSignsBecomeCommands() throws {
        try check([
            ("⟨u, v⟩ · w", #"\langle u, v \rangle \cdot w"#), ("α ∘ β ≅ γ", #"\alpha \circ \beta \cong \gamma"#),
            ("f: V → W", #"f \colon V \to W"#), ("x² + y₁", "x^2 + y_1"), ("A⁻¹", "A^{-1}"), ("v ∈ ℝ", #"v \in \mathbb{R}"#),
            ("T ∈ 𝔽", #"T \in \mathbb{F}"#), ("U⊥", #"U \perp"#), ("a − b ≤ c", #"a - b \leq c"#), ("90°", #"90^{\circ}"#),
        ])
    }

    func testCommandsOfOtherPackagesAreReplaced() throws {
        try check([
            ("f := g", "f := g"), (#"X\coloneqq Y"#, "X := Y"), (#"a\nequiv b"#, #"a \not\equiv b"#),
            (#"\mathscr{F}"#, #"\mathcal{F}"#), (#"\mathds{1}_V"#, #"\mathbf{1}_V"#), (#"\cancel{x}y"#, "{x}y"),
            (#"\ket{v}"#, #"\lvert v \rangle"#), (#"\braket{a}{b}"#, #"\langle a \vert b \rangle"#),
            (#"A\xhookrightarrow{\iota}B"#, #"A \overset{\iota}{\hookrightarrow} B"#), (#"x\xmapsto{}y"#, #"x \longmapsto y"#),
            (#"A\xrightarrow{T}B"#, #"A \xrightarrow{T} B"#), (#"a \lt b"#, "a < b"), ("P \\qed", #"P \blacksquare"#),
            (#"\color{red}{x} \tag{3}"#, "{x}"), (#"{a \over b}"#, #"{\frac{a}{b}}"#),
        ])
    }

    func testTablesThatOnlyMathtoolsHasBecomeArrays() throws {
        try check([
            (#"\left[\begin{array}{cc|c}1&2&5\\3&4&11\end{array}\right]"#, #"\left[ \begin{array}{cc|c} 1 & 2 & 5 \\ 3 & 4 & 11 \end{array} \right]"#),
            (#"\begin{pmatrix*}[r] 1 & -2 \end{pmatrix*}"#, #"\left( \begin{array}{rr} 1 & -2 \end{array} \right)"#),
            (#"\begin{array}{c|c} A & B \\ \hline 0 & D \end{array}"#, #"\begin{array}{c|c} A & B \\ \hline 0 & D \end{array}"#),
            (#"\begin{pmatrix} a & & 0 \\ [b] & * \end{pmatrix}"#, #"\begin{pmatrix} a & & 0 \\ {}[b] & \ast \end{pmatrix}"#),
            (#"\begin{rcases} x \\ y \end{rcases} \Rightarrow z"#, #"\left. \begin{array}{l} x \\ y \end{array} \right\} \Rightarrow z"#),
            (#"\begin{align} a &= b \\ &= c \end{align}"#, #"\begin{aligned} a & = b \\ & = c \end{aligned}"#),
        ])
    }

    func testWordsAreEscapedAndKeepTheirSpaces() throws {
        try check([
            (#"x \text{ if } 50\% \text{ of $T$ is a_1 & b}"#, #"x \text{ if } 50\% \text{ of } T \text{ is a\_1 \& b}"#),
            (#"\text{“so” → λ}"#, #"\text{``so'' $\to$ $\lambda$}"#),
        ])
        XCTAssertEqual(PaperLaTeX.words("both in $\\Hom(V,W)$, 5% > 4%, #1"), "both in $\\operatorname{Hom}(V, W)$, 5\\% $>$ 4\\%, \\#1")
        XCTAssertNil(PaperLaTeX.words(#"since $\frac{a$ holds"#), "Half a formula is no reason")
    }

    func testWhatNeedsAnotherPackageIsNamed() {
        let cases: [(String, [PaperLoss])] = [
            (#"\cancel{x}y"#, [.strokes]), (#"\frac{\bcancel{a}}{\xcancel a}"#, [.strokes]), (#"a = b \tag{1}"#, [.numbers]), (#"a \tag*{I}"#, [.numbers]),
            (#"\color{red}{x}"#, [.colors]), (#"\mathscr{F}"#, [.letters]), (#"\mathbb{1}_V"#, [.letters]), (#"\mathds 1"#, [.letters]), ("𝟙", [.letters]),
            (#"\mathbb{R}^n"#, []), (#"\mathbb k"#, []), (#"\mathcal{L}(V)"#, []), (#"\text{cancel the tag}"#, []), ("", []),
        ]
        for (latex, losses) in cases { XCTAssertEqual(PaperLaTeX.losses(in: latex), losses, latex) }
        XCTAssertEqual(PaperLaTeX.losses(inLabel: #"cancel $\cancel{x}$"#), [.strokes])
        XCTAssertEqual(PaperLaTeX.losses(inLabel: #"write \cancel{x}"#), [], "Words are no formula")
    }

    // MARK: Lines

    func testALineIsCutAtTheRelationThatTheBoardAlignsAt() throws {
        let cases = [
            ("Tv = Sv = 0", "Tv", "= Sv = 0", false), ("= 0 + 0", "", "= 0 + 0", true), (#"x + 1"#, "", "", false),
            (#"\implies (T - \lambda) v = 0"#, #"\implies (T - \lambda)v"#, "= 0", true), (#"a &\in b = c"#, "a", #"\in b = c"#, false),
            (#"\xrightarrow{R_1 \to 2R_1} A"#, "", #"\xrightarrow{R_1 \to 2R_1} A"#, true),
        ]
        for (latex, lead, tail, continues) in cases {
            let paper = try XCTUnwrap(PaperLaTeX(latex))
            XCTAssertEqual([paper.lead, paper.tail], [lead, tail], latex)
            XCTAssertEqual(paper.continues, continues, latex)
        }
    }

    func testWhatCannotBeReadIsNotWritten() {
        for latex in Course.broken { XCTAssertNil(PaperLaTeX(latex), latex) }
        XCTAssertNil(PaperLaTeX("x 🙂 y"), "A sign that no LaTeX has")
        XCTAssertTrue(PaperLaTeX.seemsToContinue(#"= \frac{a}{"#))
        XCTAssertTrue(PaperLaTeX.seemsToContinue(#"\mystery x = 1"#), "It could be a relation")
        XCTAssertFalse(PaperLaTeX.seemsToContinue(#"\frac{\det A}{\det(B"#))
        XCTAssertFalse(PaperLaTeX.seemsToContinue(#"x = \frac{a}{"#))
    }

    // MARK: Read back

    /// Lines of the course that no plain LaTeX can say in the way the typesetter sets them.
    private static let restated = [
        #"\mathbb{1}_V"#, #"\mathscr"#, #"\xhookrightarrow"#, #"\begin{rcases}"#, #"\cancel{x}"#, #"\begin{pmatrix*}"#, #"\begin{eqnarray}"#,
    ]

    func testWhatWasWrittenIsSetLikeTheOriginal() throws {
        for latex in Course.lines where !Self.restated.contains(where: latex.contains) {
            XCTAssertTrue(Self.ink(of: try paper(latex)) == Self.ink(of: latex), latex)
        }
    }

    /// Every pixel of a formula, as a board draws it.
    private static func ink(of latex: String) -> Data {
        let drawing = MathRenderer.drawing(latex, size: 40, color: .black)
        let pixels = Pixels(Int(drawing.size.width) + 20, Int(drawing.size.height) + 20) { drawing.draw(in: $0, at: CGPoint(x: 10, y: 10)) }
        return Data(bytes: pixels.context.data!, count: pixels.width * pixels.height * 4)
    }

    func testWritingAgainChangesNothing() throws {
        for latex in Course.lines {
            let once = try paper(latex)
            XCTAssertEqual(try paper(once), once, latex)
        }
    }
}
