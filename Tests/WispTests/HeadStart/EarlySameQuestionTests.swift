import HeadStartCore
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// An early question has to be just what the real one would be, and it is thrown away as soon as anything of it is different.
@MainActor
final class EarlySameQuestionTests: EarlyTestCase {
    private static let flow = "@board flow \"Login\"\n@node a \"Sign in\" start\nThere."
    private static let math = "@board math \"The kernel\"\n@math \"T(0) = 0\"\nThere."

    /// Puts something on a board first, if wanted.
    private func ready(_ words: String, isOn: Bool = true, board: String? = nil) async throws -> AppState {
        let app = try app(words, isOn: isOn)
        guard let board else { return app }
        answer(board)
        app.ask("Draw it")
        try await finish(app)
        XCTAssertEqual(app.drawings.boards.count, 1)
        return app
    }

    // MARK: - The same to the last word

    /// Asks the same thing with a head start and without, each time in a new app, and compares all that Claude got.
    private func assertSameQuestion(
        _ words: String, board: String? = nil, says part: String, line: UInt = #line, _ change: (AppState) -> Void = { _ in }
    ) async throws {
        var questions: [Sent] = []
        for isOn in [true, false] {
            forgetQuestions()
            let app = try await ready(words, isOn: isOn, board: board)
            change(app)
            let before = StubAPI.questions.count
            try await hold(app) { XCTAssertEqual(StubAPI.questions.count - before, isOn ? 1 : 0, "\(words): early", line: line) }
            XCTAssertEqual(StubAPI.questions.count, before + 1, "\(words): \(isOn ? "the early one counts" : "once")", line: line)
            questions += [try sent(before)]
            await app.shutdown()
        }
        XCTAssertTrue(questions[0].prompt.contains(part), "\(words): \(questions[0].prompt)", line: line)
        // The recognizer may add a question mark at the end, and by then Claude has got the words without it.
        XCTAssertEqual(questions[0].prompt, questions[1].prompt.trimmingCharacters(in: ["?"]), line: line)
        XCTAssertEqual(questions[0].texts.dropLast(), questions[1].texts.dropLast(), line: line)
        XCTAssertEqual(questions[0].earlier, questions[1].earlier, line: line)
        XCTAssertEqual(questions[0].pictures, questions[1].pictures, line: line)
        XCTAssertEqual([questions[0].system, questions[0].model], [questions[1].system, questions[1].model], line: line)
    }

    func testAnOrdinaryQuestionWithItsListOfControls() async throws {
        try await assertSameQuestion("where do I find the chart button", says: "e1 button \"Send\"")
    }

    func testAQuestionAboutSeveralThings() async throws {
        try await assertSameQuestion("what do all of these buttons do", says: "one after the other")
    }

    func testAQuestionThatMayNeedAReflex() async throws {
        try await assertSameQuestion("play this game for me", says: " reflex 60 ")
    }

    func testAQuestionThatMayNeedASolver() async throws {
        try await assertSameQuestion("what is the best move for white here", says: " solver \"")
    }

    func testAQuestionAboutAnOpenBoard() async throws {
        try await assertSameQuestion("add a second step after this", board: Self.flow, says: "The board that is open now")
    }

    func testAQuestionAboutAText() async throws {
        try await assertSameQuestion("make this sound more formal", board: "@board text \"To Anna\"\n@text \"Hi Anna,\"\nThere.", says: "@text 1 \"Hi Anna,\"")
    }

    /// From before Wisp was started again. It is closed, and no picture shows it.
    func testAQuestionAboutATextThatIsClosed() async throws {
        try await assertSameQuestion("make this sound more formal", says: "It is closed, and opens again when you change it:\n@board text \"Reply to Anna\"") { app in
            app.shelf.keep(ShelfFixture.entry(ShelfFixture.text))
            app.recalled = RecalledTalk(began: .distantPast, last: .distantPast)
        }
    }

    /// Holding the keys only pauses an answer. It has to be over before the question goes out, or the two would not know the same of it.
    func testAQuestionInTheMiddleOfAnAnswer() async throws {
        let app = try app()
        (StubAPI.answer, StubAPI.pace) = (["First this. "] + Array(repeating: "Then that. ", count: 60), 0.3)
        app.ask("How does it work?")
        try await eventually("it talks") { heard.all.count > 1 }
        (StubAPI.answer, StubAPI.pace) = (["In the toolbar."], 0)
        try await hold(app) { XCTAssertEqual(StubAPI.questions.count, 2, "early") }
        XCTAssertEqual(StubAPI.questions.count, 2, "the early one counts")
        XCTAssertEqual(app.lastReply, "In the toolbar.")
        await app.shutdown()
    }

    func testAProblemWithHintsFirst() async throws {
        try await assertSameQuestion("how do I do exercise seven", says: "Tutor mode is on.") { $0.defaults.set(true, forKey: Switch.hintsFirst.rawValue) }
    }

    /// The last task was stopped, and the early question has to say so in the same words.
    func testAQuestionAfterATaskThatWasStopped() async throws {
        try await assertSameQuestion("go on with that please now", says: "It was not finished: they stopped it.", Self.stopATask)
    }

    private static func stopATask(_ app: AppState) {
        app.hands.log.note(.began(.open("Notes"), Aim()))
        app.hands.log.end(.stopped(.app))
    }

    func testARequestForLaTeX() async throws {
        try await assertSameQuestion("give me the latex for this", says: "This asks for the LaTeX")
    }

    /// With the sharp picture and the selected text, of which each is taken once more at the release.
    func testACheckOfAProof() async throws {
        try await assertSameQuestion("please check my proof on the screen", says: "Let v be in the kernel.")
    }

    func testAProofCheckUsesTheVerySamePictureTwice() async throws {
        let app = try app("please check my proof on the screen")
        try await hold(app) { XCTAssertEqual(mac.sharpPicturesTaken, 1) }
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertEqual(mac.sharpPicturesTaken, 1)
        XCTAssertFalse(try sent(0).prompt.contains("controls"))
        await app.shutdown()
    }

    /// The check begins with the real question and not with a guess that nobody meant.
    func testAnEarlyQuestionBeginsNoCheck() async throws {
        let app = try app("please check my proof on the screen")
        app.beginListening()
        try await pass(Self.longHold)
        XCTAssertEqual(StubAPI.questions.count, 1)
        app.abandonListening()
        XCTAssertNil(app.proofs.following("next gap"), "no check is open")
        app.ask("please check my proof on the screen")
        try await finish(app)
        XCTAssertNotNil(app.proofs.following("next gap"))
        await app.shutdown()
    }

    private static let marked = "@circle 100 100 60 30 \"Save\"\n" + flow

    /// The marks are still up when the early question goes out, and gone when the real one does.
    func testAQuestionAboutWhatWasMarked() async throws {
        try await assertSameQuestion("you marked the wrong one there", board: Self.marked, says: "@circle 100 100 60 30 \"Save\"")
        try await assertSameQuestion("you marked the wrong one there", board: Self.marked, says: "The person keeps these marks") { XCTAssertTrue($0.drawings.keepMarks()) }
        try await assertSameQuestion("you marked the wrong one there", board: "@point 130 115 \"Save\"\n" + Self.flow, says: "@point 130 115 \"Save\"")
    }

    // MARK: - Anything different

    /// Asks early, changes one thing, and expects a new question without any trace of the first answer.
    private func assertAskedAnew(
        _ words: String = "where do I find the chart button", board: String? = nil, because change: String, line: UInt = #line,
        _ makeChange: (AppState) -> Void
    ) async throws {
        forgetQuestions()
        let app = try await ready(words, board: board)
        let before = StubAPI.questions.count
        let said = heard.all.count
        answer("Too early.\n@do key cmd+n\n@board flow \"Wrong\"\n@node a \"Wrong\"", "Just right.")
        try await hold(app) {
            XCTAssertEqual(StubAPI.questions.count, before + 1, change, line: line)
            makeChange(app)
        }
        XCTAssertEqual(StubAPI.questions.count, before + 2, change, line: line)
        XCTAssertEqual(Array(heard.all.dropFirst(said)), ["Just right."], change, line: line)
        XCTAssertEqual(hands.performed, [], change, line: line)
        XCTAssertFalse(app.drawings.boards.contains { $0.board.title == "Wrong" }, change, line: line)
        XCTAssertFalse(app.shelf.entries.contains { $0.title == "Wrong" }, change, line: line)
        XCTAssertFalse(app.conversation.exchanges.contains { $0.assistant.contains("Too early") }, change, line: line)
        await app.shutdown()
    }

    func testAnotherWindowPointerClickOrPage() async throws {
        let mac = mac
        try await assertAskedAnew(because: "another window") { _ in mac.front = "1/2" }
        try await assertAskedAnew(because: "the pointer has moved") { _ in mac.pointer = CGPoint(x: 100, y: 100) }
        try await assertAskedAnew(because: "something was clicked or scrolled") { _ in mac.inputs += 1 }
        try await assertAskedAnew(because: "the page has loaded") { _ in mac.page = 0.4 }
    }

    /// No picture shows a control that has changed its name, and the numbers of the list would be wrong.
    func testAnotherListOfControls() async throws {
        let hands = ChangingHands()
        self.hands = hands
        try await assertAskedAnew(because: "a control has another name") { _ in hands.name = "Send later" }
    }

    func testABoardThatWasClosed() async throws {
        try await assertAskedAnew("add a second step after this", board: Self.flow, because: "the board was closed") {
            $0.drawings.close($0.drawings.boards[0].id)
        }
    }

    /// The person goes on while Claude writes, and the marks belong to what was in front in the picture that Claude has.
    func testMarksOfAnEarlyAnswerStandOnTheWindowsOfItsPictures() async throws {
        let chrome = DeskWindow(number: 7, process: 100, frame: TwoDisplays.laptop.frame), slack = DeskWindow(number: 8, process: 200, frame: TwoDisplays.laptop.frame)
        mac.desk = [chrome, slack]
        let app = try app()
        answer("@circle 100 100 60 30 \"Save\"\nThere.")
        try await hold(app) { mac.desk = [slack, chrome] }
        XCTAssertEqual(StubAPI.questions.count, 1, "The early one counts")
        XCTAssertEqual(app.drawings.keeper.windows, [7])
        await app.shutdown()
    }

    func testMarksThatWereTakenAway() async throws {
        try await assertAskedAnew("you marked the wrong one there", board: Self.marked, because: "the marks were wiped") { $0.drawings.wipeMarks() }
    }

    func testASwitchThatChangesTheQuestion() async throws {
        try await assertAskedAnew("how do I do exercise seven", because: "hints first is on") { $0.defaults.set(true, forKey: Switch.hintsFirst.rawValue) }
        try await assertAskedAnew(because: "drawing is off") { $0.defaults.set(false, forKey: Switch.drawings.rawValue) }
        try settings().removeObject(forKey: Switch.drawings.rawValue)
        try settings().removeObject(forKey: Switch.hintsFirst.rawValue)
        try await assertAskedAnew(because: "nothing is asked before risky steps") { $0.defaults.set(false, forKey: Switch.askBeforeRisky.rawValue) }
        try await assertAskedAnew(because: "another model") { $0.model = .opus }
    }

    func testAnotherSelectionInAProof() async throws {
        let mac = mac
        try await assertAskedAnew("please check my proof on the screen", because: "something else is selected") { _ in mac.selection = "Let v be zero." }
    }

    func testATaskThatWasForgotten() async throws {
        forgetQuestions()
        let app = try app("go on with that please now")
        Self.stopATask(app)
        answer("Too early.", "Just right.")
        try await hold(app) {
            XCTAssertEqual(StubAPI.questions.count, 1)
            app.hands.log.forget()
        }
        XCTAssertEqual(StubAPI.questions.count, 2)
        XCTAssertEqual(heard.all, ["Just right."])
        XCTAssertFalse(try sent(1).prompt.contains("not finished"))
        await app.shutdown()
    }

    func testAConversationThatWasForgotten() async throws {
        try await assertAskedAnew("add a second step after this", board: Self.flow, because: "the conversation was forgotten") { $0.clearHistory() }
    }

    // MARK: - Circles

    /// Goes around in 400 ms, and ends where it began.
    private func circle(_ app: AppState, around middle: CGPoint) async throws {
        let start = ContinuousClock.now
        while case let time = start.duration(to: .now) / .milliseconds(400), time < 1 {
            let angle = 2 * Double.pi * time
            mac.pointer = CGPoint(x: middle.x + 80 * cos(angle) - 80, y: middle.y + 60 * sin(angle))
            try await pass(8)
        }
        mac.pointer = middle
        try await pass(200)
    }

    func testSomethingThatIsCircledMakesTheEarlyAnswerWrong() async throws {
        let app = try app("what does this one do here")
        answer("Too early.", "The one in the circle.")
        try await hold(app) {
            XCTAssertEqual(StubAPI.questions.count, 1)
            try await circle(app, around: mac.pointer)
            XCTAssertTrue(app.trail.isMarking)
        }
        XCTAssertEqual(StubAPI.questions.count, 2)
        XCTAssertEqual(heard.all, ["The one in the circle."])
        XCTAssertFalse(try sent(0).prompt.contains("marked with the pointer"))
        XCTAssertTrue(try sent(1).prompt.contains("marked with the pointer"))
        XCTAssertEqual(try sent(1).pictures.count, 2, "with the close-up")
        await app.shutdown()
    }

    func testNothingGoesOutAfterACircle() async throws {
        let app = try app("what does this one do here")
        app.beginListening()
        try await circle(app, around: mac.pointer)
        try await pass(1500)
        XCTAssertEqual(StubAPI.questions.count, 0)
        XCTAssertEqual(mac.picturesTaken, 0)
        app.finishListening()
        try await finish(app)
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }
}

/// One control whose name a test changes.
private final class ChangingHands: NotedHands, @unchecked Sendable {
    nonisolated(unsafe) var name = "Send"

    override func read() async throws -> ElementList {
        let list = try await super.read()
        let button = ScreenElement(id: ElementID(1), kind: .button, name: name, frame: CGRect(x: 10, y: 10, width: 60, height: 8))
        return ElementList(app: list.app, elements: [button])
    }
}
