import CoreGraphics
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Short commands beside everything else that Wisp does: planes, boards, what was shown, a task that broke off, and the live view.
@MainActor
final class InstantSeamTests: InstantTestCase {
    private static let plane = "@board plane \"Shear\"\n@matrix 1 1 0 1\nIt leans over."

    // MARK: - Who gets "again"

    func testAgainBelongsToAPlaneUntilSomethingElseWasDone() async throws {
        answer(Self.plane)
        let app = try app()
        pointer = CGPoint(x: 5, y: 5)
        try await ask(app, "Show me a shear")
        let id = try XCTUnwrap(app.drawings.shownMotion)
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "again", pointer: pointer)), .done)
        XCTAssertEqual(app.drawings.shownMotion, id)
        XCTAssertEqual(window.performed, [])
        try await say("scroll down", to: app)
        XCTAssertNil(app.drawings.shownMotion)
        try await say("again", to: app)
        XCTAssertEqual(window.performed.count, 2)
        await app.shutdown()
    }

    // MARK: - Boards

    /// The wheel is for the app behind the board, and a click is for the board, which has buttons.
    func testABoardLetsTheWheelThroughAndTakesAClick() async throws {
        answer(Self.plane)
        let app = try app()
        try await ask(app, "Show me a shear")
        let frame = try XCTUnwrap(app.drawings.boards.first?.frame)
        pointer = CGPoint(x: frame.midX, y: frame.midY)
        try await say("scroll down", to: app)
        XCTAssertEqual(window.performed.count, 1)
        XCTAssertNotNil(window.performed.first?.pixel)

        window.context = ActionContext(kind: .button, name: "Send")
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "double click", board: app.drawings.boards.first, pointer: pointer)), .done)
        try await eventually("it clicked") { window.posted.count == 5 }
        XCTAssertEqual(questions, [], "Nobody sees the button behind the board")
        XCTAssertEqual(window.performed.count, 1)
        XCTAssertEqual(window.posted.first, .move(to: place))
        XCTAssertFalse(app.drawings.isActing)
        XCTAssertEqual(app.drawings.boards.count, 1, "Boards stay open")
        await app.shutdown()
    }

    // MARK: - What Wisp has just shown

    /// "Click it" then means the button that Wisp points at, and the pointer is somewhere else.
    func testClickItIsAboutWhatWasShown() async throws {
        answer("@point 300 200 \"Share\"\nUp here, then pick Export.")
        let app = try app()
        app.drawings.handover.place = { WorkPlace(app: "Notes", process: 100, window: 7) }
        try await ask(app, "How do I export this?")
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Click it", pointer: pointer)))
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Click on that", pointer: pointer)))
        XCTAssertEqual(window.performed, [])
        try await say("click here", to: app)
        XCTAssertEqual(window.performed.count, 1)
        app.drawings.handover.forget()
        try await say("click it", to: app)
        XCTAssertEqual(window.performed.count, 2)
        await app.shutdown()
    }

    // MARK: - A task that broke off

    /// "Go on" has to find its steps, whatever was scrolled in between.
    func testTheStepsOfTheLastTaskAreStillKnown() async throws {
        answer("Sure.\n@do key cmd+n\n@do key a\n", "Which one?")
        window.onPerform = { [watcher] _ in DispatchQueue.main.async { MainActor.assumeIsolated { watcher.onStop?(.escape) } } }
        window.commandTime = .milliseconds(60)
        let app = try app()
        try await ask(app, "Write a list")
        let note = try XCTUnwrap(app.hands.log.note)
        window.onPerform = { _ in }
        window.commandTime = .zero
        for sentence in ["scroll down", "zoom in", "click"] { try await say(sentence, to: app) }
        XCTAssertEqual(app.hands.log.note, note)
        try await ask(app, "Go on")
        XCTAssertTrue(try sent(1).prompt.contains(note))
        await app.shutdown()
    }

    /// Both use the same watcher and the same reader.
    func testATaskAfterACommandAndACommandAfterATask() async throws {
        answer("Sure.\n@do key cmd+n\n@do done \"It is there.\"", "Sure.\n@do key cmd+s\n@do done \"It is saved.\"")
        let app = try app()
        try await say("scroll down", to: app)
        try await ask(app, "Make a new note")
        try await say("scroll down", to: app)
        try await ask(app, "Save it")
        XCTAssertEqual(app.lastReply, "Sure. It is saved.")
        XCTAssertEqual(window.performed.map(\.withoutPlace), [
            .scroll(.down, steps: 5), .key(KeyChord(parsing: "cmd+n")!), .scroll(.down, steps: 5), .key(KeyChord(parsing: "cmd+s")!),
        ])
        XCTAssertNil(watcher.onStop)
        XCTAssertNil(app.hands.log.note, "Commands are no part of a task")
        XCTAssertFalse(app.drawings.isActing)
        await app.shutdown()
    }

    // MARK: - While Claude works

    func testDuringATaskOnlyStopEndsIt() async throws {
        let app = try app()
        app.isActing = true
        for sentence in ["scroll down", "click", "next tab", "volume 40", "okay"] { XCTAssertNotNil(app.besideTask(Sentence(text: sentence, pointer: pointer)), sentence) }
        for sentence in ["stop", "cancel that", "what is this"] { XCTAssertNil(app.besideTask(Sentence(text: sentence, pointer: pointer)), sentence) }
        XCTAssertTrue(app.isActing)
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "stop", pointer: pointer)), .done)
        XCTAssertFalse(app.isActing)
        await app.shutdown()
    }

    // MARK: - The app itself

    /// `Senses.live` has a voice, real hands and the user's boards, so no test may make one. Without this line in it, "back" and "reload" would always go
    /// to Claude.
    func testTheAppLooksWhetherABrowserIsInFront() throws {
        let tests = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let file = tests.deletingLastPathComponent().deletingLastPathComponent().appending(path: "Sources/Wisp/Senses.swift")
        let live = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "static var live: Senses").last
        XCTAssertTrue(try XCTUnwrap(live).contains("isBrowser: FrontApp.isBrowser"))
    }

    // MARK: - Nobody else takes them

    func testNoSentenceBelongsToTwo() async throws {
        let app = try app()
        isBrowserInFront = true
        for sentence in [
            "scroll down a bit", "next tab", "zoom in", "Go back", "find", "undo", "press command T", "click", "click it", "stop", "cancel", "never mind", "a little more",
            "no, stop", "stop talking", "be quiet", "that's enough", "cancel this", "scroll back up", "scroll to the end", "scroll a bit", "once again",
            "mute", "volume 40", "a bit louder", "turn it down", "type hello", "type it here", "type your answer here", "open github.com", "go to YouTube",
        ] {
            XCTAssertNotNil(app.instant.command(in: "scroll down").map(app.instant.remember))
            XCTAssertNotNil(app.instant.command(in: sentence), sentence)
            let others: [Any?] = [
                ShelfPhrase(sentence), LaTeXWords.wish(in: sentence), TutorWords.wish(in: sentence), PlayAgain.isAsked(in: sentence) ? true : nil,
                HandoverWords.scope(of: sentence, after: .offered), ProofWords.request(in: sentence, isOpen: true),
                CopyWords.wish(in: sentence), VoiceWords.wish(in: sentence),
            ]
            XCTAssertEqual(others.compactMap { $0 }.count, 0, sentence)
        }
        await app.shutdown()
    }

    /// The other way round, they are not taken from anybody.
    func testTheSentencesOfTheOthersStayTheirs() async throws {
        let app = try app()
        for sentence in [
            "Another hint", "Show me", "Show my boards", "Copy that as LaTeX", "Do it for me", "Do the next step", "Go on", "Check my proof", "Yes", "Go ahead", "Play it again",
            "Copy that", "Copy the last command", "Bring back the reply", "Write your answers", "Talk to me again", "Stop speaking your answers", "Speak again", "Open my boards", "Open the board shelf", "Turn hints on", "Write your answer",
        ] {
            XCTAssertNil(app.instant.command(in: sentence), sentence)
        }
        await app.shutdown()
    }
}
