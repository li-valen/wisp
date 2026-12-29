import SwiftUI
import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// A click on something on a board, up to what Claude gets and what becomes of the line around it.
@MainActor
final class BoardPartClickTests: TraceTestCase {
    private nonisolated static let flow = """
    @board flow "Logging in"
    @node a "You sign in" start
    @node b "Hash matches?" decision
    @node c "You are in" result
    @edge a b
    @edge b c "yes"
    """
    private static let sketch = """
    @board plot "A slope" -1..5 -1..5
    @put f x^2/4 "the hill"
    @put p 2,1 "touches here"
    """

    private func middle(of id: String, on board: OpenBoard) throws -> CGPoint {
        let frame = try XCTUnwrap(board.laidOut.parts.first { $0.id == id }).outline
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    // MARK: What is meant

    func testOnlyAThingWithANameIsMeant() throws {
        let board = try Self.draw(Self.flow)
        for id in ["a", "b", "c"] { XCTAssertEqual(board.part(at: try middle(of: id, on: board))?.id, id) }
        XCTAssertNil(board.part(at: CGPoint(x: 4, y: 4)), "the empty paper")
        let link = try XCTUnwrap(board.laidOut.parts.first(where: \.isLink))
        let middle = CGPoint(x: link.frame.midX, y: link.frame.midY)
        XCTAssertNotEqual(board.part(at: middle)?.isLink, true)
        XCTAssertNil(board.part(at: CGPoint(x: 5000, y: 5000)))
    }

    func testEveryKindOfBoardHasParts() throws {
        let boards = [
            ("@board chart \"Heat\"\n@bar \"Coal\" 40\n@bar \"Gas\" 20", "\"Coal\""),
            ("@board compare \"Two\"\n@col \"Cats\"\n@item \"sleep a lot\"\n@col \"Dogs\"\n@item \"run\"", "\"sleep a lot\""),
            ("@board timeline \"Then\"\n@node a \"1905: light\"\n@node b \"1915: gravity\"", "\"1905: light\""),
        ]
        for (lines, name) in boards {
            let board = try Self.draw(lines), first = try XCTUnwrap(board.laidOut.parts.first)
            let part = try XCTUnwrap(board.part(at: CGPoint(x: first.outline.midX, y: first.outline.midY)), lines)
            XCTAssertEqual(PartQuestion.words(for: part), "Tell me more about \(name).")
        }
        let math = try Self.draw("@board math \"Sums\"\n@math \"T(u + v) = T(u)\" \"linear\"\n@math \"= 0\"")
        let line = try XCTUnwrap(math.part(at: try middle(of: "1", on: math)))
        XCTAssertEqual(PartQuestion.words(for: line), "Explain this line.")
    }

    func testATextIsForReading() throws {
        let board = try Self.draw("@board text \"A letter\"\n@text \"Dear Ann,\"\n@text \"thank you for the bread.\"")
        XCTAssertTrue(board.isText)
        for part in board.laidOut.parts { XCTAssertNil(board.part(at: CGPoint(x: part.frame.midX, y: part.frame.midY))) }
    }

    /// A curve is long, so the box around it says nothing.
    func testACurveIsMeantOnItsLineAndByItsName() throws {
        let board = try Self.draw(Self.sketch), curve = try XCTUnwrap(board.laidOut.parts.first { $0.id == "f" })
        try XCTSkipIf(board.canMove, "a still picture is needed")
        XCTAssertEqual(curve.name, "the hill")
        XCTAssertEqual(board.part(at: try XCTUnwrap(curve.middles.dropFirst(3).first))?.id, "f")
        XCTAssertLessThan(curve.outline.width, curve.frame.width)
    }

    // MARK: From the click to the answer

    private func ready(_ lines: String = flow) throws -> (AppState, OpenBoard) {
        let app = try app(.still(at: CGPoint(x: 700, y: 500)))
        return (app, try Self.draw(lines, on: app.drawings))
    }

    func testAClickAsksAndTheLineGoesWithTheAnswer() async throws {
        let (app, board) = try ready(), place = try middle(of: "b", on: board)
        app.drawings.clicked(board.id, at: place)
        XCTAssertEqual(app.drawings.boards.map(\.asked?.id), ["b"], "at once")
        XCTAssertEqual(app.phase, .thinking)
        let ring = try XCTUnwrap(app.drawings.boards[0].askedPlace)
        XCTAssertTrue(ring.contains(place))
        app.drawings.clicked(board.id, at: try middle(of: "a", on: board))
        XCTAssertEqual(app.drawings.boards.map(\.asked?.id), ["b"], "one after the other")
        try await eventually("it was answered") { app.phase == .idle }
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertEqual(app.drawings.boards.map(\.asked), [nil])
        XCTAssertEqual(app.lastQuestion, "Tell me more about \"Hash matches?\".")

        let texts = try texts(), prompt = try XCTUnwrap(texts.last)
        XCTAssertEqual(try sent().count, texts.count, "no picture of the screen")
        XCTAssertTrue(prompt.contains("@node b \"Hash matches?\" decision"), prompt)
        XCTAssertTrue(prompt.contains("to hear more about it: on the board \"Logging in\": node b \"Hash matches?\"."), prompt)
        XCTAssertFalse(prompt.contains("the person marked"), prompt)
        XCTAssertTrue(prompt.hasSuffix("Tell me more about \"Hash matches?\"."), prompt)
        XCTAssertEqual(requested.parts, [])
        app.drawings.clicked(board.id, at: try middle(of: "a", on: board))
        XCTAssertEqual(app.drawings.boards.map(\.asked?.id), ["a"], "and then the next one")
        app.cancel()
        XCTAssertEqual(app.drawings.boards.map(\.asked), [nil])
        await app.shutdown()
    }

    func testWhatComesToTheBoardLeavesTheLineWhereThePartIs() async throws {
        let (app, board) = try ready()
        StubAPI.answer = ["@node d \"Ask again\" note\n@edge b d \"no\"\nWithout a match it asks again."]
        app.drawings.clicked(board.id, at: try middle(of: "b", on: board))
        var seen = false
        try await eventually("it was answered") {
            if let now = app.drawings.boards.first, now.asked != nil, now.laidOut.parts.contains(where: { $0.id == "d" }) {
                seen = now.askedPlace == now.laidOut.parts.first { $0.id == "b" }?.outline
            }
            return app.phase == .idle
        }
        XCTAssertTrue(seen)
        XCTAssertEqual(app.drawings.boards.map(\.id), [board.id])
        await app.shutdown()
    }

    func testNothingThatGoesOnIsStoppedByAClick() async throws {
        let (app, board) = try ready(), place = try middle(of: "b", on: board)
        app.run { try await Task.sleep(for: .seconds(20)) }
        (app.draft, app.phase, app.isActing) = (ReplyDraft(question: "Do it"), .thinking, true)
        app.drawings.clicked(board.id, at: place)
        XCTAssertTrue(app.isActing)
        app.isActing = false
        app.drawings.clicked(board.id, at: place)
        XCTAssertEqual(app.phase, .thinking, "another question is thought about")
        XCTAssertEqual(app.drawings.boards.map(\.asked), [nil])
        XCTAssertEqual(StubAPI.questions.count, 0)
        app.cancel()
        await app.shutdown()
    }

    /// More of it may still come, and what is there then can be somewhere else.
    func testABoardThatIsStillDrawnTakesNoQuestion() throws {
        let drawings = Self.drawings()
        var asked = 0
        drawings.voice = nil  // nothing waits for its words
        drawings.onPartClick = { _, _ in asked += 1 }
        _ = drawings.begin(question: "How?", on: TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.words(in: Self.flow + "\nLike this. And there is more to say.\n")
        let board = try XCTUnwrap(drawings.boards.first), place = try middle(of: "a", on: board)
        drawings.clicked(board.id, at: place)
        XCTAssertEqual(asked, 0)
        _ = drawings.finish()
        drawings.tellTheRest()
        drawings.clicked(board.id, at: place)
        XCTAssertEqual(asked, 1)
    }

    func testAnotherQuestionTakesTheLineAway() async throws {
        let (app, board) = try ready()
        StubAPI.answer = Array(repeating: "and ", count: 400)
        StubAPI.pace = 0.05
        app.drawings.clicked(board.id, at: try middle(of: "b", on: board))
        app.ask("What time is it in Tokyo?")
        XCTAssertEqual(app.drawings.boards.map(\.asked), [nil])
        app.cancel()
        await app.shutdown()
    }

    // MARK: The mouse

    private func mouse(_ type: NSEvent.EventType) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        ))
    }

    /// The window is made but never shown.
    func testThePlaceOfAClickIsMeasuredOnThePaperAndADragAsksNothing() throws {
        let board = try Self.draw(Self.flow), stage = BoardStage(BoardCard(laidOut: board.laidOut, paper: board.paper, isPinned: false))
        let panel = NSPanel.clear(frame: board.frame, level: .board, isClickThrough: false)
        panel.contentView = stage
        defer { panel.close() }
        let node = try board.area(of: "b")
        var pointer = CGPoint(x: node.midX, y: node.midY), clicks: [CGPoint] = []
        stage.pointer = { pointer }
        stage.onClick = { clicks += [$0] }
        stage.mouseDown(with: try mouse(.leftMouseDown))
        stage.mouseUp(with: try mouse(.leftMouseUp))
        XCTAssertEqual(clicks.count, 1)
        XCTAssertEqual(board.part(at: try XCTUnwrap(clicks.first))?.id, "b")
        stage.mouseDown(with: try mouse(.leftMouseDown))
        pointer.x += 30
        stage.mouseDragged(with: try mouse(.leftMouseDragged))
        stage.mouseUp(with: try mouse(.leftMouseUp))
        XCTAssertEqual(clicks.count, 1)
    }

    // MARK: Pictures

    func testRenderTheLine() throws {
        guard let folder = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        let boards = [
            ("flow", Self.flow, "b"), ("sketch", Self.sketch, "f"),
            ("math", "@board math \"Sums stay in the kernel\"\n@math \"T(u + v) = T(u) + T(v)\" \"$T$ is linear\"\n@math \"= 0 + 0\" \"both in $\\\\ker T$\"\n@math \"= 0\"", "2"),
        ]
        for (name, lines, id) in boards {
            let board = try Self.draw(lines)
            let part = try XCTUnwrap(board.laidOut.parts.first { $0.id == id })
            let card = BoardCard(laidOut: board.laidOut, paper: board.paper, isPinned: false, asked: board.asking(about: part).askedPlace, progress: 1)
            let renderer = ImageRenderer(content: card.frame(width: board.frame.width, height: board.frame.height))
            renderer.scale = 2
            let image = try XCTUnwrap(renderer.cgImage)
            let data = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
            try data.write(to: URL(filePath: folder).appending(path: "click-\(name).png"))
        }
    }
}
