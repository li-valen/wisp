import AppKit
import SwiftUI
import WispCanvas
import WispCore
import WispPlayer
import WispVisuals
import XCTest
@testable import Wisp

/// Boards with numbers on them, from the stream to their card. No window is opened.
@MainActor
final class StageBoardTests: XCTestCase {
    static let slope = """
    @board plot "Closing in" -1..3 -1..7 play
    @put f x^2 "x^2"
    @put h 0.01 "h"
    @put Q 1+h,f(1+h)
    @put l 1+(f(1+h)-f(1))/h*(x-1) sage
    Take two points on the curve.
    @move run h 1.5
    Now one slides into the other.

    """
    private static let plane = "@board plane \"What $A$ does\"\n@vector 1 2 \"v\"\n@matrix 2 1 1 3\nThe grid leans.\n"

    private let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: 700, y: 500) })

    override func setUp() async throws {
        drawings.motion.setting = { .automatic }
        drawings.motion.reducesMotion = { false }
    }

    private func begin(_ question: String = "How?") -> String? { drawings.begin(question: question, on: TwoDisplays.pictures(), isDrawing: true) }

    @discardableResult
    private func answer(_ text: String, cutEvery length: Int = 1000) -> String {
        _ = begin()
        let cuts = stride(from: 0, to: text.count, by: length).map { String(text.dropFirst($0).prefix(length)) }
        return cuts.map(drawings.words).joined() + drawings.finish()
    }

    // MARK: - The stream

    func testTheSameBoardWhereverTheStreamIsCut() throws {
        var boards: [OpenBoard] = []
        for length in [1, 5, 1000] {
            drawings.forget()
            XCTAssertEqual(AnswerSplitter.joined(answer(Self.slope, cutEvery: length)), "Take two points on the curve. Now one slides into the other.")
            boards += [try XCTUnwrap(drawings.boards.first)]
        }
        for board in boards {
            XCTAssertEqual(board.board.stage, boards[0].board.stage)
            XCTAssertEqual(board.frame, boards[0].frame)
        }
    }

    /// Behind a sentence they would be read out otherwise.
    func testItsLinesAreFoundInTheMiddleOfASentence() throws {
        let words = answer("@board sketch \"A\" -2..2 -2..2\nA dot. @put P 1,1 \"P\"\nAnd it comes from there. @move slide P 0,0\nDone.")
        XCTAssertEqual(AnswerSplitter.joined(words), "A dot. And it comes from there. Done.")
        XCTAssertEqual(try XCTUnwrap(drawings.boards.first?.board.stage).steps.count, 1)
    }

    /// The owner's rule: nothing about a card changes because something else came.
    func testItsCardHasItsSizeAndPlaceFromTheFirstLineOn() throws {
        _ = begin()
        var frames: [CGRect] = []
        for line in Self.slope.split(separator: "\n", omittingEmptySubsequences: false) {
            _ = drawings.words(in: line + "\n")
            frames += drawings.boards.map(\.frame)
        }
        _ = drawings.finish()
        frames += drawings.boards.map(\.frame)
        XCTAssertGreaterThan(frames.count, 5)
        XCTAssertEqual(frames.filter { $0 != frames[0] }, [])
        XCTAssertEqual(drawings.boards.first?.paper, StageRoom.paper(for: .plot))
    }

    func testWithoutRangesItComesWithTheFirstWords() throws {
        _ = begin()
        _ = drawings.words(in: "@board plot \"Waves\"\n@put f sin(x)\n")
        XCTAssertEqual(drawings.boards, [], "its frame would jump with the next curve")
        _ = drawings.words(in: "Two waves.\n")
        let view = try XCTUnwrap(drawings.boards.first?.board.stage?.view)
        _ = drawings.words(in: "@put g 3*sin(x)\n")
        XCTAssertEqual(drawings.boards.first?.board.stage?.view, view)
        drawings.forget()
        _ = begin()
        _ = drawings.words(in: "@board plot \"Silent\"\n@put f sin(x)") + drawings.finish()
        XCTAssertEqual(drawings.boards.count, 1, "nobody said a word about it")
    }

    func testAThingWithoutABoardGetsOneBesideWhatIsThere() throws {
        answer("@board flow \"Steps\"\n@node a \"One\"\nSo.\n@put P 1,2 \"P\"\nAnd a point.")
        XCTAssertEqual(drawings.boards.map { $0.board.stage?.kind }, [nil, .sketch])
        drawings.forget()
        answer(Self.plane + "@put w arrow 1,1 \"w\"\nBeside it.")
        XCTAssertEqual(drawings.boards.map { $0.board.stage?.kind }, [nil, .grid])
        drawings.forget()
        answer(Self.slope + "@node a \"One\"\nSo.")
        XCTAssertEqual(drawings.boards.map { $0.board.stage == nil }, [false, true])
    }

    func testALaterAnswerChangesItInPlaceAndStartsNothing() throws {
        answer(Self.slope)
        let old = try XCTUnwrap(drawings.boards.first)
        let note = try XCTUnwrap(begin("Make the curve coral"))
        for line in ["@board plot \"Closing in\" -1..3 -1..7 play", "@put f x^2 \"x^2\"", "@move run h 1.5"] { XCTAssertTrue(note.contains(line), note) }
        XCTAssertTrue(note.contains(BoardText.buttons))
        _ = drawings.words(in: "@put f x^2 \"x^2\" coral\nThere.") + drawings.finish()
        drawings.voiceEnded()
        XCTAssertEqual(drawings.boards.map(\.id), [old.id])
        XCTAssertEqual(drawings.boards.map(\.frame), [old.frame])
        XCTAssertFalse(drawings.motion.isOpen)
        XCTAssertEqual(drawings.boards[0].board.stage?.things.count, 4)
    }

    /// What plays a board has to show the same as the board, also when an answer is taken back.
    func testAnAnswerThatIsTakenBackLeavesTheOldPicture() throws {
        answer(Self.slope)
        let old = try XCTUnwrap(drawings.boards.first)
        for takeBack in [{ (drawings: Drawings) in drawings.withdraw() }, { drawings in _ = drawings.finish(); XCTAssertNotNil(drawings.putBack()) }] {
            _ = begin("Make the curve on the board steeper")
            _ = drawings.words(in: "@put f 3x^2 \"f\"\nIt is steeper now.\n")
            XCTAssertNotEqual(drawings.boards.first?.laidOut, old.laidOut)
            takeBack(drawings)
            XCTAssertEqual(drawings.boards.first?.laidOut, old.laidOut)
            XCTAssertEqual(drawings.motion.player(for: old.id)?.scene, old.laidOut.scene)
            XCTAssertFalse(drawings.motion.isOpen, "nothing begins to move because of it")
        }
    }

    /// Another hint on the same board: its steps wait for its own words, and not for those of the one before.
    func testWhatIsAddedLaterWaitsForItsOwnWords() throws {
        answer(Self.slope)
        drawings.voiceEnded()
        XCTAssertEqual(drawings.motion.voice, .end)
        drawings.stop()
        drawings.resume(isDrawing: true)
        XCTAssertEqual(drawings.motion.voice, .start)
    }

    func testClaudeHearsWhatCouldNotBeDrawn() throws {
        answer("@board plot \"A\" 0..1 0..1\n@put f x\n@put g sin(\n@put k f(q)\nSo.")
        let note = try XCTUnwrap(begin("What is wrong with this curve?"))
        XCTAssertEqual(note.components(separatedBy: "Not drawn, because").count, 3, note)
    }

    // MARK: - The card

    func testItsButtonIsThereWhileSomethingCanMove() throws {
        answer(Self.slope)
        answer("@board plot \"Still\" 0..1 0..1\n@put f x\nSo.")
        let cards = drawings.boards.map { BoardCard(laidOut: $0.laidOut, paper: $0.paper, isPinned: false, player: drawings.motion.player(for: $0.id)) }
        XCTAssertEqual(cards.map(\.buttonsWidth), Array(repeating: BoardButtons.width(hasLaTeX: false), count: 2), "the line on the paper is enough")
        XCTAssertEqual(drawings.motion.player(for: drawings.boards[0].id)?.playName, "Open animation")
    }

    private func mouse(_ type: NSEvent.EventType) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        ))
    }

    /// The window is made but never shown.
    func testAPressOnTheStripIsNoDrag() throws {
        let still = Self.slope.replacingOccurrences(of: " play", with: " offer")
        answer(still)
        let board = try XCTUnwrap(drawings.boards.first), player = try XCTUnwrap(drawings.motion.player(for: board.id))
        let card = BoardStage(BoardCard(laidOut: board.laidOut, paper: board.paper, isPinned: false, player: player))
        let panel = NSPanel.clear(frame: board.frame, level: .board, isClickThrough: false)
        panel.contentView = card
        defer { panel.close() }
        card.layoutSubtreeIfNeeded()
        var (place, moves, presses) = (CGPoint.zero, 0, 0)
        (card.pointer, card.player) = ({ place }, { player })
        (card.onMove, card.onPress) = ({ _ in moves += 1 }, { presses += 1 })
        let foot = InkPage(size: board.paper, title: "").foot
        place = CGPoint(x: board.frame.maxX - board.paper.width + foot.maxX - 40, y: board.frame.maxY - BoardCard.strip - foot.midY)
        card.mouseMoved(with: try mouse(.mouseMoved))
        card.mouseDown(with: try mouse(.leftMouseDown))
        place.x -= 30
        card.mouseDragged(with: try mouse(.leftMouseDragged))
        card.mouseUp(with: try mouse(.leftMouseUp))
        XCTAssertEqual([moves, presses], [0, 1])
        place = CGPoint(x: board.frame.midX, y: board.frame.midY)
        card.mouseDown(with: try mouse(.leftMouseDown))
        place.x -= 30
        card.mouseDragged(with: try mouse(.leftMouseDragged))
        XCTAssertEqual(moves, 1, "the paper is there to be dragged")
    }

    func testEscapeIsTakenWhileSomethingMoves() {
        XCTAssertTrue(DrawingWindows.takesEscape(for: [], isPointerOnBoard: false, isPanelTyping: false, isMoving: true))
        XCTAssertFalse(DrawingWindows.takesEscape(for: [], isPointerOnBoard: false, isPanelTyping: true, isMoving: true))
        XCTAssertFalse(DrawingWindows.takesEscape(for: [], isPointerOnBoard: false, isPanelTyping: false))
    }

    // MARK: - Wisp's plane

    func testAPlaneMovesByTheSameSetting() throws {
        answer(Self.plane)
        XCTAssertEqual(drawings.boards.map(\.isAtRest), [true], "the finished picture is there first")
        XCTAssertTrue(drawings.motion.isOpen && drawings.motion.isMoving, "and its movement is about to begin")
        let id = drawings.boards[0].id
        drawings.clicked(id)
        XCTAssertEqual(drawings.boards.map(\.isAtRest), [true], "a click ends it")
        XCTAssertFalse(drawings.motion.isOpen)
        let before = drawings.boards[0].laidOut
        drawings.clicked(id)
        XCTAssertEqual(drawings.boards[0].laidOut, before.replayed)
        XCTAssertEqual(drawings.boards.map(\.isAtRest), [false])
        for setting in [MotionSetting.whenAsked, .never] {
            drawings.forget()
            drawings.motion.setting = { setting }
            answer(Self.plane)
            XCTAssertEqual(drawings.boards.map(\.isAtRest), [true])
            drawings.playAgain(drawings.boards[0].id)
            XCTAssertEqual(drawings.boards.map(\.isAtRest), [setting == .never])
        }
    }

    func testAHighlightOnAPlaneMovesNothing() throws {
        answer(Self.plane)
        drawings.motion.quiet()
        _ = begin("And the lines?")
        _ = drawings.words(in: "@focus eigen\nTwo of them stay.") + drawings.finish()
        XCTAssertFalse(drawings.motion.isOpen)
        XCTAssertEqual(drawings.boards.map(\.isAtRest), [true])
    }

    // MARK: - A circle around it

    func testACircleSaysWhichPieceOfWhichCurve() throws {
        answer(Self.slope)
        let board = try XCTUnwrap(drawings.boards.first), scene = try XCTUnwrap(board.laidOut.scene), paper = board.paperFrame
        let curve = try XCTUnwrap(board.laidOut.parts.first { $0.text.contains("curve f") })
        let middle = curve.middles[curve.middles.count / 2]
        let place = CGPoint(x: paper.minX + middle.x, y: paper.maxY - middle.y)
        let mark = PointerMark.loop((0 ... 24).map { step -> CGPoint in
            let angle = Double(step) / 24 * 2 * .pi
            return CGPoint(x: place.x + cos(angle) * 26, y: place.y + sin(angle) * 26)
        })
        let area = try XCTUnwrap(board.area(of: mark))
        XCTAssertTrue(area.hasPrefix("x from "), area)
        XCTAssertEqual(area, scene.words(forArea: CGRect(x: middle.x - 26, y: middle.y - 26, width: 52, height: 52)))
        let note = TraceNote(places: [(1, .board(title: "Closing in", parts: board.parts(in: mark), area: area))], hasCloseUps: false).text ?? ""
        XCTAssertTrue(note.contains("the curve f"), note)
        XCTAssertTrue(note.contains("around x from"), note)
    }

    // MARK: - Pictures

    /// `WISP_SHOTS=<folder> swift test --filter StageBoardTests` renders the cards the way they are on the screen.
    func testRenderCards() throws {
        guard let folder = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        answer(Self.slope)
        let board = try XCTUnwrap(drawings.boards.first)
        let card = BoardCard(laidOut: board.laidOut, paper: board.paper, isPinned: false, player: drawings.motion.player(for: board.id),
                             film: BoardFilm(films: drawings.films, board: board.id) { _ in }, progress: 1)
        let renderer = ImageRenderer(content: card.frame(width: board.frame.width, height: board.frame.height).padding(20).background(Color.gray))
        renderer.scale = 2
        let png = try XCTUnwrap(NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage)).representation(using: .png, properties: [:]))
        try png.write(to: URL(filePath: folder).appending(path: "stage-card.png"))
    }
}
