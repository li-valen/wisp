import XCTest
@testable import WispMath

/// The parser decides what the typesetter ever gets to see, so it is strict about structure and lenient about habits.
final class LaTeXParserTests: XCTestCase {
    private func native(_ source: String) throws -> String { try LaTeXWriter().write(LaTeXParser.parse(source)) }

    // MARK: Structure

    func testArgumentsMayBeSingleTokens() throws {
        XCTAssertEqual(try native(#"\frac12"#), #"\frac{1}{2}"#)
        XCTAssertEqual(try native(#"\hat\alpha"#), #"\hat{\alpha }"#)
        XCTAssertEqual(try native(#"x^\frac ab_i"#), #"x_{i}^{\frac{a}{b}}"#)
    }

    func testPrimesBecomeASuperscriptAndJoinOne() throws {
        XCTAssertEqual(try native("f'"), #"f^{\prime }"#)
        XCTAssertEqual(try native("f''^2"), #"f^{\prime \prime 2}"#)
    }

    func testOldStyleSwitchesAndInfixFractions() throws {
        XCTAssertEqual(try native(#"{\bf v + w} u"#), #"{\mathbf{v+w}}u"#)
        XCTAssertEqual(try native(#"{a \over b}"#), #"{\frac{a}{b}}"#)
        XCTAssertEqual(try native(#"{n \choose k}"#), #"{\binom{n}{k}}"#)
    }

    func testMatrixRowsColumnsAndRowSpacing() throws {
        XCTAssertEqual(try native(#"\begin{pmatrix} a & b \\[4pt] c & d \\ \end{pmatrix}"#), #"\begin{pmatrix}a&b\\ c&d\end{pmatrix}"#)
    }

    func testColumnSpecificationsGiveAlignmentsAndBars() throws {
        guard case let .table(table)? = try LaTeXParser.parse(#"\begin{array}{r|c||l} 1 & 2 & 3 \\ \hline 4 & 5 & 6 \end{array}"#).first else {
            return XCTFail("not a table")
        }
        XCTAssertEqual(table.alignments, [.right, .center, .left])
        XCTAssertEqual(table.bars, [1: 1, 2: 2])
        XCTAssertEqual(table.rules, [1])
        XCTAssertEqual(table.rows.count, 2)
        XCTAssertTrue(table.needsComposer(isTall: false))
    }

    func testRepeatedColumnsAndStarredAlignment() throws {
        guard case let .table(array)? = try LaTeXParser.parse(#"\begin{array}{*{3}{c}|c} 1&2&3&4 \end{array}"#).first,
              case let .table(starred)? = try LaTeXParser.parse(#"\begin{pmatrix*}[r] 1 & -2 \end{pmatrix*}"#).first,
              case let .table(option)? = try LaTeXParser.parse(#"\begin{bmatrix}[cc|c] 1 & 0 & 2 \end{bmatrix}"#).first
        else { return XCTFail("not tables") }
        XCTAssertEqual(array.alignments.count, 4)
        XCTAssertEqual(array.bars, [3: 1])
        XCTAssertEqual(starred.alignments, [.right, .right])
        XCTAssertEqual(option.bars, [2: 1])
    }

    func testMiddleSplitsAFence() throws {
        guard case let .fence(fence)? = try LaTeXParser.parse(#"\left\{ v \in V \middle| Tv = 0 \right\}"#).first else {
            return XCTFail("not a fence")
        }
        XCTAssertEqual([fence.left, fence.right], [#"\{"#, #"\}"#])
        XCTAssertEqual(fence.middles, ["|"])
        XCTAssertEqual(fence.parts.count, 2)
    }

    // MARK: Gaps of the typesetter

    func testUnknownButCommonCommandsAreTranslated() throws {
        XCTAssertEqual(try native(#"N \trianglelefteq G"#), #"N\mathrel{⊴}G"#)
        XCTAssertEqual(try native(#"\Hom(V, W)"#), #"\operatorname{Hom}(V,W)"#)
        XCTAssertEqual(try native(#"\operatorname{H}"#), #"\mathrm{H}"#, "a one-letter operator is set too large and off the line")
        XCTAssertEqual(try native(#"\color{red}{x}"#), "{x}")
        XCTAssertEqual(try native(#"\textcolor{red}{x}"#), "{x}")
        XCTAssertEqual(try native(#"f := g"#), #"f\mathrel{≔}g"#)
        XCTAssertEqual(try native(#"\varinjlim_n A"#), #"\underrightarrow{\mathrm{lim}}_{n}\,A"#)
        XCTAssertEqual(try native(#"\not\exists x"#), #"\nexists x"#)
        XCTAssertEqual(try native(#"T^*"#), #"T^{\ast }"#)
        XCTAssertEqual(try native(#"f: V \to W"#), #"f\rule{0.11em}{0em}\mathord{:}\rule{0.33em}{0em}V\to W"#)
        XCTAssertEqual(try native(#"\bigl( x \bigr)"#), #"\mathopen{\bigl( }x\mathclose{\bigr) }"#)
        XCTAssertEqual(try native(#"x = 1 \tag{3} \label{eq}"#), "x=1")
    }

    func testTextKeepsItsSpacesAndHyphens() throws {
        XCTAssertEqual(try native(#"\text{ is $T$-invariant}"#), #"\text{ is }T\text{‐invariant}"#)
        XCTAssertEqual(try native(#"\mbox{if so, yes}"#), #"\text{if so\mathord{,} yes}"#)
    }

    func testDoubledBackslashesFromAnEscapingHabitAreHalved() throws {
        XCTAssertEqual(try native(#"\\frac{a}{b} \\in V"#), #"\frac{a}{b}\in V"#)
        XCTAssertEqual(try native(#"\begin{matrix}1\\x\end{matrix}"#), #"\begin{matrix}1\\ x\end{matrix}"#, "a row break is not a doubled backslash")
    }

    // MARK: Rejection

    func testBrokenInputThrows() {
        let broken = [
            #"\frac{a}{b"#, "x^", "{", "}", #"\left( x"#, #"x \right)"#, #"\begin{pmatrix} 1"#, #"\end{matrix}"#,
            #"\begin{pmatrix} 1 \end{bmatrix}"#, #"\nosuchcommand x"#, #"\begin{nosuch} x \end{nosuch}"#, #"\left"#, #"\frac"#,
            #"\begin"#, #"\begin{array}{c"#, #"\text{a"#, #"\"#, #"\char"41"#, #"\rule{1em}{1000000pt}"#, #"\raisebox{1em}{x}"#, #"\middle|"#,
        ]
        for source in broken { XCTAssertThrowsError(try LaTeXParser.parse(source), source) }
    }

    func testDepthAndLengthAreLimited() {
        let deep = String(repeating: "{", count: 5_000) + String(repeating: "}", count: 5_000)
        XCTAssertThrowsError(try LaTeXParser.parse(deep))
        XCTAssertThrowsError(try LaTeXParser.parse(String(repeating: "x", count: 100_000)))
        XCTAssertNoThrow(try LaTeXParser.parse(String(repeating: "{", count: 12) + "x" + String(repeating: "}", count: 12)))
    }

    // MARK: Relations

    private func lead(_ source: String) throws -> String? {
        let nodes = try LaTeXParser.parse(source)
        guard let index = MathRelations.main(in: nodes) else { return nil }
        return LaTeXWriter().write(Array(nodes[..<index]))
    }

    func testTheMainRelationIsFound() throws {
        XCTAssertEqual(try lead("Tv = Sv = 0"), "Tv")
        XCTAssertEqual(try lead("= 0"), "")
        XCTAssertEqual(try lead(#"\{ v : Tv = 0 \} = \ker T"#), #"\{ \, v:Tv=0\, \}"#, "a relation inside braces does not count")
        XCTAssertEqual(try lead(#"v \in V \implies Tv = 0"#), #"v\in V"#, "an implication binds loosest")
        XCTAssertEqual(try lead(#"\implies (T - \lambda) v = 0"#), #"\implies (T-\lambda )v"#, "a leading implication only connects lines")
        XCTAssertEqual(try lead(#"x \in U \subseteq V"#), #"x\in U"#)
        XCTAssertEqual(try lead(#"f \colon V \to W"#)?.hasSuffix("V"), true)
        XCTAssertEqual(try lead(#"a &\in b = c"#), "a", "an explicit mark wins")
        XCTAssertEqual(try lead(#"\frac{a = b}{c}"#), nil)
        XCTAssertEqual(try lead(#"V \overset{\varphi}{\cong} W"#), "V")
    }

    func testLongLinesBreakAtFurtherRelationsOfTheSameStrength() throws {
        let nodes = try LaTeXParser.parse(#"a = b = c \in d = e"#)
        XCTAssertEqual(MathRelations.split(nodes).tail.map { LaTeXWriter().write($0) }, ["=b", #"=c\in d"#, "=e"])
    }
}
