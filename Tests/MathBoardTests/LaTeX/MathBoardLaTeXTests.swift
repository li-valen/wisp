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

    /// tikz-cd draws a straight arrow through everything in its way. The board does not, and neither may the copy.
    func testAnArrowGoesAroundTheObjectInItsWay() throws {
        try check(LaTeXBoards.composite, #"""
        % Needs \usepackage{tikz-cd}
        \begin{tikzcd}
          A \arrow[r, "f"] \arrow[rr, bend left=45, "g \circ f"] & B \arrow[r, "g"] & C
        \end{tikzcd}
        """#)
        try check(LaTeXBoards.column, #"""
        % Needs \usepackage{tikz-cd}
        \begin{tikzcd}
          A \arrow[d, "f"'] \arrow[dd, bend right=45, "h"'] \\
          B \arrow[d, "g"'] \\
          C
        \end{tikzcd}
        """#)
        try check(LaTeXBoards.crossed, #"""
        % Needs \usepackage{tikz-cd}
        \begin{tikzcd}
          A \arrow[r] \arrow[dr, "p"'] \arrow[ddrr, dashed, bend right=45, "q \circ p"'] & B \arrow[d] & \\
          & D \arrow[r] \arrow[dr, "q"'] & E \arrow[d] \\
          & & F
        \end{tikzcd}
        """#)
    }

    /// The rows of tikz-cd are close together, so a wide object needs more than a usual bend.
    func testTheBendFitsTheSizeOfTheObject() throws {
        try check(LaTeXBoards.wideColumn, #"""
        % Needs \usepackage{tikz-cd}
        \begin{tikzcd}
          V \arrow[d, "\iota"'] \arrow[dd, bend right=75, looseness=2.5, "S"'] \\
          V \oplus W/\ker(S + T) \arrow[d, "\bar{S}"'] \\
          U
        \end{tikzcd}
        """#)
        // Bends that were asked for keep their sides.
        try check(LaTeXBoards.bentAround, #"""
        % Needs \usepackage{tikz-cd}
        \begin{tikzcd}[ampersand replacement=\&]
          A \arrow[rr, bend left=45, "f"] \arrow[rr, bend right=45, "g"'] \& \begin{pmatrix} 1 & 2 \\ 0 & 1 \end{pmatrix} \& C
        \end{tikzcd}
        """#)
    }

    func testTheBendIsOnTheSideOfTheBoard() throws {
        let objects = (1 ... 2).flatMap { row in (1 ... 3).map { "@obj o\(row)\($0) \(row) \($0) \"X_{\(row)\($0)}\"" } }.joined(separator: "\n")
        /// Which of the maps, all of them level, the board leads above its row.
        func above(_ maps: String) -> [Bool] {
            DiagramLayout.layout(live("@board diagram \"R\"\n\(objects)\n\(maps)").math, in: CGSize(width: 900, height: 560)).arrows.map {
                $0.route.point(at: $0.route.length / 2).y < ($0.route.points.first?.y ?? 0)
            }
        }
        let single = "@map o11 o13 \"s\"\n@map o21 o23 \"t\""
        XCTAssertEqual(above(single), [true, false])
        let one = try XCTUnwrap(try latex("@board diagram \"R\"\n\(objects)\n\(single)").source)
        XCTAssertTrue(one.contains(#"\arrow[rr, bend left=45, "s"]"#) && one.contains(#"\arrow[rr, bend right=45, "t"']"#), one)

        // Two that share a path go around together, with a flatter bend that fits under the upper row.
        let double = "@map o21 o23 \"t\"\n@map o23 o21 \"u\""
        XCTAssertEqual(above(double), [true, true])
        let two = try XCTUnwrap(try latex("@board diagram \"R\"\n\(objects)\n\(double)").source)
        XCTAssertTrue(two.contains(#"\arrow[rr, bend left, shift left, "t"]"#) && two.contains(#"\arrow[ll, bend right, shift left, "u"]"#), two)
    }

    func testASignOnAnArrowStaysTheOneThatWasRead() throws {
        try check(#"""
        @board diagram "Signs"
        @obj a 1 1 "A"
        @obj b 1 2 "B"
        @obj c 1 3 "C"
        @obj d 1 4 "D"
        @obj e 1 5 "E"
        @map a b "\cong"
        @map b c "\simeq" iso
        @map c d "~"
        @map d e "f" iso
        """#, #"""
        % Needs \usepackage{tikz-cd}
        \begin{tikzcd}
          A \arrow[r, "\cong"] & B \arrow[r, "\simeq"] & C \arrow[r, "\sim"] & D \arrow[r, "f", "\sim"'] & E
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

    // MARK: What is left out

    func testReasonsCanStayBehind() throws {
        let board = live(LaTeXBoards.derivation)
        XCTAssertEqual(board.latex(hasReasons: false)?.source, #"""
        \begin{align*}
          T(u + v) &= T(u) + T(v) \\
          &= 0 + 0 \\
          &= 0
        \end{align*}
        """#)
        // A reason that cannot be read does no harm when nobody wants the reasons.
        XCTAssertEqual(live("@board math \"D\"\n@math \"a = b\" \"as $\\frac{1$\"\n@math \"= c\"").latex(hasReasons: false)?.flaws, [])
    }

    func testWhatPlainLaTeXCannotShowIsReported() throws {
        let copied = try latex(#"""
        @board math "Losses"
        @math "a = \cancel{b} \tag{1}" "since $\mathscr{L}$ is flat"
        @math "\cancel{x} = 0"
        """#)
        XCTAssertEqual(copied.losses, [.strokes, .numbers, .letters])
        XCTAssertEqual(live("@board math \"L\"\n@math \"a = b\" \"in $\\mathscr{L}$\"").latex(hasReasons: false)?.losses, [])
        XCTAssertEqual(try latex("@board diagram \"D\"\n@obj a 1 1 \"\\mathscr{F}\"\n@map a a \"\\color{red} f\"").losses, [.colors, .letters])
        for (name, stream) in LaTeXBoards.lines { XCTAssertEqual(try latex(stream).losses, [], name) }
    }

    func testAFormulaNextToOthersIsADisplay() throws {
        XCTAssertEqual(try latex(LaTeXBoards.oneLine).display, #"\[ \det(A - \lambda I) = 0 \]"#)
        for stream in [LaTeXBoards.derivation, LaTeXBoards.square] { XCTAssertEqual(try latex(stream).display, try latex(stream).source) }
        XCTAssertNil(MathBoardLaTeX(source: nil, flaws: [.line(1)]).display)
    }

    // MARK: Other boards

    func testTheKindIsKnownForEveryBoardWithLaTeX() {
        XCTAssertEqual(live(LaTeXBoards.derivation).latexKind, .math)
        XCTAssertEqual(live(LaTeXBoards.square).latexKind, .diagram)
        XCTAssertNil(live("@board flow \"F\"\n@node a \"A\" start").latexKind)
        XCTAssertNil(live("@board math \"Only a title\"").latexKind)
    }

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
