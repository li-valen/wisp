import WispCanvas
import XCTest

final class CanvasPromptTests: XCTestCase {
    /// About 1,500 tokens. The prompt goes out with every request, so growth has to be a decision.
    private static let maxLength = 6_000
    private static let symbols = CharacterSet(charactersIn: "\\$^_={}@*#`")

    private var examples: [String] {
        let all = CanvasPrompt.instructions.components(separatedBy: "# Examples\n").last ?? ""
        return all.components(separatedBy: "User: ").filter { !$0.isEmpty }
    }

    func testEveryExampleLineDraws() {
        let lines = examples.flatMap { $0.components(separatedBy: "\n") }.filter { $0.hasPrefix("@") }
        XCTAssertGreaterThan(lines.count, 15)
        for line in lines { XCTAssertNotNil(draw(line), line) }
    }

    func testNamesEveryCommandAndKind() {
        let names = ["point", "circle", "box", "arrow", "underline", "step", "board", "node", "edge", "group", "bar",
                     "dot", "col", "item", "focus", "clear", "math", "obj", "map", "commute"].map { "@\($0)" }
        let kinds = BoardKind.allCases.map(\.rawValue) + NodeKind.allCases.map(\.rawValue)
            + MapKind.allCases.map(\.rawValue) + LabelSide.allCases.map(\.rawValue) + ["bend"]
        for word in names + kinds { XCTAssertTrue(CanvasPrompt.instructions.contains(word), word) }
    }

    func testStaysShort() {
        XCTAssertLessThan(CanvasPrompt.instructions.count, Self.maxLength)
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
            let board = draws(example.components(separatedBy: "\n")).reduce(Board()) { $0.applying($1) }
            XCTAssertEqual(board.drawableMaps, board.maps)
            XCTAssertEqual(board.drawableFaces, board.faces)
            XCTAssertEqual(board.drawableEdges, board.edges)
            let cells = board.objects.map { [$0.row, $0.col] }
            XCTAssertEqual(Set(cells).count, cells.count)
            guard let focus = board.focusedID else { continue }
            let ids = board.nodes.map(\.id) + board.objects.map(\.id) + board.lines.map(\.id)
            XCTAssertTrue(ids.contains(focus), focus)
        }
    }
}
