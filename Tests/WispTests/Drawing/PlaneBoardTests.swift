import AppKit
import SwiftUI
import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// A plane in the app: from the stream to its window, and played again. No window is opened.
@MainActor
final class PlaneBoardTests: PlanTestCase {
    private static let answer = """
    @board plane "What $A$ does"
    @vector 1 2 "v"
    @matrix 2 1 1 3
    The grid leans, and one square becomes five.
    @focus eigen
    Two directions stay where they are.

    """

    private let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: 700, y: 500) })

    override func setUp() async throws { StubAPI.reset() }

    override func tearDown() async throws {
        StubAPI.reset()
        try await super.tearDown()
    }

    @discardableResult
    private func answer(_ question: String, _ text: String, cutEvery length: Int = 7) -> String {
        _ = drawings.begin(question: question, on: TwoDisplays.pictures(), isDrawing: true)
        let cuts = stride(from: 0, to: text.count, by: length).map { String(text.dropFirst($0).prefix(length)) }
        return cuts.map(drawings.words).joined() + drawings.finish()
    }

    // MARK: On the screen

    func testTheSameBoardWhereverTheStreamIsCut() throws {
        var boards: [OpenBoard] = []
        for length in [1, 4, 11, 1000] {
            drawings.forget()
            let words = answer("What does it do?", Self.answer, cutEvery: length)
            XCTAssertEqual(AnswerSplitter.joined(words), "The grid leans, and one square becomes five. Two directions stay where they are.")
            boards += [try XCTUnwrap(drawings.boards.first)]
        }
        for board in boards {
            XCTAssertEqual(board.board, boards[0].board)
            XCTAssertEqual(board.laidOut, boards[0].laidOut)
            XCTAssertEqual(board.frame, boards[0].frame)
        }
    }

    func testTheBoardHasItsFinalSizeAtOnce() throws {
        _ = drawings.begin(question: "What does it do?", on: TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.words(in: "@board plane \"What it does\"\n@vector 1 2 \"v\"\n")
        XCTAssertEqual(drawings.boards, [], "Without a matrix there is nothing to show")
        _ = drawings.words(in: "@matrix 2 1 1 3\n")
        let first = try XCTUnwrap(drawings.boards.first)
        XCTAssertEqual(first.paper, first.laidOut.size, "the paper is as large as the plane needs, and no larger")
        _ = drawings.words(in: "@vector 3 1 \"w\"\n@focus eigen\n")
        _ = drawings.finish()
        XCTAssertEqual(drawings.boards.map(\.frame), [first.frame])
        XCTAssertEqual(drawings.boards.map(\.laidOut.size), [first.laidOut.size])
        XCTAssertTrue(TwoDisplays.laptop.visibleFrame.contains(first.frame))
    }

    func testTheNextQuestionKnowsThePlaneAndChangesItInPlace() throws {
        answer("What does it do?", Self.answer)
        let old = try XCTUnwrap(drawings.boards.first)
        let note = try XCTUnwrap(drawings.begin(question: "And with a zero in the corner?", on: TwoDisplays.pictures(), isDrawing: true))
        for line in ["@board plane \"What $A$ does\"", "@vector 1 2 \"v\"", "@matrix 2 1 1 3", "@focus eigen"] { XCTAssertTrue(note.contains(line), note) }
        _ = drawings.words(in: "@matrix 2 1 1 0\nNow it flips.")
        _ = drawings.finish()
        XCTAssertEqual(drawings.boards.map(\.id), [old.id])
        XCTAssertEqual(drawings.boards.map(\.frame), [old.frame])
        XCTAssertEqual(drawings.boards.first.map { BoardText.lines(of: $0.board) }, ["@board plane \"What $A$ does\"", "@vector 1 2 \"v\"", "@matrix 2 1 1 0"])
        for question in ["Why is the determinant five?", "What happens to the area there when I double every entry of A?"] {
            XCTAssertEqual(BoardQuestion.subject(of: question, among: [old.board]), 0, question)
        }
    }

    // MARK: Again

    private func mouse(_ type: NSEvent.EventType) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        ))
    }

    /// The window is made but never shown.
    func testAClickPlaysItAgainAndADragMovesIt() throws {
        answer("What does it do?", Self.answer)
        let board = try XCTUnwrap(drawings.boards.first)
        let stage = BoardStage(BoardCard(laidOut: board.laidOut, paper: board.paper, isPinned: false))
        let panel = NSPanel.clear(frame: board.frame, level: .board, isClickThrough: false)
        panel.contentView = stage
        defer { panel.close() }
        var place = CGPoint(x: board.frame.midX, y: board.frame.midY)
        stage.pointer = { place }
        stage.onMove = { [drawings] in drawings.move(board.id, to: $0) }
        stage.onClick = { [drawings] in drawings.playAgain(board.id) }

        stage.mouseDown(with: try mouse(.leftMouseDown))
        place.x += 1  // no hand is quite still
        stage.mouseDragged(with: try mouse(.leftMouseDragged))
        stage.mouseUp(with: try mouse(.leftMouseUp))
        let played = drawings.boards[0]
        XCTAssertEqual(played.laidOut, board.laidOut.replayed, "A click plays it again")
        XCTAssertEqual(played.frame, board.frame)
        XCTAssertFalse(played.isHandPlaced)

        stage.mouseDown(with: try mouse(.leftMouseDown))
        for _ in 0 ..< 4 {
            place = CGPoint(x: place.x - 10, y: place.y + 6)
            stage.mouseDragged(with: try mouse(.leftMouseDragged))
        }
        stage.mouseUp(with: try mouse(.leftMouseUp))
        XCTAssertEqual(drawings.boards[0].laidOut, played.laidOut, "A drag does not")
        XCTAssertEqual(drawings.boards[0].frame.origin, CGPoint(x: board.frame.minX - 40, y: board.frame.minY + 24))
    }

    func testOtherBoardsDoNotMindAClick() throws {
        answer("How?", "@board flow \"Steps\"\n@node a \"One\"\nSo.")
        let board = try XCTUnwrap(drawings.boards.first)
        drawings.playAgain(board.id)
        XCTAssertEqual(drawings.boards, [board])
        XCTAssertNil(board.laidOut.replayed)
    }

    func testOnlyAPlainRequestCountsAsOne() {
        for words in ["play it again", "Play it again.", "Okay Wisp, can you play that again, please?", "Again!", "once more", "Show me again"] {
            XCTAssertTrue(PlayAgain.isAsked(in: words), words)
        }
        for words in ["Play it again with a 3 in the corner", "What does that mean again?", "Play some music", "", "please", "Why does it flip?"] {
            XCTAssertFalse(PlayAgain.isAsked(in: words), words)
        }
    }

    // MARK: Through the app

    private func app(_ script: SpokenScript = SpokenScript()) throws -> AppState {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: folder.appending(path: "settings").path))
        let connector = Connector(
            setup: try setup(), keyStore: KeyStore(read: { "sk-ant-test" }, save: { _ in }, delete: {}),
            client: ClaudeClient(session: StubAPI.session()), defaults: defaults
        )
        try connector.loadKey()
        return AppState(connector: connector, senses: Senses(
            permissions: Permissions(defaults: defaults, reader: .allGranted), dictation: Dictation(ears: ScriptedEars(script)),
            speaker: Speaker(makeSynthesizer: { SilentSynthesizer() }),
            camera: Camera(find: { TwoDisplays.shots() }, displayFrames: { TwoDisplays.all.map(\.frame) }, pointer: { CGPoint(x: 700, y: 500) }),
            drawings: drawings
        ), defaults: defaults)
    }

    func testPlayItAgainIsDoneWithoutClaude() async throws {
        let app = try app(SpokenScript(timedWords: [.init("Play", 0 ... 130), .init("it", 130 ... 260), .init("again", 260 ... 400)]))
        StubAPI.answer = [Self.answer]
        app.ask("What does it do?")
        try await eventually("it was answered", within: 15) { app.phase == .idle && !app.lastReply.isEmpty }
        let (board, reply) = (try XCTUnwrap(app.drawings.boards.first), app.lastReply)
        app.ask("play it again")
        XCTAssertTrue(app.drawings.boards.first?.laidOut == board.laidOut.replayed, "It was played")
        XCTAssertEqual(app.phase, .idle)

        app.beginListening()
        try await Task.sleep(for: .milliseconds(700))
        app.finishListening()
        XCTAssertEqual(app.phase, .thinking)
        try await eventually("it was played") { app.phase == .idle }
        XCTAssertTrue(app.drawings.boards.first?.laidOut == board.laidOut.replayed?.replayed, "It was played a second time")
        XCTAssertEqual(StubAPI.questions.count, 1, "Only the first one went to Claude")
        XCTAssertEqual(app.lastReply, reply)
        await app.shutdown()
    }

    func testWithoutAPlaneItIsAQuestionLikeAnyOther() async throws {
        let app = try app()
        app.ask("Play it again")
        try await eventually("it was answered") { app.lastReply == "From the API." && app.phase == .idle }
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    // MARK: Pictures

    /// `WISP_SHOTS=<folder> swift test --filter PlaneBoardTests` renders it the way it is on the screen.
    func testRenderThePlaneOnItsCard() throws {
        guard let folder = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        answer("What does it do?", Self.answer)
        let board = try XCTUnwrap(drawings.boards.first)
        let card = BoardCard(laidOut: board.laidOut, paper: board.paper, isPinned: false, progress: 1)
        let renderer = ImageRenderer(content: card.frame(width: board.frame.width, height: board.frame.height).padding(20).background(Color.gray))
        renderer.scale = 2
        let png = try XCTUnwrap(NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage)).representation(using: .png, properties: [:]))
        try png.write(to: URL(filePath: folder).appending(path: "plane-card.png"))
    }
}
