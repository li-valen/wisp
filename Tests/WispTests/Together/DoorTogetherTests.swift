import os
import WispCanvas
import WispCore
import WispDoor
import WispHandsCore
import XCTest
@testable import Wisp

/// What a guest leaves alone of what the other parts keep for the person: the memory, the line about cost, marks, "undo that" and the last answer.
@MainActor
final class DoorTogetherTests: DoorTogetherCase {
    private let hands = NotedHands()

    // MARK: - The memory

    private func keep(_ fact: String, in app: AppState) async throws {
        let said = heard.all.count
        app.ask(fact)
        try await eventually("it was kept") { self.heard.all.count > said && app.phase == .idle }
    }

    func testAGuestHearsNothingOfWhatIsRemembered() async throws {
        front = Self.mail
        let app = try await open(hands)
        for fact in ["Remember that I use Arc", "Remember that in Mail I sign with Best, Sam"] { try await keep(fact, in: app) }
        answer("Owls.", "Sure.\n@do key cmd+n\n", "@do done \"There.\"", "Here.")
        try await guest(app, "What is on the screen?")
        try await guest(app, "Make a new message")
        for index in 0 ..< 3 {
            let sent = try sent(index)
            for fact in ["Arc", "Best, Sam"] { XCTAssertFalse(sent.system.contains(fact) || sent.prompt.contains(fact), "\(index): \(fact)") }
        }
        try await ask(app, "Write to Anna")
        let own = try sent(3)
        XCTAssertTrue(own.system.contains("Arc"))
        XCTAssertTrue(own.prompt.contains("Best, Sam"))
        await app.shutdown()
    }

    func testAGuestChangesNothingInTheMemory() async throws {
        let app = try await open(hands)
        try await keep("Remember that I use Arc", in: app)
        answer("I can't.", "I can't.", "I can't.")
        for words in ["Remember that I like owls", "forget everything about me", "undo that"] {
            let end = try await guest(app, words)
            XCTAssertEqual(end.text, "I can't.", words)
        }
        XCTAssertEqual(app.memory.kept.places.count, 1)
        try await keep("Forget that", in: app)
        XCTAssertEqual(app.memory.kept.places.count, 0, "It is still about what they had kept last")
        await app.shutdown()
    }

    // MARK: - What an answer costs

    func testTheLineUnderTheLastAnswerStaysThePersons() async throws {
        func reply(_ text: String) -> CountedAPI.Reply { CountedAPI.Reply(text: text.replacingOccurrences(of: "@do ", with: StepMark.ofThisLaunch.text + " ")) }
        let app = try await open(hands, session: CountedAPI.session(reply("Up here."), reply("Owls."), .refusal(400, "invalid_request_error", "x"), reply("There.")))
        try await ask(app, "Where is Save?")
        func question() throws -> String {
            let text = app.report().text
            return String(text[try XCTUnwrap(text.range(of: "Last question"), text).lowerBound...]).components(separatedBy: "Last problem")[0]
        }
        let (cost, report) = (app.ownRecord.cost, try question())
        XCTAssertNotNil(cost)
        try await guest(app, "What is on the screen?")
        try await guest(app, "scroll down")
        _ = await call(.steps(["key cmd+n"]))
        XCTAssertEqual(app.ownRecord.cost, cost)
        XCTAssertEqual(try question(), report)
        XCTAssertFalse(app.report().text.contains("Last problem"))
        let failed = try await guest(app, "And this?")
        XCTAssertTrue(failed.hasFailed)
        XCTAssertEqual(app.ownRecord.cost, cost)
        XCTAssertTrue(app.report().text.contains("Last problem"), "The panel shows that it failed, so the report says why")
        await app.shutdown()
    }

    // MARK: - Marks

    /// Claude is told of what it has marked for whoever asks, and kept marks are in nobody's way.
    func testMarksAreThePersonsAndNobodyElseHearsOfThem() async throws {
        let clock = ManualClock()
        let app = try await open(hands)
        app.drawings.clock = clock
        func pass() async throws {
            try await eventually("the marks wait") { clock.sleeping > 0 }
            clock.advance(by: .seconds(20))
            try await eventually("they have gone") { !app.drawings.screens.hasMarks }
        }
        answer(Self.ring, "@circle 300 300 80 40 \"Export\"\nThere.", "@circle 500 300 80 40 \"Print\"\nThere.", "Which one?")
        try await ask(app, "Where is Share?")
        try await ask(app, "Keep that there")
        try await ask(app, "And Export?")
        try await pass()
        try await guest(app, "Show them where they can print")
        XCTAssertEqual(marks(app), ["Share", "Print"], "What is kept stays, and what they wanted to have shown is there")
        for name in ["Share", "Export"] { XCTAssertFalse(try sent(2).prompt.contains(name), name) }
        try await ask(app, "That was the wrong one")
        let prompt = try sent(3).prompt
        XCTAssertTrue(prompt.contains("Share") && prompt.contains("Export"), prompt)
        XCTAssertFalse(prompt.contains("Print"), "It was never shown to them for a question of theirs")
        XCTAssertEqual(marks(app), ["Share"])
        await app.shutdown()
    }

    /// "Keep that there" works for a place that Wisp only pointed at, too, as long as a mark would stay.
    func testAPlaceThatWasPointedAtIsLeftAlone() async throws {
        let app = try await open(hands)
        answer("@point 100 100 \"Save\"\nUp here.")
        try await ask(app, "Where is Save?")
        app.drawings.ownHandover.takeAway()  // the slip alone would do
        for wish in [DoorWish.ask("What is on the screen?"), .steps(["key cmd+n"])] {
            let no = await call(wish)
            XCTAssertEqual(no.text, DoorWords.lookedAt)
        }
        try await ask(app, "Keep that there")
        XCTAssertEqual(marks(app), ["Save"])
        XCTAssertFalse(app.drawings.isLookedAt)
        await app.shutdown()
    }

    /// Nothing flies while the companion is hidden, so a place is marked. That takes the place of the marks that stay, as every mark does.
    func testAPlaceThatIsMarkedWhileHiddenIsMeasuredInItsOwnPictures() async throws {
        let clock = ManualClock()
        let app = try await open(hands)
        (app.drawings.clock, app.isHidden) = (clock, true)
        answer("You show it.\n@underline 100 100 200 \"gap\"\nZero is left out.", "@point 300 300 \"Export\"\nThere.")
        try await ask(app, "Check my proof")
        try await eventually("the marks wait") { clock.sleeping > 0 }
        clock.advance(by: .seconds(20))
        try await eventually("Escape is free again") { !app.drawings.marksTakeEscape }
        try await guest(app, "Show them the export button")
        XCTAssertEqual(marks(app), ["Export"])
        XCTAssertFalse(app.drawings.hasLastingMarks)
        await app.shutdown()
    }

    /// Somebody still thinks about these, and nothing on the screen has moved.
    func testTheMarksOfACheckStayBesideACommandThatMovesNothing() async throws {
        let clock = ManualClock()
        let app = try await open(hands)
        app.drawings.clock = clock
        app.instant.knob = SoundKnob(level: { SoundLevel(volume: 0.5, isMuted: false) }, turn: { _ in true })
        answer("You show it.\n@underline 100 100 200 \"gap\"\nZero is left out.")
        try await ask(app, "Check my proof")
        try await eventually("the marks wait") { clock.sleeping > 0 }
        clock.advance(by: .seconds(20))
        try await eventually("Escape is free again") { !app.drawings.marksTakeEscape }
        try await guest(app, "volume 40")
        XCTAssertTrue(app.drawings.hasLastingMarks)
        XCTAssertEqual(marks(app), ["gap"])
        try await guest(app, "scroll down")
        XCTAssertEqual(marks(app), [], "They would be over something else")
        await app.shutdown()
    }

    // MARK: - Boards

    /// Whoever brings it back, it is still what the person has drawn there.
    func testABoardThatAGuestBringsBackIsStillThePersons() async throws {
        let app = try await open(hands)
        answer("@board flow \"Login\"\n@node a \"You sign in\" start\nThere.", "@clear\nGone.")
        try await ask(app, "Draw the login")
        app.drawings.close(app.drawings.boards[0].id)
        try await guest(app, "Bring back the login board")
        XCTAssertEqual(app.drawings.boards.map(\.board.title), ["Login"])
        try await guest(app, "Clear it")
        XCTAssertEqual(app.drawings.boards.map(\.board.title), ["Login"])
        await app.shutdown()
    }

    // MARK: - Undo that

    func testAChangedBoardCanStillBePutBack() async throws {
        let app = try await open(hands)
        answer(
            "@board flow \"Login\"\n@node a \"You sign in\" start\nThere.", "@board flow \"Login\"\n@node z \"Another way\" start\nThere.",
            "@board flow \"Owls\"\n@node o \"An owl\" start\nOwls."
        )
        try await ask(app, "Draw the login")
        try await ask(app, "Make it another way")
        try await guest(app, "Draw an owl")
        try await ask(app, "Undo that")
        XCTAssertEqual(heard.all.last, AppState.wordsForPutBack)
        XCTAssertEqual(app.drawings.boards.map(\.board.title).sorted(), ["Login", "Owls"])
        XCTAssertEqual(StubAPI.questions.count, 3)
        await app.shutdown()
    }

    /// Command and Z takes back what was done last there, whoever wanted it.
    func testUndoThatIsNoKeyWhileSomethingWasDoneForAGuestSince() async throws {
        let app = try await open(hands)
        func undoes() -> Bool { app.ownAnswer(to: Sentence(text: "Undo that", pointer: pointer)) == .done }
        func say(_ words: String) async throws {
            let before = hands.performed.count
            app.ask(words)
            try await eventually("\(words) was done") { self.hands.performed.count == before + 1 && app.commandAtWork == nil }
        }
        saysYes = true
        try await say("type hello there")
        answer("Owls.", "Sure.\n@do key cmd+n\n@do done \"There.\"")
        try await guest(app, "What is on the screen?")
        try await guest(app, "scroll down")
        XCTAssertTrue(undoes(), "They have changed nothing")
        try await eventually("it was pressed") { self.hands.performed.last == Self.pressed("cmd+z") && app.commandAtWork == nil }
        for words in ["type good night", "Make a new message"] {
            try await say("type hello there")
            try await guest(app, words)
            XCTAssertNil(app.ownAnswer(to: Sentence(text: "Undo that", pointer: pointer)), words)
            XCTAssertTrue(app.prompt(for: "Undo that", board: nil).contains(words), "Claude knows what it can mean")
            try await say("press command B")
            XCTAssertTrue(undoes(), "That was theirs, and came after it")
            try await eventually("it was pressed") { self.hands.performed.last == Self.pressed("cmd+z") && app.commandAtWork == nil }
        }
        await app.shutdown()
    }

    /// It did not get there, so what came last is still theirs.
    func testWhatDidNotWorkForAGuestIsNothingToUndo() async throws {
        let app = try await open(hands)
        app.ask("type hello there")
        try await eventually("it was typed") { self.hands.performed.count == 1 && app.commandAtWork == nil }
        hands.fails = { if case .type = $0 { .noFocus } else { nil } }
        let end = try await guest(app, "type good night")
        XCTAssertEqual(end.text, InstantHands.withoutCursor)
        XCTAssertFalse(app.prompt(for: "Undo that", board: nil).contains("type good night"))
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Undo that", pointer: pointer)), .done)
        try await eventually("it was pressed") { self.hands.performed.last == Self.pressed("cmd+z") }
        await app.shutdown()
    }

    // MARK: - The last answer

    func testTheLastAnswerIsStillThePersons() async throws {
        let app = try await open(hands)
        answer(Self.text, "@board text \"To Ben\"\n@text \"Monday works.\"\nIt says Monday.", "I can't.", "I can't.", "I can't.", "I can't.")
        try await ask(app, "Write to Anna")
        try await guest(app, "Write to Ben")
        XCTAssertEqual(app.drawings.boards.count, 2)
        for words in ["copy your answer", "type your answer here", "type it here", "paste it here"] {
            let end = try await guest(app, words)
            XCTAssertEqual(end.text, "I can't.", words)
        }
        XCTAssertEqual([copied.count, hands.performed.count], [0, 0])
        XCTAssertNil(app.copyFromPanel())
        try await ask(app, "Copy your answer")
        XCTAssertEqual(copied, ["Friday works.", "Friday works."])
        for words in ["type it here", "type your answer here"] {
            app.ask(words)
            try await eventually("it was typed") { app.commandAtWork == nil }
        }
        XCTAssertEqual(hands.performed, [Self.typed("Friday works."), Self.typed("Friday works.")])
        await app.shutdown()
    }

    /// The button means the answer that stands beside it, and does not wait for one that nobody will see.
    func testTheCopyButtonWhileAGuestIsAnswered() async throws {
        let app = try await open(hands)
        answer(Self.text)
        try await ask(app, "Write to Anna")
        (StubAPI.answer, StubAPI.pace) = (["@board text \"To Ben\"\n@text \"Monday works.\"\n"] + Array(repeating: "And so on. ", count: 20), 0.1)
        let running = begin(.ask("Write to Ben"))
        try await eventually("it arrives") { app.drawings.boards.count == 2 }
        XCTAssertNil(app.copyFromPanel())
        XCTAssertEqual(copied, ["Friday works."])
        XCTAssertNil(app.copyWhenDone)
        let end = await running.value
        XCTAssertFalse(end.hasFailed, end.text)
        XCTAssertEqual(copied, ["Friday works."])
        await app.shutdown()
    }

    /// The text is closed then, and a board of somebody else's is no newer answer.
    func testAfterARestartTheLastAnswerIsStillThePersons() async throws {
        let first = try await open(hands)
        answer(Self.text, "@board flow \"Owls\"\n@node o \"An owl\" start\nOwls.")
        try await ask(first, "Write to Anna")
        await first.shutdown()
        let app = try await open(hands)
        try await guest(app, "Draw an owl")
        XCTAssertEqual(app.drawings.boards.map(\.board.title), ["Owls"])
        XCTAssertFalse(try sent(1).prompt.contains("Friday works."), "It is not for them")
        try await ask(app, "Copy your answer")
        XCTAssertEqual(copied, ["Friday works."])
        await app.shutdown()
    }

    /// It opens with the first line that changes it. A line for somebody else begins a text of its own.
    func testTheClosedTextOfThePersonsIsNotContinuedForAGuest() async throws {
        let first = try await open(hands)
        answer(Self.text, "Up here.", "@text \"Monday works.\"\nIt says Monday.", "@text \"See you!\"\nThere.")
        try await ask(first, "Write to Anna")
        await first.shutdown()
        let app = try await open(hands)
        try await ask(app, "Where is Save?")
        let end = try await guest(app, "Write to Ben")
        XCTAssertTrue(end.text.hasSuffix("Monday works."), end.text)
        XCTAssertFalse(app.drawings.boards.contains { $0.board.title == "To Anna" })
        let kept = try XCTUnwrap(app.shelf.entries.first { $0.title == "To Anna" })
        XCTAssertEqual(ContinuedText.page(of: [kept]).plainText, "Friday works.")
        await app.shutdown()
    }

    /// "It" is what they have asked for themselves, although another board came after that.
    func testAQuestionIsAboutTheirOwnBoard() async throws {
        let app = try await open(hands)
        let owls = "@board flow \"Owls\"\n@node o \"An owl\" start\nOwls."
        answer(Self.text, owls, "Shorter.", owls, "Red.")
        try await ask(app, "Write to Anna")
        try await guest(app, "Draw an owl")
        try await ask(app, "Make it shorter")
        let prompt = try sent(2).prompt
        XCTAssertTrue(prompt.contains("Friday works."), prompt)
        XCTAssertFalse(prompt.contains("An owl"))
        XCTAssertTrue(prompt.contains("Owls"), "Its name is there")
        try await guest(app, "Draw an owl")
        try await ask(app, "Make the owls red")
        XCTAssertTrue(try sent(4).prompt.contains("An owl"), "They have named it")
        await app.shutdown()
    }

    // MARK: - What a guest says is not about the person

    /// "Again" and "softer" are about something that the person has seen or done.
    func testWordsThatPointAtSomethingAreForClaude() async throws {
        let app = try await open(hands)
        let level = OSAllocatedUnfairLock(initialState: SoundLevel(volume: 0.5, isMuted: false))
        app.instant.knob = SoundKnob(level: { level.withLock { $0 } }, turn: { new in
            level.withLock { $0 = new }
            return true
        })
        try await ask(app, "press command W")
        try await eventually("it was pressed") { self.hands.performed.count == 1 && app.commandAtWork == nil }
        answer("Again what?", "Softer what?")
        let again = try await guest(app, "again"), softer = try await guest(app, "make it softer")
        XCTAssertEqual([again.text, softer.text], ["Again what?", "Softer what?"])
        let quiet = try await guest(app, "volume 40")
        XCTAssertEqual(quiet.text, "Volume 40%", "They hear what came of it")
        XCTAssertEqual(level.withLock { $0.volume }, 0.4)
        XCTAssertNil(app.notice, "and it does not stand in the panel")
        XCTAssertEqual(hands.performed.count, 1)
        await app.shutdown()
    }
}
