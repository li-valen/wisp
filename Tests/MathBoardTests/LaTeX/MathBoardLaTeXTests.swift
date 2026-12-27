import XCTest
@testable import WispCanvas
@testable import WispMath

/// A whole board as LaTeX to paste.
final class MathBoardLaTeXTests: XCTestCase {
    private func latex(_ stream: String) throws -> MathBoardLaTeX { try XCTUnwrap(live(stream).latex) }

    private func check(_ stream: String, _ expected: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let copied = try latex(stream)
        XCTAssertEqual(copied.source, expected, file: file, line: line)
        XCTAssertEqual(copied.flaws, [], file: file, line: line)
    }

    // MARK: Lines

    func testOneLineIsOnlyTheFormula() throws {
        try check(LaTeXBoards.oneLine, #"\det(A - \lambda I) = 0"#)
    }

    func testSeveralLinesAlignWhereTheBoardDoes() throws {
        try check(LaTeXBoards.derivation, #"""
        \begin{align*}
          T(u + v) &= T(u) + T(v) && \text{$T$ is linear} \\
          &= 0 + 0 && \text{both in $\ker T$} \\
          &= 0
        \end{align*}
        """#)
        try check(LaTeXBoards.reduction, #"""
        \begin{align*}
          & \left[ \begin{array}{cc|c} 1 & 2 & 5 \\ 3 & 4 & 11 \end{array} \right] && \text{the system} \\
          &\xrightarrow{R_2 \to R_2 - 3R_1} \left[ \begin{array}{cc|c} 1 & 2 & 5 \\ 0 & -2 & -4 \end{array} \right] && \text{clear the first column} \\
          &\xrightarrow{R_2 \to -\frac{1}{2}R_2} \left[ \begin{array}{cc|c} 1 & 2 & 5 \\ 0 & 1 & 2 \end{array} \right]
        \end{align*}
        """#)
    }

    // MARK: Lines that cannot be read

    func testALineThatStandsAloneIsLeftOutAndNamed() throws {
        let copied = try latex(#"""
        @board math "Three facts"
        @math "T(0) = 0"
        @math "\frac{\det A}{\det(B"
        @math "x \in V"
        """#)
        XCTAssertEqual(copied.flaws, [.line(2)])
        XCTAssertEqual(copied.source, #"""
        \begin{align*}
          T(0) &= 0 \\
          x &\in V
        \end{align*}
        """#)
    }

    func testNothingIsCopiedOfADerivationWithAWrongLine() throws {
        let inside = try latex("@board math \"D\"\n@math \"a = b\"\n@math \"= \\frac{c}{\"\n@math \"x = 1\"")
        XCTAssertEqual(inside, MathBoardLaTeX(source: nil, flaws: [.line(2)]))
        let first = try latex("@board math \"D\"\n@math \"a \\mystery b\"\n@math \"= c\"\n@math \"x = 1\"")
        XCTAssertEqual(first, MathBoardLaTeX(source: nil, flaws: [.line(1)]))
        let reason = try latex("@board math \"D\"\n@math \"a = b\" \"as $\\frac{1$\"\n@math \"= c\"")
        XCTAssertEqual(reason, MathBoardLaTeX(source: nil, flaws: [.line(1)]))
        XCTAssertEqual(try latex("@board math \"D\"\n@math \"\\mystery x\"").source, nil, "Nothing is left")
    }

    // MARK: Diagrams

    func testTheFirstIsomorphismTheorem() throws {
        try check(LaTeXBoards.isomorphism, #"""
        % Needs \usepackage{tikz-cd}
        \begin{tikzcd}
          G \arrow[r, "\varphi"] \arrow[d, two heads, "\pi"'] & H \\
          G/\ker \varphi \arrow[ur, tail, "\bar{\varphi}"'] &
        \end{tikzcd}
        """#)
    }

    func testASquareWithADiagonal() throws {
        try check(LaTeXBoards.square, #"""
        % Needs \usepackage{tikz-cd}
        \begin{tikzcd}
          A \arrow[r, "f"] \arrow[d, "\alpha"', "\sim"] \arrow[dr, dashed, "h"] & B \arrow[d, "\beta"] \\
          C \arrow[r, equal] & D
        \end{tikzcd}
        """#)
    }

    func testTwoParallelMapsWithALoop() throws {
        try check(LaTeXBoards.parallel, #"""
        % Needs \usepackage{tikz-cd}
        \begin{tikzcd}
          V \arrow[r, shift left, "S"] \arrow[r, shift right, "T"'] & W \arrow[loop above, "\phi"]
        \end{tikzcd}
        """#)
    }

    func testEmptyRowsCloseUpAndAGapLeavesAnEmptyCell() throws {
        try check(#"""
        @board diagram "Gaps"
        @obj a 1 1 "A"
        @obj b 1 5 "B"
        @obj c 4 3 "C"
        @map a b "f" bend 1
        @map a b "g" bend -2
        @map c a "[x, y]" left
        """#, #"""
        % Needs \usepackage{tikz-cd}
        \begin{tikzcd}
          A \arrow[rr, bend left, "f"] \arrow[rr, bend right=45, "g"'] & & B \\
          & C \arrow[ul, "{[x, y]}"] &
        \end{tikzcd}
        """#)
    }

    func testAConnectingMapRunsBetweenTheRows() throws {
        try check(#"""
        @board diagram "Snake"
        @obj a 1 1 "\ker f"
        @obj b 1 2 "\ker g"
        @obj c 1 3 "\ker h"
        @obj d 2 1 "\coker f"
        @obj e 2 2 "\coker g"
        @obj f 2 3 "\coker h"
        @map a b
        @map b c
        @map d e
        @map e f
        @map c d "\delta" left
        """#, #"""
        % Needs \usepackage{tikz-cd}
        \begin{tikzcd}
          \ker f \arrow[r] & \ker g \arrow[r] & \ker h \arrow[dll, out=0, in=180, looseness=2, "\delta"] \\
          \operatorname{coker} f \arrow[r] & \operatorname{coker} g \arrow[r] & \operatorname{coker} h
        \end{tikzcd}
        """#)
    }

    func testAMatrixInADiagramNeedsAnotherSeparator() throws {
        try check(#"""
        @board diagram "Matrix"
        @obj a 1 1 "k^2"
        @obj b 1 2 "k^2"
        @map a b "\begin{pmatrix} 1 & 2 \\ 0 & 1 \end{pmatrix}"
        """#, #"""
        % Needs \usepackage{tikz-cd}
        \begin{tikzcd}[ampersand replacement=\&]
          k^2 \arrow[r, "\begin{pmatrix} 1 & 2 \\ 0 & 1 \end{pmatrix}"] \& k^2
        \end{tikzcd}
        """#)
    }

    func testAWrongLabelInADiagramIsNamedByItsPlace() throws {
        let board = "@board diagram \"D\"\n@obj a 0 0 \"A\"\n@obj b 0 2 \"\\frac{B\"\n@map a b \"\\mystery\""
        let expected: [MathBoardLaTeX.Flaw] = [.object(row: 1, col: 2), .map(row: 1, col: 1, toRow: 1, toCol: 2)]
        XCTAssertEqual(try latex(board), MathBoardLaTeX(source: nil, flaws: expected))
    }

    // MARK: Other boards

    func testABoardOfShapesHasNoLaTeX() {
        XCTAssertNil(live("@board flow \"F\"\n@node a \"$\\ker T$\" start\n@node b \"done\" result").latex)
        XCTAssertNil(live("@board math \"Only a title\"").latex)
        XCTAssertNil(LiveBoard().latex)
    }

    // MARK: Read back

    func testExportedLinesAreSetLikeTheBoard() throws {
        for (name, stream) in LaTeXBoards.lines {
            let board = live(stream)
            let source = try XCTUnwrap(try latex(stream).source)
            let back = LaTeXBoards.readBack(source)
            XCTAssertEqual(back.count, board.math.lines.count, name)
            for (line, copied) in zip(board.math.lines, back) {
                XCTAssertEqual(try LaTeXParser.parse(copied).filter { $0 != .mark }, try LaTeXParser.parse(line.latex).filter { $0 != .mark }, name)
            }
        }
    }
}
