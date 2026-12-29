import WispCanvas
import WispCore
import WispDoor
import WispHandsCore
import WispVisuals
import XCTest
@testable import Wisp
@testable import WispPlayer

/// A task whose hands rest, because they talk to Wisp or have something small done in between. It neither acts nor is it over: what is there because of it stays,
/// and nobody else takes its place.
@MainActor
final class RestingTaskTests: DoorTogetherCase {
    private static let count = 14, end = "It is all there."
    private static let plot = "@board plot \"Closing in\" -1..3 -1..7 play\n@put f x^2 \"x^2\"\n@put h 0.01 \"h\"\n@put l 1+(f(1+h)-f(1))/h*(x-1)\n"
        + "Take two points on the curve.\n@move run h 1.5 slow\nNow one slides into the other.\nAnd that is the slope there.\n"
    private static let sentences = ["The button for that is up here.", "And this one brings it back."]
    private static let steps = (1 ... count).map { "@do type e1 \"Line \($0).\"\n" }.joined() + "@do done \"\(end)\""
    private static let marking = "@circle 100 100 80 40 \"Share\"\n\(sentences[0])\n@circle 600 500 80 40 \"Export\"\n\(sentences[1])\n" + steps

    private let hands = MailBehind(), card = SeenCard()
    private var lineCount: Int { hands.performed.count { $0.contains("Line ") } }

    private func opened(_ replies: String...) async throws -> AppState {
        StubAPI.script(replies.map { [$0.replacingOccurrences(of: "@do ", with: StepMark.ofThisLaunch.text + " ")] })
        let window = CGRect(x: 0, y: 0, width: 1512, height: 940)
        desk.withLock { $0 = [DeskWindow(number: 7, process: 100, frame: window, title: "Shop"), DeskWindow(number: 9, process: 200, frame: window, title: "Inbox")] }
        hands.slows = { if case .type = $0 { .milliseconds(120) } else { .zero } }
        let app = try await open(hands, hearing: "")
        app.drawings.motion.reducesMotion = { false }
        return app
    }

    /// With a board from before that moves.
    private func playing() async throws -> (AppState, StagePlayer) {
        // It looks once more after a key that was pressed in the app in front.
        let app = try await opened(Self.plot, "Sure.\n" + Self.steps, Self.steps, Self.steps)
        try await ask(app, "What is a slope?")
        let player = try XCTUnwrap(app.drawings.boards.last.flatMap { app.drawings.motion.player(for: $0.id) })
        player.attach(card)
        app.ask("Write it down")
        try await eventually("it writes") { self.lineCount >= 2 }
        app.drawings.playAgain(app.drawings.boards[0].id)
        XCTAssertTrue(player.show.isRunning)
        return (app, player)
    }

    private func goesOnToItsEnd(_ app: AppState, line: UInt = #line) async throws {
        try await eventually("it is done", within: 20) { app.phase == .idle && !app.isActing }
        XCTAssertTrue(app.lastReply.hasSuffix(Self.end), app.lastReply, line: line)
        XCTAssertNil(app.hands.log.note, line: line)
    }

    private func takesEscape(_ app: AppState) -> Bool {
        DrawingWindows.takesEscape(
            for: app.drawings.boards, isPointerOnBoard: true, isPanelTyping: false, isActing: app.drawings.isActing, isTalking: true, isMoving: app.drawings.motion.isMoving
        )
    }

    // MARK: - Escape

    func testEscapeIsForTheAppInFrontAlsoWhileItRests() async throws {
        let (app, player) = try await playing()
        app.beginListening()
        try await eventually("it listens") { app.phase == .listening }
        XCTAssertTrue(player.show.isHeld, "It moves on once they are done")
        XCTAssertFalse(takesEscape(app))
        app.abandonListening()
        XCTAssertTrue(player.show.isRunning)
        hands.slows = { if case .key = $0 { .milliseconds(400) } else { .milliseconds(120) } }
        app.ask("Press command T")
        try await eventually("it is pressed") { self.hands.performed.contains { $0.hasPrefix("key") } }
        XCTAssertFalse(takesEscape(app))
        try await eventually("the task goes on") { app.paused == nil }
        XCTAssertFalse(takesEscape(app), "The short command is over, and the task is not")
        try await goesOnToItsEnd(app)
        XCTAssertTrue(takesEscape(app))
        await app.shutdown()
    }

    /// All of it, whichever of them hears it first: the command, the task and what moves.
    func testEscapeTwiceEndsAllOfItInTheMiddleOfACommand() async throws {
        let (app, player) = try await playing()
        hands.slows = { _ in .seconds(5) }
        app.ask("Press command T")
        try await eventually("it is pressed") { self.hands.performed.contains { $0.hasPrefix("key") } }
        hands.watcher.hearsEscape()
        try await eventually("all of it is over") { app.phase == .idle && !app.isActing && app.paused == nil }
        XCTAssertFalse(player.isOpen)
        let lines = lineCount
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(lineCount, lines)
        XCTAssertEqual(app.notice, "Stopped. Part of it is done.")
        XCTAssertEqual(app.phase, .idle)
        await app.shutdown()
    }

    // MARK: - Somebody at the door

    /// Nothing says "busy" while the keys are down or a volume is turned, and whoever comes in then would end the task and what moves.
    func testAGuestStillHasToWait() async throws {
        let (app, player) = try await playing()
        app.beginListening()
        for isHeld in [true, false] {
            let answer = await call(.ask("Show them"))
            XCTAssertTrue(answer.hasFailed, "isHeld \(isHeld)")
            XCTAssertTrue(app.isActing && player.isOpen, "isHeld \(isHeld)")
            guard isHeld else { break }
            app.abandonListening()
            hands.slows = { if case .key = $0 { .seconds(1) } else { .milliseconds(120) } }
            app.ask("Press command T")
            try await eventually("it is pressed") { self.hands.performed.contains { $0.hasPrefix("key") } }
        }
        try await goesOnToItsEnd(app)
        XCTAssertFalse(try sent(StubAPI.questions.count - 1).prompt.contains("Show them"))
        await app.shutdown()
    }

    /// Claude Code's task, and what it shows to them. A tap ends neither, and nobody has to hear a word of it.
    func testATapLeavesAGuestsDrawingAndItsTaskAlone() async throws {
        let app = try await opened(Self.marking)
        let running = begin(.ask("Show them both buttons, and write it down"))
        try await eventually("the first mark, and it writes") { self.marks(app).first == "Share" && self.lineCount >= 1 }
        for _ in 1 ... 3 {
            let lines = lineCount
            app.beginListening()
            try await Task.sleep(for: .milliseconds(120))
            app.finishListening()
            XCTAssertNotNil(app.door.guest)
            try await eventually("it goes on") { self.lineCount > lines }
        }
        let answer = await running.value
        XCTAssertFalse(answer.hasFailed, answer.text)
        XCTAssertEqual(marks(app), ["Share", "Export"])
        XCTAssertEqual([lineCount, companion.drawn, heard.all.count], [Self.count, 2, 0])
        await app.shutdown()
    }

    // MARK: - What it waits for

    /// It needs their mouse and keyboard, and they write on. A board has nothing to do with that, and neither has what stands beside the ember.
    func testItStillSaysWhatItWaitsForBesideABoard() async throws {
        let hands = TwoApps(), waits = "I need your mouse and keyboard for a second."
        StubAPI.script([Self.plot, "Sure.\n@do key cmd+n\n@do done \"\(Self.end)\""].map { [$0.replacingOccurrences(of: "@do ", with: StepMark.ofThisLaunch.text + " ")] })
        let app = try await open(hands)
        app.drawings.motion.reducesMotion = { false }
        try await ask(app, "What is a slope?")
        let player = try XCTUnwrap(app.drawings.boards.last.flatMap { app.drawings.motion.player(for: $0.id) })
        player.attach(card)
        hands.needsHands(10_000)
        app.ask("Make a new message")
        try await eventually("Claude was asked about Mail") { StubAPI.questions.count == 2 }
        hands.personGoes(to: TwoApps.list)
        let writer = Task {
            while !Task.isCancelled {
                hands.personTypes()
                try await Task.sleep(for: .milliseconds(200))
            }
        }
        try await eventually("it says what it waits for", within: 8) { app.notice == waits }
        for (words, isDone) in [("Again", { player.isOpen }), ("Pause", { player.pausedAt != nil }), ("Slower", { player.isOpen && player.show.speed == .slow }), ("Close the board", { app.drawings.boards.isEmpty })] as [(String, @MainActor () -> Bool)] {
            app.ask(words)
            XCTAssertTrue(isDone(), words)
            try await eventually("the task goes on") { app.paused == nil }
            XCTAssertEqual(app.notice, waits, words)
            XCTAssertTrue(app.isWaitNoticeShown && app.isActing, words)
        }
        app.ask("Captions off")
        try await eventually("they are told") { app.notice == "Okay, no captions." }
        try await eventually("and then again what it waits for", within: 8) { app.notice == waits }
        writer.cancel()
        hands.needsHands(0)
        try await finish(app)
        XCTAssertTrue(app.lastReply.hasSuffix(Self.end), app.lastReply)
        XCTAssertEqual(hands.places, [TwoApps.inbox.pid], "In its own window")
        await app.shutdown()
    }

    // MARK: - Talking and working at once

    /// The voice waits while the keys are down, and what they look at stays. Behind it the next line is written as soon as they are up.
    func testATapPausesTheAnswerAndTheTaskGoesOn() async throws {
        voice = patient(0.8, canPause: true)
        let app = try await opened(Self.marking)
        app.ask("Where are both buttons? And write it down")
        try await eventually("the first mark, and it writes") { self.marks(app) == ["Share"] && self.lineCount >= 1 }
        for _ in 1 ... 5 {
            app.shortcuts.tapIsSpent()  // each is one tap, and not three in a row
            app.beginListening()
            let (said, shown) = (heard.all.count, marks(app))
            try await Task.sleep(for: .milliseconds(170))
            let lines = lineCount
            XCTAssertEqual(heard.all.count, said)
            XCTAssertEqual(marks(app), shown)
            app.finishListening()
            XCTAssertTrue(app.isActing)
            XCTAssertNil(app.paused)
            XCTAssertNil(app.notice)
            try await eventually("it goes on") { self.lineCount > lines }
        }
        try await eventually("the second mark") { self.marks(app) == ["Export"] }
        try await goesOnToItsEnd(app)
        XCTAssertEqual(heard.all, Self.sentences + [Self.end])
        XCTAssertEqual([companion.drawn, StubAPI.questions.count], [2, 1])
        await app.shutdown()
    }

    /// Longer than a tap, and nothing was said.
    func testAHoldPausesBoth() async throws {
        voice = patient(0.8, canPause: true)
        let app = try await opened(Self.marking)
        app.ask("Where are both buttons? And write it down")
        try await eventually("the first mark, and it writes") { self.marks(app) == ["Share"] && self.lineCount >= 1 }
        app.beginListening()
        try await Task.sleep(for: .milliseconds(500))
        let lines = lineCount
        try await Task.sleep(for: .milliseconds(1_200))
        XCTAssertEqual([lineCount, heard.all.count, marks(app).count], [lines, 1, 1])
        app.finishListening()
        try await eventually("the second mark") { self.marks(app) == ["Export"] }
        try await goesOnToItsEnd(app)
        XCTAssertEqual(heard.all, Self.sentences + [Self.end])
        await app.shutdown()
    }

    /// What is being said stands there all the time, and what Wisp shows by itself does not stand there twice.
    func testACaptionStaysThroughAHold() async throws {
        voice = patient(1.4, canPause: true)
        let app = try await opened("One line after the other.\n" + Self.steps)
        app.defaults.set(true, forKey: Switch.captions.rawValue)
        app.defaults.set(true, forKey: Switch.speakAnswers.rawValue)
        app.ask("Write it down")
        try await eventually("its caption, and it writes") { app.speaker.paper.slip?.isCaption == true && self.lineCount >= 1 }
        let slip = app.speaker.paper.slip
        app.beginListening()
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(app.speaker.paper.slip, slip)
        app.finishListening()
        try await eventually("nothing was said") { app.paused == nil && !app.isHeld }
        XCTAssertEqual(app.speaker.paper.slip, slip)
        app.ask("Captions off")
        XCTAssertTrue(app.isActing)
        try await eventually("they are told") { app.notice == "Okay, no captions." }
        try await eventually("it goes with the switch") { app.speaker.paper.slip == nil }
        try await goesOnToItsEnd(app)
        XCTAssertEqual(captioned, ["One line after the other."])
        await app.shutdown()
    }
}
