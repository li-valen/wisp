import XCTest
@testable import WispMath

/// What people read when LaTeX is broken, and what VoiceOver says when it is not.
final class PlainMathTests: XCTestCase {
    func testGoodLaTeXReadsNaturally() {
        XCTAssertEqual(PlainMath.text(#"T^2 v = \lambda v"#), "T² v = λ v")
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

    func testItNeverGivesUpOnDepthOrLength() {
        XCTAssertFalse(PlainMath.text(String(repeating: "{", count: 50_000) + "x").isEmpty)
        XCTAssertLessThanOrEqual(PlainMath.text(String(repeating: "x", count: 50_000)).count, 400)
    }
}
