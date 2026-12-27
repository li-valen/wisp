import XCTest
@testable import WispMath

/// What people read when LaTeX is broken, and what VoiceOver says when it is not.
final class PlainMathTests: XCTestCase {
    func testGoodLaTeXReadsNaturally() {
        XCTAssertEqual(PlainMath.text(#"T^2 v = \lambda v"#), "T²v = λv")
        XCTAssertEqual(PlainMath.text(#"\frac{a+b}{c}"#), "(a+b)/c")
        XCTAssertEqual(PlainMath.text(#"x_{ij}^{n+1}"#), "x_ij^(n+1)")
        XCTAssertEqual(PlainMath.text(#"\operatorname{Hom}(V, W) \cong V^* \otimes W"#), "Hom(V, W) ≅ V* ⊗ W")
        XCTAssertEqual(PlainMath.text(#"\begin{pmatrix} 1 & 0 \\ 0 & 1 \end{pmatrix}"#), "[1, 0; 0, 1]")
        XCTAssertEqual(PlainMath.text(#"\text{if } x \in \mathbb{R}"#), "if x ∈ ℝ")
        XCTAssertEqual(PlainMath.text(#"\sqrt{2} \to \infty"#), "√2 → ∞")
    }

    func testBrokenLaTeXStaysReadable() {
        XCTAssertEqual(PlainMath.text(#"\frac{a}{b"#), "a/b")
        XCTAssertEqual(PlainMath.text(#"\Foo(V) = \left( 0"#), "Foo(V) = (0")
        XCTAssertEqual(PlainMath.text(#"\foo{x} + 1"#), "foo(x) + 1")
        XCTAssertEqual(PlainMath.text(#"x^{"#), "x")
        XCTAssertEqual(PlainMath.text(""), "")
        for source in [#"\begin{pmatrix} 1 & 2"#, #"\"#, "}}}{{{", #"\left"#, "^_^", "$$"] {
            XCTAssertFalse(PlainMath.text(source).contains(#"\"#), source)
        }
    }

    func testItIsStillMath() {
        XCTAssertEqual(PlainMath.text(#"\det(A - \lambda I)"#), "det(A \u{2212} λI)")
        XCTAssertEqual(PlainMath.text(#"\ker\varphi"#), "ker φ", "a name needs its blank")
        XCTAssertEqual(PlainMath.text(#"\frac{\pi"#), "π", "half a fraction is no division")
        XCTAssertEqual(PlainMath.text(#"\text{one-to-one}"#), "one-to-one", "a hyphen in words is no minus")
    }

    /// On the board, variables are slanted and names are not.
    func testVariablesAreSlanted() {
        XCTAssertEqual(PlainMath.styled(#"\det(A - \lambda I"#), "det(𝐴 \u{2212} 𝜆𝐼")
        XCTAssertEqual(PlainMath.styled(#"\Hom(V, h) \in \mathbb{R}"#), "Hom(𝑉, ℎ) ∈ ℝ")
        XCTAssertEqual(PlainMath.styled(#"\text{if } x"#), "if 𝑥")
    }

    func testItNeverGivesUpOnDepthOrLength() {
        XCTAssertFalse(PlainMath.text(String(repeating: "{", count: 50_000) + "x").isEmpty)
        XCTAssertLessThanOrEqual(PlainMath.text(String(repeating: "x", count: 50_000)).count, 400)
    }
}
