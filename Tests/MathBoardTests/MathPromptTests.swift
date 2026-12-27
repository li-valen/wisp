@testable import WispCanvas
import XCTest

final class MathPromptTests: XCTestCase {
    /// What math adds, about 1,050 tokens. The prompt goes out with every request, so growth has to be a decision.
    private static let maxLength = 4_194
    private static let symbols = CharacterSet(charactersIn: "\\$^_={}@*#`")

    private var examples: [String] {
        let all = MathPrompt.instructions.components(separatedBy: "# Examples\n").last ?? ""
        return all.components(separatedBy: "User: ").filter { !$0.isEmpty }
    }

    func testEveryExampleLineDraws() {
        let lines = examples.flatMap { $0.components(separatedBy: "\n") }.filter { $0.hasPrefix("@") }
        XCTAssertGreaterThan(lines.count, 15)
        for line in lines { XCTAssertEqual(joined([line]).filter(\.isDraw).count, 1, line) }
    }

    func testNamesEveryCommandAndKind() {
        let names = ["point", "circle", "box", "arrow", "underline", "step", "board", "node", "edge", "group", "bar",
                     "dot", "col", "item", "focus", "clear", "math", "obj", "map", "commute", "matrix", "vector"].map { "@\($0)" }
        let kinds = BoardKind.allCases.map(\.rawValue) + MathBoardKind.allCases.map(\.rawValue) + NodeKind.allCases.map(\.rawValue)
            + MapKind.allCases.map(\.rawValue) + LabelSide.allCases.map(\.rawValue) + ["bend", "eigen", "area", "basis", "kernel"]
        for word in names + kinds { XCTAssertTrue(MathPrompt.instructions.contains(word), word) }
    }

    /// The one in the chapter, which the examples at the end do not repeat.
    func testTheExampleOfAPlaneMovesOne() throws {
        let example = try XCTUnwrap(MathPrompt.rules.components(separatedBy: "Asked what a shear does:\n").last)
        let board = live(example)
        XCTAssertEqual(board.title, "A shear")
        XCTAssertEqual(board.math.plane.matrix?.entries.map(\.value), [1, 1, 0, 1])
        XCTAssertEqual(board.math.focusedID, "eigen")
        let added = try XCTUnwrap(MathPrompt.rules.range(of: "- @board plane"))
        XCTAssertLessThanOrEqual(MathPrompt.rules[added.lowerBound...].split(whereSeparator: \.isWhitespace).count, 110)
    }

    func testStaysShort() {
        XCTAssertLessThan(MathPrompt.instructions.count - CanvasPrompt.instructions.count, Self.maxLength)
    }

    /// The engine's part may change, and all of it has to come along, in its place.
    func testKeepsAllOfTheEnginesPrompt() throws {
        for line in CanvasPrompt.instructions.components(separatedBy: "\n") where !line.isEmpty { XCTAssertTrue(MathPrompt.instructions.contains(line), line) }
        let rules = try XCTUnwrap(MathPrompt.instructions.range(of: "## Math"))
        let examples = try XCTUnwrap(MathPrompt.instructions.range(of: "# Examples\n"))
        XCTAssertLessThan(rules.lowerBound, examples.lowerBound)
        XCTAssertEqual(MathPrompt.instructions.components(separatedBy: "# Examples\n").count, 2)
        XCTAssertTrue(MathPrompt.woven(into: "Just draw.").hasSuffix(MathPrompt.examples), "a prompt without examples gets some")
    }

    func testShowsThreeMathExamplesIncludingAHint() {
        let math = examples.filter { $0.contains("@board math") || $0.contains("@board diagram") }
        XCTAssertEqual(math.count, 3)
        XCTAssertTrue(math.contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("?") })
    }

    /// The examples teach by doing, so what they speak must be plain words.
    func testExamplesNeverSpeakSymbols() {
        for example in examples {
            let spoken = example.components(separatedBy: "\n").dropFirst().filter { !$0.hasPrefix("@") }
            XCTAssertFalse(spoken.isEmpty)
            for line in spoken { XCTAssertNil(line.rangeOfCharacter(from: Self.symbols), line) }
        }
    }

    func testExampleBoardsAreComplete() {
        for example in examples {
            let board = live(example)
            XCTAssertEqual(board.math.drawableMaps, board.math.maps)
            XCTAssertEqual(board.math.drawableFaces, board.math.faces)
            XCTAssertEqual(board.ink.drawableEdges, board.ink.edges)
            let cells = board.math.objects.map { [$0.row, $0.col] }
            XCTAssertEqual(Set(cells).count, cells.count)
            guard let focus = board.math.focusedID ?? board.ink.focusedID else { continue }
            let ids = board.ink.nodes.map(\.id) + board.math.objects.map(\.id) + board.math.lines.map(\.id)
            XCTAssertTrue(ids.contains(focus), focus)
        }
    }
}
