import Foundation
import WispCore
import XCTest

/// One question in the list: how it is found, and what it says about how it went.
final class DiaryEntryTests: XCTestCase {
    private typealias Step = DiaryEntry.Step

    private func entry(_ steps: [Step] = [], _ ending: DiaryEntry.Ending = .answered, answer: String? = "Sure, one shopping list.") -> DiaryEntry {
        DiaryEntry(
            date: Date(timeIntervalSince1970: 1_798_364_460), question: "Open Notes and write a list with milk and eggs", answer: answer, steps: steps,
            ending: ending
        )
    }

    private let steps = [
        Step(words: "open \"Notes\"", state: .done), Step(words: "menu \"File > New\"", state: .done),
        Step(words: "type 13 characters into \"Body\"", state: .cutOff),
    ]

    // MARK: - Finding

    func testEveryWordOfASearchHasToBeSomewhere() {
        let entry = entry(steps)
        for search in ["", "  ", "milk", "MILK list", "shopping", "body", "note", "eggs notes sure"] { XCTAssertTrue(entry.matches(search), search) }
        for search in ["bread", "milk bread"] { XCTAssertFalse(entry.matches(search), search) }
        let other = DiaryEntry(date: .now, question: "Wo ist das Café? 在哪里保存", answer: nil, steps: [], ending: .stopped)
        for search in ["cafe", "保存"] { XCTAssertTrue(other.matches(search), search) }
    }

    // MARK: - How it went

    func testAPlainAnswerSaysNothingAboutItself() {
        XCTAssertNil(entry().outcome)
        XCTAssertEqual(entry(Array(steps.prefix(1))).outcome, "1 step")
        XCTAssertEqual(entry(Array(steps.prefix(2))).outcome, "2 steps")
    }

    func testTheEndIsSaidWithWhatWasDoneUntilThen() {
        let expected: [(DiaryEntry.Ending, String)] = [
            (.interrupted, "Interrupted"), (.stopped, "Stopped"), (.declined, "You said no"), (.unanswered, "You didn’t answer"),
            (.brokeOff, "Broke off"), (.nothingDone, "Nothing was done"), (.didNotWork, "It didn’t work"), (.tookTooLong, "Took too long"),
            (.inUse, "You were using the window"),
        ]
        XCTAssertEqual(expected.count, DiaryEntry.Ending.allCases.count - 1, "each one has words")
        for (ending, words) in expected {
            XCTAssertEqual(entry([], ending).outcome, words)
            XCTAssertEqual(entry(steps, ending).outcome, "\(words), 2 steps done")
        }
        XCTAssertEqual(entry([], .interrupted, answer: nil).outcome, "Stopped", "there was nothing to interrupt yet")
        XCTAssertEqual(entry([], .brokeOff, answer: nil).outcome, "No answer came")
        XCTAssertEqual(entry([Step(words: "press Return", state: .failed)]).outcome, "Nothing was done")
    }

    /// Claude was done and had said nothing that could be used, or it was taken back.
    func testDoneWithoutAWordIsNoAnswer() {
        XCTAssertEqual(entry(answer: nil).outcome, "No answer came")
        XCTAssertEqual(entry(answer: nil).visibleEnding, .brokeOff)
        XCTAssertEqual(entry(Array(steps.prefix(2)), answer: nil).outcome, "2 steps", "it did something")
    }

    func testTheListOfStepsMayHaveLostItsBeginning() {
        let many = Array(repeating: Step(words: "press Tab", state: .done), count: DiaryEntry.mostSteps)
        XCTAssertEqual(entry(many).outcome, "20 or more steps")
        XCTAssertEqual(entry(many, .tookTooLong).outcome, "Took too long, 20 or more steps done")
    }

    func testAStepReadsLikeASentence() {
        XCTAssertEqual(steps.map(\.sentence), ["Open “Notes”", "Menu “File > New”", "Type 13 characters into “Body”"])
        XCTAssertEqual(Step(words: "\"Send\"", state: .refused).sentence, "“Send”")
        XCTAssertEqual(Step(words: "", state: .done).sentence, "")
    }

    func testAStepThatDidNotHappenSaysSo() {
        let states: [Step.State] = [.done, .failed, .refused, .cutOff]
        XCTAssertEqual(states.map { entry([], .declined).fate(of: Step(words: "press Return", state: $0)) }, [nil, "didn’t work", "you said no", "cut off"])
        XCTAssertEqual(entry([], .unanswered).fate(of: Step(words: "\"Send\"", state: .refused)), "no answer")
    }

    // MARK: - Copying

    func testTheLogHasEverythingThatTheListShows() throws {
        let utc = try XCTUnwrap(TimeZone(identifier: "UTC"))
        XCTAssertEqual(entry(steps, .stopped).log(timeZone: utc), """
        Open Notes and write a list with milk and eggs
        \(entry().stamp(timeZone: utc))

        Sure, one shopping list.

        1. Open “Notes”
        2. Menu “File > New”
        3. Type 13 characters into “Body” (cut off)
        Stopped, 2 steps done
        """)
        XCTAssertEqual(entry().log(timeZone: utc), "\(entry().question)\n\(entry().stamp(timeZone: utc))\n\nSure, one shopping list.")
        XCTAssertEqual(entry([], .interrupted, answer: nil).log(timeZone: utc), "\(entry().question)\n\(entry().stamp(timeZone: utc))\n\nStopped")
        XCTAssertTrue(entry().stamp(timeZone: utc).hasPrefix("December 27, 2026 at 9:41"), entry().stamp(timeZone: utc))
    }

    // MARK: - What was typed

    /// Only the names in a step can repeat something. The words around them are Wisp's own.
    func testATypedTextIsOnlyKeptAsItsLength() {
        let typed = ["Dear Anna, thank you", "characters", "Notes"].reduce(TypedText()) { $0.adding($1) }
        let entry = DiaryEntry(
            date: .now, question: "Write Dear Anna, thank you", answer: "I wrote “Dear Anna, thank you”.",
            steps: ["open \"Notes\"", "type 20 characters into \"Body\"", "click \"Dear Anna, thank you\""].map { Step(words: $0, state: .done) }, ending: .answered,
            typed: typed
        )
        XCTAssertEqual(entry.answer, "I wrote “[20 characters]”.")
        XCTAssertEqual(entry.steps.map(\.words), ["open \"[5 characters]\"", "type 20 characters into \"Body\"", "click \"[20 characters]\""])
        XCTAssertEqual(entry.question, "Write Dear Anna, thank you", "as it was asked")
    }
}
