import WispCanvas
import WispCore
import WispHandsCore
import WispVisuals
import XCTest
@testable import Wisp
@testable import WispPlayer

/// Boards that move, together with everything else that can happen around them: the voice that says something of its own, an answer that waits, captions,
/// a hidden companion, keys that were pressed, Escape and the shelf.
@MainActor
final class MotionTogetherTests: TogetherTestCase {
    private static let picture = "@board plot \"Closing in\" -1..3 -1..7 play\n@put f x^2 \"x^2\"\n@put h 0.01 \"h\"\n@put l 1+(f(1+h)-f(1))/h*(x-1)\n"
    private static let first = "Take two points on the curve.", second = "Now one slides into the other.", third = "And that is the slope there."
    private static let slope = picture + first + "\n@move run h 1.5 slow\n" + second + "\n" + third + "\n"

    private let hands = NotedHands()
    private let card = SeenCard()

    private func moving(_ hands: NotedHands? = nil, hearing words: String? = nil) async throws -> AppState {
        let app = try await wisp(hands ?? self.hands, hearing: words)
        app.drawings.motion.reducesMotion = { false }
        return app
    }

    /// The player of the board that came last, on a card that can be seen.
    private func player(_ app: AppState) async throws -> StagePlayer {
        try await eventually("the board is there") { app.drawings.boards.last?.board.stage != nil }
        let player = try XCTUnwrap(app.drawings.boards.last.flatMap { app.drawings.motion.player(for: $0.id) })
        player.attach(card)
        return player
    }

    // MARK: - The voice

    private func told(_ lines: String, aside: String) -> (Drawings, (Int) -> Void) {
        let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { .zero })
        var voice = 40
        (drawings.voice, drawings.given) = ({ voice }, { 40 })
        _ = drawings.begin(question: "How?", on: TwoDisplays.pictures(), isDrawing: true)
        if !aside.isEmpty { drawings.hears(aside: aside) }
        _ = drawings.words(in: lines) + drawings.finish()
        return (drawings, { said in
            voice = 40 + said
            drawings.voiceMoved()
        })
    }

    /// What Wisp says of its own belongs to no step, and neither does what was left to say from before the answer.
    func testAStepWaitsForClaudesWordsAlsoAfterWordsOfItsOwn() throws {
        let aside = "Hints first is off.", cue = Self.first.letterCount
        for words in ["", aside] {
            let (drawings, says) = told(Self.slope, aside: words)
            let step = try XCTUnwrap(drawings.boards.first?.board.stage?.steps.first).cue
            XCTAssertEqual(step.letters, cue)
            says(words.letterCount + cue - 1)
            XCTAssertLessThan(drawings.motion.voice, step, "\"\(words)\"")
            says(words.letterCount + cue)
            XCTAssertEqual(drawings.motion.voice, step, "\"\(words)\"")
        }
    }

    /// Nobody can hear it, and it moves with the sentence that stands there.
    func testAWrittenAnswerMovesItsBoardAsWell() async throws {
        isMuted.withLock { $0 = true }
        let app = try await moving()
        answer(Self.slope)
        app.ask("What is a slope?")
        let player = try await player(app)
        try await eventually("it is written") { app.speaker.paper.slip?.text.words == Self.first }
        XCTAssertFalse(player.isOpen)
        try await eventually("it moves", within: 20) { player.isOpen }
        XCTAssertEqual(app.speaker.paper.slip?.text.words, Self.second)
        XCTAssertEqual(heard.all, [])
        await app.shutdown()
    }

    // MARK: - An answer that waits

    /// The keys are down in the middle, and it turns out that nobody wanted anything.
    func testAnAnswerThatWaitsHoldsItsBoard() async throws {
        voice = patient(1.4, canPause: true)
        let app = try await moving(hearing: "Scroll")
        answer(Self.slope)
        app.ask("What is a slope?")
        let player = try await player(app)
        try await eventually("it moves", within: 20) { player.show.isRunning }
        app.beginListening()
        try await eventually("it listens") { app.phase == .listening }
        XCTAssertTrue(player.show.isHeld)
        let place = player.show.time(at: player.wall)
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(player.show.time(at: player.wall), place)
        app.abandonListening()
        XCTAssertTrue(player.show.isRunning, "and it goes on with the voice")
        try await finish(app)
        XCTAssertEqual(heard.all, [Self.first, Self.second, Self.third])
        await app.shutdown()
    }

    /// "Scroll down" beside the answer is no reason to end what moves.
    func testACommandBesideTheAnswerLeavesItsBoardAlone() async throws {
        voice = patient(1.4, canPause: true)
        let app = try await moving(hearing: "Scroll down")
        answer(Self.slope)
        app.ask("What is a slope?")
        let player = try await player(app)
        try await eventually("it moves", within: 20) { player.show.isRunning }
        try await talk(app)
        XCTAssertEqual(hands.performed.count, 1)
        XCTAssertNotEqual(player.rest.face, .offer(.animation), "it was seen, and nothing was cut off")
        XCTAssertNil(player.leftAt)
        await app.shutdown()
    }

    /// "Again" is about whatever came last. That was a scroll before the question, then the board, and then a scroll beside the answer.
    func testAgainIsAboutTheBoardOrTheScrollWhicheverCameLast() async throws {
        voice = patient(1.4, canPause: true)
        let app = try await moving()
        app.ask("Scroll down")
        try await eventually("it scrolled") { self.hands.performed.count == 1 && app.phase == .idle }
        for isScrolledMeanwhile in [true, false] {
            answer(Self.slope)
            app.ask("What is a slope?")
            let player = try await player(app)
            try await eventually("it moves", within: 20) { player.show.isRunning }
            let before = hands.performed.count
            if isScrolledMeanwhile { app.ask("Scroll down") }
            try await eventually("it scrolled") { self.hands.performed.count == before + (isScrolledMeanwhile ? 1 : 0) }
            app.ask("Again")
            if isScrolledMeanwhile {
                try await eventually("it scrolls on, and the answer with it") { self.hands.performed.count == before + 2 && app.phase == .speaking }
                app.cancel()
            } else {
                try await eventually("it plays, and the answer is over") { app.phase == .idle && player.isOpen }
                XCTAssertEqual(hands.performed.count, before)
            }
        }
        XCTAssertEqual(StubAPI.questions.count, 2)
        await app.shutdown()
    }

    /// "Pause" ends the answer, and the board stands where it was when the keys went down.
    func testPauseIsAboutWhatMovedAndPressesNothing() async throws {
        voice = patient(1.4, canPause: true)
        let app = try await moving(hearing: "Pause")
        answer(Self.slope)
        app.ask("What is a slope?")
        let player = try await player(app)
        try await eventually("it moves", within: 20) { player.show.isRunning }
        try await talk(app)
        XCTAssertNotNil(player.pausedAt)
        XCTAssertEqual(app.phase, .idle)
        XCTAssertEqual([StubAPI.questions.count, hands.performed.count], [1, 0])
        try await ask(app, "Undo that")
        XCTAssertEqual(hands.performed, [], "no key takes that back")
        await app.shutdown()
    }

    /// Claude sees no board, so it hears at which step they had something to ask. Circled parts are those of the finished picture.
    func testAQuestionInTheMiddleSaysWhereTheBoardStood() async throws {
        voice = patient(1.4, canPause: true)
        let app = try await moving(hearing: "Why does the line on the plot lean there?")
        answer(Self.slope, "Because it is steeper.", "Yes, that is right.")
        app.ask("What is a slope?")
        let player = try await player(app)
        try await eventually("it moves", within: 20) { player.show.isRunning }
        try await talk(app)
        XCTAssertEqual(StubAPI.questions.count, 2)
        let question = try sent(1).prompt
        XCTAssertTrue(question.contains("The user has stopped the movement at step 1."), question)
        XCTAssertFalse(player.isOpen, "the finished picture is there for the answer")
        XCTAssertEqual(app.drawings.boards.count, 1)
        try await ask(app, "Is the curve on the plot a parabola?")
        XCTAssertFalse(try sent(2).prompt.contains("The user has stopped the movement"), "said once, that is enough")
        await app.shutdown()
    }

    /// It is only recognized after the release, so the answer waits, and the steps of its board are still being fetched.
    func testAQuestionThatIsHeardLateEndsTheFetching() async throws {
        voice = patient(1.4, canPause: true)
        let app = try await wisp(hearing: "Why is that?", isHeardLate: true, isSilent: true)
        answer(Self.slope, "Because of this.")
        app.ask("What is a slope?")
        try await eventually("all of it is here") { app.phase == .speaking && app.draft == nil }
        let steps = Task<Void, Never> { try? await Task.sleep(for: .seconds(30)) }
        defer { steps.cancel() }
        app.stepsTask = steps
        app.beginListening()
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertNotNil(app.paused)
        XCTAssertFalse(steps.isCancelled, "it may be no question")
        app.finishListening()
        try await eventually("the next question is out") { StubAPI.questions.count == 2 }
        XCTAssertTrue(steps.isCancelled)
        try await finish(app)
        await app.shutdown()
    }

    /// Claude's lines are here within two seconds, and the voice comes to the place long after the board. "Again" means the board all the same.
    func testAgainIsAboutTheBoardAlsoAfterAPlaceBeforeIt() async throws {
        for mark in ["@circle 300 300 80 40 \"Here\"", "@point 300 300 \"Here\""] {
            voice = patient(0.6)
            let app = try await moving()
            answer("First look at this.\n" + mark + "\nThat is the formula for it.\n" + Self.slope)
            try await ask(app, "What is a slope?")
            XCTAssertNotNil(app.drawings.shownMotion, mark)
            XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Play it again")), .done, mark)
            XCTAssertNotNil(app.ownAnswer(to: Sentence(text: "Slower")), mark)
            await app.shutdown()
        }
    }

    /// A place in brackets at the very end comes after the board, so "again" is about that, and Claude has to know what is meant.
    func testAgainIsNotAboutTheBoardOnceAPlaceCameLast() async throws {
        let app = try await moving()
        answer(Self.slope + "It stands up here. [POINT:800,450:Save:screen1]")
        try await ask(app, "What is a slope?")
        XCTAssertTrue(companion.calls.contains("fly to Save"), "\(companion.calls)")
        XCTAssertNil(app.drawings.shownMotion)
        await app.shutdown()
    }

    /// The same with one that they bring back from the shelf while the voice is still on its way to the place.
    func testAgainIsAboutABoardFromTheShelfAlsoWhenAPlaceComesAfterIt() async throws {
        voice = patient(0.8)
        let app = try await moving()
        let (old, _) = told(Self.slope, aside: "")
        answer("First look at this.\n@point 300 300 \"Here\"\nThat is the formula for it.\n")
        app.ask("Where is it?")
        try await eventually("all of it is here") { self.heard.all.count == 1 && !app.drawings.answer.isRunning }
        let board = try XCTUnwrap(old.boards.first)
        XCTAssertTrue(app.drawings.open(board.board, id: board.id, isPinned: false))
        app.drawings.look(at: board.id)
        try await finish(app)
        XCTAssertTrue(companion.calls.contains { $0.contains("Here") }, "it pointed: \(companion.calls)")
        XCTAssertEqual(app.drawings.shownMotion, board.id)
        await app.shutdown()
    }

    // MARK: - Asking how it moves

    /// Somebody clicks on the picture of the answer before while the next one is still being written.
    func testAStillPictureGetsItsStepsWhileAnAnswerArrives() async throws {
        let app = try await moving()
        answer("@board plot \"Waves\" -3..3 -2..2\n@put f sin(x) \"f\"\nIt goes up and down.\n")
        try await ask(app, "What is a wave?")
        let player = try await player(app)
        (StubAPI.answer, StubAPI.pace) = (["First this. "] + Array(repeating: "Then that. ", count: 12), 0.15)
        app.ask("And how does it work?")
        try await eventually("it talks") { app.phase == .speaking && app.draft != nil }
        StubAPI.script([["@move trace f \"From left to right\"\n"]])
        player.play()
        try await eventually("it moves") { player.isOpen }
        XCTAssertNotNil(app.draft, "The answer still arrives")
        try await finish(app)
        XCTAssertEqual(StubAPI.questions.count, 3)
        XCTAssertTrue(app.lastReply.hasSuffix("Then that."), "All of it came: \(app.lastReply)")
        await app.shutdown()
    }

    // MARK: - Captions

    /// A picture without ranges is only there once its first words come, which is late for a caption to make way.
    func testTheCaptionMakesWayBeforeThePictureIsThere() {
        let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { .zero })
        var boards: [Int] = []
        drawings.willShow = { boards += [drawings.boards.count] }
        _ = drawings.begin(question: "How?", on: TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.words(in: "@board plot \"Waves\"\n@put f sin(x)\n")
        XCTAssertEqual(drawings.nextLine, .drawing, "so a caption waits a moment")
        XCTAssertFalse(drawings.isShowing)
        XCTAssertEqual(boards, [])
        _ = drawings.words(in: "It goes up and down.\n")
        XCTAssertEqual(boards.first, 0, "before it is there")
        XCTAssertEqual(drawings.boards.count, 1)
        XCTAssertTrue(drawings.isShowing)
        _ = drawings.finish()
        XCTAssertTrue(drawings.isShowing, "for as long as it stays")
        drawings.close(drawings.boards[0].id)
        XCTAssertFalse(drawings.isShowing)
    }

    func testNoCaptionLiesOverABoardThatMoves() async throws {
        voice = patient(1.2)
        let app = try await moving()
        answer(Self.slope)
        app.ask("What is a slope?")
        _ = try await player(app)
        try await finish(app)
        XCTAssertEqual(captioned, [])
        XCTAssertEqual(heard.all, [Self.first, Self.second, Self.third])
        await app.shutdown()
    }

    // MARK: - Sentences

    /// They mean the board as long as there is one, also while Wisp hides, and then nothing in the app in front is pressed.
    func testSentencesAboutMovementComeBeforeTheOthers() async throws {
        let app = try await moving()
        answer(Self.slope)
        try await ask(app, "What is a slope?")
        let player = try await player(app)
        var films: [Bool] = []
        app.drawings.onFilm = { films += [$1] }
        try await ask(app, "Hide yourself")
        XCTAssertTrue(app.isHidden)
        for sentence in ["Animate it", "Play it again"] {
            XCTAssertEqual(app.ownAnswer(to: Sentence(text: sentence)), .done, sentence)
            XCTAssertTrue(player.isOpen, sentence)
        }
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Pause")), .done)
        XCTAssertNotNil(player.pausedAt)
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Make a silent video")), .done)
        XCTAssertEqual(films, [true])
        XCTAssertTrue(app.isHidden, "none of them is about the ember")
        try await ask(app, "Undo that")
        XCTAssertEqual(hands.performed, [])
        await app.shutdown()
    }

    /// It begins again, as slowly as it was asked to, and stays that way.
    func testSlowerPlaysItOnceMoreAndIsAboutNothingElse() async throws {
        voice = patient(1.4, canPause: true)
        let app = try await moving(hearing: "Slower")
        answer(Self.slope)
        app.ask("What is a slope?")
        let player = try await player(app)
        try await eventually("it moves", within: 20) { player.show.isRunning }
        try await talk(app)
        XCTAssertEqual(player.show.speed, .slow)
        XCTAssertTrue(player.isOpen)
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Faster")), .done)
        XCTAssertEqual(player.show.speed, .usual)
        app.drawings.lookAway()
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Slower")), "something else was shown, so Claude has to know what")
        await app.shutdown()
    }

    /// Without such a board the same words are what they always were.
    func testWithoutABoardStopItStopsAndScrollsGoOn() async throws {
        let app = try await moving()
        XCTAssertNotNil(app.ownAnswer(to: Sentence(text: "Scroll down", pointer: pointer)))
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Stop it")), .done)
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Animate it")))
        XCTAssertFalse(app.mayAnswerItself("animate"))
        await app.shutdown()
    }

    // MARK: - The shelf

    /// In a file, in another Wisp, and as a small picture.
    func testItComesBackFromTheFileWithItsStepsAndASmallPicture() async throws {
        let app = try await moving()
        answer(Self.slope)
        try await ask(app, "What is a slope?")
        let board = try XCTUnwrap(app.drawings.boards.first), stage = try XCTUnwrap(board.board.stage)
        await app.shelf.settle()
        await app.shutdown()
        let next = try await moving()
        let entry = try XCTUnwrap(next.shelf.entries.first)
        XCTAssertEqual([entry.title, entry.kind], ["Closing in", "plot"])
        let picture = await ShelfPictures(room: BoardSizing.laptop).picture(of: entry)
        XCTAssertGreaterThan(try XCTUnwrap(picture).width, 100)
        XCTAssertEqual(next.ownAnswer(to: Sentence(text: "Bring back the plot")), .done)
        let back = try XCTUnwrap(next.drawings.boards.first)
        XCTAssertEqual(back.board.stage?.things, stage.things)
        XCTAssertEqual(back.board.stage?.steps.map(\.motion), stage.steps.map(\.motion))
        XCTAssertEqual(back.paper, board.paper)
        let player = try await player(next)
        try await eventually("it plays once by itself") { player.isOpen }
        await next.shutdown()
    }

    // MARK: - The controls

    /// The pointer that presses a button there has the ember right beside it.
    func testTheEmberStaysOffTheLineWithTheButtons() async throws {
        let app = try await moving()
        answer(Self.slope)
        try await ask(app, "What is a slope?")
        let drawings = app.drawings, strip = try XCTUnwrap(drawings.controls(on: drawings.boards).first), screen = TwoDisplays.laptop.frame
        XCTAssertTrue(drawings.boards[0].sheet.contains(strip))
        var ground = WrittenGround()
        drawings.ground(under: app.speaker.paper.$slip).sink { ground = $0.ground }.cancel()
        XCTAssertEqual(ground.controls, [strip], "also while nothing is written")
        for x in stride(from: strip.minX - 40, through: strip.maxX + 10, by: 10) {
            for y in [strip.minY, strip.midY, strip.maxY, strip.maxY + 30] {
                let home = ground.home(beside: CGPoint(x: x, y: y), in: screen, clearOf: [])
                let ember = CGRect(x: home.x - 12, y: home.y - 14, width: 24, height: 28)
                XCTAssertFalse(ember.intersects(strip), "\(x) \(y)")
            }
        }
        app.defaults.set(MotionSetting.never.rawValue, forKey: MotionSetting.key)
        XCTAssertEqual(drawings.controls(on: drawings.boards), [], "then there are none")
        await app.shutdown()
    }
}
