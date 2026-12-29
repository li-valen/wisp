import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// How long it took until an answer could be seen. A flight there is no ink yet.
@MainActor
final class FirstInkTests: CostTestCase {
    /// A companion that takes its time.
    private final class SlowCompanion: Companion {
        var flight = 0.2
        func show() {}
        func hide() {}
        func fly(to target: CGPoint, label: String, tint: MarkTint, within limit: Double) -> Double { flight }
        func visit(_ target: CGPoint, label: String) {}
        func draw(_ job: PenJob) -> Double { flight }
        func hurry(within limit: Double) {}
        func returnHome() {}
    }

    private let start = ContinuousClock.now

    func testAMarkCountsOnceTheCompanionIsThere() async throws {
        let app = try app(CountedAPI.session(.init(text: "@circle 300 300 90 30 \"this\"\nHere it is.\n"))), companion = SlowCompanion()
        app.overlay = companion
        try await ask(app)
        let times = try XCTUnwrap(app.record.times), ink = try XCTUnwrap(times.reached[.firstInk]), text = try XCTUnwrap(times.reached[.firstText])
        XCTAssertGreaterThanOrEqual(ink - text, .milliseconds(195))
        XCTAssertEqual(app.record.shownTimes?.reached[.firstInk], ink, "The panel has it, whichever of the two was first")
        XCTAssertTrue(app.report().text.contains("First thing to see"))
        await app.shutdown()
    }

    func testABoardCountsWhenItOpensAndWordsAloneNever() async throws {
        for (answer, isSeen) in [("Two steps.\n@board flow \"How\"\n@node a \"One\"\n@node b \"Two\"\n@edge a b\nThat is all.\n", true), ("Good morning.\n", false)] {
            let app = try app(CountedAPI.session(.init(text: answer)))
            try await ask(app)
            XCTAssertEqual(app.record.times?.reached[.firstInk] != nil, isSeen, answer)
            await app.shutdown()
        }
    }

    func testWhatWasStoppedOnTheWayWasNeverSeen() async throws {
        let app = try app(CountedAPI.session(.init()))
        app.record.begin(isSpoken: false)
        app.inkComes(in: 0.1)
        app.cancel()
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNil(app.record.times?.reached[.firstInk])
        app.inkComes(in: 0.02)
        app.inkComes(in: 0)
        let first = try XCTUnwrap(app.record.times?.reached[.firstInk])
        try await Task.sleep(for: .milliseconds(60))
        app.inkComes(in: 0)
        XCTAssertEqual(app.record.times?.reached[.firstInk], first)
        await app.shutdown()
    }

    func testTheLineSaysHowLongItTook() {
        func words(_ reached: [Milestone: Duration]) -> String? {
            reached.reduce(StepTimes(isSpoken: true, at: start)) { $0.reaching($1.key, at: start + $1.value) }.words(in: Locale(identifier: "en_US"))
        }
        XCTAssertEqual(words([.firstInk: .milliseconds(2_140), .firstSound: .milliseconds(2_460)]), "Something to see after 2.1 s, to hear after 2.5 s.")
        XCTAssertEqual(words([.firstInk: .seconds(2)]), "Something to see after 2.0 s.")
        XCTAssertEqual(words([.firstSound: .seconds(1)]), "Something to hear after 1.0 s.")
        XCTAssertNil(words([.firstText: .seconds(1)]))
    }

    /// The panel shows an answer as soon as all of it is here, and the first mark of a short one can come after that. The next question changes nothing there.
    func testALateMarkCountsForTheAnswerThatIsShown() {
        let record = AnswerRecord()
        record.begin(isSpoken: false, at: start)
        record.settle()
        record.mark(.firstInk, at: start + .seconds(1))
        XCTAssertEqual(record.shownTimes?.reached, [.firstInk: .seconds(1)])
        record.begin(isSpoken: false, at: start + .seconds(5))
        record.mark(.firstInk, at: start + .seconds(6))
        XCTAssertEqual(record.shownTimes?.start, start)
    }
}
