import WispCore
import XCTest
@testable import WispCanvas
@testable import Wisp

/// What is asked for while the held rungs still arrive, and what becomes of them when they do not arrive whole.
@MainActor
final class TutorArrivalTests: TutorTestCase {
    /// The later rungs, a few letters at a time.
    private var rest: [String] { pieces(Self.rungs[1...].joined(separator: "@hold\n"), of: 12) }

    func testShowMeRightAfterTheNudgeGoesOnWithTheSameAnswer() async throws {
        let app = try app()
        try await askSlowly(app, rest)
        app.ask("Show me the answer")
        try await quiet(app) { heard.all.count == 5 }
        XCTAssertEqual(heard.all, Self.words.flatMap { $0 })
        XCTAssertEqual(StubAPI.questions.count, 1, "Nothing was cut off, so nothing has to be asked again")
        XCTAssertEqual(app.drawings.boards.first?.board.math.lines.count, 4)
        XCTAssertNil(app.tutor.ladder)
        await app.shutdown()
    }

    func testHoldingTheKeysCutsNothingOff() async throws {
        let app = try app(hearing: SpokenScript(timedWords: [.init("Show", 50...250), .init("me", 250...400)]))
        try await askSlowly(app, rest)
        app.beginListening()
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(app.phase, .listening)
        app.finishListening()
        try await quiet(app) { heard.all.count == 5 }
        XCTAssertEqual(heard.all, Self.words.flatMap { $0 })
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    func testEachRungIsOfferedAsSoonAsItIsHere() async throws {
        let app = try app()
        var offers: [Tutor.Offer] = []
        let watch = app.tutor.$offer.sink { offers += [$0] }
        try await askSlowly(app, rest + Array(repeating: "And so on. ", count: 60))
        try await eventually("the nudge is over", within: 15) { app.phase == .idle }
        XCTAssertTrue(app.tutor.offer.isMoreToCome, "Wisp is quiet while the rest arrives, and not silently speaking")
        try await eventually("all of it is here", within: 15) { !app.tutor.offer.isMoreToCome }
        XCTAssertEqual(offers.map(\.left).filter { $0 > 0 }, [1, 2, 3])
        watch.cancel()
        await app.shutdown()
    }

    func testAnotherHintWaitsForARungThatIsHalfHere() async throws {
        let app = try app()
        try await askSlowly(app, rest)
        app.ask("Another hint")
        XCTAssertEqual(app.phase, .thinking, "There is nothing to tell yet")
        try await quiet(app) { heard.all.count > 1 }
        XCTAssertEqual(heard.all, Self.words[0] + Self.words[1])
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    func testAQuestionForClaudeCutsTheRest() async throws {
        let app = try app()
        try await askSlowly(app, [Self.rungs[1] + "@hold\n"] + Array(repeating: "half ", count: 400))
        try await eventually("the second rung is here") { app.tutor.rungsLeft == 1 }
        (StubAPI.answer, StubAPI.pace) = (["Yes, that is it."], 0)
        try await ask(app, "Is it because the kernel is zero?")
        XCTAssertEqual(heard.all.last, "Yes, that is it.")
        XCTAssertTrue(try XCTUnwrap(request().texts.last).contains("They heard 1 part of your last answer"))
        XCTAssertNil(app.tutor.ladder)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNil(app.tutor.ladder, "The old answer adds nothing any more")
        await app.shutdown()
    }

    /// Claude Code takes the next question only once the old answer has ended, which must not add to the wait after the keys go up.
    func testAnotherQuestionCutsTheRestWhileItIsStillBeingSaid() async throws {
        let app = try app(hearing: SpokenScript(timedWords: [
            .init("What", 50...120), .init("does", 120...200), .init("ker", 200...300), .init("mean", 300...400), .init("here", 400...500),
        ]))
        try await askSlowly(app, [Self.rungs[1] + "@hold\n"] + Array(repeating: "half ", count: 400))
        try await eventually("the second rung is here") { app.tutor.rungsLeft == 1 }
        app.beginListening()
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(app.tutor.ladder?.isArriving, true, "It could still be a wish")
        try await eventually("the old answer was stopped") { app.tutor.ladder?.isArriving == false }
        XCTAssertEqual(app.phase, .listening, "The keys are still down")
        XCTAssertEqual(app.tutor.rungsLeft, 1, "What is here stays, in case that this comes to nothing")
        app.cancel()
        await app.shutdown()
    }

    func testNothingMoreComesOverAConnectionThatIsOff() async throws {
        for isSwitched in [false, true] {  // the choice is saved, so the switch comes last
            let app = try app()
            heard.forget()
            try await askSlowly(app, [Self.rungs[1] + "@hold\n"] + Array(repeating: "half ", count: 400))
            try await eventually("the second rung is here") { app.tutor.rungsLeft == 1 }
            if isSwitched { app.use(.plan) } else { app.removeKey() }
            XCTAssertEqual(app.tutor.offer, .init(left: 1, isMoreToCome: true))
            XCTAssertEqual(app.tutor.ladder?.isArriving, false)
            await app.shutdown()
        }
    }

    /// The same with the official command, whose process has to end one answer before it takes the next question.
    func testAQuestionStopsTheReadingOnAPlanToo() async throws {
        let client = PlanClient(setup: try setup())
        let tutor = Tutor(window: { nil })
        tutor.begin(isOn: true, for: "slow")
        let old = await client.ask(images: [], prompt: "slow", model: .opus, system: "S")
        for try await piece in old {
            XCTAssertEqual(tutor.words(in: "Look." + "\n@hold\n" + piece), "Look.\n\n")
            if tutor.isHolding { break }
        }
        XCTAssertEqual(tutor.finish(readingOn: old) { XCTFail("It was not lost: \($0)") }, "")
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(tutor.ladder?.isArriving, true, "The process still writes")

        XCTAssertEqual(tutor.stopped(), "")
        XCTAssertEqual(tutor.ladder?.isArriving, true, "Stopping the voice does not stop that")
        tutor.begin(isOn: true, for: "hello")
        XCTAssertEqual(tutor.ladder?.isCut, true)
        var told = ""
        for try await piece in await client.ask(images: [], prompt: "hello", model: .opus, system: "S") { told += tutor.words(in: piece) }
        XCTAssertEqual(told, "Hello there.")
        XCTAssertNil(tutor.ladder)
        XCTAssertEqual(try launches().count, 1, "The process that knows the conversation stays")
        await client.shutdown()
    }

    // MARK: Lost on the way

    /// The connection is lost in the middle of the third rung.
    private func lost() async throws -> AppState {
        let app = try app()
        StubAPI.stop = nil
        try await askSlowly(app, [Self.rungs[1] + "@hold\n@math \"= 0 + 0\"\nEach ha"])
        try await eventually("it broke off") { app.tutor.ladder?.isCut == true }
        try await quiet(app)
        XCTAssertEqual(app.tutor.offer, .init(left: 1, isMoreToCome: true), "Nobody has to know before more is asked for")
        (StubAPI.answer, StubAPI.pace, StubAPI.stop) = (["Each half lands on zero.\n@hold\nDone."], 0, "end_turn")
        return app
    }

    func testAHalfRungIsGoneAndTheWholeOnesStay() async throws {
        let app = try await lost()
        let spoken = try await say(app, "Another hint")
        XCTAssertEqual(spoken, Self.words[1])
        XCTAssertEqual(app.drawings.boards.first?.board.math.lines.count, 2)
        XCTAssertEqual(StubAPI.questions.count, 1)
        try await ask(app, "Another hint")
        XCTAssertEqual(StubAPI.questions.count, 2, "The third rung is gone")
        XCTAssertTrue(try XCTUnwrap(request().texts.last).contains("heard 2 parts"), "Claude may think that it said everything")
        await app.shutdown()
    }

    func testShowMeFetchesAnEndThatIsMissing() async throws {
        let app = try await lost()
        let spoken = try await say(app, "Show me")
        XCTAssertEqual(spoken, [Self.words[1][0], "Each half lands on zero.", "Done."], "No word about it, and nothing is held back")
        XCTAssertEqual(StubAPI.questions.count, 2)
        let last = try XCTUnwrap(request().texts.last)
        XCTAssertTrue(last.hasSuffix("They heard 2 parts of your last answer and have not seen the rest.\n\nShow me"), last)
        XCTAssertTrue(last.contains("T(u + v)"), "Claude knows how far the board is: \(last)")
        XCTAssertFalse(last.contains("Tutor mode is on"), last)
        await app.shutdown()
    }

    func testWhenThatFailsTooTheVoiceIsNotCutOff() async throws {
        let app = try await lost()
        (StubAPI.answer, StubAPI.stop) = ([], nil)
        app.ask("Show me")
        try await eventually("it failed", within: 15) { if case .failed = app.phase { true } else { false } }
        XCTAssertEqual(heard.all, Self.words[0] + Self.words[1])
        XCTAssertFalse(app.speaker.isSpeaking)
        await app.shutdown()
    }

    /// An answer that was refused must not be sent again, and must not be told.
    func testARefusalTakesBackWhatIsHeldBack() async throws {
        let app = try app()
        StubAPI.stop = "refusal"
        try await askSlowly(app, [Self.rungs[1] + "@hold\nEach half"])
        try await eventually("it was refused") { app.tutor.ladder == nil }
        XCTAssertEqual(app.conversation.exchanges, [])
        try await quiet(app)

        heard.forget()
        try await askSlowly(app, [Self.rungs[1] + "@hold\n"] + Array(repeating: "half ", count: 30))
        app.ask("Show me")
        try await eventually("whoever waits for it hears about it", within: 15) {
            app.phase == .failed(ClaudeError.refused.localizedDescription)
        }
        await app.shutdown()
    }

    // MARK: A question that comes to nothing

    func testAnAttemptThatIsStoppedKeepsTheHints() async throws {
        let app = try app()
        StubAPI.answer = pieces(Self.ladder, of: 9)
        try await ask(app, "How do I do exercise 7?")
        (StubAPI.answer, StubAPI.pace) = (["Yes, that is it."], 5)
        app.ask("Is it because the kernel is zero?")
        try await eventually("it was sent") { StubAPI.questions.count == 2 }
        XCTAssertEqual(app.phase, .thinking)
        app.cancel()
        try await goesOn(app)
        XCTAssertEqual(StubAPI.questions.count, 2)
        await app.shutdown()
    }

    func testAnAttemptThatFailsKeepsTheHints() async throws {
        let app = try app()
        StubAPI.answer = pieces(Self.ladder, of: 9)
        try await ask(app, "How do I do exercise 7?")
        (StubAPI.answer, StubAPI.stop) = ([], nil)
        app.ask("Is it because the kernel is zero?")
        try await eventually("it failed", within: 15) { if case .failed = app.phase { true } else { false } }
        try await goesOn(app)
        await app.shutdown()
    }

    /// The second rung comes at once, on the board of the first, and nothing is remembered of the question in between.
    private func goesOn(_ app: AppState) async throws {
        XCTAssertEqual(app.tutor.rungsLeft, 3)
        let count = StubAPI.questions.count
        let spoken = try await say(app, "Another hint")
        XCTAssertEqual(spoken, Self.words[1])
        XCTAssertEqual(StubAPI.questions.count, count)
        XCTAssertEqual(app.drawings.boards.map(\.board.math.lines.count), [2])
        XCTAssertEqual(app.conversation.exchanges.map(\.user), ["How do I do exercise 7?"])
        XCTAssertEqual(app.conversation.exchanges.first?.assistant, Self.words[0][0] + " " + Self.words[1][0])
    }
}
