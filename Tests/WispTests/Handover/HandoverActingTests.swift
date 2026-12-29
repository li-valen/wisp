import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// "Do it for me" until it is done, with hands that only take notes. Nothing is clicked, no window opens, and nobody is asked for real.
@MainActor
final class HandoverActingTests: HandsTestCase {
    private static let howTo = "How do I export this?"
    private static let shown = "@point 300 200 \"Share\"\nUp here, then pick Export."

    /// An app in which something was just shown. The rest of the replies is for what comes then.
    private func explained(_ hands: NotedHands = NotedHands(), hintsFirst: Bool = false) async throws -> AppState {
        let app = try app(hands)
        app.defaults.set(hintsFirst, forKey: Switch.hintsFirst.rawValue)
        app.drawings.handover.place = { WorkPlace(app: "Mail", process: 100, window: 7) }
        try await ask(app, Self.howTo)
        return app
    }

    private func clickTheSlip(of app: AppState) async throws {
        XCTAssertNotNil(app.drawings.handover.slip)
        app.drawings.handover.accept()
        try await finish(app)
    }

    // MARK: - Done at once

    func testAClickOnTheSlipIsCarriedOutWithNewPicturesAndTheListOfNow() async throws {
        answer(Self.shown, "Sure.\n@do key cmd+s\n@do done \"The PDF is on your desktop.\"")
        let hands = NotedHands()
        let app = try await explained(hands)
        app.onAct = { [drawings = app.drawings] in XCTAssertEqual(drawings.handover.offer, .none, "Nothing of Wisp's is in the way") }
        try await clickTheSlip(of: app)
        XCTAssertEqual(hands.performed.count, 1)
        XCTAssertEqual(questions, [], "Handing over is enough, nothing of this is risky")
        XCTAssertEqual(app.lastReply, "Sure. The PDF is on your desktop.")
        let sent = try sent(1)
        XCTAssertEqual(sent.labels.count, 2, "Both screens, as they are now")
        let parts = ["e1 button \"Send\"", "A note from Wisp", Self.howTo, "Up here, then pick Export.", "1. \"Share\"", "Do all of it", "\n\nDo it for me"]
        let places = try parts.map { try XCTUnwrap(sent.prompt.range(of: $0), "\($0) is missing in \(sent.prompt)").lowerBound }
        XCTAssertEqual(places, places.sorted())
        XCTAssertTrue(sent.prompt.hasSuffix("\n\nDo it for me"))
        XCTAssertNil(app.drawings.handover.slip)
        XCTAssertNil(app.drawings.handover.takes("Do it for me"), "All of it is done")
        await app.shutdown()
    }

    /// Saying "do it for me" is no yes to sending something.
    func testARiskyStepIsAskedAboutAllTheSame() async throws {
        for says in [false, true] {
            StubAPI.reset()
            questions = []
            saysYes = says
            let hands = NotedHands()
            StubAPI.script([[Self.shown], ["\(StepMark.ofThisLaunch.text) click e1\n\(StepMark.ofThisLaunch.text) done \"It is sent.\""]])
            let app = try await explained(hands)
            try await clickTheSlip(of: app)
            XCTAssertEqual(questions.count, 1)
            XCTAssertEqual(hands.performed.count, says ? 1 : 0)
            XCTAssertEqual(app.lastReply, says ? "It is sent." : "Okay, I left it and stopped there.")
            await app.shutdown()
        }
    }

    /// The words of docs/tasks.md, and those that answer an offer. The click was refused, Claude asked once more, and so it went on.
    func testEveryWayToHandItOverSendsAfterOneQuestion() async throws {
        saysYes = true
        for words in ["Do the next step", "Do step one", "Can you do that for me?", "Do the rest", "Please do"] {
            StubAPI.reset()
            questions = []
            let hands = NotedHands()
            StubAPI.script([[Self.shown + " Shall I do it?"], ["\(StepMark.ofThisLaunch.text) click e1\n\(StepMark.ofThisLaunch.text) done \"It is sent.\""]])
            let app = try await explained(hands)
            try await ask(app, words)
            XCTAssertEqual([questions.count, hands.performed.count], [1, 1], words)
            XCTAssertEqual(app.lastReply, "It is sent.", words)
            await app.shutdown()
        }
    }

    func testOneStepAfterTheOther() async throws {
        let step = "@do key cmd+s\n@do done \"That was one.\""
        answer(Self.shown, step, step)
        let hands = NotedHands()
        let app = try await explained(hands)
        for number in 1 ... 2 {
            try await ask(app, "Do the next step")
            XCTAssertEqual(hands.performed.count, number)
            XCTAssertTrue(try sent(number).prompt.contains("Do only the next step"))
        }
        await app.shutdown()
    }

    func testWhatWasStoppedCanBeHandedOverAgain() async throws {
        answer(Self.shown, "@do key cmd+s\n", "Fine.")
        let hands = NotedHands(commandTime: .seconds(30))
        let app = try await explained(hands)
        app.ask("Do it for me")
        try await eventually("it acts") { hands.performed.count == 1 }
        hands.watcher.onStop?(.escape)
        try await eventually("it stopped") { app.phase == .idle }
        XCTAssertEqual(app.notice, "Stopped.")
        XCTAssertNil(app.drawings.handover.slip)
        try await ask(app, "Do it for me")
        XCTAssertTrue(try sent(2).prompt.contains("A note from Wisp"))
        await app.shutdown()
    }

    // MARK: - Nothing was carried out

    private func assertReply(_ expected: String, after replies: [String], hands: NotedHands = NotedHands(), line: UInt = #line) async throws {
        StubAPI.reset()
        StubAPI.script(([Self.shown] + replies).map { [$0.replacingOccurrences(of: "@do ", with: StepMark.ofThisLaunch.text + " ")] })
        let app = try await explained(hands)
        let before = heard.all.count
        try await clickTheSlip(of: app)
        XCTAssertEqual(app.lastReply.split(whereSeparator: \.isWhitespace).joined(separator: " "), expected, line: line)
        XCTAssertEqual(heard.all.dropFirst(before).joined(separator: " "), expected, line: line)
        await app.shutdown()
    }

    /// Claude may say that it is done without having done anything. Wisp knows better, and does not repeat that.
    func testASuccessThatThereWasNotIsNotSpoken() async throws {
        let claim = "@do done \"The PDF is on your desktop.\""
        try await assertReply("Exporting it now. I didn't change anything.", after: ["Exporting it now."])
        try await assertReply("Sure. I didn't change anything.", after: ["Sure.\n" + claim])
        try await assertReply("Which folder should it go in?", after: ["Which folder should it go in?"])
        try await assertReply("That didn't work.", after: ["@do type \"Report\"\n", claim], hands: FailingHands(failures: 9))
        try await assertReply("The PDF is on your desktop.", after: ["@do type \"Report\"\n", "@do type \"Report\"\n" + claim], hands: FailingHands(failures: 1))
        let end = "That did not work: no text field took what I typed, so I stopped here."
        try await assertReply(end, after: Array(repeating: "@do type \"Report\"\n", count: 3), hands: FailingHands(failures: 9))
    }

    /// Only a handover is checked. What Claude says of any other task is its own business, as before.
    func testAnyOtherAnswerIsLeftAlone() async throws {
        answer(Self.shown, "@do done \"It was there already.\"")
        let app = try await explained()
        try await ask(app, "Make a new folder")
        XCTAssertEqual(app.lastReply, "It was there already.")
        await app.shutdown()
    }

    // MARK: - Never offered

    func testAnAnswerThatActedOffersNothing() async throws {
        answer("@point 300 200 \"Share\"\nI'll do it.\n@do key cmd+s\n@do done \"Done.\"")
        let app = try await explained()
        XCTAssertNil(app.drawings.handover.slip)
        XCTAssertNil(app.drawings.handover.takes("Do it for me"))
        await app.shutdown()
    }

    func testAProofLaTeXAndMoreOfAHintOfferNothing() async throws {
        for question in ["Check my proof, how do I export it?", "How do I write this in LaTeX?", "Show me the rest"] {
            StubAPI.reset()
            StubAPI.script([[Self.shown], ["Do what?"]])
            let app = try app(NotedHands())
            try await ask(app, question)
            XCTAssertNil(app.drawings.handover.slip, question)
            try await ask(app, "Do it for me")
            XCTAssertFalse(try sent(1).prompt.contains("A note from Wisp"), question)
            await app.shutdown()
        }
    }

    // MARK: - Beside the tutor

    func testAHintIsNotOfferedAndShowMeStaysWithTheTutor() async throws {
        answer(
            "@point 300 200 \"This\"\nWhere would you look?\n@hold\nIn the kernel.\n", "Which one do you mean?"
        )
        let app = try app(NotedHands())
        app.defaults.set(true, forKey: Switch.hintsFirst.rawValue)
        try await ask(app, "How do I print this proof?")
        XCTAssertNil(app.drawings.handover.slip)
        XCTAssertNil(app.drawings.handover.takes("Do the next step"))
        try await ask(app, "Show me")
        XCTAssertEqual(StubAPI.questions.count, 1, "The tutor has the rest")
        XCTAssertEqual(app.lastReply, "In the kernel.")
        XCTAssertNil(app.drawings.handover.slip)
        try await ask(app, "Do it for me")
        XCTAssertFalse(try sent(1).prompt.contains("A note from Wisp"))
        await app.shutdown()
    }

    /// With hints on, a question about the Mac is answered as usual, and handing it over is no exercise.
    func testWithHintsFirstOnAHandoverGetsNoHints() async throws {
        answer(Self.shown, "@do key cmd+s\n@do done \"Done.\"", "Up here again.")
        let app = try await explained(hintsFirst: true)
        XCTAssertTrue(try sent(0).prompt.contains("Tutor mode is on."))
        try await clickTheSlip(of: app)
        let prompt = try sent(1).prompt
        XCTAssertTrue(prompt.contains("A note from Wisp"))
        XCTAssertFalse(prompt.contains("Tutor mode is on."), prompt)
        try await ask(app, "Show me")
        XCTAssertEqual(StubAPI.questions.count, 3, "No hint waits, so Claude hears it")
        await app.shutdown()
    }

    /// Whichever feature is asked first, none of its sentences is one of the others'.
    func testNoSentenceBelongsToTwo() async throws {
        answer(Self.shown)
        let app = try await explained()
        for words in ["Do it for me", "You do it", "Can you do that?", "Do the next step", "Do step two", "Do the rest", "Do this for me", "Go ahead"] {
            XCTAssertNil(app.ownAnswer(to: Sentence(text: words)), words)
            XCTAssertNil(TutorWords.wish(in: words), words)
        }
        XCTAssertFalse(app.mayAnswerItself("do it for me"), "Or it could never go out early")
        for words in ["Show me", "Just show me", "Show me the rest", "Another hint", "I'm stuck", "Play it again", "Do it again", "Show my boards", "Reopen it", "Copy that as LaTeX"] {
            for cue in [HandoverCue.marked, .howTo, .offered] { XCTAssertNil(HandoverWords.scope(of: words, after: cue), words) }
        }
        await app.shutdown()
    }

    // MARK: - Circles

    func testSomethingThatIsCircledIsMeantInstead() async throws {
        answer(Self.shown, "The one in the circle.")
        let app = try await explained()
        let circle = Traced([.loop([CGPoint(x: 100, y: 100), CGPoint(x: 200, y: 100), CGPoint(x: 200, y: 200), CGPoint(x: 100, y: 200)])], on: [])
        app.phase = .thinking
        app.run { try await app.respond(to: "Do this for me", on: TwoDisplays.pictures(), marked: circle) }
        try await finish(app)
        XCTAssertEqual(app.lastReply, "The one in the circle.", "Nothing is added to an ordinary answer")
        let prompt = try sent(1).prompt
        XCTAssertTrue(prompt.contains("marked with the pointer"), prompt)
        XCTAssertFalse(prompt.contains("A note from Wisp"), prompt)
        await app.shutdown()
    }

    /// It is about something that Wisp drew, and there is nothing to click on a board.
    func testAQuestionAboutACircledBoardOffersNothing() async throws {
        answer("@board flow \"Login\"\n@node a \"Sign in\"\nThis.", Self.shown)
        let app = try app(NotedHands())
        try await ask(app, "What happens at a login?")
        let paper = try XCTUnwrap(app.drawings.boards.first).paperFrame.insetBy(dx: -10, dy: -10)
        let corners = [(paper.minX, paper.minY), (paper.maxX, paper.minY), (paper.maxX, paper.maxY), (paper.minX, paper.maxY)]
        let circle = Traced([.loop(corners.map { CGPoint(x: $0.0, y: $0.1) })], on: app.drawings.boards)
        XCTAssertEqual(circle.boards.count, 1)
        app.phase = .thinking
        app.run { try await app.respond(to: Self.howTo, on: TwoDisplays.pictures(), marked: circle) }
        try await finish(app)
        XCTAssertNil(app.drawings.handover.slip)
        XCTAssertNil(app.drawings.handover.takes("Do it for me"))
        await app.shutdown()
    }

    // MARK: - The control

    /// Its place comes from the list that Claude got, so that the slip stays off all of it.
    func testTheSlipKnowsTheControlThatWasPointedAt() async throws {
        answer(Self.shown)
        let app = try await explained()
        let send = QuartzSpace.flipped(CGRect(x: 10, y: 10, width: 60, height: 8), mainHeight: TaskCamera.mainHeight)
        XCTAssertEqual(app.hands.control(at: CGPoint(x: send.midX, y: send.midY)), send)
        XCTAssertNil(app.hands.control(at: CGPoint(x: send.midX, y: send.minY - 100)))
        await app.shutdown()
    }
}

/// Fails so many times, half of the way through a text.
private final class FailingHands: NotedHands, @unchecked Sendable {
    private let lock = NSLock()
    private var failures: Int

    init(failures: Int) {
        self.failures = failures
        super.init()
    }

    override func perform(_ command: HandCommand, aim: Aim, through gate: InputGate) async throws -> HandsEffect {
        let fails = lock.withLock {
            failures -= 1
            return failures >= 0
        }
        if fails { throw HandsFailure.focusLeft }
        return try await super.perform(command, aim: aim, through: gate)
    }
}

/// When something happened first, on any thread.
private final class Moment: @unchecked Sendable {
    private let lock = NSLock()
    private var first: ContinuousClock.Instant?
    var time: ContinuousClock.Instant? { lock.withLock { first } }
    var passed: Duration? { time?.duration(to: .now) }
    func note() { lock.withLock { first = first ?? .now } }
}
