import AppKit
import WispCore
@testable import WispHandsCore
import XCTest
@testable import Wisp

/// "Type see you at five".
@MainActor
final class TextCommandTests: InstantTestCase {
    private var copied: [String] = []

    private func app(after answers: String...) async throws -> AppState {
        let app = try app(clipboard: Clipboard(write: { [weak self] item in
            self?.copied += [item.string(forType: .string) ?? ""]
            return true
        }))
        for answer in answers { self.answer(answer) }
        for number in answers.indices { try await ask(app, "Question \(number)") }
        return app
    }

    // MARK: - Word for word

    func testWordsGoWhereTheCursorIs() async throws {
        let app = try await app()
        try await say("Type see you at five.", to: app)
        app.ask("type See you at five.")
        try await eventually("it was typed") { self.window.performed.count == 2 && !app.drawings.isActing }
        XCTAssertEqual(window.performed, [.type(text: "see you at five"), .type(text: "See you at five.")], "A typed full stop is meant")
        XCTAssertNil(app.notice)
        XCTAssertEqual([StubAPI.questions.count, heard.all.count, copied.count], [0, 0, 0])
        XCTAssertNil(app.hands.log.note, "It is no step of a task")
        await app.shutdown()
    }

    /// What was typed is nobody's business afterwards, also when it did not work.
    func testTheTextIsNowhereAfterwards() async throws {
        let app = try await app()
        for (failure, words) in [(HandsFailure.noFocus, InstantHands.withoutCursor), (.passwordField, "Passwords are yours to type."), (.focusLeft, "The cursor went elsewhere, so only a part of it is there.")] {
            window.failure = failure
            try await say("type tiger 42", to: app)
            try await eventually(words) { app.notice == words && app.phase == .idle }
        }
        XCTAssertFalse(([app.notice ?? "", app.lastReply, app.lastQuestion, app.typed.text] + heard.all).contains { $0.contains("tiger") })
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "again", pointer: pointer)), "and it is not kept for that either")
        await app.shutdown()
    }

    func testADescriptionAndACircledFieldAreForClaude() async throws {
        let app = try await app()
        for sentence in ["Type a reply to Anna", "type the date", "type hello and send it"] { XCTAssertNil(app.ownAnswer(to: Sentence(text: sentence, pointer: pointer)), sentence) }
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "type hello", isAboutScreen: true, pointer: pointer)), "It belongs into what was circled")
        XCTAssertEqual(window.performed, [])
        await app.shutdown()
    }
}
