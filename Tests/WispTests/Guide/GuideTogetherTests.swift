import WispCanvas
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// A guide beside everything else that came with it: telling again, talking into a task, the slip under the menu bar, clicks on boards.
@MainActor
final class GuideTogetherTests: GuideTestCase {
    private static let film = "A GIF is a small film without sound."
    private func count(of words: String) -> Int { heard.all.filter { $0 == words }.count }

    // MARK: Say that again

    func testSayThatAgainIsAboutTheStep() async throws {
        let app = try await atGIF()
        app.ask("Say that again")
        try await eventually("the step once more") { self.count(of: "And GIF.") == 2 && app.phase == .idle }
        XCTAssertEqual(count(of: "Open the File menu."), 1, "The first step is what the conversation has")
        try await shows("GIF", app)
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    func testAfterAnAnswerInBetweenItIsAboutThat() async throws {
        let app = try await atExport(Self.film)
        app.ask("What is a GIF anyway?")
        try await eventually("it was answered") { self.heard.all.last == Self.film && app.phase == .idle }
        app.ask("Say that again")
        try await eventually("once more") { self.count(of: Self.film) == 2 && app.phase == .idle }
        XCTAssertEqual(count(of: "Now Export To, further down."), 1)
        XCTAssertEqual(label(app), "Export To", "And its ring is where it was")
        app.ask("Show me again")
        try await eventually("nothing was shown but the step") { self.count(of: "Now Export To, further down.") == 2 }
        try await cutter.clicks(Layout.export)
        try await shows("GIF", app)
        XCTAssertEqual(StubAPI.questions.count, 2)
        XCTAssertNil(app.ownRecord.shownTimes?.reached[.firstInk], "The answer showed nothing, and the next ring is not a part of it")
        await app.shutdown()
    }

    /// What was said last counts, and not the first step, which is the last answer in the conversation.
    func testOnceItIsOverTheLastWordsOfTheGuideAreSaidAgain() async throws {
        let app = try await atGIF()
        app.guide.lieDown()
        app.ask("Say that again")
        try await eventually("once more") { self.count(of: "And GIF.") == 2 && app.phase == .idle }
        XCTAssertEqual(count(of: "Open the File menu."), 1)
        XCTAssertNil(app.drawings.guideMark, "Nobody would take that ring away")
        await app.shutdown()
    }

    // MARK: What Claude is told

    /// One says "the first step only", the other "one after the other, and all of them on a board".
    func testSeveralThingsAtOnceAreNoGuide() async throws {
        let app = try wisp()
        for words in ["How can I improve this slide?", "How do I use these buttons?", "What are the best ways to do this, how can I improve?"] {
            XCTAssertNotNil(ManyThings.note(for: words), words)
            XCTAssertNil(app.guideNote(for: words), words)
        }
        XCTAssertNotNil(app.guideNote(for: Self.howTo))
        await app.shutdown()
    }

    /// Wisp opens the map for that by itself. And nobody is told to show one step and to begin without a thought in one breath.
    func testAWayAndHasteHaveNotesOfTheirOwn() async throws {
        let app = try wisp()
        XCTAssertNotNil(ReadyWay(for: "How do I get to the airport?"))
        XCTAssertNil(app.guideNote(for: "How do I get to the airport?"))
        let words = "Walk me through this"
        XCTAssertNotNil(HasteNote.text(for: words, model: .sonnet))
        let prompt = app.prompt(for: words, board: nil)
        XCTAssertTrue(prompt.contains(GuideNote.rules))
        XCTAssertFalse(prompt.contains(HasteNote.minimalThinking))
        await app.shutdown()
    }

    // MARK: A board in the middle of it

    private static let board = "@board flow \"A film\"\n@node a \"Frames\" start\n@node b \"GIF\" result\n@edge a b\nLike this."

    /// It is asked about like anything else in between, and the step waits.
    func testAClickOnABoardIsAnsweredAndTheStepWaits() async throws {
        let app = try await atExport(Self.board, "Those are many small pictures.")
        app.ask("What is a GIF made of?")
        try await eventually("the board is there") { !app.drawings.boards.isEmpty && app.phase == .idle }
        let board = try XCTUnwrap(app.drawings.boards.first), part = try XCTUnwrap(board.laidOut.parts.first { $0.id == "a" }).outline
        app.drawings.clicked(board.id, at: CGPoint(x: part.midX, y: part.midY))
        XCTAssertEqual(app.drawings.boards.first?.asked?.id, "a", "Its line is there at once")
        try await eventually("it was answered") { self.heard.all.last == "Those are many small pictures." && app.phase == .idle }
        let prompt = try sent(2).prompt
        XCTAssertTrue(prompt.contains("clicked on this part"))
        XCTAssertFalse(prompt.contains("You are guiding them"), "It is about the board alone")
        XCTAssertNil(app.drawings.boards.first?.asked)
        XCTAssertEqual(app.guide.course?.step?.name, "Export To")
        XCTAssertEqual(label(app), "Export To")
        try await cutter.clicks(Layout.export)
        try await shows("GIF", app)
        await app.shutdown()
    }

    /// Whoever clicks while Claude looks for the next step loses neither.
    func testAClickOnABoardWhileClaudeLooksStopsNothing() async throws {
        let app = try await atGIF(Self.board, Self.name)
        app.ask("What is a GIF made of?")
        try await eventually("the board is there") { !app.drawings.boards.isEmpty && app.phase == .idle }
        StubAPI.pace = 0.1
        try await cutter.clicks(Layout.gif)
        try await eventually("Claude looks") { StubAPI.questions.count == 3 && app.phase == .thinking }
        let board = try XCTUnwrap(app.drawings.boards.first), part = try XCTUnwrap(board.laidOut.parts.first { $0.id == "a" }).outline
        app.drawings.clicked(board.id, at: CGPoint(x: part.midX, y: part.midY))
        try await shows("Name", app)
        XCTAssertEqual(StubAPI.questions.count, 3)
        await app.shutdown()
    }

    // MARK: Without a key

    /// Both hands are free for the step, and one word is enough.
    func testAGuideHearsItsWordsWithoutAKey() async throws {
        let app = try await atExport()
        ears.turns = [HandsFreeTestCase.says("again")]
        app.startHandsFree()
        XCTAssertEqual(label(app), "Export To", "The ring stays")
        try await eventually("it says the step again", within: 6) { self.count(of: "Now Export To, further down.") == 2 && app.phase == .idle }
        XCTAssertTrue(app.isHandsFree)
        XCTAssertEqual(StubAPI.questions.count, 1)
        try await cutter.clicks(Layout.export)
        try await shows("GIF", app)
        app.endHandsFree()
        await app.shutdown()
    }

    // MARK: Escape

    /// Once for the voice, and never for the ring: a menu is closed with the same key.
    func testEscapeSilencesAndLeavesTheGuide() async throws {
        makeVoice = { [heard] in
            let voice = PatientSynthesizer()
            (voice.length, voice.onSpeak) = (4, { heard.add($0) })
            return voice
        }
        let app = try wisp(Self.first)
        app.ask(Self.howTo)
        try await eventually("it is told", within: 8) { self.label(app) == "File" && app.guide.watch?.step != nil && app.phase == .speaking }
        _ = app.drawings.escape(over: nil, after: SilencingEsc())
        try await eventually("it is quiet") { app.phase == .idle }
        XCTAssertNotNil(app.guide.course)
        XCTAssertEqual(label(app), "File")
        XCTAssertNotNil(slip(app))
        try await cutter.clicks(Layout.file)
        try await shows("Export To", app)
        await app.shutdown()
    }

    // MARK: The other connection

    /// The person's own talk has one process, and whoever looks for the guide another. That one ends with the guide.
    func testOverTheClaudePlanAHelperLooks() async throws {
        try Data(#"{"loggedIn": true, "authMethod": "claude.ai"}"#.utf8).write(to: config.appending(path: "auth.json"))
        try setMode("say", to: Self.first)
        let app = try wisp(via: .plan)
        app.connector.checkPlan()
        await app.connector.finishPlanCheck()
        app.ask(Self.howTo)
        try await shows("File", app)
        try setMode("say", to: Self.drag)
        try await cutter.clicks(Layout.file)
        try await shows("Export To", app)
        try await cutter.clicks(Layout.export)
        try await shows("GIF", app)
        try await cutter.clicks(Layout.gif)
        try await shows("End", app)
        let turns = try turns()
        XCTAssertEqual(turns.count, 2, "Two steps were known ahead")
        XCTAssertNotEqual(turns[0].pid, turns[1].pid)
        try setMode("say", to: Self.film)
        app.ask("What is a GIF anyway?")
        try await eventually("it was answered", within: 8) { self.heard.all.last == Self.film && app.phase == .idle }
        XCTAssertEqual(try self.turns().last?.pid, turns[0].pid, "It still knows what was said before")
        XCTAssertEqual(label(app), "End")
        app.ask("stop the guide")
        try await eventually("the helper is gone", within: 8) { !self.isAlive(turns[1].pid) }
        await app.shutdown()
    }

    // MARK: Something else is told again

    /// The ring of the step belongs to the guide, so the answer in between takes neither it nor its place in what is told again.
    func testMarksInBetweenComeAgainAndTheRingIsThereAfterwards() async throws {
        let app = try await atExport(Self.ring(CGRect(x: 270, y: 104, width: 80, height: 28), "Titles") + "Over there.")
        app.ask("Where are the titles?")
        try await eventually("it is told") { self.heard.all.last == "Over there." && app.phase == .idle }
        app.ask("Show me again")
        try await eventually("once more") { self.count(of: "Over there.") == 2 && app.phase == .idle }
        XCTAssertEqual(count(of: "Now Export To, further down."), 1)
        XCTAssertEqual(label(app), "Export To")
        XCTAssertEqual(StubAPI.questions.count, 2)
        await app.shutdown()
    }
}
