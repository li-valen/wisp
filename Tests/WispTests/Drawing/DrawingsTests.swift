import AppKit
import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// What is on the screens while and after an answer. No window is opened here.
@MainActor
final class DrawingsTests: XCTestCase {
    private var displays = TwoDisplays.all
    private var pointer = CGPoint(x: 700, y: 500)
    private lazy var drawings = Drawings(displays: { [unowned self] in displays }, pointer: { [unowned self] in pointer })

    private static let steps = """
    @board flow "Steps"
    @node a "One" start
    First this.
    @node b "Two"
    @edge a b
    Then that.

    """

    /// Streams a whole answer in pieces of 7 characters and returns the words.
    @discardableResult
    private func answer(_ question: String, _ text: String, on pictures: [CapturedScreen]? = nil, isDrawing: Bool = true) -> String {
        _ = drawings.begin(question: question, on: pictures ?? TwoDisplays.pictures(), isDrawing: isDrawing)
        return stream(text) + drawings.finish()
    }

    private func stream(_ text: String) -> String {
        var (rest, words) = (text[...], "")
        while !rest.isEmpty {
            words += drawings.words(in: String(rest.prefix(7)))
            rest = rest.dropFirst(7)
        }
        return words
    }

    // MARK: Marks

    func testMarksGoToTheScreenTheyWereMeasuredOn() throws {
        answer("Where?", "@circle 400 300 80 40 \"Here\"\n@box 10 20 30 40 s2\n@underline 5 6 7 s3\nThere.")
        XCTAssertEqual(drawings.screens.map(\.displayFrame), TwoDisplays.all.map(\.frame))
        XCTAssertEqual(drawings.screens.map(\.marks.count), [1, 1], "There is no third screen")
        XCTAssertEqual(drawings.screens[1].picture, TwoDisplays.monitorPicture)
    }

    func testEveryMarkCoversTheSamePixelOfItsDisplay() throws {
        for isOnMonitor in [false, true] {
            answer("Where?", "@circle 800 450 100 50 \"a\"\n@circle 800 450 100 50 s2 \"b\"\n@circle 800 450 100 50 \"b\" s2\nThere.",
                   on: TwoDisplays.pictures(pointerOnMonitor: isOnMonitor))
            XCTAssertEqual(drawings.screens.map(\.marks.count), [1, 1])
            for screen in drawings.screens {
                let area = try XCTUnwrap(screen.markedAreas.first).insetBy(dx: 36, dy: 36)
                let scale = screen.displayFrame.width / CGFloat(screen.picture.width)
                XCTAssertEqual(area.minX, screen.displayFrame.minX + 800 * scale, accuracy: 0.5)
                XCTAssertEqual(area.maxY, screen.displayFrame.maxY - 450 * scale, accuracy: 0.5)
                XCTAssertEqual(area.width, 100 * scale, accuracy: 0.5)
            }
        }
    }

    func testAMarkForADisplayThatIsGoneIsNotDrawnElsewhere() {
        _ = drawings.begin(question: "Where?", on: TwoDisplays.pictures(), isDrawing: true)
        _ = stream("@circle 1 2 30 40 s2\n")
        XCTAssertEqual(drawings.screens[1].marks.count, 1)
        displays = [TwoDisplays.laptop]
        drawings.displaysChanged()
        _ = stream("@circle 1 2 30 40 s2\n@circle 1 2 30 40\n")
        XCTAssertEqual(drawings.screens.map(\.marks.count), [1, 0])
    }

    func testMarksGoWhenTheAnswerIsStoppedOrAnotherDesktopComes() {
        answer("Where?", "@circle 1 2 30 40\nHere.")
        drawings.desktopChanged()
        XCTAssertEqual(drawings.screens.map(\.marks.count), [0, 0])
        answer("Where?", "@circle 1 2 30 40\nHere.")
        drawings.stop()
        XCTAssertEqual(drawings.screens.map(\.marks.count), [0, 0])
    }

    func testWithDrawingOffOnlyTheCompanionMoves() {
        var points: [PointTarget] = []
        drawings.onPoint = { points += [$0] }
        let words = answer("Where?", "@circle 1 2 30 40\n@point 5 6 \"Save\" s2\nHere.\n" + Self.steps, isDrawing: false)
        XCTAssertEqual(words, "Here.\nFirst this.\nThen that.\n")
        XCTAssertEqual(points, [PointTarget(x: 5, y: 6, label: "Save", screen: 2)])
        XCTAssertEqual(drawings.screens.map(\.marks.count), [0, 0])
        XCTAssertEqual(drawings.boards, [])
    }

    // MARK: Boards

    func testABoardGrowsWithTheAnswerAndStaysAfterTheVoice() throws {
        _ = drawings.begin(question: "How?", on: TwoDisplays.pictures(), isDrawing: true)
        _ = stream("@board flow \"Steps\"\n")
        XCTAssertEqual(drawings.boards, [], "A title alone is no board yet")
        _ = stream("@node a \"One\"\n")
        let first = try XCTUnwrap(drawings.boards.first)
        _ = stream("@node b \"Two\"\n@edge a b\n")
        XCTAssertEqual(drawings.boards.map(\.id), [first.id])
        XCTAssertEqual(nodes(of: drawings.boards[0]).count, 2)
        XCTAssertEqual(drawings.boards[0].frame.maxY, first.frame.maxY)
        _ = drawings.finish()
        drawings.voiceEnded()
        XCTAssertEqual(drawings.boards.count, 1)
        XCTAssertTrue(TwoDisplays.laptop.visibleFrame.contains(drawings.boards[0].frame))
    }

    func testABoardLeavesThePointerAndTheMarksInView() throws {
        for x in stride(from: 100, through: 1500, by: 200) {
            drawings.forget()
            let marks = "@circle \(x) 200 60 30\n@point \(1600 - x) 800 \"There\"\n"
            for text in [marks + Self.steps, Self.steps + marks] {
                answer("Who won the match yesterday?", text)
                let frame = try XCTUnwrap(drawings.boards.first).frame
                XCTAssertFalse(frame.contains(pointer))
                for area in drawings.screens.flatMap(\.markedAreas) { XCTAssertFalse(frame.intersects(area), "\(x)") }
            }
        }
    }

    func testTheNextQuestionCanChangeTheBoard() throws {
        answer("How?", Self.steps)
        let id = try XCTUnwrap(drawings.boards.first).id
        let note = try XCTUnwrap(drawings.begin(question: "Add a step after this", on: TwoDisplays.pictures(), isDrawing: true))
        XCTAssertTrue(note.contains("@node b \"Two\" step"), note)
        _ = stream("@node c \"Three\" result\n@edge b c\nDone.")
        _ = drawings.finish()
        XCTAssertEqual(drawings.boards.map(\.id), [id])
        XCTAssertEqual(drawings.boards[0].board.ink.nodes.map(\.text), ["One", "Two", "Three"])

    }

    func testANewBoardOnTheSameSubjectOpensBesideTheOldOne() throws {
        answer("How?", Self.steps)
        let old = try XCTUnwrap(drawings.boards.first)
        answer("Now draw how the second step works", "@board flow \"Inside two\"\n@node x \"Load\"\n@node y \"Save\"\n@edge x y\nLike so.")
        XCTAssertEqual(drawings.boards.map(\.board.title), ["Steps", "Inside two"])
        XCTAssertEqual(drawings.boards[0], old, "The old one is exactly as it was")
        XCTAssertFalse(drawings.boards[0].frame.intersects(drawings.boards[1].frame))
        answer("What about the weather?", "It will rain.")
        XCTAssertEqual(drawings.boards.count, 2, "Only Claude knows whether the subject changed, and it did not clear")
    }

    func testClaudeClearsTheBoardsWhenTheSubjectChanges() throws {
        answer("How?", Self.steps)
        answer("Who won the match yesterday?", "@clear\nThe home team did.")
        XCTAssertEqual(drawings.boards, [])
        answer("How?", Self.steps)
        let kept = drawings.boards
        _ = drawings.begin(question: "Who won?", on: TwoDisplays.pictures(), isDrawing: true)
        _ = stream("@clear\n@board flow \"Final\"\n@node a \"Kick-off\"\n")
        XCTAssertEqual(drawings.boards.map(\.board.title), ["Final"])
        drawings.withdraw()
        XCTAssertEqual(drawings.boards, kept, "A refused answer changes nothing")
    }

    func testWithDrawingOffAnUnrelatedQuestionClosesTheBoard() {
        answer("How?", Self.steps)
        answer("Who won the match yesterday?", "They did.", isDrawing: false)
        XCTAssertEqual(drawings.boards, [])
    }

    /// The connection was down, the person stopped it before the first word, or the answer was refused.
    func testWithDrawingOffAQuestionThatComesToNothingClosesNoBoard() {
        answer("How?", Self.steps)
        let before = drawings.boards
        for isRefused in [false, true] {
            _ = drawings.begin(question: "Who won the match yesterday?", on: TwoDisplays.pictures(), isDrawing: false)
            XCTAssertEqual(drawings.boards, before, "There is no answer yet")
            if isRefused { _ = drawings.words(in: "They ") }
            XCTAssertEqual(drawings.boards.isEmpty, isRefused)
            if isRefused { drawings.withdraw() } else { drawings.stop() }
            XCTAssertEqual(drawings.boards, before)
        }
        _ = drawings.begin(question: "Who won the match yesterday?", on: TwoDisplays.pictures(), isDrawing: false)
        drawings.togglePin(before[0].id)
        _ = drawings.words(in: "They did.") + drawings.finish()
        XCTAssertEqual(drawings.boards.map(\.id), before.map(\.id), "It was pinned while Claude thought")
    }

    // MARK: Nothing changes its shape

    func testABoardKeepsItsSizeWhileItFillsAndWhenItIsDone() throws {
        _ = drawings.begin(question: "How?", on: TwoDisplays.pictures(), isDrawing: true)
        _ = stream("@board flow \"Steps\"\n@node a \"One\" start\n")
        let first = try XCTUnwrap(drawings.boards.first)
        for line in ["@node b \"Two\"\n", "@edge a b\n", "@node c \"Three\" result\n", "@edge b c\n"] {
            _ = stream(line)
            XCTAssertEqual(drawings.boards[0].frame, first.frame, line)
        }
        let nodes = self.nodes(of: drawings.boards[0])
        _ = drawings.finish()
        XCTAssertEqual(drawings.boards[0].frame, first.frame)
        XCTAssertEqual(self.nodes(of: drawings.boards[0]), nodes, "Finishing moves nothing")
        XCTAssertEqual(self.nodes(of: first)[0], nodes[0], "The first node is where it was from the start")
    }

    func testAMarkKeepsTheShapeItWasDrawnWith() async throws {
        _ = drawings.begin(question: "Where?", on: TwoDisplays.pictures(), isDrawing: true)
        _ = stream("@box 400 300 80 40 \"Here\"\n")
        let drawn = drawings.screens[0]
        try await Task.sleep(for: .milliseconds(400))  // by now the picture was read
        XCTAssertEqual(drawings.screens[0], drawn)
    }

    func testAPinnedBoardStaysAndTheNextOneOpensBesideIt() throws {
        answer("How?", Self.steps)
        let pinned = try XCTUnwrap(drawings.boards.first)
        drawings.togglePin(pinned.id)
        answer("Who won the match yesterday?", "@board flow \"Final\"\n@node x \"Kick-off\"\nThey did.")
        XCTAssertEqual(drawings.boards.map(\.board.title), ["Steps", "Final"])
        XCTAssertFalse(drawings.boards[0].frame.intersects(drawings.boards[1].frame))
        // Also when the question is about the pinned one and Claude starts over.
        answer("Compare these steps", "@board compare \"Both\"\n@col \"One\"\n@item \"Fast\"\nHere.")
        XCTAssertEqual(drawings.boards.map(\.board.title), ["Steps", "Final", "Both"])
        XCTAssertEqual(drawings.boards[0].board, pinned.board)
        drawings.close(pinned.id)
        XCTAssertEqual(drawings.boards.map(\.board.title), ["Final", "Both"])
    }

    /// Claude likes to use a title again, such as "Row reduction".
    func testAPinnedBoardIsNotDrawnOver() throws {
        answer("How?", Self.steps)
        let pinned = try XCTUnwrap(drawings.boards.first)
        drawings.togglePin(pinned.id)
        for _ in 1 ... 2 { answer("And how is the other one done?", "@board flow \"Steps\"\n@node x \"Load\"\nLike so.") }
        XCTAssertEqual(drawings.boards.map { $0.board.ink.nodes.map(\.text) }, [["One", "Two"], ["Load"]], "Only the loose one is replaced")
        XCTAssertEqual(drawings.boards[0].id, pinned.id)
        XCTAssertFalse(drawings.boards[0].frame.intersects(drawings.boards[1].frame))
        answer("Add a step to the pinned one", "@node c \"Three\"\nThere.")
        XCTAssertEqual(drawings.boards.count, 2)
    }

    /// It is as large as the display, and it is not needed once the marks are gone.
    func testWhatWasMadeOfThePicturesGoesWithTheMarks() async throws {
        let shots = TwoDisplays.shots()
        let pictures = try await ScreenCapture.develop([shots[0]], [shots[1]])
        for text in ["Here.", "@circle 1 2 30 40\nHere."] {
            _ = drawings.begin(question: "Where?", on: pictures, isDrawing: true)
            for _ in 0 ..< 200 where drawings.screens.contains(where: { $0.texture == nil }) { try await Task.sleep(for: .milliseconds(5)) }
            XCTAssertTrue(drawings.screens.allSatisfy { $0.texture != nil })
            _ = stream(text) + drawings.finish()
            let isMarked = text.contains("circle")
            XCTAssertEqual(drawings.screens.map { $0.texture != nil }, [isMarked, false], "Labels that are shown need it")
            drawings.removeMarks()
            XCTAssertEqual(drawings.screens.map { $0.texture != nil }, [false, false])
        }
        drawings.forget()
        XCTAssertEqual(drawings.screens, [])
    }

    func testABoardThatWasClosedDoesNotComeBackWithTheRestOfTheAnswer() throws {
        _ = drawings.begin(question: "How?", on: TwoDisplays.pictures(), isDrawing: true)
        _ = stream("@board flow \"Steps\"\n@node a \"One\"\n")
        drawings.close(try XCTUnwrap(drawings.boards.first).id)
        _ = stream("@node b \"Two\"\n@board flow \"More\"\n@node c \"Three\"\n")
        _ = drawings.finish()
        drawings.stop()
        XCTAssertEqual(drawings.boards, [])
        answer("How?", Self.steps)
        XCTAssertEqual(drawings.boards.count, 1, "The next answer may draw again")
    }

    func testAStoppedAnswerKeepsItsBoardAndARefusedOneDoesNot() throws {
        _ = drawings.begin(question: "How?", on: TwoDisplays.pictures(), isDrawing: true)
        _ = stream("@board flow \"Steps\"\n@node a \"One\"\n@node b \"Tw")
        drawings.stop()
        XCTAssertEqual(drawings.boards.first?.board.ink.nodes.map(\.text), ["One"])
        let before = try XCTUnwrap(drawings.boards.first)
        _ = drawings.begin(question: "Add a step", on: TwoDisplays.pictures(), isDrawing: true)
        _ = stream("@node b \"Bad\"\n")
        XCTAssertEqual(drawings.boards.first?.board.ink.nodes.count, 2)
        drawings.withdraw()
        XCTAssertEqual(drawings.boards, [before], "The board is as it was before the refused answer")
        _ = drawings.begin(question: "Who won the match yesterday?", on: TwoDisplays.pictures(), isDrawing: true)
        _ = stream("@board flow \"Final\"\n@node a \"One\"\n")
        drawings.withdraw()
        XCTAssertEqual(drawings.boards, [before], "Only what the refused answer drew goes")
    }

    func testAMovedBoardStaysWhereItWasPutAndReturnsWhenItsDisplayGoes() throws {
        _ = drawings.begin(question: "How?", on: TwoDisplays.pictures(), isDrawing: true)
        _ = stream("@board flow \"Steps\"\n@node a \"One\"\n")
        let id = try XCTUnwrap(drawings.boards.first).id
        drawings.move(id, to: CGPoint(x: 2500, y: 300))
        let corner = drawings.boards[0].frame.maxY
        _ = stream("@node b \"Two\"\n@edge a b\n@circle 1550 500 40 40 s2\n")
        XCTAssertEqual(drawings.boards[0].frame.minX, 2500)
        XCTAssertEqual(drawings.boards[0].frame.maxY, corner)
        displays = [TwoDisplays.laptop]
        drawings.displaysChanged()
        XCTAssertTrue(TwoDisplays.laptop.visibleFrame.contains(drawings.boards[0].frame))
    }

    /// Where the nodes of the engine's own board are.
    private func nodes(of board: OpenBoard) -> [CGRect] { if case let .sheet(.ink(laidOut)) = board.laidOut { laidOut.nodes.map(\.frame) } else { [] } }

    func testABoardOfMathIsABoardLikeAnyOther() throws {
        answer("Why?", "@board math \"The kernel\"\n@math \"T(0) = 0\" \"so $0 \\in \\ker T$\"\nZero is in it.\n@math \"T(u + v) = 0\"\nSo are sums.")
        let board = try XCTUnwrap(drawings.boards.first)
        XCTAssertEqual(board.board.math.lines.count, 2)
        XCTAssertTrue(TwoDisplays.laptop.visibleFrame.contains(board.frame))
        let note = try XCTUnwrap(drawings.begin(question: "Why is the first line true?", on: TwoDisplays.pictures(), isDrawing: true))
        XCTAssertTrue(note.contains("@math \"T(0) = 0\" \"so $0 \\in \\ker T$\""), note)
        _ = stream("@focus 1\nBecause T is linear.")
        _ = drawings.finish()
        XCTAssertEqual(drawings.boards.map(\.id), [board.id])
        XCTAssertEqual(drawings.boards[0].board.math.focusedID, "1")
        // With drawing off, nothing of it is drawn or spoken.
        drawings.forget()
        _ = drawings.begin(question: "Why?", on: TwoDisplays.pictures(), isDrawing: false)
        XCTAssertEqual(stream("@board math \"The kernel\"\n@math \"T(0) = 0\"\nZero is in it.") + drawings.finish(), "Zero is in it.")
        XCTAssertEqual(drawings.boards, [])
    }

    func testClearWipesEverythingButAPinnedBoard() throws {
        answer("How?", "@circle 1 2 30 40\n" + Self.steps + "@clear\nGone.")
        XCTAssertEqual(drawings.boards, [])
        XCTAssertEqual(drawings.screens.map(\.marks.count), [0, 0])
    }

    // MARK: The window of a board

    /// The window is made but never shown.
    func testDraggingThePaperMovesTheBoardAndTheButtonsStayButtons() throws {
        answer("How?", Self.steps)
        let board = try XCTUnwrap(drawings.boards.first)
        let stage = BoardStage(BoardCard(laidOut: board.laidOut, paper: board.paper, isPinned: false))
        let panel = NSPanel.clear(frame: board.frame, level: .board, isClickThrough: false)
        panel.contentView = stage
        XCTAssertFalse(panel.canBecomeKey, "Typing must stay with the app in front")
        XCTAssertEqual(stage.effectiveAppearance.name, .aqua, "Boards are light, also on a Mac in dark mode")
        let (width, height) = (board.frame.width, board.frame.height)
        XCTAssertIdentical(stage.hitTest(CGPoint(x: width / 2, y: height / 2)), stage)
        XCTAssertNil(stage.hitTest(CGPoint(x: 10, y: height - 10)), "Next to the buttons there is nothing to click")
        XCTAssertTrue(stage.hitTest(CGPoint(x: width - 15, y: height - 12))?.isDescendant(of: stage.host) ?? false)

        var place = CGPoint(x: board.frame.midX, y: board.frame.midY)
        stage.pointer = { place }
        stage.onMove = { [drawings] in drawings.move(board.id, to: $0) }
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0,
            clickCount: 1, pressure: 1
        ))
        stage.mouseDown(with: event)
        place = CGPoint(x: place.x - 40, y: place.y + 25)
        stage.mouseDragged(with: event)
        XCTAssertEqual(drawings.boards[0].frame.origin, CGPoint(x: board.frame.minX - 40, y: board.frame.minY + 25))
        XCTAssertTrue(drawings.boards[0].isHandPlaced)
        panel.close()
    }
}
