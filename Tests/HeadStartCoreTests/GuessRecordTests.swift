import HeadStartFakes
import XCTest
@testable import HeadStartCore

@MainActor
final class GuessRecordTests: HeadStartTestCase {
    private let cost = TokenCount(input: 4000, output: 50)

    private func record(_ outcomes: [GuessOutcome]) -> GuessRecord {
        outcomes.reduce(GuessRecord()) { $0.adding($1, spent: cost) }
    }

    func testCountsWhatWasRightAndWhatTheRestCost() {
        let record = record([.right, .wordsChanged, .right, .abandoned, .screenChanged, .failed])
        XCTAssertEqual(record.sent, 6)
        XCTAssertEqual(record.right, 2)
        XCTAssertEqual(record.wasted, TokenCount(input: 16_000, output: 200))
        XCTAssertEqual(try XCTUnwrap(record.shareRight), 2.0 / 5, accuracy: 0.001, "a failed connection is no wrong guess")
        XCTAssertNil(GuessRecord().shareRight)
    }

    func testRestsWhenMostGuessesMiss() {
        XCTAssertTrue(record([.wordsChanged, .wordsChanged, .wordsChanged, .wordsChanged, .wordsChanged]).mayGuess, "too few to tell")
        XCTAssertFalse(record(Array(repeating: .wordsChanged, count: 6)).mayGuess)
        XCTAssertTrue(record([.right, .wordsChanged, .right, .wordsChanged, .right, .wordsChanged]).mayGuess, "half is not most")
        XCTAssertTrue(record(Array(repeating: .failed, count: 20)).mayGuess)
    }

    func testTriesAgainAfterARestAndRestsLongerIfThatMisses() {
        var record = record(Array(repeating: .wordsChanged, count: 6))
        for expected in [10, 20, 40, 40] {
            for _ in 0..<expected {
                XCTAssertFalse(record.mayGuess)
                record = record.afterQuestionWithoutGuess()
            }
            XCTAssertTrue(record.mayGuess)
            record = record.adding(.wordsChanged, spent: cost)
        }
        XCTAssertFalse(record.mayGuess)
        record = record.adding(.right, spent: cost)
        XCTAssertTrue(record.mayGuess, "a right guess ends the rest")
        XCTAssertTrue(record.adding(.wordsChanged, spent: cost).mayGuess, "and starts the count anew")
    }

    func testARestingRecordKeepsTheHoldFromGuessing() async throws {
        start(record: record(Array(repeating: .wordsChanged, count: 6)))
        headStart.pressed()
        let last = await say("what is the capital of France", from: 300)
        assertFresh(try await finish(at: last + 1500, with: "what is the capital of France"))
        XCTAssertTrue(work.asked.isEmpty)
        XCTAssertEqual(headStart.record.rest, 9)
    }

    func testTheMissThatStartsARestIsNotPartOfIt() async throws {
        start(record: record(Array(repeating: .wordsChanged, count: 5)))
        headStart.pressed()
        let last = await say("what is the capital of France", from: 300)
        assertFresh(try await finish(at: last + 1500, with: "never mind"))
        XCTAssertEqual(headStart.record.rest, 10)
    }

    func testAnAbandonedHoldDoesNotShortenTheRest() async {
        start(record: record(Array(repeating: .wordsChanged, count: 6)))
        headStart.pressed()
        await run(500)
        headStart.drop()
        XCTAssertEqual(headStart.record.rest, 10)
    }

    func testIsKeptAsNumbersOnly() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "headstart-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { XCTAssertNoThrow(try FileManager.default.removeItem(at: folder)) }
        let defaults = try XCTUnwrap(UserDefaults(suiteName: folder.appending(path: "settings").path))
        XCTAssertEqual(try GuessRecord.saved(in: defaults), GuessRecord())
        let record = record([.right, .wordsChanged])
        try record.save(in: defaults)
        XCTAssertEqual(try GuessRecord.saved(in: defaults), record)
        defaults.set(Data("nonsense".utf8), forKey: GuessRecord.defaultsKey)
        XCTAssertThrowsError(try GuessRecord.saved(in: defaults))
    }

    func testTokensAreEstimatedWhenTheAPIDoesNotSay() async throws {
        start()
        work.tellsTokens = false
        headStart.pressed()
        let last = await say("what is the capital of France", from: 300)
        await run(last + 3000)
        _ = try await finish(at: last + 3000, with: "never mind")
        XCTAssertEqual(headStart.record.wasted.input, 4000)
        XCTAssertGreaterThan(headStart.record.wasted.output, 5)
    }

    func testEstimatesTokens() {
        XCTAssertEqual(TokenEstimate.picture(width: 1596, height: 1036), 57 * 37)
        XCTAssertEqual(TokenEstimate.picture(width: 0, height: 10), 0)
        XCTAssertEqual(TokenEstimate.text(""), 0)
        XCTAssertEqual(TokenEstimate.text("12345678"), 3)
    }
}
