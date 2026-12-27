import WispCanvas
import XCTest

final class MathParserTests: XCTestCase {
    private static let matrix = #"\begin{pmatrix} 1 & 2 \\ 0 & 1 \end{pmatrix}"#

    // MARK: Grammar

    func testReadsEveryMathLine() {
        let expected: [(String, MathCommand)] = [
            (#"@board math "Kernels""#, .board(kind: .math, title: "Kernels")),
            (#"@board diagram "Quotients""#, .board(kind: .diagram, title: "Quotients")),
            (#"@math "Tv = 0""#, .math(latex: "Tv = 0")),
            (#"@math "= T(u) + T(v)" "T is linear""#, .math(latex: "= T(u) + T(v)", note: "T is linear")),
            (#"@obj q 2 1 "V / \ker T""#, .obj(id: "q", row: 2, col: 1, latex: #"V / \ker T"#)),
            (#"@map a b "f""#, .map(from: "a", to: "b", latex: "f")),
            ("@map a b", .map(from: "a", to: "b")),
            (#"@map a b """#, .map(from: "a", to: "b")),
            ("@map a b equal", .map(from: "a", to: "b", kind: .equal)),
            (#"@map a a "\sigma""#, .map(from: "a", to: "a", latex: #"\sigma"#)),
            (#"@map a b "f" mono left bend 1"#,
             .map(from: "a", to: "b", latex: "f", kind: .mono, side: .left, bend: 1)),
            ("@commute a b c", .commute(ids: ["a", "b", "c"])),
        ]
        expected.forEach { line, command in XCTAssertEqual(math(line), command, line) }
        XCTAssertEqual(draw("@focus 2"), .focus(id: "2"))
        XCTAssertEqual(draw(#"@focus "Fast ones""#), .focus(id: "Fast ones"), "a bar goes by its label")
        XCTAssertEqual(draw(#"@board flow "Then""#), .board(kind: .flow, title: "Then"))
    }

    func testReadsEveryMapKindAndSide() {
        XCTAssertEqual(MapKind.allCases.map(\.rawValue), ["plain", "mono", "epi", "iso", "dashed", "equal"])
        for kind in MapKind.allCases {
            XCTAssertEqual(math(#"@map a b "f" \#(kind.rawValue)"#), .map(from: "a", to: "b", latex: "f", kind: kind))
        }
        for side in LabelSide.allCases {
            XCTAssertEqual(math(#"@map a b "f" \#(side.rawValue)"#), .map(from: "a", to: "b", latex: "f", side: side))
        }
    }

    func testMapOptionsComeInAnyOrder() {
        let expected = MathCommand.map(from: "a", to: "b", latex: "f", kind: .epi, side: .right, bend: -2)
        for options in ["epi right bend -2", "bend -2 epi right", "right bend -2 epi"] {
            XCTAssertEqual(math(#"@map a b "f" \#(options)"#), expected, options)
        }
    }

    /// Someone used to TikZ gives degrees, and still gets the arrow.
    func testBendIsHeldToItsRange() {
        XCTAssertEqual(math("@map a b bend 30"), .map(from: "a", to: "b", bend: MathLimits.bend))
        XCTAssertEqual(math("@map a b bend -30"), .map(from: "a", to: "b", bend: -MathLimits.bend))
    }

    func testAFaceListsEachObjectOnce() {
        XCTAssertEqual(math("@commute a b c a"), .commute(ids: ["a", "b", "c"]))
    }

    // MARK: LaTeX

    func testBackslashesReachTheBoardAsWritten() {
        let formulas = [
            Self.matrix, #"\nu \neq \nabla"#, #"\{ v \mid \|v\| = 1 \}"#, #"a \\ b"#, #"\text{if } x\ y"#,
            #"f(x) = \begin{cases} 0 & x < 0 \\ 1 & x \geq 0 \end{cases}"#, #"\sum_{i=1}^{n} \lambda_i"#,
        ]
        for latex in formulas {
            XCTAssertEqual(math("@math \"\(latex)\""), .math(latex: latex), latex)
            XCTAssertEqual(math("@obj a 0 0 \"\(latex)\""), .obj(id: "a", row: 0, col: 0, latex: latex), latex)
            XCTAssertEqual(math("@map a b \"\(latex)\""), .map(from: "a", to: "b", latex: latex), latex)
            XCTAssertEqual(draw("@node a \"$\(latex)$\""), .node(id: "a", text: "$\(latex)$"), latex)
        }
    }

    /// Whether LaTeX parses is for the renderer to find out, which then shows it as text.
    func testBrokenLaTeXIsPassedOn() {
        for latex in [#"\frac{1"#, "x^", "}{", #"\nosuchthing{x}"#, #"\left( x"#, #"\begin{pmatrix} 1"#, "a & b", "$"] {
            XCTAssertEqual(math("@math \"\(latex)\""), .math(latex: latex), latex)
        }
    }

    func testStripsMathDelimitersAroundAWholeFormula() {
        for wrapped in ["$x+y$", "$$x+y$$", #"\(x+y\)"#, #"\[ x+y \]"#, "$ x+y $"] {
            XCTAssertEqual(math("@math \"\(wrapped)\""), .math(latex: "x+y"), wrapped)
        }
        XCTAssertEqual(math(#"@math "$a$ and $b$""#), .math(latex: "$a$ and $b$"))
        XCTAssertEqual(math(#"@math "$x\$""#), .math(latex: #"$x\$"#))
    }

    /// `\ ` is a space in LaTeX. Trimming the blank must not leave half a command.
    func testTrimsASpaceCommandAtTheEnd() {
        XCTAssertEqual(math(#"@math "x \ ""#), .math(latex: "x"))
        XCTAssertEqual(math(#"@math "x \\ ""#), .math(latex: #"x \\"#))
    }

    func testCleansControlAndBidiCharactersFromLaTeX() {
        XCTAssertEqual(math("@math \"a\u{0}\u{202E}+\t  b\""), .math(latex: "a + b"))
    }

    // MARK: Limits

    func testDropsLaTeXPastItsLimitInsteadOfCuttingIt() {
        let long = String(repeating: "x", count: MathLimits.lineLength)
        let short = String(repeating: "x", count: MathLimits.symbolLength)
        XCTAssertEqual(math("@math \"\(long)\""), .math(latex: long))
        XCTAssertEqual(math("@obj a 1 1 \"\(short)\""), .obj(id: "a", row: 1, col: 1, latex: short))
        XCTAssertEqual(math("@map a b \"\(short)\""), .map(from: "a", to: "b", latex: short))
        for line in ["@math \"\(long)x\"", "@obj a 1 1 \"\(short)x\"", "@map a b \"\(short)x\""] {
            XCTAssertEqual(pieces(line), [], line)
        }
    }

    func testAnEightByEightMatrixFits() {
        let row = Array(repeating: #"\lambda_{1}"#, count: 8).joined(separator: " & ")
        let rows = Array(repeating: row, count: 8).joined(separator: #" \\ "#)
        let latex = #"\begin{pmatrix} \#(rows) \end{pmatrix}"#
        XCTAssertEqual(math("@math \"\(latex)\""), .math(latex: latex))
    }

    /// A LaTeX parser recurses, so nesting without end would overflow its stack.
    func testDropsEndlessNesting() {
        let bombs = [
            "{", #"\sqrt"#, #"\sqrt "#, #"\left("#, #"\begin{matrix}"#, "x^{", #"\sqrt\sqrt{"#, #"\frac1"#,
            #"\frac{1}"#, #"\sqrt[3]"#,
            #"\sqrt[{"#, #"1\over"#, #"\binom n"#, #"\overset{a}"#, #"\color{red}"#, #"\frac{1}\sqrt{"#,
        ]
        for bomb in bombs {
            let latex = String(repeating: bomb, count: 60)
            XCTAssertEqual(pieces("@math \"\(latex)\"\nBye"), [.speech("Bye")], bomb)
        }
        // Ten braces, but a hundred levels.
        let hidden = String(repeating: String(repeating: #"\sqrt"#, count: 9) + "{", count: 10)
        XCTAssertEqual(pieces("@math \"\(hidden)x\""), [])
        let depth = MathLimits.depth
        let fine = String(repeating: "{", count: depth) + "x" + String(repeating: "}", count: depth)
        XCTAssertEqual(math("@math \"\(fine)\""), .math(latex: fine))
        XCTAssertNil(math("@math \"{\(fine)}\""))
    }

    func testLongFormulasAreNotDeep() {
        let units = [
            #"{\sqrt{x}} + "#, #"\left( y \right) "#, #"\frac{1}{2}"#, #"\frac12 + "#, #"\sqrt[3]{x}"#,
            #"\alpha & \beta \\ "#, #"\binom{n}{k} "#, #"x \in [0, 1], "#, #"{a \over b}"#,
            #"\begin{matrix} \alpha \end{matrix}"#, "x^2_i", "}",
        ]
        for unit in units {
            let latex = String(repeating: unit, count: MathLimits.lineLength / unit.count)
            XCTAssertNotNil(math("@math \"\(latex)\""), unit)
        }
    }

    func testStopsAtEveryMathLimit() {
        let cases: [(String, Int)] = [
            (#"@math "x""#, MathLimits.lines), (#"@obj o# 1 1 "X""#, MathLimits.objects),
            (#"@map a b "f_#""#, MathLimits.maps), ("@commute a b c#", MathLimits.faces),
        ]
        for (line, limit) in cases {
            let lines = (0..<200).map { line.replacingOccurrences(of: "#", with: String($0)) }
            XCTAssertEqual(maths(lines).count, limit, line)
            XCTAssertEqual(maths(lines + ["@board math"] + lines).count, 2 * limit + 1, line)
        }
    }

    // MARK: Malformed lines

    func testDropsMalformedMathLinesWithoutSpeakingThem() {
        let malformed = [
            "@math", "@math x", #"@math """#, #"@math "  ""#, #"@math "$$""#, #"@math "x" y"#, #"@math "x" "y" "z""#,
            #"@math "x"#, #"@math "x\"#, #"@math "\text{"hi"}""#, "@Math \"x\"", #"@board maths "x""#, "@board Diagram",
            "@obj", "@obj a", "@obj a 1", "@obj a 1 2", #"@obj a 1 2 """#, #"@obj a 1 "V""#, #"@obj "a" 1 2 "V""#,
            #"@obj a -1 2 "V""#, #"@obj a 1 99 "V""#, #"@obj a 1.5 2 "V""#, #"@obj a x y "V""#, #"@obj a 1 2 "V" note"#,
            #"@obj a 99999999999999999999 1 "V""#, "@map", "@map a", #"@map "f" a b"#, #"@map a b "f" "g""#,
            #"@map a b mono "f""#,
            #"@map a b "f" blue"#, #"@map a b "f" mono epi"#, #"@map a b "f" left right"#, #"@map a b "f" bend"#,
            #"@map a b "f" bend x"#, #"@map a b "f" bend 1.5"#, #"@map a b "f" bend 1 bend 2"#, #"@map a b "f" 1"#,
            #"@map a b "f" bend 99999999999999999999"#, "@commute", "@commute a", "@commute a b", "@commute a b a b",
            #"@commute a b "c""#,
        ]
        for line in malformed {
            XCTAssertEqual(pieces(line), [], line)
            XCTAssertEqual(pieces("Hi\n\(line)\nBye"), [.speech("Hi\nBye")], line)
        }
    }

    // MARK: Chunk boundaries

    func testEverySplitPositionGivesTheSamePieces() {
        let all = Array(Self.sample.unicodeScalars)
        let whole = joined([Self.sample])
        XCTAssertEqual(whole.filter(\.isDraw).count, 18)
        for cut in 0...all.count {
            XCTAssertEqual(joined([text(all[..<cut]), text(all[cut...])]), whole, "cut at \(cut)")
        }
        for size in 1...40 {
            let chunks = stride(from: 0, to: all.count, by: size).map { text(all[$0..<min($0 + size, all.count)]) }
            XCTAssertEqual(joined(chunks), whole, "chunks of \(size)")
        }
    }

    func testEveryPairOfSplitsInsideAFormulaGivesTheSamePieces() {
        let sample = "Hi\n@math \"\\{a\\} \\\\ \\\"\\nu\\\\\" \"a $b$\"\r\nBye"
        let all = Array(sample.unicodeScalars)
        let whole = joined([sample])
        XCTAssertEqual(whole.dropFirst().first, .math(.math(latex: #"\{a\} \\ "\nu\\"#, note: "a $b$")))
        for first in 0...all.count {
            for second in first...all.count {
                let chunks = [text(all[..<first]), text(all[first..<second]), text(all[second...])]
                XCTAssertEqual(joined(chunks), whole, "cuts at \(first) and \(second)")
            }
        }
    }

    func testRandomHostileMathIsStableAndNeverSpeaksADrawLine() {
        let alphabet = [
            "@math ", "@obj a 1 1 ", "@map a a ", "@commute a b c", "@node a ", "\"", "\"", "\\", "\\\\", "$", "$",
            "\n", " ", "{", "}", "\\frac", "\\begin{", "bend 1", "mono", "\u{301}", "é", "&", "%", "x",
        ]
        var random = ParserTestRandom(state: 55)
        for _ in 0..<4_000 {
            let parts = (0..<Int.random(in: 1...30, using: &random)).map { _ in alphabet.randomElement(using: &random)! }
            let whole = parts.joined()
            let result = joined([whole])
            XCTAssertEqual(joined(parts), result, whole.debugDescription)
            XCTAssertEqual(spoken(result), expectedSpeech(whole), whole.debugDescription)
        }
    }

    // MARK: Speed

    func testTheWorstLinesParseQuickly() {
        let worst = ["$", "$a", #"\$"#, "{", "}", #"\sqrt"#, #"\\"#, "a ", "$ $a", "\u{301}"].map { unit in
            let latex = String(repeating: unit, count: 4_000 / unit.utf8.count)
            return "@math \"\(latex)\"\n@item \"\(latex)\"\n"
        }
        for lines in worst {
            let elapsed = ContinuousClock().measure { _ = pieces(lines) }
            XCTAssertLessThan(elapsed, .milliseconds(100), String(lines.prefix(20)))
        }
    }
}

private extension MathParserTests {
    static let sample = #"""
    Let’s see what the kernel looks like.
    @board math "Kernel of $T$ — été"
    @math "T = \begin{pmatrix} 1 & 2 \\ 2 & 4 \end{pmatrix}" "two equal rows, \"nearly\""
    @math "T(x, y) = (x + 2y,\ 2x + 4y)"
    Both parts vanish together.
      @math "\ker T = \{ (x, y) \mid x = -2y \}" "$x$ follows $y$"
    @math "broken \\" note"
    @math "never closed \\\"
    @focus 3
    @board diagram "Through the quotient"
    @obj v 1 1 "V"
    @obj w 1 2 "W"
    @obj q 2 1 "V/\ker T"
    @map v w "T"
    @map v q "\pi" epi left
    @map q w "\bar{T}" dashed right bend -1
    @map v v "\mathrm{id}_V"
    @map w w equal
    @commute v w q

    So the map $T$ goes through it. 🎉
    @obj z 1 1 ""
    @board flow "Then"
    @node a "Is $\det A \neq 0$?" decision
    @edge a a "$A^{-1}$"
    """#
}
