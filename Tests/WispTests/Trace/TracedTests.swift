import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// What a mark stands for: a place in a picture, a close-up of it, or something on a board.
@MainActor
final class TracedTests: XCTestCase {
    private let laptop = TwoDisplays.laptop.frame, monitor = TwoDisplays.monitor.frame

    private func loop(_ box: CGRect) -> PointerMark { .loop(ScriptedPointer.Leg.around(box).line) }

    private func names(_ board: OpenBoard, _ mark: PointerMark) -> [String] { board.parts(in: mark).map { $0.id.isEmpty ? $0.text : $0.id } }

    // MARK: Places

    func testTheNoteTellsPlacesInTheirOrder() throws {
        let marks = [
            loop(CGRect(x: 3000, y: 100, width: 160, height: 80)), PointerMark.scrub(from: 200, to: 420, y: 500), loop(CGRect(x: 5000, y: 100, width: 80, height: 80)),
        ]
        let note = try XCTUnwrap(Traced(marks, on: []).note(on: TwoDisplays.pictures()))
        XCTAssertEqual(note, """
        While asking, the person marked with the pointer, in this order:
        1. 930 600 100 50 on screen 2
        2. 212 490 233 25 on screen 1, a line of text
        "This", "that" and "here" probably mean these places, if that fits the question. On a screen, a place is x y w h in whole pixels of that screen's picture.
        """, "The third one is on no display")
        XCTAssertNil(Traced.nothing.note(on: TwoDisplays.pictures()))
        XCTAssertNil(Traced([marks[2]], on: []).note(on: TwoDisplays.pictures()))
    }

    func testScreenNumbersFollowThePictures() throws {
        let traced = Traced([loop(CGRect(x: 3000, y: 100, width: 160, height: 80))], on: [])
        let note = try XCTUnwrap(traced.note(on: TwoDisplays.pictures(pointerOnMonitor: true)))
        XCTAssertTrue(note.contains("1. 930 600 100 50 on screen 1\n"), note)
    }

    // MARK: Close-ups

    private func closeUps(of areas: [CGRect]) async -> (parts: [CGRect], images: [ScreenImage]) {
        let asked = TraceTestCase.Requested()
        let shots = TwoDisplays.shots().map { whole in
            Shot(displayFrame: whole.displayFrame, hidesWisp: true, take: whole.take, takePart: { part in
                asked.add(part)
                // The first one takes longest, so an order by arrival would be noticed.
                try await Task.sleep(for: .milliseconds(part.minX < 100 ? 60 : 1))
                return await SyntheticScreen.blank(CloseUp.frame(of: part, scale: 2).size)
            })
        }
        let images = await CloseUp.pictures(of: areas.enumerated().map { ($0.offset + 1, $0.element) }, from: shots)
        return (asked.parts, images)
    }

    func testCloseUpsHaveAMarginAndStayInTheirOrder() async {
        let (parts, images) = await closeUps(of: [CGRect(x: 60, y: 600, width: 100, height: 40), CGRect(x: 1520, y: 1100, width: 200, height: 40)])
        XCTAssertEqual(Set(parts.map(\.debugDescription)), Set([
            CGRect(x: 36, y: 318, width: 148, height: 88), CGRect(x: 0, y: 0, width: 232, height: 64),
        ].map(\.debugDescription)), "The second one is cut off at the corner of its display")
        XCTAssertEqual(images.map(\.size), [PixelSize(width: 296, height: 176), PixelSize(width: 464, height: 128)])
        XCTAssertEqual(images.map { $0.label.prefix(18) }, ["Close-up of mark 1", "Close-up of mark 2"])
    }

    func testNoCloseUpOfMostOfTheDisplay() async {
        let most = laptop.insetBy(dx: 100, dy: 70)
        let (parts, images) = await closeUps(of: [most, CGRect(x: 9000, y: 0, width: 100, height: 100)])
        XCTAssertEqual(parts, [])
        XCTAssertEqual(images.count, 0)
    }

    func testAShotThatTakesNoPartsHasNoCloseUp() async {
        let images = await CloseUp.pictures(of: [(1, CGRect(x: 60, y: 600, width: 100, height: 40))], from: TwoDisplays.shots())
        XCTAssertEqual(images.count, 0)
    }

    func testALargeCloseUpIsMadeSmallerAndASmallOneIsNot() {
        let small = CloseUp.frame(of: CGRect(x: 10.2, y: 20.3, width: 100, height: 50), scale: 2)
        XCTAssertEqual(small.source, CGRect(x: 10, y: 20, width: 100.5, height: 50.5), "Whole pixels, or it would be blurred")
        XCTAssertEqual(small.size, PixelSize(width: 201, height: 101))
        let large = CloseUp.frame(of: CGRect(x: 0, y: 0, width: 400, height: 1000), scale: 2)
        XCTAssertEqual(large.size, PixelSize(width: 400, height: 1000))
    }

    // MARK: Boards

    private static let flow = """
    @board flow "Logging in"
    @node a "You sign in to the server" start
    @node b "Hash matches?" decision
    @edge a b "sends"
    @node c "You are in" result
    @edge b c "yes"
    """

    func testNodesAreNamedByALoopAroundThemOrInsideThem() throws {
        let board = try TraceTestCase.draw(Self.flow)
        XCTAssertEqual(names(board, loop(try board.loop(around: "a"))), ["a"])
        XCTAssertEqual(names(board, loop(try board.loop(around: "a", "b", "c"))), ["a", "b", "c"])
        let node = try board.area(of: "a")
        XCTAssertEqual(names(board, loop(CGRect(x: node.minX + 6, y: node.midY - 12, width: 50, height: 24))), ["a"], "One word of it")
        XCTAssertEqual(names(board, .scrub(from: node.minX + 10, to: node.maxX - 10, y: node.midY - 12)), ["a"])
    }

    func testAnArrowIsNamedOnlyWhenNoNodeIs() throws {
        let board = try TraceTestCase.draw(Self.flow)
        let link = try XCTUnwrap(board.laidOut.parts.first { $0.kind == .link(from: "b", to: "c") })
        let middle = try XCTUnwrap(link.middles.first)
        let place = CGPoint(x: board.paperFrame.minX + middle.x, y: board.paperFrame.maxY - middle.y)
        let mark = loop(CGRect(x: place.x - 14, y: place.y - 14, width: 28, height: 28))
        XCTAssertEqual(board.parts(in: mark), [link])
        let note = try XCTUnwrap(Traced([mark], on: [board]).note(on: TwoDisplays.pictures()))
        XCTAssertTrue(note.contains("1. on the board \"Logging in\": the arrow from b to c \"yes\"\n"), note)
    }

    func testLinesOfMathAreNamedByAnyPieceOfThem() throws {
        let board = try TraceTestCase.draw("""
        @board math "Sums stay in the kernel"
        @math "T(u + v) = T(u) + T(v)" "$T$ is linear"
        @math "= \\begin{pmatrix} 1 & 2 \\\\ 3 & 4 \\\\ 5 & 6 \\end{pmatrix} v" "by hand"
        @math "= 0" "both in the kernel"
        """)
        let rows = try ["1", "2", "3"].map(board.area)
        let last = rows[2]
        XCTAssertEqual(names(board, loop(try board.loop(around: "3"))), ["3"])
        XCTAssertEqual(names(board, loop(CGRect(x: last.minX, y: last.midY - 13, width: 40, height: 26))), ["3"], "One term")
        XCTAssertEqual(names(board, loop(CGRect(x: last.maxX - 90, y: last.midY - 14, width: 100, height: 28))), ["3"], "Its reason")
        XCTAssertEqual(names(board, loop(CGRect(x: rows[1].minX + 30, y: rows[1].maxY - 32, width: 60, height: 28))), ["2"], "One row of its matrix")
        XCTAssertEqual(names(board, loop(rows[1].union(rows[2]).insetBy(dx: -90, dy: -30))), ["2", "3"])
    }

    func testEveryKindOfBoardHasNames() throws {
        let compare = try TraceTestCase.draw("@board compare \"Memory or storage\"\n@col \"Memory\"\n@item \"Fast\"\n@item \"Gone at night\"\n@col \"Storage\"\n@item \"Big\"")
        let fast = try XCTUnwrap(compare.laidOut.parts.first { $0.text == "Fast" })
        XCTAssertEqual(fast.kind, .item(column: "Memory"))
        let place = fast.frame.offsetBy(dx: compare.paperFrame.minX, dy: 0)
        let mark = loop(CGRect(x: place.minX, y: compare.paperFrame.maxY - place.maxY, width: 90, height: place.height))
        let note = try XCTUnwrap(Traced([mark], on: [compare]).note(on: []))
        XCTAssertTrue(note.contains("1. on the board \"Memory or storage\": the item \"Fast\" under \"Memory\"\n"), note)

        let bars = try TraceTestCase.draw("@board chart \"Sales\"\n@bar \"March\" 42\n@bar \"April\" 30")
        XCTAssertEqual(bars.laidOut.parts.map(\.text), ["March", "April"])
        let dots = try TraceTestCase.draw("@board chart \"Cars\"\n@axis \"Weight\" \"Price\"\n@dot \"Van\" 1200 5\n@dot \"Bike\" 12 1")
        XCTAssertEqual(dots.laidOut.parts.map(\.kind), [.dot, .dot])
        let labels = try TraceTestCase.draw("@board flow \"Maps\"\n@node a \"Take $v \\\\in V$ now\" start\n@node b \"Plain words here\"")
        XCTAssertEqual(labels.laidOut.parts.map(\.text), labels.board.ink.nodes.map(\.text), "As Claude wrote it")
    }

    func testEmptyPaperMeansTheWholeBoardAndNextToItIsTheScreen() throws {
        let board = try TraceTestCase.draw(Self.flow)
        let paper = board.paperFrame
        let whole = Traced([loop(CGRect(x: paper.maxX - 70, y: paper.minY + 8, width: 60, height: 30))], on: [board])
        XCTAssertEqual(whole.boards.map(\.id), [board.id])
        XCTAssertTrue(try XCTUnwrap(whole.note(on: [])).contains("1. all of the board \"Logging in\"\n"))
        for beside in [CGRect(x: paper.maxX + 4, y: paper.minY, width: 60, height: 40), CGRect(x: paper.maxX - 20, y: paper.minY, width: 60, height: 40)] {
            let traced = Traced([loop(beside)], on: [board])
            XCTAssertEqual(traced.boards, [])
            XCTAssertEqual(traced.places.map(\.number), [1])
        }
    }

    // MARK: Underlines

    private static let proof = """
    @board math "Sums stay in the kernel"
    @math "T(u + v) = T(u) + T(v)" "$T$ is linear"
    @math "= \\begin{pmatrix} 1 & 2 \\\\ 3 & 4 \\\\ 5 & 6 \\end{pmatrix} v" "by hand"
    @math "= 0 + 0" "both in the kernel"
    @math "= 0"
    """

    /// The hand seldom touches the words, and the next line is not much farther away.
    func testAScrubNamesTheLineAboveItAndNotTheWholeBoard() throws {
        let board = try TraceTestCase.draw(Self.proof)
        for id in ["1", "2", "3", "4"] {
            let row = try board.area(of: id)
            for below in stride(from: CGFloat(-6), through: 14, by: 2) {
                let scrub = PointerMark.scrub(from: row.minX, to: max(row.maxX, row.minX + 62), y: row.minY - below)
                XCTAssertEqual(names(board, scrub), [id], "\(below) points below")
            }
        }
    }

    /// Two or three ways of an open scrub make a flat loop.
    func testAFlatLoopBelowALineUnderlinesIt() throws {
        let board = try TraceTestCase.draw(Self.proof)
        for id in ["1", "2", "3", "4"] {
            let row = try board.area(of: id)
            for height in [CGFloat(14), 18] {
                let flat = loop(CGRect(x: row.minX, y: row.minY - 4 - height, width: max(row.width, 62), height: height))
                XCTAssertEqual(names(board, flat), [id], "\(height) points high")
            }
            XCTAssertNotEqual(names(board, loop(CGRect(x: row.maxX + 20, y: row.minY - 22, width: 70, height: 18))), [id], "Beside it, not below")
        }
        let last = try board.area(of: "4")
        XCTAssertEqual(names(board, .scrub(from: last.minX, to: last.minX + 70, y: last.minY - 40)), [], "Too far down")
        XCTAssertEqual(names(board, loop(CGRect(x: last.minX, y: last.minY - 44, width: 70, height: 40))), [], "A round loop underlines nothing")
    }

    // MARK: Whole boards

    func testALoopAroundAWholeBoardMeansThatBoardAndNoPlaceBelowIt() throws {
        for lines in [Self.flow, Self.proof, "@board flow \"One\"\n@node a \"Alone\" start"] {
            let board = try TraceTestCase.draw(lines)
            for times in [1.05, 1.2, 1.45, 1.6, 1.9] as [CGFloat] {
                let traced = Traced([loop(board.ring(times))], on: [board])
                XCTAssertEqual(traced.boards.map(\.id), [board.id], "\(times)")
                XCTAssertEqual(traced.places.count, 0, "No close-up of the app below")
                let note = try XCTUnwrap(traced.note(on: TwoDisplays.pictures()))
                XCTAssertTrue(note.contains("1. all of the board \"\(board.board.title)\"\n"), note)
                XCTAssertFalse(note.contains("screen"), note)
            }
        }
    }

    /// Two boards that Wisp put beside each other.
    private func pair() throws -> (first: OpenBoard, second: OpenBoard) {
        let drawings = TraceTestCase.drawings()
        try TraceTestCase.draw(Self.flow, on: drawings)
        try TraceTestCase.draw(Self.proof, on: drawings)
        XCTAssertEqual(drawings.boards.count, 2)
        return (drawings.boards[0], drawings.boards[1])
    }

    func testOneLoopAroundTwoBoardsNamesBoth() throws {
        let (first, second) = try pair()
        XCTAssertEqual(first.paperFrame.intersection(second.paperFrame).area, 0)
        let both = first.paperFrame.union(second.paperFrame)
        for times in [1.1, 1.45, 1.6] as [CGFloat] {
            let box = both.insetBy(dx: -both.width * (times - 1) / 2, dy: -both.height * (times - 1) / 2)
            let traced = Traced([loop(box)], on: [first, second])
            XCTAssertEqual(traced.places.count, 0, "\(times)")
            let note = try XCTUnwrap(traced.note(on: TwoDisplays.pictures()))
            XCTAssertTrue(note.contains("\n1. all of the board \"Logging in\" and all of the board \"Sums stay in the kernel\"\n"), note)
        }
        XCTAssertEqual(Traced([loop(first.ring(1.2))], on: [first, second]).boards.map(\.id), [first.id], "Only the one inside")
    }

    func testABoardUnderAnotherOneOrInACornerOfALargePlaceIsNotMeant() throws {
        let (below, above) = try pair()
        let hidden = below.at(above.frame.insetBy(dx: 20, dy: 0), byHand: true)
        XCTAssertEqual(Traced([loop(above.ring(1.3))], on: [hidden, above]).boards.map(\.id), [above.id])
        let line = loop(try above.loop(around: "3"))
        XCTAssertEqual(Traced([line], on: [hidden, above]).boards.map(\.id), [above.id])
        let screenful = Traced([loop(CGRect(x: above.paperFrame.maxX - 2400, y: -200, width: 2400, height: 1300))], on: [above])
        XCTAssertEqual(screenful.boards, [])
        XCTAssertEqual(screenful.places.map(\.number), [1])
    }

    func testTheOtherCircledBoardsAreOnlyForReading() throws {
        let (first, second) = try pair()
        let (step, node) = (loop(try second.loop(around: "3")), loop(try first.loop(around: "b")))
        let traced = Traced([step, node], on: [first, second])
        XCTAssertEqual(traced.boards.map(\.id), [second.id, first.id], "The last one circled is the one to change, not the newest")
        let reading = try XCTUnwrap(traced.reading)
        XCTAssertTrue(reading.hasPrefix("This board was circled as well. Its draw lines are only for reading"), reading)
        XCTAssertTrue(reading.hasSuffix(BoardText.lines(of: second.board).joined(separator: "\n")), reading)
        XCTAssertFalse(reading.contains("Logging in"), reading)
        let back = Traced([node, step, loop(try first.loop(around: "c"))], on: [first, second])
        XCTAssertEqual(back.boards.map(\.id), [second.id, first.id], "Each one once")
        XCTAssertNil(Traced([node], on: [first, second]).reading)
        XCTAssertNil(Traced.nothing.reading)
    }

    func testABoardAndAPlaceInOneQuestionKeepTheirNumbers() throws {
        let board = try TraceTestCase.draw(Self.flow)
        let traced = Traced([loop(CGRect(x: 3000, y: 100, width: 160, height: 80)), loop(try board.loop(around: "b"))], on: [board])
        XCTAssertEqual(traced.places.map(\.number), [1])
        let note = try XCTUnwrap(traced.note(on: TwoDisplays.pictures()))
        XCTAssertTrue(note.contains("\n1. 930 600 100 50 on screen 2\n2. on the board \"Logging in\": node b \"Hash matches?\"\n"), note)
    }
}
