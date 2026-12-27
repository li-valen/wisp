import XCTest
@testable import WispCanvas

/// The lines of a plane, from the stream to the board and back.
final class PlaneStreamTests: XCTestCase {
    private static let stream = "@board plane \"What $A$ does\"\n@vector 1 2 \"v\"\n@matrix 2 1 1 3\n@focus eigen"

    private func number(_ word: String) throws -> PlaneNumber { try XCTUnwrap(PlaneNumber(word), word) }

    func testReadsAPlaneLineByLine() throws {
        XCTAssertEqual(math("@board plane \"A shear\""), .board(kind: .plane, title: "A shear"))
        XCTAssertEqual(math("@matrix 2 -1 1/2 0.75"), .matrix(try XCTUnwrap(Matrix2("2 -1 1/2 0.75"))))
        XCTAssertEqual(math("@vector 1 -2/3 \"v\""), .vector(PlaneVector(try number("1"), try number("-2/3"), label: "v")))
        XCTAssertEqual(math("@vector 1 2"), .vector(PlaneVector(try number("1"), try number("2"))))
        XCTAssertEqual(math("  @matrix\t1 0  0 1 \r"), .matrix(try XCTUnwrap(Matrix2("1 0 0 1"))))
    }

    func testDropsBrokenLinesWithoutSpeakingThem() {
        for line in [
            "@matrix", "@matrix 1 2 3", "@matrix 1 2 3 4 5", "@matrix nan 0 0 1", "@matrix 1/0 0 0 1", "@matrix 21 0 0 1", "@matrix 1 0 0 -20.01",
            "@matrix \"1\" 0 0 1", "@matrix 1 0 0 1 \"A\"", "@matrix 1, 0, 0, 1", "@vector 1", "@vector 1 21", "@vector 1 2 v", "@vector \"v\" 1 2",
            "@vector 1 2 \"v\" \"w\"", "@vector inf 2",
        ] {
            XCTAssertEqual(pieces("Hi\n\(line)\nBye"), [.speech("Hi\nBye")], line)
        }
    }

    func testTheSameBoardWhereverTheStreamIsCut() {
        let text = "Look.\n" + Self.stream + "\n@matrix 21 0 0 1\n@vector -1 1/2 \"w\"\nDone."
        let whole = live(text)
        XCTAssertEqual(whole.math.plane.vectors.count, 2)
        XCTAssertEqual(whole.math.plane.matrix, Matrix2("2 1 1 3"))
        for length in [1, 4, 11, 1000] {
            let cuts = stride(from: 0, to: text.count, by: length).map { String(text.dropFirst($0).prefix(length)) }
            XCTAssertEqual(joined(cuts), joined([text]), "pieces of \(length)")
            var splitter = ReplySplitter()
            let board = (cuts.flatMap { splitter.feed($0) } + splitter.finish()).reduce(LiveBoard()) { $0.applying($1) }
            XCTAssertEqual(board, whole, "pieces of \(length)")
        }
    }

    func testANewMatrixTakesThePlaceOfTheOldOneAndItsHighlight() {
        let board = live(Self.stream + "\n@matrix 0 1 1 0")
        XCTAssertEqual(board.math.plane.matrix, Matrix2("0 1 1 0"))
        XCTAssertEqual(board.math.plane.vectors.map(\.label), ["v"])
        XCTAssertEqual(board.title, "What $A$ does")
        XCTAssertNil(board.math.focusedID)
    }

    func testUpToFourVectorsAndOneOfAName() {
        let lines = (1 ... 6).map { "@vector \($0) 1 \"v\($0)\"" } + ["@vector 0 1 \"v2\"", "@vector 5 5"]
        let vectors = live(lines.joined(separator: "\n")).math.plane.vectors
        XCTAssertEqual(vectors.map(\.label), ["v1", "v2", "v3", "v4"])
        XCTAssertEqual(vectors[1].x.value, 0, "a vector that is sent again is replaced")
        XCTAssertEqual(live("@vector 1 2\n@vector 1 2\n@vector 2 1").math.plane.vectors.count, 2)
        // By hand, past the splitter that counts as well.
        let many = (0 ..< 20).reduce(MathBoard()) { $0.applying(.vector(PlaneVector(PlaneNumber($1), PlaneNumber(1)))) }
        XCTAssertEqual(many.plane.vectors.count, MathLimits.vectors)
        let commands = maths((0 ..< 9).map { "@vector \($0) 1" })
        XCTAssertEqual(commands.count, MathLimits.vectors, "the splitter and the board agree")
    }

    func testABoardAsTextMakesTheSameBoardAgain() {
        for stream in [
            Self.stream, "@board plane \"\"\n@matrix 1/2 -0.25 0 -20", "@board plane \"Say \\\"hi\\\"\"\n@matrix 1 0 0 1\n@vector 1/3 0.5\n@vector 1 1 \"$w_1$\"\n@focus $w_1$",
            "@board plane \"t\"\n@vector 1 1 \"rain today\"\n@matrix 1 0 0 1\n@focus \"rain today\"",
        ] {
            let board = live(stream)
            let again = live(board.math.drawLines.joined(separator: "\n"))
            XCTAssertEqual(again, board, "\(board.math.drawLines)")
            XCTAssertNotNil(board.math.plane.matrix)
        }
        XCTAssertEqual(live(Self.stream).math.drawLines, Self.stream.components(separatedBy: "\n"))
    }

    func testAPlaneNeedsAMatrixToBeShown() {
        let size = CGSize(width: 660, height: 560)
        func isPlane(_ stream: String) -> Bool { if case .plane = SheetLayout.layout(live(stream), in: size) { true } else { false } }
        XCTAssertTrue(isPlane(Self.stream))
        XCTAssertTrue(isPlane("@matrix 1 1 0 1"), "the @board line was forgotten")
        XCTAssertFalse(isPlane("@board plane \"Only a title\""))
        XCTAssertFalse(isPlane("@board plane \"t\"\n@vector 1 2 \"v\""))
        XCTAssertFalse(isPlane(Self.stream + "\n@board flow \"Next\"\n@node a \"A\""))
        XCTAssertFalse(live("@matrix 1 1 0 1").isEmpty)
        XCTAssertEqual(live(Self.stream + "\n@clear"), LiveBoard())
        guard case let .ink(board) = SheetLayout.layout(live("@board plane \"Only a title\""), in: size) else { return XCTFail("no title") }
        XCTAssertEqual(board.title?.text, "Only a title")
    }

    func testAQuestionFindsWhatThePlaneShows() {
        let names = live(Self.stream).math.spokenNames
        for name in ["What A does", "v", "determinant", "eigenvalue", "kernel"] { XCTAssertTrue(names.contains(name), name) }
        XCTAssertFalse(live("@board math \"t\"\n@math \"x\"").math.spokenNames.contains("kernel"))
    }
}
