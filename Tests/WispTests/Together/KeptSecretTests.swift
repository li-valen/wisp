import WispCore
import XCTest
@testable import Wisp

/// A password that somebody says must not end up in a file, whichever part of Wisp hears it: the memory, the list of questions or a report.
@MainActor
final class KeptSecretTests: TogetherTestCase {
    func testAPasswordForTheMemoryIsNeitherKeptNorListedNorSent() async throws {
        let app = try await wisp()
        for sentence in ["Remember that my password is hunter2", "My wifi password is hunter2, remember that", "Remember that in Mail my PIN is 4821"] {
            try await ask(app, sentence)
            XCTAssertEqual(heard.all.last, RememberReply.refused(.secret), sentence)
        }
        XCTAssertEqual(StubAPI.questions.count, 0)
        XCTAssertEqual(app.diary.book.entries, [])
        XCTAssertTrue(app.memory.kept.isEmpty)
        XCTAssertEqual([app.lastQuestion, app.typed.text], ["", ""])
        let text = try await files(app)
        XCTAssertFalse(text.contains("hunter2") || text.contains("4821"), text)
        await app.shutdown()
    }

    /// This one is for Claude, because they want to be logged in. But the list goes into a file.
    func testAPasswordInAQuestionIsNotInTheList() async throws {
        let app = try await wisp()
        answer("Friday.", "You are logged in with hunter2.", "It is Sunday.")
        try await ask(app, "What day is it?")
        try await ask(app, "Log me in, my password is hunter2")
        XCTAssertEqual(StubAPI.questions.count, 2)
        XCTAssertEqual(app.diary.book.entries.map(\.question), ["What day is it?"])
        XCTAssertEqual(app.lastQuestion, "", "and it does not stand above the answer, where others may see it")
        try await ask(app, "And today?")
        XCTAssertEqual(app.diary.book.entries.map(\.question), ["What day is it?", "And today?"], "The next one is kept again")
        let text = try await files(app)
        XCTAssertFalse(text.contains("hunter2"), text)
        XCTAssertTrue(text.contains("And today?"))
        XCTAssertFalse(app.report().text.contains("hunter2"))
        await app.shutdown()
    }

    /// What Wisp understood stands beside the ember until the answer begins. Not that.
    func testASpokenPasswordIsNotWrittenOnASlip() async throws {
        for (words, isShown) in [("My password is hunter2 log me in", false), ("Where do I change my password", true)] {
            let app = try await wisp(hearing: words)
            var slips = 0
            let watch = app.speaker.paper.$slip.sink { if $0?.isQuestion == true { slips += 1 } }
            (StubAPI.answer, StubAPI.pace) = (["Here."], 0.5)
            try await talk(app)
            XCTAssertEqual(slips, isShown ? 1 : 0, words)
            watch.cancel()
            await app.shutdown()
        }
    }

    func testTalkAboutPasswordsIsInTheList() async throws {
        let app = try await wisp()
        let asked = ["How do I change my password?", "Where is the password manager?", "My password is not working, what now?"]
        for question in asked { try await ask(app, question) }
        XCTAssertEqual(app.diary.book.entries.map(\.question), asked)
        await app.shutdown()
    }

    // MARK: - Facts and the list

    /// Neither takes the other one along, and Wisp says so when it could be meant.
    func testForgettingEverythingAboutMeLeavesTheList() async throws {
        let app = try await wisp()
        try await ask(app, "Remember that I use Arc")
        XCTAssertEqual(app.diary.book.entries, [], "That is no question")
        try await ask(app, "Forget everything about me")
        XCTAssertEqual(heard.all.last, RememberReply.forgottenAll)
        try await ask(app, "Where is Save?")
        try await ask(app, "Remember that I use Arc")
        try await ask(app, "Forget everything about me")
        XCTAssertEqual(heard.all.last, RememberReply.forgottenButQuestions)
        XCTAssertEqual(app.diary.book.entries.map(\.question), ["Where is Save?"])
        try await ask(app, "Remember that I use Arc")
        app.clearHistory()
        XCTAssertEqual(app.diary.book.entries, [])
        XCTAssertEqual(app.memory.kept.places.count, 1)
        await app.shutdown()
    }
}
