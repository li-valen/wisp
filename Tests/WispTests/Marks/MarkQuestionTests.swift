import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// "Keep that there", "clear that" and "you marked the wrong one", as whole questions with a made-up Mac.
@MainActor
final class MarkQuestionTests: HandsTestCase {
    /// A Mac with one button at a known place on the laptop, 20 points off from where Claude thinks it is in one direction or none.
    private final class OneButton: NotedHands, @unchecked Sendable {
        nonisolated(unsafe) var button = CGRect.zero

        override func read() async throws -> ElementList {
            let window = CGRect(x: button.minX - 500, y: button.minY - 200, width: 1200, height: 800)
            let app = FrontApp(name: "Pages", bundleID: "com.apple.pages", window: "Letter", frame: window)
            return ElementList(app: app, elements: [ScreenElement(id: ElementID(1), kind: .button, name: "Share", frame: button, isFixed: true)])
        }
    }

    private static let ring = "@circle 800 300 90 32 \"Share\"\nIt is up here."
    private static let scale = TwoDisplays.laptop.frame.width / CGFloat(TwoDisplays.laptopPicture.width)
    /// Where Claude puts the ring, on the desktop.
    private static let guess = CGRect(
        x: 800 * scale, y: TwoDisplays.laptop.frame.maxY - 332 * scale, width: 90 * scale, height: 32 * scale
    )

    private var hands = OneButton()
    private var marks: Int { app.drawings.screens.map(\.marks.count).reduce(0, +) }
    private var app: AppState!

    private func start(_ words: String..., button: CGRect? = nil) throws {
        let button = button ?? Self.guess.offsetBy(dx: 9, dy: -7)
        hands.button = QuartzSpace.flipped(button, mainHeight: TaskCamera.mainHeight)
        let timed = words.enumerated().map { SpokenScript.Word($1, $0 * 90 ... $0 * 90 + 80) }
        app = try app(hands, hearing: timed.isEmpty ? SpokenScript() : SpokenScript(timedWords: timed))
        try settings().set(true, forKey: AppState.stopHintKey)
    }

    private func say() async throws {
        app.beginListening()
        try await Task.sleep(for: .milliseconds(600))
        app.finishListening()
    }

    // MARK: Fitting

    func testTheRingIsOnTheButtonOfTheList() async throws {
        let button = Self.guess.offsetBy(dx: 9, dy: -7)
        try start(button: button)
        answer(Self.ring)
        try await ask(app, "Where is Share?")
        let place = try XCTUnwrap(app.drawings.screens[0].markedAreas.first).insetBy(dx: DrawnScreen.labelRoom, dy: DrawnScreen.labelRoom)
        XCTAssertEqual(place.minX, button.minX, accuracy: 0.5)
        XCTAssertEqual(place.minY, button.minY, accuracy: 0.5)
        XCTAssertEqual(place.width, button.width, accuracy: 0.5)
        await app.shutdown()
    }

    /// An answer that may not act has no list, and a gap in a proof is no button.
    func testInACheckOfAProofNothingSnaps() async throws {
        try start()
        answer("You show it.\n@circle 800 300 90 32 \"gap\"\nZero is left out.")
        try await ask(app, "Check my proof")
        XCTAssertEqual(app.drawings.screens[0].marks, [.circle(around: CGRect(x: 800, y: 300, width: 90, height: 32), label: "gap")])
        await app.shutdown()
    }

    // MARK: Keeping

    func testKeepThatThereIsAnsweredWithoutClaude() async throws {
        try start("Keep", "that", "there")
        answer(Self.ring, "It opens a menu.")
        try await ask(app, "Where is Share?")
        let shown = app.drawings.screens[0]
        app.beginListening()
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(app.phase, .listening)
        XCTAssertEqual(app.drawings.screens[0], shown, "It is in view while the person talks about it")
        app.finishListening()
        XCTAssertEqual(app.drawings.screens[0], shown, "and until the words are known")
        try await finish(app)
        XCTAssertEqual(app.drawings.keeper.kept.map(\.screen), [shown])
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertEqual(heard.all.last, AppState.wordsForKeeping)
        XCTAssertEqual(app.notice, AppState.wordsForKeeping, "The sound may be off")
        try await ask(app, "What does it do?")
        XCTAssertEqual(app.drawings.keeper.kept.map(\.screen), [shown])
        XCTAssertTrue(try sent(1).prompt.contains("The person keeps these marks of yours"))
        app.ask("Clear that")
        XCTAssertEqual(app.phase, .idle)
        XCTAssertFalse(app.drawings.hasAnyMarks)
        XCTAssertEqual(StubAPI.questions.count, 2)
        await app.shutdown()
    }

    func testItWorksInTheMiddleOfAnAnswer() async throws {
        try start()
        StubAPI.script([[Self.ring + " "] + Array(repeating: "And so on. ", count: 60)])
        StubAPI.pace = 0.05
        app.ask("Where is Share?")
        try await eventually("the ring is there") { self.marks == 1 && self.app.phase == .speaking }
        app.ask("Keep that there")
        try await finish(app)
        StubAPI.pace = 0
        XCTAssertEqual(app.drawings.keeper.kept.count, 1)
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    func testMarksGoAsSoonAsTheWordsAreSomethingElse() async throws {
        try start("What", "is", "that", "for")
        answer(Self.ring, "For sending it to somebody.")
        try await ask(app, "Where is Share?")
        try await say()
        XCTAssertEqual(marks, 1)
        try await eventually("they went") { self.marks == 0 }
        try await finish(app)
        XCTAssertEqual(StubAPI.questions.count, 2)
        XCTAssertFalse(app.drawings.hasAnyMarks)
        await app.shutdown()
    }

    /// Then nothing goes to Claude that would take them away.
    func testMarksAlsoGoWithASentenceThatWispAnswersItself() async throws {
        try start()
        answer(Self.ring)
        try await ask(app, "Where is Share?")
        XCTAssertEqual(marks, 1)
        app.ask("Turn hints first on")
        XCTAssertEqual(marks, 0)
        try await finish(app)
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    func testNothingIsKeptWithoutMarks() async throws {
        try start()
        answer("Sure.", "Fine.")
        try await ask(app, "Keep that there")
        try await ask(app, "Clear that")
        XCTAssertEqual(StubAPI.questions.count, 2, "Claude may know what is meant")
        for words in ["keep that", "clear that"] { XCTAssertFalse(app.mayAnswerItself(words), "Nothing is held up") }
        await app.shutdown()
    }

    /// "That" is the newest thing, and a board that is pointed at comes before it.
    func testABoardIsNotMistakenForAMark() async throws {
        let board = "@board flow \"Steps\"\n@node a \"One\"\n@node b \"Two\"\nThere."
        try start()
        answer(Self.ring, board, "Gone.")
        try await ask(app, "Where is Share?")
        app.ask("Keep that there")
        try await finish(app)
        try await ask(app, "How does that work?")
        let open = try XCTUnwrap(app.drawings.boards.first)
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Clear that")), "The board came last")
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Keep that there", board: open)))
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Keep that there", isAboutScreen: true)))
        XCTAssertEqual([app.drawings.boards.count, app.drawings.keeper.kept.count], [1, 1])
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Clear the marks")), .done)
        XCTAssertEqual([app.drawings.boards.count, app.drawings.keeper.kept.count], [1, 0])
        await app.shutdown()
    }

    func testClearEverythingTakesTheBoardsToo() async throws {
        try start()
        answer(Self.ring + "\n@board flow \"Steps\"\n@node a \"One\"\n@node b \"Two\"\nThere.")
        for sentence in ["Clear everything", "Clear that"] {
            StubAPI.reset()
            answer(Self.ring + "\n@board flow \"Steps\"\n@node a \"One\"\n@node b \"Two\"\nThere.")
            try await ask(app, "Where is Share?")
            XCTAssertEqual([app.drawings.boards.count, marks], [1, 1], sentence)
            app.ask(sentence)
            XCTAssertEqual([app.drawings.boards.count, marks], [0, 0], sentence)
            XCTAssertEqual(app.phase, .idle)
        }
        await app.shutdown()
    }

    /// An old mark is still up, and the sentence answers what Claude said.
    func testAnAnswerToClaudeIsNotTakenForTheMarks() async throws {
        try start()
        answer(Self.ring, "I would cut the second sentence.")
        try await ask(app, "Where is Share?")
        app.ask("Keep that there")
        try await finish(app)
        try await ask(app, "How is this text?")
        app.drawings.keeper.now = { .now + .seconds(60) }
        for sentence in [
            "No, keep it", "Keep it", "Keep this", "Keep that", "Leave it on", "Keep it on", "Keep it up", "Leave it there", "Don't delete that", "Keep the lines", "Keep that box",
        ] { XCTAssertNil(app.ownAnswer(to: Sentence(text: sentence)), sentence) }
        XCTAssertEqual(app.drawings.keeper.kept.count, 1)
        await app.shutdown()
    }

    /// "Should Bluetooth stay on?" with a fresh ring on its switch.
    func testLeaveItOnIsAboutTheSwitch() async throws {
        try start()
        answer(Self.ring + " Should it stay on?")
        try await ask(app, "Where is Bluetooth?")
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Leave it on")))
        await app.shutdown()
    }

    /// The pointer has to be somewhere. Only a circle around a board says that the board is meant.
    func testAPointerThatRestsOnABoardDoesNotCostTheMarks() async throws {
        let board = "@board flow \"Steps\"\n@node a \"One\"\n@node b \"Two\"\n"
        try start()
        answer(board + "There.", Self.ring, Self.ring)
        try await ask(app, "How does that work?")
        let open = try XCTUnwrap(app.drawings.boards.first)
        try await ask(app, "Where is Share?")
        for sentence in ["Keep that there", "Remove the Share ring"] {
            XCTAssertNil(app.marksAnswer(to: Sentence(text: sentence, board: open, isBoardCircled: true)), sentence)
        }
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Keep that there", board: open)), .says(AppState.wordsForKeeping))
        XCTAssertEqual(app.drawings.keeper.kept.count, 1)
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Clear that", board: open)), "Nothing newer than the board is up")
        try await ask(app, "Where is Share now?")
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Clear that", board: open)), .done)
        XCTAssertEqual([app.drawings.boards.count, app.drawings.keeper.kept.count, marks], [1, 1, 0])
        await app.shutdown()
    }

    func testOneMarkGoesAndTheOthersStay() async throws {
        try start()
        answer(Self.ring + "\n@circle 100 300 90 32 \"Send\"")
        try await ask(app, "Where is Share?")
        XCTAssertTrue(app.mayAnswerItself("Clear the Sha"))
        XCTAssertFalse(app.mayAnswerItself("Clear the downloads"), "Nothing is held up")
        app.ask("Clear the Share ring")
        XCTAssertEqual(app.phase, .idle)
        XCTAssertEqual(app.drawings.screens[0].shown.compactMap { $0.shown?.0 }, ["Send"])
        app.ask("Clear that")
        XCTAssertFalse(app.drawings.hasAnyMarks)
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    /// Text goes away when it is scrolled, and a button of the toolbar does not.
    func testTheWordsAreTrue() async throws {
        try start()
        answer("@underline 100 700 90 \"Here\"\nThere.", Self.ring, Self.ring + "\n@circle 100 300 90 32 \"Send\"")
        for (question, words) in [
            ("Where does it say so?", "It stays until you scroll there or press Escape."), ("Where is Share?", "It stays until you press Escape."),
            ("Which two?", "They stay until you scroll there or press Escape."),
        ] {
            try await ask(app, question)
            app.ask("Keep that there")
            try await finish(app)
            XCTAssertEqual(app.notice, words)
        }
        await app.shutdown()
    }

    /// Opening another app changes nothing under a kept mark, and a click in its window does.
    func testAStepTakesKeptMarksOnlyWhereItHappens() async throws {
        for (step, left) in [(HandCommand.open("Notes"), 1), (.focus(app: "Notes"), 1), (.click(.element(ElementID(1))), 0)] {
            StubAPI.reset()
            try start()
            answer("@underline 800 700 90 \"Here\"\nThere.")
            try await ask(app, "Where does it say so?")
            app.ask("Keep that there")
            try await finish(app)
            let window = DeskWindow(number: 7, process: 1, frame: TwoDisplays.laptop.frame)
            app.drawings.looked(at: [window])
            app.isActing = true
            await app.approach(Aim(point: nil, label: ""), for: step)
            app.isActing = false
            XCTAssertEqual(app.drawings.keeper.kept.count, left, "\(step)")
            await app.shutdown()
        }
    }

    // MARK: What was only pointed at

    func testYouMarkedTheWrongOneAfterAPoint() async throws {
        try start()
        answer(Self.ring, "@point 100 300 \"Send\"\nHere.", "Sorry, there.")
        try await ask(app, "Where is Share?")
        try await ask(app, "And Send?")
        try await ask(app, "You marked the wrong one")
        let prompt = try sent(2).prompt
        XCTAssertTrue(prompt.contains("What you marked last.") && prompt.contains("@point 100 300 \"Send\"") && !prompt.contains("@circle"), prompt)
        await app.shutdown()
    }

    func testKeepThatThereAfterAPoint() async throws {
        try start("Keep", "that", "there")
        answer("@point 830 320 \"Share\"\nHere.")
        try await ask(app, "Where is Share?")
        try await say()
        try await finish(app)
        let kept = try XCTUnwrap(app.drawings.keeper.kept.first?.screen)
        let place = try XCTUnwrap(kept.markedAreas.first).insetBy(dx: DrawnScreen.labelRoom, dy: DrawnScreen.labelRoom)
        XCTAssertEqual(place.width, Self.guess.width, accuracy: 0.5, "Right around its button")
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertEqual(app.notice, AppState.wordsForKeeping)
        await app.shutdown()
    }

    /// The companion points at a field, and then "clear that" is about what is in it.
    func testClearThatAfterAPointIsForClaude() async throws {
        try start()
        answer(Self.ring, "@point 830 320 \"Name\"\nIn this field.")
        try await ask(app, "Where is Share?")
        app.ask("Keep that there")
        try await finish(app)
        try await ask(app, "Where do I type the name?")
        for sentence in ["Clear that", "Clear it"] { XCTAssertNil(app.marksAnswer(to: Sentence(text: sentence)), sentence) }
        XCTAssertEqual(app.drawings.keeper.kept.count, 1)
        XCTAssertEqual(app.marksAnswer(to: Sentence(text: "Clear the marks")), .done)
        XCTAssertFalse(app.drawings.hasAnyMarks)
        await app.shutdown()
    }

    // MARK: What Claude is told

    func testYouMarkedTheWrongOneSaysWhichThatWas() async throws {
        try start()
        answer(Self.ring, "Sorry, this one.\n@circle 100 300 90 32 \"Send\"")
        try await ask(app, "Where is Share?")
        try await ask(app, "You marked the wrong one")
        let prompt = try sent(1).prompt
        let ring = try XCTUnwrap(prompt.split(separator: "\n").first { $0.hasPrefix("@circle") })
        XCTAssertTrue(ring.hasSuffix("\"Share\""), prompt)
        XCTAssertTrue(prompt.contains("What you marked last.") && prompt.hasSuffix("\n\nYou marked the wrong one"), prompt)
        app.ask("Clear the marks")
        try await ask(app, "Where is Share?")
        XCTAssertTrue(try sent(2).prompt.contains("the person has wiped it"))
        await app.shutdown()
    }

    func testAfterAMinuteOrWithoutMarksNothingIsTold() async throws {
        try start()
        answer(Self.ring, "One.", "Two.")
        try await ask(app, "Where is Share?")
        app.drawings.removeMarks()
        app.drawings.keeper.now = { .now + .seconds(61) }
        try await ask(app, "Who won the match?")
        XCTAssertFalse(try sent(1).prompt.contains("marked"))
        await app.shutdown()
    }

    /// It has a note of its own, which says that no place from before counts.
    func testAHandoverBringsNoPlaces() async throws {
        try start()
        answer(Self.ring, "Done that.")
        try await ask(app, "How do I share this?")
        try await ask(app, "Do it for me")
        XCTAssertTrue(try sent(1).prompt.contains("You marked, in this order"))
        XCTAssertFalse(try sent(1).prompt.contains("@circle"))
        await app.shutdown()
    }

    /// Between the last word and the question, with nothing marked.
    func testAnOrdinaryQuestionTakesNoLonger() async throws {
        try start()
        _ = app.marksAnswer(to: Sentence(text: "Where do I save this?"))
        let time = ContinuousClock().measure {
            for _ in 0 ..< 1000 {
                _ = app.marksAnswer(to: Sentence(text: "Where do I save this?"))
                _ = app.drawings.keeper.note(on: [])
            }
        }
        XCTAssertLessThan(time / 1000, .microseconds(50))
        print("Marks cost an ordinary question \(time / 1000)")
        await app.shutdown()
    }
}
