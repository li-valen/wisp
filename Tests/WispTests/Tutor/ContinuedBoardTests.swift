import XCTest
@testable import WispCanvas
@testable import Wisp

private struct SplitMix: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}

/// What a held rung does to the board that the person is looking at. No window is opened here.
@MainActor
final class ContinuedBoardTests: XCTestCase {
    private var pointer = CGPoint(x: 700, y: 500)
    private lazy var drawings = Drawings(displays: { TwoDisplays.all }, pointer: { [unowned self] in pointer })

    /// The first rung, as it arrives and is stopped, which is what every new hold does.
    @discardableResult
    private func open(_ text: String) throws -> OpenBoard {
        _ = drawings.begin(question: "Why?", on: TwoDisplays.pictures(), isDrawing: true, isGrowing: true)
        _ = drawings.words(in: text) + drawings.finish()
        drawings.stop()
        return try XCTUnwrap(drawings.boards.last)
    }

    @discardableResult
    private func goOn(_ text: String) -> String {
        drawings.stop()
        drawings.resume(isDrawing: true)
        return text.split(separator: "\n", omittingEmptySubsequences: false).map { drawings.words(in: $0 + "\n") }.joined() + drawings.finish()
    }

    private func rows(_ board: OpenBoard) throws -> [LaidOutMathBoard.Row] {
        guard case let .sheet(.lines(lines)) = board.laidOut else { throw XCTSkip("No lines") }
        return lines.rows
    }

    /// Every number that says where something of a line is, and how large.
    private func places(_ rows: [LaidOutMathBoard.Row]) -> [[CGRect]] {
        rows.map { [$0.frame, $0.math] + $0.formulas.map(\.frame) + [$0.note?.frame ?? .null] }
    }

    // MARK: Lines of math

    private static let kernel = "@board math \"The kernel\"\n@math \"T(u) = 0\" \"$u$ is in $\\ker T$\"\n"

    func testMoreLinesLeaveTheOldOnesWhereTheyAre() throws {
        // A longer left side, a longer line, a line without a relation, a tall one, and one that is far too long.
        let more = [
            "@math \"T(u + v) - T(v) = T(u)\" \"by the first line\"", "@math \"= 0\"", "@math \"v \\in \\ker T\"", "@math \"\\ker T\"",
            "@math \"A = \\begin{pmatrix} 1 & 2 & 3 \\\\ 4 & 5 & 6 \\\\ 7 & 8 & 9 \\end{pmatrix}\" \"a tall one\"",
            "@math \"\\det(A^T - \\lambda I) = \\det((A - \\lambda I)^T) = \\det(A - \\lambda I) = (\\lambda_1 - \\lambda)(\\lambda_2 - \\lambda)\" \"both have the same roots\"",
        ]
        for line in more {
            drawings.forget()
            let first = try open(Self.kernel)
            goOn(line)
            XCTAssertEqual(drawings.boards.map(\.id), [first.id], line)
            let (old, all) = (try rows(first), try rows(drawings.boards[0]))
            XCTAssertEqual(all.count, 2)
            XCTAssertEqual(places(Array(all.prefix(1))), places(old), line)
            XCTAssertGreaterThanOrEqual(all[1].math.minY, old[0].frame.maxY, line)
            check(drawings.boards[0], after: first, line)
        }
    }

    /// The top left corner stays, everything is on the paper, and the paper on the screen.
    private func check(_ board: OpenBoard, after first: OpenBoard, _ what: String) {
        XCTAssertEqual(board.frame.minX, first.frame.minX, what)
        XCTAssertEqual(board.frame.maxY, first.frame.maxY, what)
        XCTAssertTrue(TwoDisplays.laptop.visibleFrame.contains(board.frame), what)
        let paper = CGRect(origin: .zero, size: board.paper)
        guard case let .sheet(.lines(lines)) = board.laidOut else { return }
        for row in lines.rows {
            XCTAssertTrue(paper.contains(row.math), "\(what): \(row.math) on \(paper)")
            guard let note = row.note else { continue }
            XCTAssertTrue(paper.contains(note.frame), "\(what): \(note.frame) on \(paper)")
            // A reason under its line may only cross the margin where that has a gap.
            if let margin = lines.margin, note.frame.minX < margin { XCTAssertGreaterThan(row.math.maxX, margin - 8, what) }
        }
        let things = lines.rows.flatMap { [$0.math] + ($0.note.map { [$0.frame] } ?? []) }
        for (index, thing) in things.enumerated() {
            for other in things.dropFirst(index + 1) { XCTAssertFalse(thing.insetBy(dx: 1, dy: 1).intersects(other.insetBy(dx: 1, dy: 1)), what) }
        }
    }

    func testThreeRungsInARowMoveNothing() throws {
        var board = try open("@board math \"Same eigenvalues\"\n@math \"\\det(A - \\lambda I) = 0\"\nWhat does transposing do?\n")
        let id = board.id
        for rung in [
            "@math \"\\det M = \\det M^T\" \"for every square $M$\"\nThe determinant does not care.",
            "@math \"\\det(A^T - \\lambda I) = \\det((A - \\lambda I)^T)\" \"$I$ is symmetric\"\nSo put them together.",
            "@math \"= \\det(A - \\lambda I)\" \"by the second line\"\n@math \"\\det(A^T - \\lambda I) = 0 \\iff \\det(A - \\lambda I) = 0\"\n@focus 4\nDone.",
        ] {
            goOn(rung)
            XCTAssertEqual(drawings.boards.map(\.id), [id])
            let next = drawings.boards[0]
            XCTAssertEqual(places(Array(try rows(next).prefix(try rows(board).count))), places(try rows(board)))
            check(next, after: board, rung)
            board = next
        }
        XCTAssertEqual(try rows(board).count, 5)
        XCTAssertEqual(board.board.math.focusedID, "4")
    }

    /// Boards of every make, continued twice. Seeded, so that a failure can be looked at.
    func testWhateverIsAddedTheOldLinesStay() throws {
        let formulas = [
            "x", "T(u) = 0", "= 0", "\\ker T", "T(u + v) = T(u) + T(v)", "v \\in \\ker T \\subseteq V", "\\frac{a}{b} = \\frac{c}{d}",
            "\\det(A^T - \\lambda I) = \\det((A - \\lambda I)^T)", "\\xrightarrow{R_2 \\to R_2 - 3R_1} \\begin{pmatrix} 1 & 2 \\\\ 0 & 1 \\end{pmatrix}",
            "p(x) = a_0 + a_1 x + a_2 x^2 + a_3 x^3 + a_4 x^4 + a_5 x^5 + a_6 x^6 + a_7 x^7 + a_8 x^8", "= (a + b) + (c + d) + (e + f)",
            "\\sum_{i=1}^{n} \\lambda_i v_i = 0 \\implies \\lambda_1 = \\dots = \\lambda_n = 0", "\\dim V = \\dim \\ker T + \\dim \\operatorname{im} T",
        ]
        let notes = ["", "", "by linearity", "$T$ is linear", "because every vector in the kernel is sent to zero", "definition"]
        var random = SplitMix(state: 55)
        func line() -> String {
            let note = notes.randomElement(using: &random) ?? ""
            return "@math \"\(formulas.randomElement(using: &random) ?? "x")\"" + (note.isEmpty ? "" : " \"\(note)\"") + "\n"
        }
        var continued = 0
        for round in 0 ..< 150 {
            drawings.forget()
            var board = try open("@board math \"Round \(round)\"\n" + (0 ..< Int.random(in: 1 ... 3, using: &random)).map { _ in line() }.joined())
            for _ in 0 ..< 2 {
                let more = (0 ..< Int.random(in: 1 ... 3, using: &random)).map { _ in line() }.joined()
                goOn(more + "So.")
                let what = "round \(round): \(more)"
                XCTAssertEqual(drawings.boards.map(\.id), [board.id], what)
                let same = drawings.boards[0]
                // Without room for more, all of it is laid out anew.
                guard places(Array(try rows(same).prefix(try rows(board).count))) == places(try rows(board)) else { break }
                check(same, after: board, what)
                continued += 1
                board = same
            }
        }
        XCTAssertGreaterThan(continued, 270, "Laying a board out anew is the exception")
    }

    /// Claude may name the board again that it goes on with.
    func testNamingTheSameBoardAgainDoesNotStartItOver() throws {
        let first = try open(Self.kernel)
        goOn(Self.kernel.split(separator: "\n")[0] + "\n@math \"= 0\"\nSo.")
        XCTAssertEqual(drawings.boards.map(\.id), [first.id])
        XCTAssertEqual(try rows(drawings.boards[0]).count, 2)
        goOn("@board math \"The image\"\n@math \"T(v) = w\"\nNow this.")
        XCTAssertEqual(drawings.boards.map(\.board.title), ["The kernel", "The image"])
    }

    func testABoardWithoutRoomIsLaidOutAnewInItsPlace() throws {
        let first = try open(Self.kernel)
        goOn(Array(repeating: "@math \"\\frac{a}{b} = \\frac{c}{d}\"", count: 20).joined(separator: "\n") + "\nSo.")
        XCTAssertEqual(drawings.boards.map(\.id), [first.id], "and not once more beside it")
        XCTAssertEqual(try rows(drawings.boards[0]).count, 21)
        XCTAssertTrue(TwoDisplays.laptop.visibleFrame.contains(drawings.boards[0].frame))
        let paper = CGRect(origin: .zero, size: drawings.boards[0].paper)
        for row in try rows(drawings.boards[0]) { XCTAssertTrue(paper.contains(row.math)) }
    }

    // MARK: Said again

    /// Claude may start again from the title.
    func testLinesThatAreThereAreNotDrawnTwice() throws {
        try open(Self.kernel)
        goOn(Self.kernel + "@math \"T(v) = 0\"\n@math \"T(u) = 0\"\nSo.")
        XCTAssertEqual(drawings.boards.map { $0.board.math.lines.map(\.latex) }, [["T(u) = 0", "T(v) = 0", "T(u) = 0"]], "Only up to what is new")
        goOn("@math \"T(w) = 0\"\nAnd one more.")
        XCTAssertEqual(drawings.boards[0].board.math.lines.count, 4)

        drawings.forget()
        let steps = "@board flow \"Steps\"\n@node a \"One\"\n@node b \"Two\"\n@edge a b\n"
        try open(steps)
        goOn(steps + "@edge b c\n@node c \"Three\"\nSo.")
        let flow = try XCTUnwrap(drawings.boards.first).board.ink
        XCTAssertEqual(flow.nodes.map(\.text), ["One", "Two", "Three"])
        XCTAssertEqual(flow.drawableEdges.map(\.to), ["b", "c"])

        drawings.forget()
        let columns = "@board compare \"Both\"\n@col \"Kernel\"\n@item \"Goes to zero\"\n@col \"Image\"\n"
        try open(columns)
        goOn(columns + "@item \"What is hit\"\nSo.")
        XCTAssertEqual(drawings.boards.first?.board.ink.columns, [.init(title: "Kernel", items: ["Goes to zero"]), .init(title: "Image", items: ["What is hit"])])
    }

    func testARungThatOnlyRepeatsDrewNothing() throws {
        try open(Self.kernel)
        goOn(Self.kernel)
        XCTAssertFalse(drawings.hasDrawn)
        XCTAssertEqual(drawings.boards.map(\.board.math.lines.count), [1])
    }

    // MARK: Other boards

    func testShapesAndDiagramsStayToo() throws {
        let boards = [
            // Whether what is there can stay when more comes. Trees, bars and columns have to make room.
            ("@board flow \"Steps\"\n@node a \"One\" start\n@node b \"Two\"\n@edge a b\n", "@node c \"Three\"\n@edge b c\n@node d \"Four\" result\n@edge c d\n", true),
            ("@board tree \"Cases\"\n@node a \"Dimension\"\n@node b \"Finite\"\n@edge a b\n", "@node c \"Infinite\"\n@edge a c\n", false),
            ("@board chart \"Size\"\n@bar \"One\" 3\n@bar \"Two\" 5\n", "@bar \"Three\" 50\n", false),
            ("@board compare \"Both\"\n@col \"Kernel\"\n@item \"Goes to zero\"\n", "@col \"Image\"\n@item \"What is hit\"\n", false),
            ("@board timeline \"Proof\"\n@node a \"Assume\"\n@node b \"Split\"\n", "@node c \"Conclude\"\n", true),
            ("@board diagram \"First theorem\"\n@obj g 1 1 \"G\"\n@obj h 1 2 \"H\"\n@map g h \"\\varphi\"\n",
             "@obj q 2 1 \"G/\\ker\\varphi\"\n@map g q \"\\pi\" epi\n@map q h \"\\bar{\\varphi}\" mono\n@commute g h q\n", true),
        ]
        for (start, more, isStill) in boards {
            drawings.forget()
            let first = try open(start)
            goOn(more + "So.")
            XCTAssertEqual(drawings.boards.map(\.id), [first.id], start)
            let longer = drawings.boards[0]
            XCTAssertEqual(longer.laidOut.keepsPlaces(of: first.laidOut), isStill, start)
            XCTAssertEqual(longer.frame, first.frame, "The paper has room for this: \(start)")
            let paper = CGRect(origin: .zero, size: longer.paper)
            for element in longer.laidOut.content { XCTAssertTrue(paper.contains(element.frame), start) }
        }
    }

    /// A tree has to make room for each new node, and still there is one of it.
    func testNoRungLeavesACopyOrClosesAnotherBoard() throws {
        let other = try open("@board math \"Rank nullity\"\n@math \"\\dim V = 5\"\n")
        let tree = try open("@board tree \"Cases\"\n@node a \"Dimension\"\n@node b \"Finite\"\n@edge a b\n")
        XCTAssertEqual(drawings.boards.map(\.id), [other.id, tree.id])
        for (id, name) in [("c", "Infinite"), ("d", "Countable"), ("e", "Uncountable")] {
            goOn("@node \(id) \"\(name)\"\n@edge \(id == "c" ? "a" : "c") \(id)\n\(name) next.")
            XCTAssertEqual(drawings.boards.map(\.id), [other.id, tree.id], name)
            XCTAssertEqual(drawings.boards[0], other)
        }
        XCTAssertEqual(drawings.boards[1].board.ink.nodes.count, 5)
        XCTAssertEqual(drawings.boards[1].frame.minX, tree.frame.minX)
        XCTAssertEqual(drawings.boards[1].frame.maxY, tree.frame.maxY)
    }

    // MARK: The column of reasons

    /// A nudge is one short line, and the steps after it are longer.
    func testReasonsStayInOneColumn() throws {
        let first = try open("@board math \"Same eigenvalues\"\n@math \"\\det(A - \\lambda I) = 0\" \"$\\lambda$ is an eigenvalue\"\n")
        goOn("@math \"\\det M^T = \\det M\" \"for every square $M$\"\nIt does not notice.")
        goOn("@math \"\\det(A^T - \\lambda I) = \\det((A - \\lambda I)^T)\" \"$I$ is symmetric\"\n@math \"= \\det(A - \\lambda I)\" \"by line 2\"\nSo they agree.")
        let all = try rows(drawings.boards[0])
        let notes = all.compactMap(\.note?.frame.minX)
        XCTAssertEqual(notes.count, 4)
        for left in notes { XCTAssertEqual(left, notes[0], accuracy: 0.5) }
        for row in all { XCTAssertEqual(try XCTUnwrap(row.note).frame.midY, row.math.midY, accuracy: row.math.height, "beside its line") }
        XCTAssertEqual(drawings.boards[0].paper, first.paper)
        check(drawings.boards[0], after: first, "one column")
    }

    /// The first reasons can come with a later rung, and a nudge can be a long line already.
    func testTheColumnHasRoomWhereverItStarts() throws {
        try open("@board math \"Later\"\n@math \"T(0) = 0\"\n")
        goOn("@math \"T(u) = 0\" \"$u$ is in it\"\nSo.")
        goOn("@math \"T(u + v) = T(u) + T(v) = 0\" \"linearity\"\nSo.")
        let notes = try rows(drawings.boards[0]).compactMap(\.note?.frame.minX)
        XCTAssertEqual(notes.count, 2)
        XCTAssertEqual(notes[0], notes[1], accuracy: 0.5)

        drawings.forget()
        let long = "@board math \"Long\"\n@math \"\\sum_{i=1}^{n} \\lambda_i v_i = 0 \\implies \\lambda_1 = \\dots = \\lambda_n = 0\" \"because the vectors are linearly independent\"\n"
        let board = try open(long)
        let paper = CGRect(origin: .zero, size: board.paper)
        for row in try rows(board) { XCTAssertTrue(paper.contains(try XCTUnwrap(row.note).frame)) }
    }

    /// Outside of tutor mode nothing is added later, and boards look as they always did.
    func testOtherBoardsKeepTheirColumn() throws {
        let lines = "@board math \"The kernel\"\n@math \"T(u) = 0\" \"$u$ is in it\"\n"
        let roomy = try XCTUnwrap(try rows(try open(lines))[0].note).frame.minX
        drawings.forget()
        _ = drawings.begin(question: "Why?", on: TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.words(in: lines) + drawings.finish()
        XCTAssertLessThan(try XCTUnwrap(try rows(drawings.boards[0])[0].note).frame.minX, roomy - 50)
    }

    // MARK: What a held rung cannot do

    func testNothingIsMarkedOrPointedAtFromMemory() throws {
        var places = 0
        drawings.onPoint = { _ in places += 1 }
        drawings.onMark = { _ in places += 1 }
        _ = try open(Self.kernel)
        XCTAssertEqual(goOn("@point 10 20 \"Save\"\n@circle 10 20 30 40 \"Save\"\n@box 1 2 30 40 s2\n@step 1 5 6\nHere.\n"), "Here.\n\n")
        XCTAssertEqual(places, 0)
        XCTAssertEqual(drawings.screens.flatMap(\.marks), [])
    }

    // MARK: A board that was closed

    /// Whoever asks for more wants to see it.
    func testABoardThatWasClosedOpensAgainWithAllOfIt() throws {
        for more in ["@math \"= 0\"\n", Self.kernel + "@math \"= 0\"\n", "@board math \"The kernel\"\n@math \"= 0\"\n"] {
            drawings.forget()
            let first = try open(Self.kernel)
            drawings.close(first.id)
            XCTAssertTrue(drawings.hasLostBoard)
            goOn(more + "So.")
            XCTAssertEqual(drawings.boards.map { $0.board.math.lines.map(\.latex) }, [["T(u) = 0", "= 0"]], more)
            XCTAssertEqual(drawings.boards.map(\.board.title), ["The kernel"])
            XCTAssertFalse(drawings.hasLostBoard)
        }
    }

    func testItStaysClosedForTheRestOfThatRung() throws {
        let first = try open(Self.kernel)
        drawings.resume(isDrawing: true)
        _ = drawings.words(in: "@math \"= 0\"\n")
        drawings.close(first.id)
        _ = drawings.words(in: "@math \"= 1\"\nSo.\n")
        XCTAssertEqual(drawings.boards, [])
        goOn("@math \"= 2\"\nSo.")
        XCTAssertEqual(drawings.boards.map { $0.board.math.lines.map(\.latex) }, [["T(u) = 0", "= 0", "= 1", "= 2"]], "and has no hole after that")
    }

    /// The nudge was only words, and the board on the screen is from the question before.
    func testClosingAnOldBoardDoesNotStopTheNextRung() throws {
        for isClosedEarly in [true, false] {
            drawings.forget()
            let old = try open("@board math \"Rank nullity\"\n@math \"\\dim V = 5\"\n")
            _ = drawings.begin(question: "How do I do exercise 7?", on: TwoDisplays.pictures(), isDrawing: true, isGrowing: true)
            if isClosedEarly { drawings.close(old.id) }
            _ = drawings.words(in: "Where does it go?\n") + drawings.finish()
            drawings.close(old.id)
            XCTAssertFalse(drawings.hasLostBoard, "It was never a board of this answer")
            goOn(Self.kernel + "Look at this line.")
            XCTAssertEqual(drawings.boards.map(\.board.title), ["The kernel"])
            XCTAssertEqual(drawings.boards.map(\.board.math.lines.count), [1])
        }
    }

    /// A question that was stopped before its answer began changes nothing.
    func testAQuestionInBetweenThatCameToNothing() throws {
        let other = try open("@board math \"Rank nullity\"\n@math \"\\dim V = 5\"\n")
        let first = try open(Self.kernel)
        _ = drawings.begin(question: "Is it about the rank nullity theorem?", on: TwoDisplays.pictures(), isDrawing: true, isGrowing: true)
        goOn("@math \"= 0\"\nSo.")
        XCTAssertEqual(drawings.boards.map(\.id), [other.id, first.id])
        XCTAssertEqual(drawings.boards.map(\.board.math.lines.count), [1, 2])
    }

    func testARungCanDrawTheFirstBoardOfItsAnswer() throws {
        _ = drawings.begin(question: "Why?", on: TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.words(in: "Look at zero.\n@board math \"The kernel\"\n") + drawings.finish()
        goOn("@math \"T(0) = 0\"\nIt stays.")
        XCTAssertEqual(drawings.boards.map(\.board.title), ["The kernel"])
    }

    func testAPinnedOrMovedBoardIsNotMovedEither() throws {
        let first = try open(Self.kernel)
        drawings.move(first.id, to: CGPoint(x: 300, y: 200))
        drawings.togglePin(first.id)
        let moved = drawings.boards[0]
        pointer = CGPoint(x: moved.frame.midX, y: moved.frame.midY)  // reading it with the pointer on it
        goOn("@math \"T(u + v) = T(u) + T(v)\" \"$T$ is linear\"\nSo.")
        XCTAssertEqual(drawings.boards.count, 1)
        check(drawings.boards[0], after: moved, "moved")
        XCTAssertTrue(drawings.boards[0].isPinned)
    }
}
