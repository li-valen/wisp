import WispCanvas
import WispCore
import WispHandsCore
import WispVisuals
import XCTest
@testable import Wisp
@testable import WispPlayer

/// Wisp works in one window and has drawn something in front of another. Whatever they say about the drawing is done, and the task goes on: with its slip, its
/// window and what it waits for.
@MainActor
final class DrawnBesideTaskTests: DoorTogetherCase {
    private static let count = 14, end = "It is all there."
    private static let plot = "@board plot \"Closing in\" -1..3 -1..7 play\n@put f x^2 \"x^2\"\n@put h 0.01 \"h\"\n@put l 1+(f(1+h)-f(1))/h*(x-1)\n"
        + "Take two points on the curve.\n@move run h 1.5 slow\nNow one slides into the other.\nAnd that is the slope there.\n"
    private static let still = "@board plot \"Waves\" -3..3 -2..2\n@put f sin(x) \"f\"\nIt goes up and down.\n"
    private static let steps = "Sure.\n" + (1 ... count).map { "@do type e1 \"Line \($0).\"\n" }.joined() + "@do done \"\(end)\""
    private static let sentences = ["The button for that is up here.", "And this one brings it back."]
    /// Two marks with their sentences, and then something to do.
    private static let marking = "@circle 100 100 80 40 \"Share\"\n\(sentences[0])\n@circle 600 500 80 40 \"Export\"\n\(sentences[1])\n" + steps

    private let hands = MailBehind(), card = SeenCard()

    /// How many lines there are by now.
    private var lineCount: Int { hands.performed.count { $0.contains("Line ") } }
    private var before = 0

    /// - Parameter isHeardLate: The words only come after the release, but for those that a test hands on itself.
    private func opened(_ replies: [String], hearing words: String? = nil, isHeardLate: Bool = false) async throws -> AppState {
        StubAPI.reset()
        companion.forget()
        StubAPI.script(replies.map { [$0.replacingOccurrences(of: "@do ", with: StepMark.ofThisLaunch.text + " ")] })
        let window = CGRect(x: 0, y: 0, width: 1512, height: 940)
        desk.withLock { $0 = [DeskWindow(number: 7, process: 100, frame: window, title: "Shop"), DeskWindow(number: 9, process: 200, frame: window, title: "Inbox")] }
        hands.slows = { if case .type = $0 { .milliseconds(120) } else { .zero } }
        before = lineCount
        let app = isHeardLate ? try await wisp(hands, hearing: words, isHeardLate: true, isSilent: true) : try await open(hands, hearing: words)
        app.drawings.motion.reducesMotion = { false }
        app.instant.knob = SoundKnob(level: { SoundLevel(volume: 0.5, isMuted: false) }, turn: { _ in true })
        for key in [Switch.captions.rawValue, Switch.speakAnswers.rawValue] { app.defaults.set(true, forKey: key) }
        return app
    }

    /// Something was drawn before, and now Wisp writes one line after the other.
    private func working(after lines: String, isForGuest: Bool = false, hearing words: String? = nil, isHeardLate: Bool = false, then more: [String] = []) async throws -> AppState {
        let app = try await opened([lines, Self.steps] + more, hearing: words, isHeardLate: isHeardLate)
        if isForGuest { try await guest(app, "Show them") } else { try await ask(app, "What is that?") }
        app.ask("Write it down")
        try await eventually("it writes") { app.isActing && self.lineCount >= self.before + 2 }
        return app
    }

    /// Returns while the first mark is there, the second still waits and Wisp works.
    private func marked(hearing words: String? = nil, after lines: String? = nil, then more: [String] = []) async throws -> AppState {
        voice = patient(1.6, canPause: true)
        let app = try await opened([lines, Self.marking].compactMap { $0 } + more, hearing: words)
        if lines != nil { try await ask(app, "What is that?") }
        app.ask("Where are both buttons? And write it down")
        try await eventually("the first mark, and it writes") { self.marks(app) == ["Share"] && app.isActing && self.lineCount >= self.before + 1 }
        XCTAssertEqual(app.drawings.screens.flatMap(\.waiting).count, 1)
        return app
    }

    private func player(_ app: AppState) throws -> StagePlayer {
        let player = try XCTUnwrap(app.drawings.boards.last.flatMap { app.drawings.motion.player(for: $0.id) })
        player.attach(card)
        return player
    }

    private func say(_ words: String, to app: AppState, isTyped: Bool) async throws {
        if isTyped { return app.ask(words) }
        app.beginListening()
        try await Task.sleep(for: .milliseconds(500))
        app.finishListening()
    }

    private func goesOn(_ app: AppState, _ what: String, line: UInt = #line) async throws {
        try await eventually("the task goes on, \(what)") { app.paused == nil && app.replyTask != nil }
        XCTAssertTrue(app.isActing, what, line: line)
    }

    /// - Parameter questions: How many Claude has got. Nil if something was done in the app in front, because then it looks once more.
    private func goesOnToItsEnd(_ app: AppState, _ what: String, questions: Int? = 2, line: UInt = #line) async throws {
        try await goesOn(app, what, line: line)
        try await isDone(app, what, questions: questions, line: line)
    }

    private func isDone(_ app: AppState, _ what: String, questions: Int?, line: UInt = #line) async throws {
        try await eventually("it is done, \(what)", within: 20) { app.phase == .idle && !app.isActing }
        XCTAssertTrue(app.lastReply.hasSuffix(Self.end), "\(what): \(app.lastReply)", line: line)
        XCTAssertNil(app.hands.log.note, "Claude hears of nothing that has ended it, \(what)", line: line)
        guard let questions else { return }
        XCTAssertEqual(lineCount - before, Self.count, what, line: line)
        XCTAssertEqual(StubAPI.questions.count, questions, what, line: line)
        XCTAssertEqual(hands.doneForThem, [], "Its window is as it was, \(what)", line: line)
    }

    // MARK: - A board that moves

    func testABoardIsPlayedAndHeldBesideATask() async throws {
        let done: [(String, isRunning: Bool, @MainActor (StagePlayer) -> Bool)] = [
            ("Pause", true, { $0.pausedAt != nil }), ("Slower", true, { $0.show.speed == .slow && $0.isOpen }), ("Again", false, \.isOpen), ("Animate it", false, \.isOpen),
            ("Play it again", false, \.isOpen),
        ]
        for isForGuest in [false, true] {
            for (words, isRunning, isDone) in done {
                let app = try await working(after: Self.plot, isForGuest: isForGuest, hearing: words), player = try player(app)
                if isRunning { app.drawings.playAgain(app.drawings.boards[0].id) }
                XCTAssertEqual(player.isOpen, isRunning)
                try await say(words, to: app, isTyped: isForGuest)
                try await eventually("“\(words)” was done") { isDone(player) }
                XCTAssertEqual(app.drawings.boards.count, 1)
                if words == "Pause" { XCTAssertNil(app.notice, "They see that it stands still") }
                try await goesOnToItsEnd(app, words)
                if words == "Pause" { XCTAssertNotNil(player.pausedAt, "It stays so") }
                await app.shutdown()
            }
        }
    }

    /// Nothing of the task's is about a board, so that is as it was.
    func testWhatIsNotAboutTheBoardLeavesItMoving() async throws {
        for (words, news) in [("Volume 40", "Volume 40%"), ("Captions off", "Okay, no captions.")] {
            let app = try await working(after: Self.plot, hearing: words), player = try player(app)
            app.drawings.playAgain(app.drawings.boards[0].id)
            try await say(words, to: app, isTyped: false)
            try await eventually("“\(words)” was done") { app.notice == news }
            try await eventually("it moves on") { player.show.isRunning }
            XCTAssertFalse(heard.all.contains(news), "Nobody speaks in the middle")
            try await goesOnToItsEnd(app, words)
            await app.shutdown()
        }
    }

    func testTheBoardGoesAndTheTaskStays() async throws {
        for (words, isForGuest) in [("Close the board", false), ("Clear that", false), ("Close all boards", true), ("Clear that", true)] {
            let app = try await working(after: Self.plot, isForGuest: isForGuest, hearing: words), player = try player(app)
            app.drawings.playAgain(app.drawings.boards[0].id)
            try await say(words, to: app, isTyped: !isForGuest)
            try await eventually("“\(words)” was done") { app.drawings.boards.isEmpty }
            XCTAssertFalse(player.isOpen)
            try await goesOnToItsEnd(app, words)
            await app.shutdown()
        }
    }

    /// The steps of the task are nothing that they have asked for a moment ago. A scroll is.
    func testAgainIsTheScrollOrTheBoardWhicheverCameLast() async throws {
        let app = try await working(after: Self.plot, then: Array(repeating: Self.steps, count: 12)), player = try player(app)
        app.ask("Scroll down")
        try await eventually("it scrolled") { self.hands.doneForThem == [.scroll] && app.paused == nil }
        app.ask("Again")
        try await eventually("and once more") { self.hands.doneForThem == [.scroll, .scroll] && app.paused == nil }
        XCTAssertFalse(player.isOpen)
        for words in ["Slower", "Animate it", "Pause"] {
            let scrolls = hands.doneForThem.count
            app.ask("Scroll down")
            try await eventually("it scrolled") { self.hands.doneForThem.count == scrolls + 1 && app.paused == nil }
            if words == "Pause" { app.drawings.playAgain(app.drawings.boards[0].id) }
            app.ask(words)
            XCTAssertTrue(player.isOpen, words)
            try await eventually("the task goes on") { app.paused == nil }
            app.drawings.motion.quiet()
            let lines = lineCount
            try await eventually("a step came in between") { self.lineCount > lines }
            app.ask("Again")
            XCTAssertTrue(player.isOpen, words)
            try await eventually("the task goes on") { app.paused == nil }
            app.drawings.motion.quiet()
        }
        try await goesOnToItsEnd(app, "again", questions: nil)
        XCTAssertEqual(hands.doneForThem, Array(repeating: .scroll, count: 5))
        await app.shutdown()
    }

    /// The one that moves is meant, also if another one came after it.
    func testSlowerIsAboutTheOneThatMoves() async throws {
        let app = try await working(after: Self.plot + Self.plot.replacingOccurrences(of: "Closing in", with: "And again")), last = try player(app)
        XCTAssertEqual(app.drawings.boards.count, 2)
        let first = try XCTUnwrap(app.drawings.motion.player(for: app.drawings.boards[0].id)), card = SeenCard()
        first.attach(card)
        app.drawings.playAgain(app.drawings.boards[0].id)
        let lines = lineCount
        try await eventually("a step came in between") { self.lineCount > lines }
        app.ask("Slower")
        XCTAssertEqual([first.show.speed, last.show.speed], [.slow, .usual])
        XCTAssertTrue(first.isOpen && !last.isOpen)
        try await goesOnToItsEnd(app, "slower")
        await app.shutdown()
    }

    func testAPlaneOfWispsMovesOnceMore() async throws {
        let app = try await working(after: "@board plane \"Plane\"\n@vector 1 2 \"v\"\n@matrix 2 1 1 3\nIt leans over.\n", hearing: "Again")
        try await eventually("it rests") { app.drawings.boards.last?.isAtRest == true }
        try await say("Again", to: app, isTyped: false)
        try await eventually("it moves") { app.drawings.boards.last?.isAtRest == false }
        try await goesOnToItsEnd(app, "again")
        await app.shutdown()
    }

    /// Nobody has said how it moves, so Claude is asked, and not in the middle of the task's own talk.
    func testAStillPictureGetsItsStepsBesideATask() async throws {
        let app = try await working(after: Self.still, then: ["@move trace f \"From left to right\"\n"]), player = try player(app)
        app.ask("Animate it")
        try await eventually("Claude was asked how") { StubAPI.questions.count == 3 }
        XCTAssertEqual(try sent(2).earlier, [])
        try await eventually("it moves") { player.isOpen }
        try await goesOnToItsEnd(app, "animate it", questions: 3)
        await app.shutdown()
    }

    /// With the plan, the process of the task has its pictures and takes one question at a time.
    func testTheStepsOfAPictureAreAskedOfAnotherProcess() async throws {
        let app = try await opened([Self.still])
        try await ask(app, "What is that?")
        _ = try player(app)
        app.connector.choose(.plan)
        try setMode("say", to: Self.steps.replacingOccurrences(of: "@do ", with: StepMark.ofThisLaunch.text + " "))
        hands.slows = { if case .type = $0 { .milliseconds(200) } else { .zero } }
        app.ask("Write it down")
        try await eventually("it writes") { app.isActing && self.lineCount >= 2 }
        app.ask("Animate it")
        try await eventually("Claude was asked how") { try self.turns().count == 2 }
        let processes = try turns().map(\.pid)
        XCTAssertNotEqual(processes[0], processes[1])
        try await eventually("nobody needs that one any more") { !self.isAlive(processes[1]) }
        try await goesOn(app, "animate it")
        try await isDone(app, "animate it", questions: nil)
        XCTAssertEqual(lineCount, Self.count)
        await app.shutdown()
    }

    // MARK: - Marks that wait for their words

    func testWhatWaitsForItsWordsStillComes() async throws {
        let left: [(String, isTyped: Bool, [String])] = [
            ("Volume 40", false, ["Export"]), ("Captions off", false, ["Export"]), ("Close the board", true, ["Export"]), ("Clear that", false, ["Export"]),
            ("Clear the Share ring", true, ["Export"]), ("Keep that there", true, ["Share", "Export"]), ("Clear the marks", false, []),
        ]
        for (words, isTyped, labels) in left {
            let app = try await marked(hearing: words, after: words == "Close the board" ? Self.still : nil, then: ["The red one."])
            try await say(words, to: app, isTyped: isTyped)
            try await goesOn(app, words)
            if words.hasPrefix("Clear") { try await eventually("“\(words)” was done") { self.marks(app) == [] } }
            if words == "Close the board" { XCTAssertEqual(app.drawings.boards.count, 0) }
            try await eventually("all of it was said, \(words)") { self.heard.all.last == Self.end }
            XCTAssertEqual(marks(app), labels, words)
            XCTAssertEqual(companion.drawn, labels.isEmpty ? 1 : 2, words)
            try await isDone(app, words, questions: words == "Close the board" ? 2 : 1)
            try await ask(app, "Which one is it?")
            XCTAssertEqual(marks(app), words == "Keep that there" ? ["Share"] : [], "The next question takes the others, \(words)")
            await app.shutdown()
        }
    }

    // MARK: - Undo that

    /// What was done last for them is what they mean, and not what Wisp does behind their window.
    func testUndoThatIsAboutWhatWasDoneBesideIt() async throws {
        let app = try await working(after: Self.plot, then: [Self.steps, Self.steps, Self.steps]), player = try player(app)
        app.ask("Type hello there")
        try await eventually("it was typed") { self.hands.doneForThem == [.letters] && app.paused == nil }
        app.ask("Undo that")
        try await eventually("the key was pressed") { self.hands.doneForThem == [.letters, .shortcut] && app.paused == nil }
        app.ask("Slower")
        XCTAssertTrue(player.isOpen)
        try await eventually("the task goes on") { app.paused == nil }
        app.ask("Undo that")
        try await eventually("no key takes that back") { app.notice == AppState.wordsForNothingToUndo }
        try await goesOnToItsEnd(app, "undo that", questions: nil)
        XCTAssertEqual(hands.doneForThem, [.letters, .shortcut])
        await app.shutdown()
    }

    // MARK: - What ends it

    /// Nobody can tell the two apart, and whoever says it wants quiet. The board stands where it was.
    func testStopItIsAboutBoth() async throws {
        for words in ["Stop it", "Freeze"] {
            let app = try await working(after: Self.plot, hearing: words), player = try player(app)
            app.drawings.playAgain(app.drawings.boards[0].id)
            try await say(words, to: app, isTyped: false)
            try await eventually("both are over") { app.phase == .idle && !app.isActing }
            XCTAssertNotNil(player.pausedAt, words)
            XCTAssertEqual(app.notice, "Stopped. Part of it is done.", words)
            XCTAssertEqual(StubAPI.questions.count, 2, words)
            await app.shutdown()
        }
    }

    /// With nothing that moves it is said to the task.
    func testPauseWithoutABoardStopsTheTask() async throws {
        let app = try await working(after: "It is that.", hearing: "Pause")
        try await say("Pause", to: app, isTyped: false)
        try await eventually("it is over") { app.phase == .idle && !app.isActing }
        XCTAssertEqual(app.notice, "Stopped. Part of it is done.")
        XCTAssertEqual(StubAPI.questions.count, 2, "Claude has nothing to say about it")
        await app.shutdown()
    }

    /// "Stop" is the first word of it, and the recognizer hands on one word after the other.
    func testStopTheAnimationIsNoStopForTheTask() async throws {
        let app = try await working(after: Self.plot, hearing: "Stop the animation", isHeardLate: true), player = try player(app)
        app.drawings.playAgain(app.drawings.boards[0].id)
        app.beginListening()
        try await eventually("it listens") { app.phase == .listening }
        app.hear("Stop", isReleased: false)
        try await Task.sleep(for: .milliseconds(300))
        app.hear("Stop the animation", isReleased: false)
        XCTAssertTrue(app.isActing)
        app.finishListening()
        try await eventually("it stands still") { player.pausedAt != nil }
        try await goesOnToItsEnd(app, "stop the animation")
        await app.shutdown()
    }
}
