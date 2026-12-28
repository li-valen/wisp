import CoreGraphics
import WispMath
import XCTest
@testable import WispCanvas

/// Math in the labels of the engine's own boards and marks.
final class LabelTextTests: XCTestCase {
    private let types: [InkType] = [.title, .heading, .mark] + NodeKind.allCases.map(InkType.node)

    func testPlainWordsAreTheEnginesOwn() {
        for type in types {
            for text in ["Look up the address", "It costs $5 and $10", "1957: Sputnik orbits", ""] {
                XCTAssertEqual(LabelText(text, type: type, width: 120).size, InkText(text, type: type, width: 120).size, text)
            }
        }
    }

    /// The layout measures, the pen draws later, and both have to break the lines at the same places.
    func testALabelIsDrawnAsItWasMeasured() {
        let texts = ["Is $\\det A = 0$?", "Some $T - \\lambda_i I$ is not injective", "$\\dim V = \\dim \\ker T + \\dim \\operatorname{im} T$", "$\\frac{a}{b}$ over $\\sum_i x_i$ and more words"]
        for type in types {
            for text in texts {
                let measured = InkTextSizes.shared.size(of: text, in: type, width: 150)
                let drawn = LabelText(text, type: type, width: measured.width, height: measured.height)
                XCTAssertEqual(drawn.size.height, measured.height, accuracy: 0.5, "\(type) \(text)")
                XCTAssertLessThanOrEqual(drawn.size.width, measured.width + 1, "\(type) \(text)")
            }
        }
    }

    func testSmallMathKeepsTheRowsOfTheEngine() {
        for type in types {
            XCTAssertEqual(LabelText("Take $v$ in $V$", type: type, width: 400).size.height, InkText("Take v in V", type: type, width: 400).size.height, accuracy: 1, "\(type)")
        }
    }

    func testALeadStandsOnItsOwnLine() {
        let type = InkType.node(.step)
        XCTAssertGreaterThan(
            LabelText("1843: $i^2 = -1$", type: type, width: 400).size.height, LabelText("In 1843 $i^2 = -1$", type: type, width: 400).size.height * 1.7
        )
    }

    /// Titles have one line. Math in them gets smaller first, and then words go, but never half a formula.
    func testATitleThatIsTooLongIsCutBetweenItsWords() {
        for text in ["When $\\begin{pmatrix} a & b \\\\ c & d \\end{pmatrix}$ is invertible", String(repeating: "On $V \\otimes W$ and ", count: 9)] {
            let title = LabelText(text, type: .title, width: 420, height: BoardLayout.titleHeight)
            XCTAssertLessThanOrEqual(title.size.width, 421, text)
            XCTAssertGreaterThan(title.size.width, 40, text)
            XCTAssertLessThanOrEqual(title.size.height, BoardLayout.titleHeight + 1, text)
        }
    }

    func testEveryKindOfLabelReadsMath() throws {
        let raw = #"$\mathbb{R}^{n}$"#
        let limit = InkText(raw, type: .node(.note), width: 900).size.width / 2
        let flow = Board(nodes: [.init(id: "a", text: raw), .init(id: "b", text: "B")], edges: [.init(from: "a", to: "b", label: raw)], groups: [.init(id: "g", title: raw, members: ["a"])])
        let laidOut = BoardLayout.layout(flow, in: CGSize(width: 800, height: 500))
        XCTAssertLessThan(try XCTUnwrap(laidOut.nodes.first).textFrame.width, limit)
        XCTAssertLessThan(try XCTUnwrap(laidOut.edges.first?.label).frame.width, limit)
        XCTAssertLessThan(try XCTUnwrap(laidOut.groups.first?.title).frame.width, limit)
        let tag = MarkSheet(marks: [], size: CGSize(width: 500, height: 400), screenshot: CGSize(width: 500, height: 400), screen: 1).placed
        XCTAssertTrue(tag.isEmpty)
        XCTAssertLessThan(LabelText(raw, type: .mark, width: 200, isCentered: true).size.width, limit)
        // What is drawn is what was measured, so no part may be wider either.
        for case let .text(text, _, scale, _) in laidOut.elements(.light).flatMap(\.parts) { XCTAssertLessThan(text.size.width * scale, limit) }
    }

    /// Shapes with math in them and shapes without are in the same type, and a board without any stays in the engine's.
    func testABoardHasOneVoice() {
        let words = Board(nodes: [.init(id: "a", text: "Look it up"), .init(id: "b", text: "Done", kind: .result)])
        XCTAssertEqual(LabelVoice.united(words), words)
        let mixed = LabelVoice.united(Board(nodes: words.nodes + [.init(id: "c", text: "Is $x = 0$?", kind: .decision)], edges: [.init(from: "a", to: "b", label: "yes")]))
        XCTAssertEqual(mixed.nodes.map(\.id), ["a", "b", "c"])
        XCTAssertEqual(mixed.nodes.map { LabelVoice.unmarked($0.text) }, ["Look it up", "Done", "Is $x = 0$?"])
        XCTAssertEqual(mixed.edges.map(\.label), ["yes"])
        let (serif, sans) = (LabelText(mixed.nodes[0].text, type: .node(.step), width: 400), LabelText("Look it up", type: .node(.step), width: 400))
        XCTAssertNotEqual(serif.size.width, sans.size.width)
        XCTAssertEqual(serif.size.height, sans.size.height, accuracy: 0.5)
        XCTAssertGreaterThan(serif.size.width, sans.size.width * 0.8, "the mark is no ink")
        let columns = LabelVoice.united(Board(kind: .compare, columns: [.init(title: "One", items: ["$x$", "a word"])]))
        XCTAssertEqual(columns.columns[0].items.map(LabelVoice.unmarked), ["$x$", "a word"])
        XCTAssertTrue(LabelVoice.isMarked(columns.columns[0].items[1]))
        // A shape is as wide as its longest word, which the engine measures on its own and has to measure in the right type.
        let parts = LabelVoice.united(Board(nodes: [.init(id: "a", text: "a nonconstant $p + q$ in $x$")])).nodes[0].text.split(separator: " ").map(String.init)
        XCTAssertTrue(LabelVoice.isMarked(parts[1]))
        XCTAssertEqual(LabelVoice.unmarked(parts.joined(separator: " ")), "a nonconstant $p + q$ in $x$")
        XCTAssertTrue(parts.joined(separator: " ").contains("$p + q$"), "nothing is put inside a formula")
    }

    func testAFormulaOnItsOwnIsALittleLarger() {
        let type = InkType.node(.step)
        XCTAssertGreaterThan(LabelText("$\\ker T = 0$", type: type, width: 400).size.width * 1.02, LabelText("$\\ker T = 0$", type: .mark, width: 400).size.width)
        XCTAssertTrue(MathText.isLoneFormula("$x = 1$"))
        XCTAssertFalse(MathText.isLoneFormula("so $x = 1$"))
    }

    func testBrokenMathInALabelBecomesWords() {
        let label = LabelText(#"see $\frac{a}{$ here"#, type: .node(.step), width: 400)
        XCTAssertLessThan(label.size.width, InkText(#"see $\frac{a}{$ here"#, type: .node(.step), width: 400).size.width)
        XCTAssertGreaterThan(label.size.width, 40)
    }
}
