import HeadStartCore
import WispCore
import XCTest
@testable import Wisp

/// Sentences that Wisp answers by itself, and the only thing that it may do on the Mac before the keys are up: bring an app forward.
@MainActor
final class EarlyNothingTests: EarlyTestCase {
    private static let math = "@board math \"The kernel\"\n@math \"T(0) = 0\"\nThere."
    private static let plane = "@board plane \"Shear\"\n@matrix 1 1 0 1\nIt leans over."

    /// Says it, holds the keys for another second, and expects that Claude never hears of it.
    private func assertOwn(_ words: String, after earlier: String? = nil, line: UInt = #line, _ prepare: (AppState) -> Void = { _ in }) async throws {
        forgetQuestions()
        let app = try app(words)
        if let earlier {
            answer(earlier)
            app.ask("Draw it")
            try await finish(app)
        }
        prepare(app)
        let (asked, pictures) = (StubAPI.questions.count, mac.picturesTaken)
        XCTAssertGreaterThanOrEqual(words.split(separator: " ").count, 4, "fewer words never go out early", line: line)
        try await hold(app) {
            XCTAssertEqual(StubAPI.questions.count, asked, "\(words): early", line: line)
            XCTAssertEqual(mac.picturesTaken, pictures, "\(words): not even a picture", line: line)
        }
        XCTAssertEqual(StubAPI.questions.count, asked, words, line: line)
        XCTAssertEqual(app.headStart.record.sent, 0, words, line: line)
        await app.shutdown()
    }

    // MARK: - Sentences that Wisp answers by itself

    /// The keys go down again while the words of the last hold are still being recognized. What that one ends is not the new one's: an app
    /// that comes forward now would cover the page without a picture of it.
    func testTheHoldBeforeDoesNotEndTheNextOne() async throws {
        let app = try app()
        let displays = { Task<[Shot], Error> { [] } }
        app.early.begin(found: displays())
        app.early.released()
        app.early.begin(found: displays())
        app.early.endReleased()
        XCTAssertNotNil(app.early.displays)
        app.early.released()
        app.early.endReleased()
        XCTAssertNil(app.early.displays)
        await app.shutdown()
    }

    func testTheyNeverGoOutEarly() async throws {
        try await assertOwn("please show me all my boards")
        try await assertOwn("bring back the kernel board please", after: Self.math) { $0.drawings.close($0.drawings.boards[0].id) }
        try await assertOwn("please copy that as latex", after: Self.math)
        try await assertOwn("turn on hints first please")
        try await assertOwn("can you scroll down a little bit")
        try await assertOwn("please press command shift t")
        try await assertOwn("could you play it once more", after: Self.plane)
        try settings().set(true, forKey: Switch.hintsFirst.rawValue)
        try await assertOwn("could you give me another hint", after: "What does T do to a sum?\n@hold\nIt splits.\n@hold\nSo it is zero.")
    }

    /// A pause in the middle of one is no question either.
    func testHalfOfOneDoesNotGoOutEarly() async throws {
        let app = try app()
        answer(Self.math)
        app.ask("Draw it")
        try await finish(app)
        ears.script.timedWords = [.init("could you copy that", 0 ... 400), .init("as latex", 1900 ... 2300)]
        app.beginListening()
        try await pass(1800)
        XCTAssertEqual(StubAPI.questions.count, 1, "only the one before")
        try await pass(1000)
        app.finishListening()
        try await finish(app)
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    /// The live words sounded like a question and went out. What was really said is for Wisp.
    func testAQuestionThatTurnsOutToBeForWispIsDropped() async throws {
        let app = try app("coffee that is late hex")
        ears.script.finalText = "Show my boards."
        ears.script.finalLag = .milliseconds(20)
        answer("One coffee.\n@do key cmd+n\n")
        var shown = 0
        app.shelf.onShow = { _ in shown += 1 }
        app.beginListening()
        try await pass(Self.longHold)
        XCTAssertEqual(StubAPI.questions.count, 1)
        ears.recognitions.first?.endAudio()
        try await pass(100)
        app.finishListening()
        try await finish(app)
        XCTAssertEqual(shown, 1)
        XCTAssertEqual(app.headStart.record.abandoned, 1)
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertEqual([heard.all.count, hands.performed.count, app.conversation.exchanges.count], [0, 0, 0])
        await app.shutdown()
    }

    /// Asking whether Wisp would take a sentence must not do what it says.
    func testAskingDoesNothing() async throws {
        let app = try app()
        answer(Self.plane)
        app.ask("Draw it")
        try await finish(app)
        var shown = 0
        app.shelf.onShow = { _ in shown += 1 }
        let boards = app.drawings.boards
        for words in ["show my boards", "copy that as latex", "just give me the answers", "tutor mode on", "play it again", "bring back the shear board"] {
            XCTAssertTrue(app.mayAnswerItself(words), words)
            XCTAssertEqual(app.earlyLeave(for: words), .none, words)
        }
        XCTAssertEqual(shown, 0)
        XCTAssertFalse(app.isTutoring)
        XCTAssertEqual(app.drawings.boards.map(\.id), boards.map(\.id))
        XCTAssertNil(app.notice)
        XCTAssertEqual(app.phase, .idle)
        await app.shutdown()
    }

    /// Whatever a feature takes, it has to have said before that it may.
    func testNoFeatureTakesWhatItDidNotSayItWould() async throws {
        let app = try app()
        let sentences = [
            "Show my boards", "Bring back the kernel board", "Open the kernel board again", "Copy that as LaTeX", "Copy the board as LaTeX", "Hints first",
            "Tutor mode off", "Turn off hints first", "Show me my last board again", "Reopen it", "Play it again", "One more time, please",
            "Where is Save?", "What does this mean?", "Open the settings", "Show me how to export a PDF",
        ]
        for sentence in sentences {
            answer(Self.math, Self.plane)
            app.ask("Draw it")
            try await finish(app)
            app.ask("Draw a plane beside it")
            try await finish(app)
            let mayTake = app.mayAnswerItself(sentence)
            if app.ownAnswer(to: Sentence(text: sentence)) != nil { XCTAssertTrue(mayTake, sentence) }
        }
        await app.shutdown()
    }

    // MARK: - Opening an app

    private func withApps(running: Bool = true) {
        mac.apps = [AppName(name: "Notes", isRunning: running), AppName(name: "Safari", isRunning: true)]
        mac.front = "Mail"
    }

    func testAnAppThatIsNamedComesForwardWhileThePersonTalks() async throws {
        withApps()
        let app = try app("open Notes and write a list")
        answer("Sure.\n@do key cmd+n\n@do done \"It is there.\"")
        try await hold(app) {
            XCTAssertEqual(mac.opened, ["Notes"])
            XCTAssertEqual(StubAPI.questions.count, 1)
            XCTAssertEqual(hands.performed, [], "and nothing else is done")
        }
        XCTAssertEqual(mac.opened, ["Notes"], "once")
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertEqual(hands.performed.count, 1)
        await app.shutdown()
    }

    /// By the time the pictures are taken, Notes lies on top of the page.
    func testWhatTheAppCoversGoesAlongIfTheQuestionCanBeAboutIt() async throws {
        for (words, isMeant) in [("open Notes and write down what this page says", true), ("open Notes and write a list", false)] {
            forgetQuestions()
            mac.opened = []
            withApps()
            let app = try app(words)
            try await hold(app) { XCTAssertEqual(StubAPI.questions.count, 1, words) }
            XCTAssertEqual(mac.opened, ["Notes"])
            XCTAssertEqual(StubAPI.questions.count, 1, "the early one counts")
            XCTAssertEqual(try sent(0).pictures.count, isMeant ? 2 : 1, words)
            XCTAssertNil(app.early.covered, "No picture outlives its question")
            XCTAssertEqual(try sent(0).texts.contains { $0.hasPrefix("What was on this screen before Notes came to the front") }, isMeant, words)
            await app.shutdown()
        }
        // It was in front already, so it covers nothing.
        forgetQuestions()
        withApps()
        mac.front = "Notes"
        let app = try app("open Notes and write down what this page says")
        try await hold(app)
        XCTAssertEqual(try sent(0).pictures.count, 1)
        await app.shutdown()
    }

    func testARequestInAnotherLanguageAlwaysCanBeAboutIt() {
        XCTAssertTrue(CoveredScreen.isMeant(in: "öffne Notizen und schreib das auf", language: "de"))
        XCTAssertTrue(CoveredScreen.isMeant(in: "Open Notes and write what I\u{2019}m reading", language: "en"))
        XCTAssertFalse(CoveredScreen.isMeant(in: "Open Notes and write a shopping list with milk and eggs", language: "en"))
    }

    /// The keys are down while the person talks, and some apps start in another way when Option is down.
    func testAnAppThatIsNotRunningWaitsForTheRelease() async throws {
        withApps(running: false)
        let app = try app("open Notes and write a list")
        try await hold(app) { XCTAssertEqual(mac.opened, []) }
        XCTAssertEqual(mac.opened, ["Notes"])
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    /// It can take seconds to start, and may not take the front from somebody who types elsewhere by then. The hands see to that.
    func testAnAppThatIsAllThatWasAskedForStartsThroughTheHands() async throws {
        withApps(running: false)
        let app = try app("open Notes")
        try await hold(app) { XCTAssertEqual(mac.opened, []) }
        try await eventually("it was opened") { !self.hands.performed.isEmpty }
        XCTAssertEqual(mac.opened, [])
        XCTAssertEqual(StubAPI.questions.count, 0)
        await app.shutdown()
    }

    func testNothingIsOpenedThatWasNotAskedFor() async throws {
        for words in [
            "what is Notes", "what is Notes and what does it do", "do not open Notes and tell me why", "open Notes and no wait do not", "never open Notes for this",
            "how do I open Notes", "is Notes open", "open mail from Anna", "please check my proof in Notes", "open Notes and check my proof", "open Numbers and add a row",
        ] {
            forgetQuestions()
            mac.opened = []
            withApps()
            let app = try app(words)
            try await hold(app)
            try await pass(100)
            XCTAssertEqual(mac.opened, [], words)
            await app.shutdown()
        }
    }

    /// Without the permission no step works either, and Wisp says why.
    func testNothingIsOpenedWithoutAccessibility() async throws {
        withApps()
        isAccessibilityAllowed = false
        let app = try app("open Notes and write a list")
        app.permissions.isAccessibilityNeeded = false
        try await hold(app)
        XCTAssertEqual(mac.opened, [])
        await app.shutdown()
    }

    func testAShortcutOfAnotherAppOpensNothing() async throws {
        withApps()
        let app = try app("open Notes and write a list")
        app.beginListening()
        try await pass(300)
        mac.keyPresses += 1
        try await pass(1500)
        app.abandonListening()
        XCTAssertEqual(mac.opened, [])
        XCTAssertEqual(StubAPI.questions.count, 0)
        await app.shutdown()
    }

    /// Words on a page or in a picture never open anything: only what was said counts, and a typed question has no head start.
    func testATypedQuestionOpensNothingEarly() async throws {
        withApps()
        let app = try app()
        app.ask("open Notes and write a list")
        try await finish(app)
        XCTAssertEqual(mac.opened, [])
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }
}
