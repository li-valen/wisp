import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// What Claude gets when something was circled while asking, and what becomes of its answer.
@MainActor
final class TraceQuestionTests: TraceTestCase {
    private static let question = "Where do I find the chart button?"
    private let laptop = TwoDisplays.laptop.frame, monitor = TwoDisplays.monitor.frame

    /// What the request was before there were marks, built from the same parts.
    private func plainBody(_ app: AppState, _ question: String, board: String? = nil, history: [Exchange] = [], pointerOnMonitor: Bool = false) async throws -> Data {
        let point = pointerOnMonitor ? CGPoint(x: monitor.midX, y: monitor.midY) : CGPoint(x: 700, y: 500)
        let screens = try await Camera(
            find: { TwoDisplays.shots() }, displayFrames: { TwoDisplays.all.map(\.frame) }, pointer: { point }
        ).capture()
        return try XCTUnwrap(ClaudeRequestBuilder.urlRequest(
            apiKey: "sk-ant-test", model: .standard, system: VoicePrompt.system(isDrawing: true), history: history,
            images: screens.map(\.image), prompt: [board, question].compactMap { $0 }.joined(separator: "\n\n")
        ).httpBody)
    }

    func testWithoutAMarkTheRequestIsTheSameByteForByte() async throws {
        let quiet = ScriptedPointer.still(at: CGPoint(x: 700, y: 500))
        let moving = ScriptedPointer([
            .to(CGPoint(x: 1200, y: 800), from: CGPoint(x: 200, y: 200)), .to(CGPoint(x: 700, y: 500), from: CGPoint(x: 1200, y: 800)),
        ])
        for pointer in [quiet, moving] {
            let app = try app(pointer)
            try await askAloud(app, pointer)
            var expected = try await plainBody(app, Self.question)
            XCTAssertEqual(try body(StubAPI.questions.last), expected)

            // Typed, with a history and an open board.
            let board = try Self.draw("@board flow \"Steps\"\n@node a \"One\" start\n@node b \"Two\"\n@edge a b", on: app.drawings)
            app.ask("And after this?")
            try await eventually("it was answered") { app.phase == .idle && StubAPI.questions.count % 2 == 0 }
            expected = try await plainBody(
                app, "And after this?", board: BoardText.note(for: board.board), history: [Exchange(user: Self.question, assistant: "From the API.")]
            )
            XCTAssertEqual(try body(StubAPI.questions.last), expected)
            await app.shutdown()
        }
        XCTAssertEqual(requested.parts, [])
    }

    func testTwoMarksOnTheSecondDisplayAreNamedInTheirOrder() async throws {
        let first = CGRect(x: 3200, y: 500, width: 160, height: 120), second = CGRect(x: 1900, y: 100, width: 320, height: 90)
        let pointer = ScriptedPointer([
            .around(first), .to(CGPoint(x: second.midX, y: second.maxY), from: CGPoint(x: first.midX, y: first.maxY)),
            .rest(at: CGPoint(x: second.midX, y: second.maxY), seconds: 0.35), .around(second),
            .to(CGPoint(x: 300, y: 300), from: CGPoint(x: second.midX, y: second.maxY)),  // and back to the laptop
        ])
        StubAPI.answer = ["@circle 800 450 100 50 \"That one\" s2\nIt is this one."]
        let app = try app(pointer)
        try await askAloud(app, pointer) { XCTAssertTrue(app.trail.hasMarks) }

        let blocks = try sent()
        XCTAssertEqual(blocks.count, 9, "Two screens and two close-ups, each with its label, and the question")
        let texts = try texts()
        XCTAssertTrue(texts[0].hasPrefix("Screen 1 of 2, with the mouse pointer on it: 1600 x"), texts[0])
        XCTAssertTrue(texts[1].hasPrefix("Screen 2 of 2: 1600 x 900"), texts[1])
        for number in [1, 2] {
            XCTAssertTrue(texts[number + 1].hasPrefix("Close-up of mark \(number). Draw lines still use the pixels of the whole picture"), texts[number + 1])
        }
        let prompt = try XCTUnwrap(texts.last)
        // The recognizer adds the question mark, and is not waited for after a long hold.
        XCTAssertTrue(prompt.contains("\n\n" + Self.question.dropLast()), prompt)
        let lines = prompt.components(separatedBy: "\n")
        XCTAssertEqual(lines[0], "While asking, the person marked with the pointer, in this order:")
        for (line, area) in zip(lines[1 ... 2], [first, second]) {
            XCTAssertTrue(line.hasSuffix(" on screen 2"), line)
            let numbers = line.dropFirst(3).split(separator: " ").prefix(4).compactMap { Double($0) }
            let scale = 1600 / monitor.width
            let expected = [area.minX - monitor.minX, monitor.maxY - area.maxY, area.width, area.height].map { Double($0 * scale) }
            // The pointer is read 60 times a second, so the outermost point of a loop can be a little off.
            for (number, right) in zip(numbers, expected) { XCTAssertEqual(number, right, accuracy: 1.5, line) }
        }
        XCTAssertTrue(lines[3].contains("\"This\", \"that\" and \"here\" probably mean these places, if that fits the question."), lines[3])

        // Half across and half down the picture of the monitor.
        let mark = try XCTUnwrap(places.first)
        XCTAssertEqual(mark.x, monitor.minX + 850 * 1.6, accuracy: 1)
        XCTAssertEqual(mark.y, monitor.maxY - 475 * 1.6, accuracy: 1)
        XCTAssertEqual(app.drawings.screens.map(\.marks.count), [0, 1])
        await app.shutdown()
    }

    func testCloseUpsAreSharpAndShowALittleAround() async throws {
        let icon = CGRect(x: 600, y: 400, width: 60, height: 50)
        let pointer = ScriptedPointer([.around(icon)])
        let app = try app(pointer)
        try await askAloud(app, pointer)
        let part = try XCTUnwrap(requested.parts.first)
        for (side, right) in zip([part.minX, part.minY, part.width, part.height], [576, laptop.maxY - 474, 108, 98]) {
            XCTAssertEqual(side, right, accuracy: 1.5)
        }
        let label = try texts()[2]
        XCTAssertTrue(label.hasSuffix(": \(Int((part.width * 2).rounded())) x \(Int((part.height * 2).rounded())) pixels") || label.contains(": 2"), label)
        await app.shutdown()
    }

    // MARK: Boards

    private static let flow = """
    @board flow "Logging in"
    @node a "You sign in" start
    @node b "Hash matches?" decision
    @edge a b
    @node c "You are in" result
    @edge b c "yes"
    """
    private static let math = """
    @board math "Sums stay in the kernel"
    @math "T(u + v) = T(u) + T(v)" "$T$ is linear"
    @math "= 0 + 0" "both in $\\ker T$"
    @math "= 0"
    """
    private static let diagram = """
    @board diagram "Isomorphism"
    @obj g 1 1 "G"
    @obj h 1 2 "H"
    @map g h "\\varphi"
    @obj q 2 1 "G/K"
    @map g q "\\pi" epi
    """

    func testAMarkOnABoardNamesWhatIsInsideAndNoPlaceOnTheScreen() async throws {
        let cases: [(lines: String, circled: (OpenBoard) throws -> CGRect, words: String)] = [
            (Self.flow, { try $0.loop(around: "b") }, "on the board \"Logging in\": node b \"Hash matches?\""),
            (Self.math, { try $0.loop(around: "3") }, "on the board \"Sums stay in the kernel\": line 3 \"= 0\""),
            (Self.diagram, { try $0.loop(around: "g", "q") }, "on the board \"Isomorphism\": object g \"G\" and object q \"G/K\""),
        ]
        for (lines, circled, words) in cases {
            let pointer = ScriptedPointer([.around(try circled(Self.draw(lines)))])
            let app = try app(pointer)
            let board = try Self.draw(lines, on: app.drawings)
            try await askAloud(app, pointer)
            let prompt = try XCTUnwrap(texts().last)
            XCTAssertTrue(prompt.hasPrefix(BoardText.note(for: board.board)), prompt)
            let note = "While asking, the person marked with the pointer, in this order:\n1. \(words)\n\"This\""
            XCTAssertTrue(prompt.contains("\n\n" + note), prompt)
            XCTAssertFalse(prompt.contains("screen"), prompt)
            XCTAssertEqual(try sent().count, 5, "No close-up of the app below")
            await app.shutdown()
        }
        XCTAssertEqual(requested.parts, [])
    }

    func testTheCircledBoardIsTheSubjectAndNotTheNewestOne() async throws {
        let (first, second) = ("@board flow \"Old one\"\n@node a \"First\" start", "@board flow \"New one\"\n@node z \"Last\" start")
        let paper = try Self.draw(first).paperFrame
        let empty = CGRect(x: paper.maxX - 90, y: paper.minY + 12, width: 70, height: 50)  // the lower right corner
        let pointer = ScriptedPointer([.around(empty)])
        let app = try app(pointer)
        try Self.draw(first, on: app.drawings)
        try Self.draw(second, on: app.drawings)
        XCTAssertEqual(app.drawings.boards.map(\.board.title), ["Old one", "New one"])
        StubAPI.answer = ["@node b \"Added\"\n@edge a b\nThere."]
        try await askAloud(app, pointer)
        let prompt = try XCTUnwrap(texts().last)
        XCTAssertTrue(prompt.hasPrefix("The board that is open now, as draw lines:\n@board flow \"Old one\""), prompt)
        XCTAssertTrue(prompt.contains("1. all of the board \"Old one\""), prompt)
        XCTAssertEqual(app.drawings.boards.map(\.board.ink.nodes.count), [2, 1], "The answer changes the board that was circled")
        await app.shutdown()
    }

    // MARK: Giving up

    func testGivingUpDropsTheTrailAndSendsNothing() async throws {
        let icon = CGRect(x: 600, y: 400, width: 60, height: 60)
        let ways: [(String, Double, (AppState) -> Void)] = [
            ("too early", 0.3, { $0.finishListening() }), ("another key or Escape", 0.8, { $0.abandonListening() }), ("cancelled", 0.8, { $0.cancel() }),
        ]
        for (name, seconds, giveUp) in ways {
            let pointer = ScriptedPointer([.around(icon, seconds: 0.25), .around(icon, seconds: 0.3)])
            let app = try app(pointer)
            pointer.start()
            app.beginListening()
            try await Task.sleep(for: .seconds(seconds))
            if seconds > 0.35 { XCTAssertTrue(app.trail.hasMarks, name) }
            giveUp(app)
            XCTAssertEqual(app.trail.marks, [], name)
            XCTAssertFalse(app.trail.isFollowing, name)
            let reads = pointer.reads
            app.finishListening()  // the keys come up later
            try await Task.sleep(for: .milliseconds(300))
            XCTAssertEqual(pointer.reads, reads, "Nobody looks any more")
            XCTAssertEqual(StubAPI.questions.count, 0, name)
            XCTAssertEqual(app.phase, .idle, name)
            await app.shutdown()
        }
        XCTAssertEqual(requested.parts, [])
    }

    func testTheMarkStaysUntilTheAnswerBegins() async throws {
        let pointer = ScriptedPointer([.around(CGRect(x: 600, y: 400, width: 90, height: 80))])
        let app = try app(pointer)
        // Many pieces, because a URLSession holds back the first few hundred bytes.
        StubAPI.answer = ["@point 10 10 \"Here\"\n"] + Array(repeating: "and ", count: 60) + ["so on."]
        StubAPI.pace = 0.02
        var seen: Set<Int> = []
        pointer.start()
        app.beginListening()
        try await Task.sleep(for: .seconds(1))
        app.finishListening()
        while app.phase == .thinking, !app.drawings.hasPointed {
            seen.insert(app.trail.marks.count)
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertEqual(seen, [1])
        XCTAssertEqual(app.trail.marks, [], "The answer draws, and has not said a word yet")
        XCTAssertEqual(app.phase, .thinking)
        app.cancel()
        await app.shutdown()
    }

    func testAFailedCloseUpLeavesTheNote() async throws {
        let pointer = ScriptedPointer([.around(CGRect(x: 600, y: 400, width: 90, height: 80))])
        let broken = TwoDisplays.shots().map { shot in
            Shot(displayFrame: shot.displayFrame, hidesWisp: true, take: shot.take) { _ in throw ScreenCaptureError.captureFailed("x") }
        }
        let app = try app(pointer, shots: { broken })
        try await askAloud(app, pointer)
        XCTAssertEqual(try sent().count, 5)
        let prompt = try XCTUnwrap(texts().last)
        XCTAssertTrue(prompt.contains(" on screen 1\n"), prompt)
        XCTAssertFalse(prompt.contains("Close-ups"), prompt)
        await app.shutdown()
    }
}
