import WispCanvas
import WispCore
import WispVisuals
import XCTest
@testable import Wisp

/// A board that went into a file has to come back as the same drawing.
final class BoardLinesTests: XCTestCase {
    private func layout(_ board: LiveVisual) -> LaidOutVisual { BoardSizing.sheet(of: board, in: BoardRoom(on: BoardSizing.laptop)).laidOut }

    private func survives(_ text: String, _ name: String) throws {
        let board = ShelfFixture.board(text)
        let entry = try ShelfEntry(json: try ShelfFixture.entry(text).json(), id: UUID())
        XCTAssertTrue(board.hasContent, name)
        XCTAssertEqual(BoardText.lines(of: entry.board), BoardText.lines(of: board), name)
        XCTAssertEqual(layout(entry.board), layout(board), "\(name): the same frames")
        XCTAssertEqual(BoardLines.lines(of: entry.board), entry.lines, "\(name): writing it again changes nothing")
    }

    func testEveryKindOfBoardSurvivesItsFile() throws {
        for (name, text) in ShelfFixture.all { try survives(text, name) }
        try survives(ShelfFixture.tree, "tree")
        try survives("@board compare \"A or B\"\n@col \"A\"\n@item \"Fast\"\n@item \"Loud\"\n@col \"B\"\n@item \"Slow\"\n", "compare")
        try survives("@board plane \"By name\"\n@vector 3 1 \"my v\"\n@matrix -1/3 0.25 2 0\n@focus \"my v\"\n", "plane with a name of two words")
        try survives("@matrix 0 1 1 0\n", "a plane without a title")
        try survives("@board timeline \"Space\"\n@node a \"1957: Sputnik\"\n@node b \"1969: Moon\" result\n", "timeline")
        try survives("@board cycle \"Water\"\n@node a \"Rain\"\n@node b \"Sea\"\n@node c \"Cloud\"\n@edge a b\n@edge b c\n@edge c a\n", "cycle")
        try survives("@board diagram \"Bent\"\n@obj a 0 0 \"A\"\n@obj b 0 2 \"B\"\n@map a b \"f\" epi right bend 2\n@map a b \"\"\n@map a a \"g\"\n@focus b\n", "bent")
        try survives("@board chart \"Cars\"\n@axis \"Weight, kg\" \"Price, $\"\n@dot \"Van\" 1200 0.25\n@dot \"\" 900 -1e-7\n", "dots")
    }

    /// The label of a map goes to the side that was free when the map came. Writing all objects first would move it.
    func testADiagramRemembersInWhatOrderItWasDrawn() throws {
        let board = ShelfFixture.board(ShelfFixture.diagram)
        let again = ShelfFixture.entry(ShelfFixture.diagram).board
        XCTAssertEqual(again.math.maps.map(\.objectsBefore), board.math.drawableMaps.map(\.objectsBefore))
        XCTAssertEqual(board.math.drawableMaps.map(\.objectsBefore), [2, 2, 3, 3])
    }

    /// Claude mixes them up now and then. What is seen stays what is seen.
    func testMathAmongShapesSurvives() throws {
        for text in [
            "@board flow \"Mixed\"\n@node a \"One\"\n@node b \"Two\"\n@edge a b\n@math \"x = 1\"\n@focus b\n",
            "@board flow \"Only math\"\n@math \"x = 1\" \"so\"\n", "@board math \"Odd\"\n@node a \"One\"\n@math \"x = 1\"\n@math \"y = 2\"\n@focus 1\n",
            "@board math \"No math\"\n@node a \"One\"\n", "@board flow \"Plane\"\n@node a \"One\"\n@matrix 1 1 0 1\n@focus a\n",
            "@board plane \"Both\"\n@node a \"One\"\n@matrix 1 1 0 1\n@focus area\n", "@board text \"Odd\"\n@node a \"One\"\n@text \"a\"\n",
            "@board flow \"Only text\"\n@text \"1. a\"\n@code \"b\"\n@focus 2\n",
        ] {
            let board = ShelfFixture.board(text)
            let again = ShelfFixture.entry(text).board
            XCTAssertEqual(layout(again), layout(board), text)
            XCTAssertEqual(again.title, board.title)
        }
    }

    func testTheTitleIsReadableAndTheKindIsWhatIsSeen() {
        XCTAssertEqual(ShelfFixture.entry(ShelfFixture.diagram).title, "Kill the kernel K first")
        XCTAssertEqual(ShelfFixture.all.map { ShelfFixture.entry($0.1).kind }, ["flow", "chart", "math", "diagram", "plane", "text", "plot", "grid"])
    }

    func testLinesThatAreNoBoardGiveNothing() {
        let entry = ShelfEntry(title: "x", kind: "flow", date: .now, lines: ["@board flow \"x\"", "hello", "@circle 1 2 3 4"])
        XCTAssertFalse(entry.board.hasContent)
    }
}
