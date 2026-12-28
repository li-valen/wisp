import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// What holds the parts together. Each of these fails once its line is taken out.
@MainActor
final class CaptionWiringTests: WrittenTestCase {
    private static let login = "@board flow \"Login\"\n@node a \"Sign in\" start\n@node b \"Your page\" result\n@edge a b\n"

    private func shown(_ app: AppState) -> String? { app.speaker.paper.slip?.text.lines.joined(separator: " ") }

    private func appWithABoard() async throws -> AppState {
        let app = try app(voice: patientVoice(1.2))
        StubAPI.answer = [Self.login, "You sign in there."]
        app.ask("How does signing in work?")
        try await finish(app)
        XCTAssertEqual(captioned, [])
        return app
    }

    func testAfterATapTheWordsGoOn() async throws {
        let app = try app(voice: patientVoice(1.2))
        StubAPI.answer = ["It is open until nine. ", "On Sundays only until six. ", "It is closed on Mondays."]
        app.ask("When does it close?")
        try await eventually("the first stands there") { self.captioned.count == 1 }
        app.beginListening()
        try await Task.sleep(for: .milliseconds(100))
        app.finishListening()
        try await finish(app)
        XCTAssertEqual(captioned, ["It is open until nine.", "On Sundays only until six.", "It is closed on Mondays."])
        await app.shutdown()
    }

    func testWhatWispSaysByItselfHasACaptionBesideAnOldBoard() async throws {
        let app = try await appWithABoard()
        app.ask("Hints first.")
        try await eventually("it answers") { app.phase != .idle }
        try await finish(app)
        XCTAssertEqual(captioned, ["Hints first is on."])
        XCTAssertEqual(app.drawings.boards.count, 1)
        await app.shutdown()
    }

    /// Its words come after that, and the voice needs longer than a caption waits to come back.
    func testAnAnswerThatAddsToAnOpenBoardHasNone() async throws {
        let app = try await appWithABoard()
        StubAPI.answer = ["@node c \"A code comes\" step\n@edge a c\n", "A code comes in between."]
        app.ask("What about the code on that board?")
        try await finish(app)
        XCTAssertEqual(app.drawings.boards.first?.board.ink.nodes.count, 3)
        XCTAssertEqual(captioned, [])
        await app.shutdown()
    }

    /// Claude has begun a board, and what is on it follows.
    func testABoardWithNothingOnItYetIsAboutToCome() {
        let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: 700, y: 500) })
        _ = drawings.begin(question: "How does signing in work?", on: TwoDisplays.pictures(), isDrawing: true)
        XCTAssertEqual(drawings.words(in: "It has two steps.\n"), "It has two steps.\n")
        XCTAssertEqual(drawings.nextLine, .unknown)
        _ = drawings.words(in: "@board flow \"Login\"\n")
        XCTAssertEqual(drawings.nextLine, .drawing)
        _ = drawings.words(in: "@node a \"Sign in\" start\nYou")
        XCTAssertEqual(drawings.nextLine, .words)
        _ = drawings.finish()
        XCTAssertEqual(drawings.nextLine, .end)
    }

    /// A board that opens before its own words waits until these can have been read.
    func testDrawingsKnowOfWordsThatHaveJustComeUp() async throws {
        let app = try app(voice: patientVoice(1.2))
        var time = Date(timeIntervalSinceReferenceDate: 0)
        app.drawings.now = { time }
        XCTAssertFalse(app.drawings.hasNewCaption())
        StubAPI.answer = ["It is open until nine."]
        app.ask("When does it close?")
        try await eventually("it stands there") { self.captioned.count == 1 }
        XCTAssertTrue(app.drawings.hasNewCaption())
        time += 1
        XCTAssertFalse(app.drawings.hasNewCaption())
        try await finish(app)
        await app.shutdown()
    }

    func testNothingTurnsDuringAPause() async throws {
        let speaker = Speaker { let voice = PatientSynthesizer(); voice.length = 0.2; return voice }
        speaker.hearing = Hearing { false }
        speaker.captions.isWanted = { true }
        ["Open the File menu.", "Then choose Export."].forEach(speaker.enqueue)
        try await until("the first is heard") { speaker.paper.slip != nil }
        speaker.pause()
        // This voice cannot be paused, as a real one can be a word behind.
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(speaker.paper.slip?.text.lines, ["Open the File menu."])
        speaker.resume()
        XCTAssertEqual(speaker.paper.slip?.text.lines, ["Then choose Export."])
        speaker.stop()
    }

    /// The sound went off after the last answer, and nobody has looked since.
    func testWhetherItCanBeHeardIsLookedUpAnew() async throws {
        let app = try app()
        app.ask("What is this?")
        try await finish(app)
        isMuted.withLock { $0 = true }
        guard case let .says(words) = app.ownAnswer(to: Sentence(text: "Captions off")) else { return XCTFail("Not for Wisp") }
        XCTAssertTrue(words.contains("once I talk again"), words)
        await app.shutdown()
    }

    // MARK: On paper

    func testNoCaptionTakesThePlaceOfWhatIsWritten() throws {
        let paper = WrittenVoice()
        paper.add("Open the File menu.")
        paper.putUp(caption: try XCTUnwrap(SlipText.pieces(of: "Then choose Export.").first))
        XCTAssertEqual(paper.slip?.text.lines, ["Open the File menu."])
        XCTAssertTrue(paper.isReading)
        paper.stop()
    }
}
