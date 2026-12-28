import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// Several boards at once: which one a question is about, which ones stay, and what a board keeps for as long as it is open.
@MainActor
final class BoardLifeTests: XCTestCase {
    private var displays = [TwoDisplays.small]
    private var pointer = CGPoint(x: 700, y: 500)
    private lazy var drawings = Drawings(displays: { [unowned self] in displays }, pointer: { [unowned self] in pointer })

    private var titles: [String] { drawings.boards.map(\.board.title) }

    @discardableResult
    private func ask(_ question: String, isDrawing: Bool = true) -> String? {
        drawings.begin(question: question, on: TwoDisplays.pictures(), isDrawing: isDrawing)
    }

    @discardableResult
    private func answer(_ lines: String) -> String { drawings.words(in: lines + "\n") + drawings.finish() }

    private func open(_ title: String, _ node: String = "One") {
        ask("And then?")
        answer("@board flow \"\(title)\"\n@node a \"\(node)\"")
    }

    private func board(_ title: String) throws -> OpenBoard {
        try XCTUnwrap(drawings.boards.first { $0.board.title == title }, title)
    }

    private func texts(on title: String) throws -> [String] { try board(title).board.ink.nodes.map(\.text) }

    // MARK: Closing

    func testClosingAnOldBoardWhileClaudeThinksDoesNotStopTheNewOne() throws {
        for start in ["@clear\n", ""] {
            drawings.forget()
            open("Login")
            ask("How do plants make sugar?")
            drawings.close(try board("Login").id)
            XCTAssertEqual(answer(start + "@board flow \"Photosynthesis\"\n@node a \"Light\"\n@node b \"Sugar\"\n@edge a b"), "")
            XCTAssertEqual(titles, ["Photosynthesis"])
            XCTAssertEqual(try texts(on: "Photosynthesis"), ["Light", "Sugar"])
            XCTAssertTrue(drawings.hasDrawn, "An answer that only draws is an answer")
        }
    }

    func testABoardThatWasClosedWhileClaudeThinksDoesNotComeBackInPieces() throws {
        open("Login")
        ask("Add a step after this")
        drawings.close(try board("Login").id)
        answer("@node b \"Two\"\n@edge a b")
        XCTAssertEqual(titles, [], "These lines were for the board that is gone")
    }

    func testClearWorksAfterABoardWasClosed() throws {
        for title in ["A", "B"] { open(title) }
        ask("Who won the match yesterday?")
        drawings.close(try board("B").id)
        answer("@clear\nThe home team.")
        XCTAssertEqual(titles, [], "closed while Claude was thinking")

        open("A")
        ask("And then?")
        _ = drawings.words(in: "@board flow \"B\"\n@node a \"One\"\n")
        drawings.close(try board("B").id)
        answer("@clear\n@board flow \"C\"\n@node a \"One\"")
        XCTAssertEqual(titles, [], "closed while it was being drawn, so nothing of this answer comes back")
    }

    /// The key goes to one place: the panel while it takes the typing, and only then a board.
    func testEscapeIsThePanelsWhileItTakesTheTyping() throws {
        open("A")
        func takes(isPointerOnBoard: Bool = false, isPanelTyping: Bool = false) -> Bool {
            DrawingWindows.takesEscape(for: drawings.boards, isPointerOnBoard: isPointerOnBoard, isPanelTyping: isPanelTyping)
        }
        XCTAssertTrue(takes())
        XCTAssertFalse(takes(isPanelTyping: true))
        XCTAssertFalse(takes(isPointerOnBoard: true, isPanelTyping: true))
        drawings.togglePin(try board("A").id)
        XCTAssertFalse(takes(), "the app in front needs it")
        XCTAssertTrue(takes(isPointerOnBoard: true))
    }

    // MARK: Which board

    func testAQuestionChangesTheBoardThatItNames() throws {
        for question in ["Add a step to the login board", "Can you explain the login board again?", "Change the first step of the login"] {
            drawings.forget()
            open("Login", "Password check")
            open("Token", "Refresh it")
            let note = try XCTUnwrap(ask(question))
            XCTAssertTrue(note.contains("@node a \"Password check\""), note)
            XCTAssertFalse(note.contains("Refresh it"), note)
            XCTAssertTrue(note.contains("\"Token\""), "Claude knows what else is open: \(note)")
            answer("@node b \"Captcha\"\n@edge a b")
            XCTAssertEqual(try texts(on: "Login"), ["Password check", "Captcha"], question)
            XCTAssertEqual(try texts(on: "Token"), ["Refresh it"], question)
        }
    }

    func testAQuestionThatNamesNoBoardIsAboutTheNewestOneOrTheOneUnderThePointer() throws {
        open("Login", "Password check")
        open("Token", "Refresh it")
        XCTAssertTrue(try XCTUnwrap(ask("Add a step after this")).contains("Refresh it"))
        let old = try board("Login").frame
        pointer = CGPoint(x: old.midX, y: old.midY)
        XCTAssertTrue(try XCTUnwrap(ask("What does this mean?")).contains("Password check"))
        XCTAssertTrue(try XCTUnwrap(ask("What does the token do?")).contains("Refresh it"), "A name counts more")
    }

    func testTheTitleOfAnOpenBoardDrawsThatBoardAgain() throws {
        open("Login", "Password check")
        open("Token", "Refresh it")
        let before = try (board("Login"), board("Token"))
        ask("Who won the match yesterday?")
        answer("@board flow \"Login\"\n@node a \"Passkey\"")
        XCTAssertEqual(titles, ["Login", "Token"], "and no second one with the same name")
        XCTAssertEqual(try texts(on: "Login"), ["Passkey"])
        XCTAssertEqual(try board("Login").frame, before.0.frame)
        XCTAssertEqual(try board("Token"), before.1)
    }

    // MARK: How many

    func testRelatedBoardsStayAsLongAsThereIsRoom() {
        displays = [TwoDisplays.large]
        pointer = CGPoint(x: 1280, y: 700)
        let names = ["Overview", "Step one", "Step two", "Step three"]
        names.forEach { open($0) }
        XCTAssertEqual(titles, names)
        for (index, board) in drawings.boards.enumerated() {
            for other in drawings.boards[(index + 1)...] { XCTAssertFalse(board.frame.intersects(other.frame)) }
        }
    }

    func testTheOldestBoardOnlyGoesWhenNoDisplayHasRoomForAnother() throws {
        ["A", "B", "C", "D"].forEach { open($0) }
        XCTAssertEqual(titles, ["B", "C", "D"])
        drawings.togglePin(try board("B").id)
        ["E", "F"].forEach { open($0) }
        XCTAssertEqual(titles, ["B", "D", "E", "F"], "A pinned one does not count")
        drawings.close(try board("B").id)
        drawings.forget()
        displays = TwoDisplays.all
        ["A", "B", "C", "D"].forEach { open($0) }
        XCTAssertEqual(titles, ["A", "B", "C", "D"], "The monitor has room")
    }

    // MARK: What a board keeps

    private static let kinds = [
        "@board flow \"Web request\"\n@node a \"Browser\" start\n@node b \"DNS lookup\"\n@edge a b\n@node c \"TLS handshake\"\n@edge b c\n@group g \"Before the server\" a b c\n@node d \"Server\"\n@edge c d\n@node e \"Database\" data\n@edge d e",
        "@board tree \"Animals\"\n@node a \"Animals\" start\n@node b \"Vertebrates\"\n@edge a b\n@node c \"Invertebrates\"\n@edge a c",
        "@board cycle \"Water\"\n@node a \"Ocean\"\n@node b \"Vapor\"\n@edge a b\n@node c \"Rain\"\n@edge b c\n@edge c a",
        "@board timeline \"Space race\"\n@node a \"1957: Sputnik\"\n@node b \"1961: Gagarin in orbit\"\n@node c \"1965: First spacewalk\"\n@node d \"1969: Moon landing\" result\n@node e \"1971: Salyut one\"\n@node f \"1975: Apollo and Soyuz\"\n@node g \"1981: Space Shuttle\"",
        "@board compare \"Memory or disk\"\n@col \"a\"\n@item \"Fast to read\"\n@item \"Gone without power\"\n@col \"Disk\"\n@item \"Slow to read\"",
        "@board chart \"Cars\"\n@axis \"Weight, kg\" \"Price, $\"\n@dot \"a\" 900 12\n@dot \"Golf\" 1300 25\n@dot \"Truck\" 2800 60",
        "@board chart \"Coffee\"\n@bar \"a\" 5.9\n@bar \"Germany\" 6.5\n@bar \"Finland\" 12",
    ]

    /// Everything on a board but the highlight, which the question asks for.
    private func places(on board: OpenBoard) -> [CGRect] {
        guard case let .sheet(.ink(sheet)) = board.laidOut else { return [] }
        return sheet.nodes.map(\.frame) + sheet.columns.map(\.frame) + sheet.bars.map(\.frame) + (sheet.plot?.dots.map { CGRect(origin: $0.center, size: .zero) } ?? [])
    }

    func testABoardIsNotArrangedAnewOnALargerDisplay() throws {
        displays = TwoDisplays.all
        for stream in Self.kinds {
            drawings.forget()
            ask("How?")
            answer(stream)
            let before = try XCTUnwrap(drawings.boards.first)
            XCTAssertFalse(places(on: before).isEmpty, stream)
            drawings.move(before.id, to: CGPoint(x: 1700, y: 200))
            ask("Focus on this step")
            answer("@focus \"a\"\nHere.")
            let after = try XCTUnwrap(drawings.boards.first)
            XCTAssertEqual(after.paper, before.paper, stream)
            XCTAssertEqual(places(on: after), places(on: before), stream)
        }
    }

    func testABoardThatOpensOnTheOtherDisplayKeepsItsSize() throws {
        displays = TwoDisplays.all
        pointer = CGPoint(x: 756, y: 500)
        ask("How?")
        _ = drawings.words(in: "@box 100 100 200 800 \"Left\"\n@box 1300 100 200 800 \"Right\"\n@box 500 100 600 800 \"Middle\"\n")
        var frames: [CGRect] = []
        for line in Self.kinds[3].components(separatedBy: "\n") {
            _ = drawings.words(in: line + "\n")
            frames += drawings.boards.map(\.frame)
        }
        XCTAssertTrue(TwoDisplays.monitor.frame.contains(try XCTUnwrap(frames.first)), "the laptop is full of marks")
        XCTAssertEqual(Set(frames.map { "\($0)" }).count, 1, "\(frames)")
    }

    func testABoardStaysPutWhenThePointerIsOnItAsTheQuestionBegins() throws {
        for title in ["A", "B"] { open(title) }
        for title in ["A", "B"] {
            let before = drawings.boards.map(\.frame)
            let frame = try board(title).frame
            pointer = CGPoint(x: frame.midX, y: frame.midY)
            ask("What does this mean?")
            answer("@node a \"One, renamed\"\n@focus a\nThat one.")
            XCTAssertEqual(try texts(on: title), ["One, renamed"])
            XCTAssertEqual(drawings.boards.map(\.frame), before, title)
        }
        // What is marked still has to be in view.
        ask("And where is it?")
        let frame = try board("B").frame
        let (x, y) = (Int(frame.midX / 1512 * 1600), Int((982 - frame.midY) / 982 * 1039))
        displays = [TwoDisplays.laptop]
        answer("@circle \(x) \(y) 40 40 \"Here\"\nHere.")
        XCTAssertNotEqual(try board("B").frame, frame)
    }

    // MARK: A refused answer

    func testARefusedAnswerTakesBackEveryBoardThatItDrew() throws {
        ask("How?")
        _ = drawings.words(in: "@board flow \"A\"\n@node a \"One\"\n@board flow \"B\"\n@node b \"Two\"\n")
        XCTAssertEqual(titles, ["A", "B"])
        drawings.withdraw()
        XCTAssertEqual(titles, [])

        ["A", "B", "C"].forEach { open($0) }
        let before = drawings.boards
        ask("And then?")
        _ = drawings.words(in: "@node a \"Changed\"\n@board flow \"D\"\n@node a \"One\"\n")
        XCTAssertEqual(titles, ["B", "C", "D"], "no room for a fourth one here")
        drawings.withdraw()
        XCTAssertEqual(drawings.boards, before)
    }

    func testWhatTheUserDidToABoardMeanwhileOutlivesARefusedAnswer() throws {
        ["A", "B", "C"].forEach { open($0) }
        let (moved, pinned, closed) = try (board("A"), board("B"), board("C"))
        ask("Who won the match yesterday?")
        drawings.move(moved.id, to: CGPoint(x: 100, y: 120))
        drawings.togglePin(pinned.id)
        drawings.close(closed.id)
        _ = drawings.words(in: "@clear\n@board flow \"D\"\n@node a \"One\"\n")
        XCTAssertEqual(titles, ["B", "D"])
        drawings.withdraw()
        XCTAssertEqual(titles, ["A", "B"])
        XCTAssertEqual(try board("A").frame.origin, CGPoint(x: 100, y: 120))
        XCTAssertTrue(try board("A").isHandPlaced)
        XCTAssertTrue(try board("B").isPinned)
    }
}
