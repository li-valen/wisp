import WispCore
import XCTest
@testable import WispCanvas
@testable import Wisp

@MainActor
final class TutorQuestionTests: TutorTestCase {
    // MARK: What is held back

    func testOnlyTheFirstRungIsToldWhereverTheStreamWasCut() async throws {
        for length in [1, 4, 11, 1000] {
            places = []
            StubAPI.answer = pieces(Self.ladder, of: length)
            let app = try app()
            let before = heard.all.count
            try await ask(app, "How do I do exercise 7?")
            XCTAssertEqual(Array(heard.all.dropFirst(before)), Self.words[0], "pieces of \(length)")
            XCTAssertEqual(app.lastReply, Self.words[0][0])
            XCTAssertEqual(app.tutor.rungsLeft, 3)
            XCTAssertEqual(app.drawings.screens.map(\.marks.count), [1, 0])
            XCTAssertEqual(places.count, 1)
            let board = try XCTUnwrap(app.drawings.boards.first)
            XCTAssertEqual(board.board.math.lines.count, 1)
            for shown in [app.lastReply, BoardText.note(for: board.board), board.laidOut.spokenSummary] {
                for secret in Self.secrets where !(secret == "zero" && shown == board.laidOut.spokenSummary) {
                    XCTAssertFalse(shown.contains(secret), "\(secret) in \(shown)")
                }
            }
            XCTAssertFalse(String(reflecting: app.tutor.ladder).contains("inear"))
            await app.shutdown()
            XCTAssertNil(app.tutor.ladder, "Nothing is kept after quitting")
        }
    }

    func testAnAnswerWithoutRungsIsToldAsEver() async throws {
        let app = try app()
        StubAPI.answer = pieces("It is up here.\nClick it.", of: 5)
        try await ask(app, "Where is Save?")
        XCTAssertEqual(heard.all, ["It is up here.", "Click it."])
        XCTAssertNil(app.tutor.ladder)
        await app.shutdown()
    }

    /// The nudge must not wait for the rest of the answer, which takes many times longer.
    func testTheFirstRungIsSpokenWhileTheOthersStillArrive() async throws {
        let app = try app()
        StubAPI.answer = ["What does T do to a sum?\n@hold\n"] + Array(repeating: "And so on. ", count: 20)
        StubAPI.pace = 0.05
        let start = ContinuousClock.now
        try await ask(app, "How do I do exercise 7?")
        let spoken = try XCTUnwrap(heard.first(after: 0))
        XCTAssertLessThan(start.duration(to: spoken), .milliseconds(600))
        XCTAssertEqual(heard.all.count, 1)
        await app.shutdown()
    }

    // MARK: Asking for more

    func testMoreHelpComesAtOnceAndWithoutARequest() async throws {
        let app = try app()
        StubAPI.answer = pieces(Self.ladder, of: 7)
        try await ask(app, "How do I do exercise 7?")
        let first = try XCTUnwrap(app.drawings.boards.first)
        for (sentence, expected, left) in [("Another hint", Self.words[1], 2), ("I'm stuck.", Self.words[2], 1), ("hint", Self.words[3], 0)] {
            let count = heard.all.count
            let start = ContinuousClock.now
            let spoken = try await say(app, sentence)
            XCTAssertEqual(spoken, expected)
            XCTAssertLessThan(start.duration(to: try XCTUnwrap(heard.first(after: count))), .milliseconds(100), sentence)
            XCTAssertEqual(app.tutor.rungsLeft, left)
            XCTAssertEqual(app.lastReply, expected.joined(separator: " "))
        }
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertNil(app.tutor.ladder, "Nothing is left to say about it")

        // The board grew, and nothing on it moved. The marks of the later rungs were for a screen from long ago.
        XCTAssertEqual(app.drawings.boards.map(\.id), [first.id])
        XCTAssertEqual(app.drawings.boards[0].board.math.lines.count, 4)
        XCTAssertTrue(app.drawings.boards[0].laidOut.keepsPlaces(of: first.laidOut))
        XCTAssertEqual(app.drawings.boards[0].frame.maxY, first.frame.maxY)
        XCTAssertEqual(app.drawings.screens.flatMap(\.marks), [])
        XCTAssertEqual(places.count, 1, "Only the first rung pointed at something")
        await app.shutdown()
    }

    func testShowMeTellsAllTheRestInOrder() async throws {
        let app = try app()
        StubAPI.answer = pieces(Self.ladder, of: 9)
        try await ask(app, "How do I do exercise 7?")
        let start = ContinuousClock.now
        let spoken = try await say(app, "Show me the answer")
        XCTAssertEqual(spoken, Self.words[1] + Self.words[2] + Self.words[3])
        XCTAssertLessThan(start.duration(to: try XCTUnwrap(heard.first(after: 1))), .milliseconds(100))
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertEqual(app.drawings.boards.first?.board.math.lines.count, 4)
        XCTAssertNil(app.tutor.ladder)
        await app.shutdown()
    }

    func testMoreCanBeAskedForOutLoud() async throws {
        let app = try app(hearing: SpokenScript(timedWords: [.init("Another", 50...250), .init("hint", 250...400)]))
        StubAPI.answer = pieces(Self.ladder, of: 9)
        try await ask(app, "How do I do exercise 7?")
        app.beginListening()
        XCTAssertEqual(app.tutor.rungsLeft, 3, "A new hold does not close the ladder")
        try await Task.sleep(for: .milliseconds(600))
        app.finishListening()
        try await quiet(app) { heard.all.count > 1 }
        XCTAssertEqual(heard.all, Self.words[0] + Self.words[1])
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    func testWithoutALadderTheSameWordsAreAQuestion() async throws {
        let app = try app()
        try await ask(app, "Another hint")
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertTrue(try XCTUnwrap(request().texts.last).hasSuffix("\n\nAnother hint"))
        try await ask(app, "Show me")
        XCTAssertEqual(StubAPI.questions.count, 2)
        await app.shutdown()
    }

    // MARK: Anything else

    func testAnAttemptGoesToClaudeWithWhatWasHeard() async throws {
        let app = try app()
        StubAPI.answer = pieces(Self.ladder, of: 9)
        try await ask(app, "How do I do exercise 7?")
        try await say(app, "Another hint")
        StubAPI.answer = ["Yes, that is it."]
        try await ask(app, "Is it because the kernel is zero?")
        let sent = try request().texts
        let last = try XCTUnwrap(sent.last)
        XCTAssertTrue(last.contains("They heard 2 parts of your last answer"), last)
        XCTAssertTrue(last.contains("have not seen the rest") && last.contains("Judge an attempt first"), last)
        XCTAssertTrue(last.hasSuffix("\n\nIs it because the kernel is zero?"), last)
        XCTAssertNil(app.tutor.ladder)

        // Only what was heard is in the history, and the board note has only what was drawn.
        XCTAssertEqual(sent.filter { $0 == "How do I do exercise 7?" || $0 == "Another hint" }.count, 2)
        XCTAssertTrue(sent.contains(Self.words[0][0]) && sent.contains(Self.words[1][0]), "\(sent)")
        XCTAssertFalse(sent.contains { $0.contains("Each half") || $0.contains("vanish") || $0.contains("stays inside") }, "\(sent)")

        try await ask(app, "And now?")
        XCTAssertFalse(try XCTUnwrap(request().texts.last).contains("They heard"))
        await app.shutdown()
    }

    func testForgettingClosesTheLadder() async throws {
        let app = try app()
        StubAPI.answer = pieces(Self.ladder, of: 9)
        try await ask(app, "How do I do exercise 7?")
        app.clearHistory()
        XCTAssertNil(app.tutor.ladder)
        try await ask(app, "Another hint")
        XCTAssertEqual(StubAPI.questions.count, 2)
        await app.shutdown()
    }

    // MARK: Cut off

    /// The third rung is half here when the keys go down.
    private func interrupted() async throws -> AppState {
        let app = try app()
        StubAPI.answer = [Self.rungs[0] + "@hold\n" + Self.rungs[1] + "@hold\n@math \"= 0 + 0\"\nEach ha"] + Array(repeating: "lf", count: 200)
        StubAPI.pace = 0.05
        app.ask("How do I do exercise 7?")
        try await eventually("the nudge was spoken") { heard.all == Self.words[0] }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNil(app.tutor.ladder, "Nothing is offered before the answer is here")
        app.beginListening()
        try await eventually("it listens") { app.phase == .listening }
        XCTAssertEqual(app.tutor.rungsLeft, 1)
        app.cancel()
        (StubAPI.answer, StubAPI.pace) = (["Look at the sum again."], 0)
        return app
    }

    func testAHalfRungIsGoneAndTheWholeOnesStay() async throws {
        let app = try await interrupted()
        let spoken = try await say(app, "Another hint")
        XCTAssertEqual(spoken, Self.words[1])
        XCTAssertEqual(app.drawings.boards.first?.board.math.lines.count, 2)
        XCTAssertEqual(StubAPI.questions.count, 1)
        try await ask(app, "Another hint")
        XCTAssertEqual(StubAPI.questions.count, 2, "The third rung is gone")
        XCTAssertTrue(try XCTUnwrap(request().texts.last).contains("heard 2 parts"), "Claude may think that it said everything")
        await app.shutdown()
    }

    func testShowMeSaysWhenTheEndIsMissing() async throws {
        let app = try await interrupted()
        let spoken = try await say(app, "Show me")
        XCTAssertEqual(spoken.first, Self.words[1][0])
        XCTAssertTrue(try XCTUnwrap(spoken.last).contains("cut off"), "\(spoken)")
        XCTAssertFalse(app.lastReply.contains("cut off"), "That was not part of the answer")
        await app.shutdown()
    }

    func testAWishTypedWhileTheAnswerArrivesWorksTheSame() async throws {
        let app = try app()
        StubAPI.answer = [Self.rungs[0] + "@hold\n" + Self.rungs[1] + "@hold\nEach "] + Array(repeating: "half ", count: 200)
        StubAPI.pace = 0.05
        app.ask("How do I do exercise 7?")
        try await eventually("the nudge was spoken") { heard.all == Self.words[0] }
        try await Task.sleep(for: .milliseconds(200))
        let spoken = try await say(app, "Another hint")
        XCTAssertEqual(spoken, Self.words[1])
        XCTAssertEqual(app.tutor.rungsLeft, 0)
        await app.shutdown()
    }

    /// Interrupting the second rung keeps what was said of it and leaves the third.
    func testARungCanBeInterrupted() async throws {
        let app = try app()
        StubAPI.answer = pieces(Self.ladder, of: 9)
        try await ask(app, "How do I do exercise 7?")
        app.ask("Another hint")
        try await eventually("it speaks") { heard.all.count == 2 }
        app.cancel()
        XCTAssertEqual(app.phase, .idle)
        XCTAssertEqual(app.lastReply, Self.words[1][0])
        let spoken = try await say(app, "Another hint")
        XCTAssertEqual(spoken, Self.words[2])
        await app.shutdown()
    }

    // MARK: The mode

    func testWithTheModeOffAStrayMarkIsDroppedAndEverythingPlays() async throws {
        for length in [1, 4, 11, 1000] {
            let app = try app(isTutoring: false)
            let before = heard.all.count
            StubAPI.answer = pieces(Self.ladder, of: length)
            try await ask(app, "How do I do exercise 7?")
            XCTAssertEqual(Array(heard.all.dropFirst(before)), Self.words.flatMap { $0 })
            XCTAssertEqual(app.drawings.boards.first?.board.math.lines.count, 4)
            XCTAssertNil(app.tutor.ladder)
            XCTAssertEqual(try request().texts.last, "How do I do exercise 7?", "No note")
            await app.shutdown()
        }
    }

    func testTheSystemPromptIsTheSameWithTheModeOnAndOff() async throws {
        let app = try app(isTutoring: false)
        try await ask(app, "How do I do exercise 7?")
        let off = try request()
        try await say(app, "Tutor mode on")
        try await ask(app, "How do I do exercise 7?")
        let on = try request()
        XCTAssertEqual(Data(on.system.utf8), Data(off.system.utf8))
        XCTAssertFalse(on.system.contains("@hold"))
        XCTAssertTrue(try XCTUnwrap(on.texts.last).contains("@hold"))
        await app.shutdown()
    }

    func testEveryPhraseSwitchesTheModeWithoutARequest() async throws {
        let app = try app(isTutoring: false)
        XCTAssertFalse(app.isTutoring, "Off on the first start")
        for (sentence, isOn) in [("Tutor mode on.", true), ("just give me answers", false), ("Hints first", true), ("tutor mode off", false)] {
            let spoken = try await say(app, sentence)
            XCTAssertEqual(spoken.isEmpty, false)
            XCTAssertLessThanOrEqual(spoken.joined(separator: " ").split(separator: " ").count, 7, "A few words")
            XCTAssertEqual(app.isTutoring, isOn, sentence)
            XCTAssertEqual(try self.app(isTutoring: false).isTutoring, isOn, "It stays after a restart")
        }
        XCTAssertEqual(StubAPI.questions.count, 0)
        XCTAssertEqual(app.lastReply, "")
        XCTAssertFalse(app.hasMemory, "Nothing was asked")
        await app.shutdown()
    }

    /// With the mode off an open ladder can still be climbed, and Claude still hears what the person has not.
    func testTurningTheModeOffKeepsTheHelpThatIsThere() async throws {
        let app = try app()
        StubAPI.answer = pieces(Self.ladder, of: 9)
        try await ask(app, "How do I do exercise 7?")
        try await say(app, "Just give me answers")
        XCTAssertEqual(app.tutor.rungsLeft, 3)
        let spoken = try await say(app, "Another hint")
        XCTAssertEqual(spoken, Self.words[1])
        try await ask(app, "Is it because the kernel is zero?")
        let last = try XCTUnwrap(request().texts.last)
        XCTAssertTrue(last.contains("heard 2 parts"))
        XCTAssertFalse(last.contains("Tutor mode is on"))
        await app.shutdown()
    }

    func testTheNoteIsShort() {
        let long = HintLadder().adding("a").endingRung().adding("b").endingRung().adding("c").arrived().next()?.0.next()?.0
        let notes = [TutorNote.text(isOn: true, before: nil), TutorNote.text(isOn: true, before: long)].compactMap { $0 }
        XCTAssertEqual(notes.count, 2)
        for note in notes {
            XCTAssertLessThanOrEqual(note.split(whereSeparator: \.isWhitespace).count, 120)
            XCTAssertTrue(note.contains("replaces the rule to hint before you answer"))
        }
        XCTAssertNil(TutorNote.text(isOn: false, before: nil))
        print("WORDS", notes.map { $0.split(whereSeparator: \.isWhitespace).count })
    }
}
