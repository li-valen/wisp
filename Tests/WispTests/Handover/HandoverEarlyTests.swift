import HeadStartCore
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// "Do it for me" with a head start. The early question has to carry what was shown, and one that nobody meant must not use it up.
@MainActor
final class HandoverEarlyTests: EarlyTestCase {
    private var now = ContinuousClock.now
    private var place = WorkPlace(app: "Preview", process: 100, window: 7)

    /// Something was just shown, and the keys go down next.
    private func explained(isOn: Bool = true) async throws -> AppState {
        forgetQuestions()
        let app = try app("do it for me", isOn: isOn)
        app.drawings.handover.now = { [unowned self] in now }
        app.drawings.handover.place = { [unowned self] in place }
        answer("@point 640 312 \"Share\"\nUp here, then pick Export.")
        app.ask("How do I export this?")
        try await finish(app)
        XCTAssertNotNil(app.drawings.handover.slip)
        XCTAssertEqual(StubAPI.questions.count, 1)
        return app
    }

    func testTheEarlyQuestionCarriesTheNoteAndCounts() async throws {
        var questions: [Sent] = []
        for isOn in [true, false] {
            let app = try await explained(isOn: isOn)
            answer("Sure.\n@do key cmd+s\n@do done \"The PDF is on your desktop.\"")
            let done = hands.performed.count
            try await hold(app) {
                XCTAssertEqual(StubAPI.questions.count, isOn ? 2 : 1)
                XCTAssertEqual(hands.performed.count, done, "Nothing is done before the keys are up")
                XCTAssertNil(app.drawings.handover.slip)
            }
            XCTAssertEqual(StubAPI.questions.count, 2, isOn ? "The early one counts" : "Once")
            XCTAssertEqual(hands.performed.count, done + 1)
            XCTAssertEqual(app.lastReply, "Sure. The PDF is on your desktop.")
            questions += [try sent(1)]
            await app.shutdown()
        }
        XCTAssertTrue(questions[0].prompt.contains("A note from Wisp") && questions[0].prompt.contains("1. \"Share\""), questions[0].prompt)
        XCTAssertEqual(questions[0].prompt, questions[1].prompt.trimmingCharacters(in: ["?"]))
        XCTAssertEqual(questions[0].earlier, questions[1].earlier)
        XCTAssertEqual(questions[0].pictures, questions[1].pictures)
    }

    /// The hold was the shortcut of another app, or the person said something else in the end.
    func testAnEarlyQuestionThatNobodyMeantUsesNothingUp() async throws {
        let app = try await explained()
        answer("Too early.\n@do key cmd+n\n@do done \"Done.\"", "Sure.")
        app.beginListening()
        try await pass(Self.longHold)
        XCTAssertEqual(StubAPI.questions.count, 2)
        app.abandonListening()
        XCTAssertEqual(app.drawings.handover.takes("Do it for me"), .all)
        app.ask("Do it for me")
        try await finish(app)
        XCTAssertTrue(try sent(2).prompt.contains("A note from Wisp"))
        XCTAssertEqual(hands.performed, [])
        XCTAssertFalse(heard.all.contains("Too early."))
        await app.shutdown()
    }

    private func assertAskedAnew(because change: String, says part: String?, _ makeChange: () -> Void) async throws {
        now = .now
        place = WorkPlace(app: "Preview", process: 100, window: 7)
        let app = try await explained()
        answer("Too early.\n@do key cmd+n\n", "Which one?")
        try await hold(app) {
            XCTAssertEqual(StubAPI.questions.count, 2, change)
            makeChange()
        }
        XCTAssertEqual(StubAPI.questions.count, 3, change)
        XCTAssertEqual(hands.performed, [], change)
        XCTAssertFalse(heard.all.contains("Too early."), change)
        let prompt = try sent(2).prompt
        if let part { XCTAssertTrue(prompt.contains(part), "\(change): \(prompt)") } else { XCTAssertFalse(prompt.contains("A note from Wisp"), change) }
        await app.shutdown()
    }

    func testItIsAskedAnewWhenTheTimeIsOverOrTheWindowHasGone() async throws {
        try await assertAskedAnew(because: "three minutes are over", says: nil) { now += .seconds(180) }
        try await assertAskedAnew(because: "the window has gone", says: "Another window is in front") { place.window = 8 }
    }
}
