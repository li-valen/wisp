import WispCore
import XCTest
@testable import Wisp

/// What is known about an answer while something is said in the middle of it: it may go on, or be over and stand in the panel.
@MainActor
final class WaitingRecordTests: XCTestCase {
    private let start = ContinuousClock.now
    private func question(_ model: ClaudeModel = .opus, isFollowUp: Bool = false) -> ScreenQuestion {
        ScreenQuestion(prompt: "p", images: [], history: [], model: model, isFollowUp: isFollowUp)
    }

    /// Asked by typing, with two looks and a stand-in.
    private func record() -> AnswerRecord {
        let record = AnswerRecord()
        record.begin(isSpoken: false, at: start)
        record.asked(question(.haiku), insteadOf: .opus)
        record.asked(question(.haiku, isFollowUp: true))
        record.mark(.firstText, at: start + .seconds(1))
        record.mark(.released, at: start + .seconds(5))
        record.begin(isSpoken: true, besideAnswer: true)
        record.mark(.transcript, at: start + .seconds(6))
        return record
    }

    func testAnAnswerThatGoesOnHasAllOfItAgain() {
        let record = record()
        XCTAssertEqual(record.looks.count, 0)
        record.goesOn()
        XCTAssertEqual(record.looks.count, 2)
        XCTAssertEqual(record.chosen, .opus)
        XCTAssertEqual(record.times?.start, start)
        XCTAssertEqual(record.times?.reached, [.firstText: .seconds(1)])
        record.settle()
        XCTAssertEqual(record.shown.count, 2)
    }

    /// The new question has its own, from the release on, with the words that were known before the old one was over.
    func testAnAnswerThatIsOverIsSettledAndTheQuestionGoesOnFromItsRelease() {
        let record = record()
        record.settle()
        record.waitIsOver()
        XCTAssertEqual(record.shown.count, 2)
        record.asked(question(.sonnet))
        XCTAssertEqual(record.looks.map(\.model), [.sonnet])
        XCTAssertNil(record.chosen)
        XCTAssertEqual(record.times?.isSpoken, true)
        XCTAssertEqual(record.times?.reached, [.transcript: .seconds(1)])
        record.settle()
        XCTAssertEqual(record.shown.map(\.model), [.sonnet])
    }

    /// Two commands right after each other: the second hold finds the same answer waiting.
    func testASecondHoldBesideTheSameAnswerLosesNothing() {
        let record = record()
        record.begin(isSpoken: true, besideAnswer: true)
        record.goesOn()
        XCTAssertEqual(record.looks.count, 2)
        record.begin(isSpoken: false)
        record.goesOn()
        XCTAssertEqual(record.looks.count, 0, "Nothing waits any more")
    }
}
