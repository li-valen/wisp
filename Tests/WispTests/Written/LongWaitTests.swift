import Combine
import WispCore
import XCTest
@testable import Wisp

/// What stands beside the ember when an answer lets wait for itself: what really goes on, and nothing else.
@MainActor
final class LongWaitTests: XCTestCase {
    private var clock = ManualClock(), wait = LongWait(), shown: [String] = []

    override func setUp() async throws {
        (clock, wait, shown) = (ManualClock(), LongWait(), [])
        wait.clock = clock
        wait.show = { [unowned self] in shown += [$0.rawValue] }
    }

    private func pass(_ milliseconds: Int) async throws {
        for _ in 0 ..< 20 { await Task.yield() }
        clock.advance(by: .milliseconds(milliseconds))
        try await Task.sleep(for: .milliseconds(20))
    }

    func testItIsSaidAfterAWhileAndCountsFromTheKeys() async throws {
        wait.begins(after: .milliseconds(400), with: .readingPage)
        try await pass(2_000)
        XCTAssertEqual(shown, [])
        try await pass(100)
        XCTAssertEqual(shown, ["Reading the page"])
        wait.goesOn(with: .askingAgain)
        wait.goesOn(with: .askingAgain)
        XCTAssertEqual(shown, ["Reading the page", "Asking again"], "From then on at once, and once")
    }

    func testNothingButThinkingIsNotWorthAWord() async throws {
        wait.begins(after: .zero, with: nil)
        try await pass(3_000)
        XCTAssertEqual(shown, [])
        wait.goesOn(with: .lookingCloser)
        XCTAssertEqual(shown, ["Looking closer"])
    }

    func testAnAnswerThatIsThereSaysNothing() async throws {
        wait.begins(after: .zero, with: .readingPage)
        try await pass(1_000)
        wait.ends()
        try await pass(3_000)
        wait.goesOn(with: .askingAgain)
        XCTAssertEqual(shown, [])
        wait.begins(after: .seconds(9), with: .readingPage)
        try await pass(0)
        XCTAssertEqual(shown, ["Reading the page"], "It is late already")
    }

    /// It takes the place of their own words, and goes with the first word of the answer.
    func testItStandsWhereTheirWordsStood() async throws {
        let paper = WrittenVoice()
        paper.clock = clock
        paper.show(heard: "What does this page say?")
        try await pass(250)
        XCTAssertEqual(paper.slip?.text.words, "“What does this page say?”")
        let first = paper.slip?.id
        paper.show(work: "Reading the page")
        XCTAssertEqual(paper.slip?.text.words, "Reading the page")
        XCTAssertNotEqual(paper.slip?.id, first, "Another slip, and not one that changes")
        XCTAssertEqual(paper.slip?.isQuestion, true, "It looks like that one, and a hidden ember has none")
        paper.answerBegins()
        XCTAssertNil(paper.slip)
        paper.add("Here it is.")
        paper.show(work: "Reading the page")
        XCTAssertEqual(paper.slip?.text.words, "Here it is.", "Never in the place of an answer")
    }
}

/// The same in whole questions, with a Claude that takes its time.
@MainActor
final class LongWaitQuestionTests: CostTestCase {
    private var slips: [String] = [], watching: Set<AnyCancellable> = []

    private func slow(_ replies: CountedAPI.Reply...) throws -> (AppState, ManualClock) {
        let app = try app(replies.count == 1 ? CountedAPI.session(replies[0]) : CountedAPI.session(replies[0], replies[1])), clock = ManualClock()
        app.longWait.clock = clock
        app.speaker.paper.$slip.compactMap { $0?.text.words }.sink { [weak self] in self?.slips += [$0] }.store(in: &watching)
        return (app, clock)
    }

    func testAQuestionThatGoesOutOnceMoreSaysSo() async throws {
        let (app, clock) = try slow(.init(status: 500), .init(after: 0.4))
        app.ask("Where is Save?")
        try await eventually("it waits") { clock.sleeping == 1 }
        clock.advance(by: .seconds(3))
        try await eventually("it is said") { slips.contains("Asking again") }
        try await finish(app)
        XCTAssertEqual(slips.filter { $0 == "Asking again" }.count, 1)
        XCTAssertEqual(heard.all, ["From the API."], "It is never said aloud")
        XCTAssertNil(app.notice)
        await app.shutdown()
    }

    func testAnOrdinaryQuestionThatTakesLongOnlyThinks() async throws {
        let (app, clock) = try slow(.init(after: 0.5))
        app.ask("Where is Save?")
        try await eventually("it waits") { clock.sleeping == 1 }
        clock.advance(by: .seconds(3))
        try await finish(app)
        XCTAssertFalse(slips.contains { LongWait.Work(rawValue: $0) != nil }, "\(slips)")
        await app.shutdown()
    }

    func testWhatWasStoppedWaitsForNothing() async throws {
        let (app, clock) = try slow(.init(after: 5))
        app.ask("Summarize this page")
        try await eventually("it waits") { clock.sleeping == 1 }
        app.cancel()
        try await eventually("nobody waits") { clock.sleeping == 0 }
        await app.shutdown()
    }
}

/// Nobody has heard the excuse, so the wait is as long as two answers.
@MainActor
final class LongWaitExcuseTests: TogetherTestCase {
    func testAnExcuseThatIsAskedAboutOnceMoreSaysSo() async throws {
        answer("I can't tell from here when it closes.", "It closes at nine.")
        let app = try await wisp(), clock = ManualClock()
        app.longWait.clock = clock
        StubAPI.pace = 0.05
        var slips: [String] = []
        let watching = app.speaker.paper.$slip.compactMap { $0?.text.words }.sink { slips += [$0] }
        app.ask("When does the library close?")
        try await eventually("it waits") { clock.sleeping == 1 }
        clock.advance(by: .seconds(3))
        try await eventually("Claude is asked once more") { StubAPI.questions.count == 2 }
        try await finish(app)
        XCTAssertEqual(slips.filter { $0 == "Asking again" }.count, 1, "\(slips)")
        XCTAssertEqual(heard.all, ["It closes at nine."])
        watching.cancel()
        await app.shutdown()
    }

    /// "The ..." can be both for a whole sentence, and the ember is not to wait for that.
    func testTheEmberSetsOutWhileItCanStillBeAnExcuse() async throws {
        answer("@circle 100 100 80 40 \"Share\"\nThe button for that is up here in the corner.\n")
        let app = try await wisp()
        StubAPI.pace = 0.08
        app.ask("Where is the share button?")
        try await eventually("it is on its way") { self.companion.calls.contains("set out") }
        XCTAssertEqual(heard.all, [])
        XCTAssertEqual(companion.drawn, 0)
        try await finish(app)
        XCTAssertEqual(companion.calls.filter { $0 == "set out" }.count, 1)
        XCTAssertEqual(companion.drawn, 1)
        await app.shutdown()
    }
}
