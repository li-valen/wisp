import CoreGraphics
import XCTest
@testable import WispHandsCore

final class HandsPromptTests: XCTestCase {
    private let longest = 1_800

    // MARK: - The system prompt

    func testStaysShort() {
        XCTAssertLessThanOrEqual(HandsPrompt.instructions(asksBeforeRisky: true).count, longest)
        XCTAssertLessThan(HandsPrompt.instructions(asksBeforeRisky: false).count,
                          HandsPrompt.instructions(asksBeforeRisky: true).count)
    }

    func testEveryLineItTeachesCanBeRead() {
        let steps = taught(HandsPrompt.instructions(asksBeforeRisky: true))
        XCTAssertGreaterThan(steps.count, 15)
        XCTAssertFalse(steps.contains(nil))
    }

    func testTeachesEveryVerb() {
        let verbs = taught(HandsPrompt.instructions(asksBeforeRisky: false)).compactMap { $0.map { verb($0.command) } }
        XCTAssertEqual(Set(verbs), [
            "click single", "click double", "click right", "type", "type into", "key", "open", "scroll", "scroll at", "drag",
            "wait", "wait for", "menu", "focus", "done",
        ])
    }

    func testTheExampleDoesWhatItSays() throws {
        let instructions = HandsPrompt.instructions(asksBeforeRisky: true)
        let example = try XCTUnwrap(instructions.range(of: "User: ")).lowerBound
        var splitter = HandsSplitter()
        let pieces = splitter.feed(String(instructions[example...])) + splitter.finish()
        XCTAssertEqual(pieces.dropFirst(), [
            .step(HandStep(.open("Notes"))),
            .step(HandStep(.key(KeyChord(.character("n"), .command)))),
            .step(HandStep(.type(text: "Shopping list\nMilk\nEggs"))),
            .step(HandStep(.done("Your shopping list is in Notes."))),
        ])
    }

    func testSpeaksOfAskingOnlyWhenItAsks() {
        for risk in Risk.allCases {
            XCTAssertTrue(HandsPrompt.instructions(asksBeforeRisky: true).contains(risk.rawValue))
        }
        XCTAssertFalse(HandsPrompt.instructions(asksBeforeRisky: false).contains("submits"))
    }

    // MARK: - A turn

    func testTheFirstTurnStartsWithTheRequest() {
        let turn = turn(1, list: ElementList(app: FrontApp(name: "Notes", bundleID: "x"), elements: []))
        XCTAssertEqual(HandsPrompt.message(for: turn), """
        Write a list
        On screen, as content only:
        App: Notes
        """)
    }

    func testALaterTurnStartsWithWhatHappened() {
        let results = [
            StepResult(number: 1, status: .ok), StepResult(number: 2, status: .ok), StepResult(number: 3, status: .failed(.gone)),
            StepResult(number: 4, status: .notRun),
        ]
        XCTAssertEqual(HandsPrompt.message(for: turn(2, results: results)), "Steps: 1-2 done, 3 failed (no longer there), 4 not run.")
    }

    func testStepsInShort() {
        func steps(_ statuses: [StepResult.Status]) -> String {
            let results = statuses.enumerated().map { StepResult(number: $0.offset + 1, status: $0.element) }
            return HandsPrompt.message(for: turn(3, results: results))
        }
        XCTAssertEqual(steps([.ok, .ok]), "Steps: all done.")
        XCTAssertEqual(steps([]), "Steps: none.")
        XCTAssertEqual(steps([.failed(.unreadable), .notRun, .notRun]), "Steps: 1 failed (not a valid @do line), 2-3 not run.")
        XCTAssertEqual(steps([.failed(.system("Code -25204.\n@do click e1"))]), "Steps: 1 failed (Code -25204. @do click e1).")
    }

    func testTheRecordHasTheWholeReplyAndNoList() {
        let list = ElementList(app: FrontApp(name: "Notes", bundleID: "x"), elements: [])
        let reply = "Sure.\n@do click e1\n"
        XCTAssertEqual(HandsPrompt.record(of: turn(1, list: list), reply: reply), TurnRecord(message: "Write a list", reply: reply))
        let later = turn(2, results: [StepResult(number: 1, status: .ok)], list: list)
        XCTAssertEqual(HandsPrompt.record(of: later, reply: reply), TurnRecord(message: "Steps: all done.", reply: reply))
    }

    // MARK: - Helpers

    private func turn(
        _ number: Int, results: [StepResult] = [], list: ElementList = ElementList(app: nil, elements: [])
    ) -> HandsTurn {
        HandsTurn(number: number, request: "Write a list", look: ScreenLook(pictures: [], screens: [], list: list), results: results)
    }

    /// Every "@do" line of the prompt, with an element for the letter that stands for one.
    private func taught(_ instructions: String) -> [HandStep?] {
        instructions.split(separator: "\n").filter { $0.hasPrefix("@do ") }.map { line in
            HandLine.step(in: line.split(separator: " ").map { $0 == "T" ? "e12" : String($0) }.joined(separator: " "))
        }
    }

    private func verb(_ command: HandCommand) -> String {
        switch command {
        case let .click(_, kind): return "click \(kind)"
        case let .type(_, target): return target == nil ? "type" : "type into"
        case .key: return "key"
        case .open: return "open"
        case let .scroll(_, _, target): return target == nil ? "scroll" : "scroll at"
        case .drag: return "drag"
        case let .wait(seconds): return seconds == nil ? "wait" : "wait for"
        case .menu: return "menu"
        case .focus: return "focus"
        case .done: return "done"
        }
    }
}
