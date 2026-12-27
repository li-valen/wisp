import XCTest
@testable import WispMath

/// Random formulas, always the same ones. Whatever Wisp agrees to copy has to be read back by its own parser and by TeX.
final class LaTeXFuzzTests: XCTestCase {
    private static let atoms = [
        "a", "B", "x", "0", "12", "-", "+", "=", ",", "(", ")", "[", "]", "|", "/", "*", "!", ":", "<", "'", #"\alpha"#, #"\varphi"#, #"\in"#, #"\to"#, #"\le"#,
        #"\cdot"#, #"\otimes"#, #"\ker"#, #"\det"#, #"\Hom"#, #"\rank"#, #"\colim"#, #"\sum"#, #"\bigoplus"#, #"\lim"#, #"\mid"#, #"\{"#, #"\}"#, #"\langle"#,
        #"\rangle"#, #"\,"#, #"\quad"#, #"\ldots"#, #"\coloneqq"#, #"\trianglelefteq"#, #"\not\subset"#, #"\not="#, #"\implies"#, #"\colon"#, #"\|"#, #"\%"#,
        "²", "₁", "∈", "→", "ℝ", "·", "⟨", "°", #"\degree"#, #"\bigl("#, #"\Bigr\rangle"#, #"\pmod{n}"#, #"\bmod"#, #"\text{ if $x$ is 5\% "so"}"#, #"\infty"#,
    ]
    private static let wraps: [(String, String)] = [
        ("^{", "}"), ("_{", "}"), ("{", "}"), (#"\sqrt{"#, "}"), (#"\sqrt[3]{"#, "}"), (#"\bar{"#, "}"), (#"\mathbb{"#, "}"), (#"\left("#, #"\right)"#),
        (#"\left\{"#, #"\right\}"#), (#"\left\langle"#, #"\right|"#), (#"\frac{"#, "}{2}"), (#"\binom{n}{"#, "}"), (#"\begin{pmatrix}"#, #"& 1 \\ [b] & * \end{pmatrix}"#),
        (#"\begin{array}{c|r}"#, #"& 0 \\ \hline 1 & 2 \end{array}"#), (#"\begin{cases}"#, #"& x \\ 0 \end{cases}"#), (#"\xrightarrow{"#, "}"),
        (#"\overset{"#, "}{=}"), (#"\operatorname{"#, "}"), (#"\cancel{"#, "}"), (#"\underbrace{"#, "}_{k}"), (#"\begin{rcases}"#, #"\end{rcases}"#),
        (#"\left.\begin{bmatrix}["#, #"\end{bmatrix}\middle|x\right|"#), (#"\begin{pmatrix*}[r]"#, #"\\ -3\end{pmatrix*}"#), (#"\mathrm{"#, "}"),
    ]

    private struct Random: RandomNumberGenerator {
        var state: UInt64 = 5
        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return state ^ (state >> 29)
        }
    }

    private func formula(_ depth: Int, _ random: inout Random) -> String {
        (0 ..< Int.random(in: 1 ... 5, using: &random)).map { _ in
            guard depth > 0, Int.random(in: 0 ..< 10, using: &random) < 4, let wrap = Self.wraps.randomElement(using: &random) else {
                return Self.atoms.randomElement(using: &random) ?? "x"
            }
            return wrap.0 + " " + formula(depth - 1, &random) + " " + wrap.1
        }.joined(separator: " ")
    }

    func testWhateverIsCopiedCanBeReadByWispAndByTeX() throws {
        var random = Random()
        let sources = (0 ..< 500).map { _ in formula(3, &random) }
        let papers = sources.compactMap { source in PaperLaTeX(source).map { (source, $0) } }
        XCTAssertGreaterThan(papers.count, 250)
        for (source, paper) in papers {
            let again = PaperLaTeX(paper.formula)
            XCTAssertEqual(again?.formula, paper.formula, source)
            XCTAssertEqual(again?.continues, paper.continues, source)
        }
        let body = papers.map { "$\($0.1.formula)$" }.joined(separator: "\n\n")
        XCTAssertEqual(try Tectonic.set(Tectonic.document(body), asPDF: false).log, "")
    }
}
