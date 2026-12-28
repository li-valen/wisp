import WispCanvas
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Marks that wait for their words, together with what else can happen while Wisp talks: the sound goes off, somebody says something in the middle,
/// the companion is hidden, marks are kept, and there are two displays.
@MainActor
final class DrawnTogetherTests: TogetherTestCase {
    private static let share = "@circle 100 100 80 40 \"Share\"\n", export = "@circle 600 500 80 40 \"Export\"\n"
    private static let sentences = ["It is up here on the right.", "Then you choose this one.", "That is all there is to it."]
    private let hands = NotedHands()

    /// Two marks, each with its sentence, and one sentence more.
    private var two: String { Self.share + Self.sentences[0] + "\n" + Self.export + Self.sentences[1] + "\n" + Self.sentences[2] }

    private typealias Look = (words: String?, marks: [String])

    /// What could be seen together, until it is over.
    private func looks(at app: AppState, _ words: @escaping () -> String?) async throws -> [Look] {
        var looks: [Look] = []
        try await eventually("it is over", within: 40) {
            let look = (words(), self.marks(app))
            if looks.last.map({ $0 != look }) ?? true { looks += [look] }
            return app.phase == .idle
        }
        return looks
    }

    /// A look can fall between the words and the companion, which looks 25 times a second. So a mark may be late, but never early.
    private func check(_ looks: [Look], line: UInt = #line) {
        XCTAssertTrue(looks.contains { $0 == (Self.sentences[0], ["Share"]) }, "\(looks)", line: line)
        XCTAssertTrue(looks.contains { $0 == (Self.sentences[1], ["Export"]) }, "\(looks)", line: line)
        XCTAssertFalse(looks.contains { $0.words == Self.sentences[0] && $0.marks.contains("Export") }, "\(looks)", line: line)
        XCTAssertFalse(looks.contains { $0.marks.count > 1 }, "One at a time: \(looks)", line: line)
    }

    // MARK: - Written

    func testWithTheSoundOffEachMarkComesWithTheSentenceThatIsRead() async throws {
        isMuted.withLock { $0 = true }
        let app = try await wisp()
        answer(two)
        app.ask("Where is it?")
        check(try await looks(at: app) { app.speaker.paper.slip?.text.words })
        XCTAssertEqual(written, Self.sentences)
        XCTAssertEqual(heard.all, [])
        XCTAssertEqual(companion.drawn, 2)
        await app.shutdown()
    }

    /// The first sentence is still heard. The place in the answer is the same for both.
    func testWhenTheSoundGoesOffTheMarksGoOnWithTheReading() async throws {
        voice = patient(1.2)
        let app = try await wisp()
        answer(two)
        app.ask("Where is it?")
        try await eventually("it talks") { self.marks(app) == ["Share"] }
        isMuted.withLock { $0 = true }
        try await eventually("it writes") { !self.written.isEmpty }
        check(try await looks(at: app) { app.speaker.paper.slip?.text.words })
        XCTAssertEqual(written.last, Self.sentences[2])
        XCTAssertEqual(companion.drawn, 2)
        await app.shutdown()
    }

    /// The slip comes along with the companion, and nobody reads on the way.
    func testTheTimeOfTheFlightAndTheStrokeIsNoTimeToRead() async throws {
        isMuted.withLock { $0 = true }
        let app = try await wisp(), clock = ManualClock()
        app.speaker.paper.clock = clock
        companion.flight = 0.3
        app.speaker.enqueue("One.")
        app.speaker.enqueue("Two.")
        let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { .zero })
        var jobs: [PenJob] = []
        drawings.voice = { 0 }
        _ = drawings.begin(question: "Where?", on: TwoDisplays.pictures(), isDrawing: true)
        drawings.onDraw = { jobs += [$0]; return app.draw($0) }
        _ = drawings.words(in: Self.share + "Here.\n")
        let way = 0.3 + (try XCTUnwrap(jobs.first)).pen.length + CompanionMotion.hop, reading = try XCTUnwrap(app.speaker.paper.slip).text.readingTime
        try await until("it waits") { clock.sleeping == 1 }
        clock.advance(by: reading + .seconds(way - 0.05))
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(app.speaker.paper.slip?.text.words, "One.")
        try await until("it waits on") { clock.sleeping == 1 }
        clock.advance(by: .seconds(0.06))
        try await until("the next one") { app.speaker.paper.slip?.text.words == "Two." }
        app.isHidden = true
        XCTAssertEqual(app.draw(jobs[0]), 0, "Nothing flies while it is hidden")
        await app.shutdown()
    }

    // MARK: - An answer that waits

    /// Returns while the first mark is there and the second still waits for its words.
    private func talking(_ app: AppState) async throws {
        (StubAPI.answer, StubAPI.pace) = ([Self.share + "It is up here. ", "Then you click it. ", "A list comes up.\n", Self.export, "In that you choose this one. ", "And that is all."], 0.05)
        app.ask("How does it work?")
        try await eventually("the first mark is there and all of it has arrived") { self.marks(app) == ["Share"] && app.draft == nil }
        XCTAssertEqual(app.drawings.screens.first?.waiting.count, 1)
    }

    private func listening(_ app: AppState) async throws {
        app.beginListening()
        try await eventually("it listens") { app.phase == .listening }
    }

    func testWhatHasNotComeYetComesWithItsWordsAfterAHoldThatWasNoQuestion() async throws {
        voice = patient(0.7, canPause: true)
        // That may still become a command, and then the keys are let go.
        let app = try await wisp(hands, hearing: "Scroll")
        try await talking(app)
        try await listening(app)
        try await Task.sleep(for: .milliseconds(1200))
        XCTAssertEqual(marks(app), ["Share"], "It stays, and nothing else comes")
        app.abandonListening()
        try await eventually("the second mark", within: 10) { self.marks(app) == ["Export"] }
        XCTAssertTrue(heard.all.contains("In that you choose this one."), "\(heard.all)")
        XCTAssertFalse(heard.all.contains("And that is all."), "\(heard.all)")
        try await finish(app)
        XCTAssertEqual(companion.drawn, 2, "None was drawn twice")
        await app.shutdown()
    }

    /// The voice is done, and the companion is still on its way to the last mark. Nobody has seen that yet, so it comes after the hold, and until then Wisp listens.
    func testAHoldWhileTheLastMarkIsOnItsWay() async throws {
        companion.flight = 3
        let app = try await wisp(hands, hearing: "Scroll")
        answer(Self.share + "Here.")
        app.ask("Where is it?")
        try await eventually("the voice is done") { app.drawings.isVoiceDone }
        XCTAssertEqual(companion.drawn, 1)
        try await listening(app)
        try await eventually("the answer waits") { app.paused != nil }
        XCTAssertEqual(marks(app), [], "It is not there yet")
        try await Task.sleep(for: .milliseconds(3000))
        XCTAssertEqual(app.phase, .listening)
        XCTAssertEqual(companion.drawn, 1)
        app.abandonListening()
        try await eventually("it comes after all") { self.marks(app) == ["Share"] }
        XCTAssertEqual(companion.drawn, 2)
        try await finish(app)
        XCTAssertEqual(marks(app), ["Share"])
        await app.shutdown()
    }

    /// The line is there, and its label is the last thing to come. Holding the keys then ends nothing.
    func testAHoldRightAfterTheLastMark() async throws {
        companion.flight = 0.1
        let app = try await wisp(hands, hearing: "Scroll")
        answer(Self.share + "Here.")
        app.ask("Where is it?")
        try await listening(app)
        try await Task.sleep(for: .milliseconds(1500))
        XCTAssertEqual(app.phase, .listening)
        app.abandonListening()
        try await finish(app)
        XCTAssertEqual(marks(app), ["Share"])
        await app.shutdown()
    }

    /// It was measured in a picture that is not true any more.
    func testAfterAScrollInTheMiddleNothingMoreIsMarked() async throws {
        voice = patient(0.5)
        let app = try await wisp(hands, hearing: "Scroll down")
        try await talking(app)
        app.beginListening()
        try await Task.sleep(for: .milliseconds(700))
        app.finishListening()
        try await eventually("it scrolled") { self.hands.performed.count == 1 }
        XCTAssertEqual(marks(app), [])
        try await finish(app)
        XCTAssertEqual(heard.all.last, "And that is all.", "The answer goes on")
        XCTAssertEqual(companion.drawn, 1)
        XCTAssertFalse(app.drawings.screens.hasMarks)
        await app.shutdown()
    }

    /// Neither the shelf nor a question brings up what belonged to an answer that is over.
    func testWhatWaitsGoesWithItsAnswer() async throws {
        voice = patient(0.6)
        let app = try await wisp(hands, hearing: "Show my boards")
        try await talking(app)
        app.beginListening()
        try await Task.sleep(for: .milliseconds(700))
        app.finishListening()
        try await finish(app)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(marks(app), [])
        XCTAssertTrue(app.drawings.answer.queue.isEmpty)
        XCTAssertEqual(companion.drawn, 1)
        await app.shutdown()
    }

    // MARK: - Hidden

    func testWithoutTheEmberTheMarksComeWithTheirWordsAllTheSame() async throws {
        voice = patient(0.8)
        let app = try await wisp()
        app.isHidden = true
        answer(two.replacingOccurrences(of: Self.share, with: "@point 100 100 \"Share\"\n"))
        app.ask("Where is it?")
        check(try await looks(at: app) { self.heard.all.last })
        XCTAssertEqual(companion.calls, ["hide"], "Nothing flies")
        await app.shutdown()
    }

    /// It was still there when Claude wrote the line for it to fly somewhere.
    func testAPlaceIsMarkedIfTheEmberIsHiddenBeforeItsWords() async throws {
        voice = patient(0.8)
        let app = try await wisp()
        answer(Self.sentences[0] + "\n@point 100 100 \"Save\"\n" + Self.sentences[1] + "\n" + Self.export + Self.sentences[2])
        app.ask("Where is it?")
        try await eventually("all of it has arrived") { app.phase == .speaking && app.draft == nil }
        XCTAssertEqual(marks(app), [])
        app.isHidden = true
        try await eventually("it is marked") { self.marks(app) == ["Save"] }
        XCTAssertEqual(heard.all.last, Self.sentences[1])
        try await finish(app)
        XCTAssertEqual(marks(app), ["Export"], "It makes room like every other")
        XCTAssertEqual(companion.calls, ["hide"])
        await app.shutdown()
    }

    /// Hidden, what is only shown otherwise is said, here in the middle of the answer. The mark still waits for its own words.
    func testWhatWispSaysInTheMiddleDoesNotBringTheNextMarkForward() async throws {
        voice = patient(0.6)
        let app = try await wisp(hands)
        app.isHidden = true
        let rest = [Self.text, "And here is the button. ", "Click it to send that.\n", Self.export, "This one sends it later."]
        (StubAPI.answer, StubAPI.pace) = (["Here is a draft for you. "] + rest, 0.4)
        app.ask("Write to Anna")
        try await eventually("the text is there") { app.drawings.boards.count == 1 && app.draft != nil }
        app.ask("Copy that")
        try await eventually("the mark") { self.marks(app) == ["Export"] }
        XCTAssertTrue(heard.all.contains(AppState.wordsForLater), "\(heard.all)")
        XCTAssertEqual(heard.all.last, "This one sends it later.")
        try await finish(app)
        await app.shutdown()
    }

    // MARK: - Kept, cleared, and two displays

    /// Only what was seen is kept, and what came before it on another display has made room.
    func testKeepingOneOfSeveralOnTwoDisplays() async throws {
        voice = patient(0.6)
        let app = try await wisp()
        answer(two.replacingOccurrences(of: "\"Export\"", with: "\"Export\" s2"), "@circle 300 300 80 40 \"Home\"\nHere it is.\n@circle 900 300 80 40 \"Back\" s2\nAnd here.")
        try await ask(app, "Where is it?")
        XCTAssertEqual(marks(app), ["Export"])
        try await ask(app, "Keep that there")
        XCTAssertEqual(app.drawings.keeper.kept.map { $0.screen.id }, [2])
        app.ask("And the others?")
        try await eventually("the first one") { self.marks(app) == ["Export", "Home"] }
        try await eventually("the next one takes its place, on the other display") { self.marks(app) == ["Export", "Back"] }
        try await finish(app)
        XCTAssertEqual(marks(app), ["Export", "Back"])
        app.ask("Clear that")
        XCTAssertEqual(marks(app), ["Export"], "The newest goes first")
        await app.shutdown()
    }

    func testClearThatInTheMiddleTakesTheMarkAndWhatStillWaits() async throws {
        voice = patient(0.6)
        let app = try await wisp()
        try await talking(app)
        app.ask("Clear that")
        XCTAssertEqual(marks(app), [])
        try await Task.sleep(for: .milliseconds(1500))
        XCTAssertEqual(marks(app), [])
        XCTAssertEqual(companion.drawn, 1)
        await app.shutdown()
    }
}
