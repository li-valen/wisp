import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Something is said to a task that works behind their window. What goes along depends on whether the words can be about what they see.
@MainActor
final class MeanwhileSeenTests: TogetherTestCase {
    private static let seen = "Screen 1 as they saw it when they said that"
    private static let writing = "Sure.\n" + (1 ... 20).map { "@do type \"Line \($0).\"\n" }.joined() + "@do done \"There.\""

    private let hands = MailBehind()

    /// It has looked once and works behind their window by now.
    private func working(_ hands: NotedHands, hearing words: String? = nil, isHeardLate: Bool = false, after lines: String? = nil, then more: String...) async throws -> AppState {
        StubAPI.reset()
        let window = CGRect(x: 0, y: 0, width: 1512, height: 940)
        desk.withLock { $0 = [DeskWindow(number: 7, process: 100, frame: window, title: "Shop"), DeskWindow(number: 9, process: 200, frame: window, title: "Inbox")] }
        hands.slows = { if case .type = $0 { .milliseconds(120) } else { .zero } }
        StubAPI.script(([lines].compactMap { $0 } + ["@do key cmd+n\n", Self.writing] + more).map { [$0.replacingOccurrences(of: "@do ", with: StepMark.ofThisLaunch.text + " ")] })
        let app = try await wisp(hands, hearing: words, isHeardLate: isHeardLate), before = hands.performed.count
        if lines != nil { try await ask(app, "What is that?") }
        app.ask("Write it down")
        try await eventually("it writes") { app.isActing && hands.performed.count >= before + 3 }
        return app
    }

    private func newest() throws -> Sent { try sent(StubAPI.questions.count - 1) }

    func testTheirScreenOnlyComesAlongIfTheyMayMeanIt() async throws {
        for (words, isSent) in [("What does this mean?", true), ("Use Tuesday instead", false)] {
            let app = try await working(hands, then: "@do done \"Okay.\""), before = StubAPI.questions.count
            app.ask(words)
            try await eventually("Claude has it") { StubAPI.questions.count == before + 1 }
            let sent = try newest()
            XCTAssertEqual(sent.labels.contains { $0.hasPrefix(Self.seen) }, isSent, "\(words): \(sent.labels)")
            XCTAssertEqual(sent.prompt.contains("The last picture is their own screen"), isSent, words)
            if isSent { XCTAssertEqual(sent.labels.last?.hasPrefix(Self.seen), true) }
            XCTAssertTrue(sent.prompt.contains(AppState.noteForBehind), "What they want to know goes on a board")
            try await finish(app)
            await app.shutdown()
        }
    }

    /// What it works in is in front, so the next look shows it anyway.
    func testInFrontNothingMoreIsSent() async throws {
        let front = NotedHands(), app = try await working(front, then: "@do done \"Okay.\"")
        app.ask("What does this mean?")
        try await eventually("Claude has it") { StubAPI.questions.count == 3 }
        XCTAssertFalse(try newest().labels.contains { $0.hasPrefix(Self.seen) })
        try await finish(app)
        await app.shutdown()
    }

    /// The pointer is on it, and no picture shows Wisp's own windows.
    func testTheBoardThatTheyMeanGoesAlongAndStays() async throws {
        let app = try await working(hands, after: "@board flow \"Login\"\n@node a \"You sign in\" start\nLike that.\n", then: "@do done \"Okay.\"")
        let board = try XCTUnwrap(app.drawings.boards.first)
        pointer = CGPoint(x: board.frame.midX, y: board.frame.midY)
        app.ask("What does this one say?")
        try await eventually("Claude has it") { StubAPI.questions.count == 4 }
        let sent = try newest()
        XCTAssertTrue(sent.prompt.contains("They mean this board of yours."), sent.prompt)
        XCTAssertTrue(sent.prompt.contains("You sign in"))
        XCTAssertFalse(sent.labels.contains { $0.hasPrefix(Self.seen) })
        try await finish(app)
        XCTAssertEqual(app.drawings.boards.map(\.id), [board.id])
        await app.shutdown()
    }

    /// Their words stand beside the ember until the next word of Claude's, so they see that they were understood.
    func testTheirWordsAreShown() async throws {
        let app = try await working(hands, hearing: "Use Tuesday instead", then: "Okay, Tuesday.\n@do done \"It is on Tuesday.\"")
        var shown: [String] = []
        let watching = app.speaker.paper.$slip.compactMap { $0 }.filter(\.isQuestion).sink { shown += [$0.text.words] }
        app.beginListening()
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(StubAPI.questions.count, 2, "Nothing goes out early")
        StubAPI.pace = 1.2
        app.finishListening()
        try await eventually("they are there") { shown.contains { $0.contains("Tuesday") } }
        XCTAssertEqual(app.hands.log.said, "Use Tuesday instead")
        try await finish(app)
        XCTAssertNil(app.stoppedLog)
        watching.cancel()
        await app.shutdown()
    }

    /// A connection that remembers nothing gets the words again with every look.
    func testTheyStayInTheTalkWithAKey() async throws {
        let app = try await working(hands, then: "@do type \"Tuesday\"\n", "@do done \"It is on Tuesday.\"")
        app.ask("Use Tuesday instead")
        try await eventually("two looks later") { StubAPI.questions.count == 4 }
        let sent = try newest()
        XCTAssertFalse(sent.prompt.contains("Use Tuesday instead"))
        XCTAssertEqual(sent.earlier.count { $0.contains("They have just said: \"Use Tuesday instead\"") }, 1)
        try await finish(app)
        await app.shutdown()
    }
}
