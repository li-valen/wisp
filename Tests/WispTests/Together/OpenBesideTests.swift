import HeadStartCore
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// The volume, copying, opening and typing in the middle of an answer, and while the companion is hidden.
@MainActor
final class OpenBesideTests: TogetherTestCase {
    private final class Device: @unchecked Sendable {
        private let lock = NSLock()
        private var now = SoundLevel(volume: 0.5, isMuted: false)
        var level: SoundLevel { get { lock.withLock { now } } set { lock.withLock { now = newValue } } }
    }

    private static let mark = "@circle 100 100 80 40 \"Share\"\n"
    private let hands = NotedHands(), device = Device()

    private func app(hearing words: String? = nil) async throws -> AppState {
        let app = try await wisp(hands, hearing: words)
        app.instant.knob = SoundKnob(level: { [device] in device.level }, turn: { [device, isMuted] level in
            device.level = level
            isMuted.withLock { $0 = level.isMuted == true }
            return true
        })
        return app
    }

    /// Asks something with an answer that goes on for half a minute, and returns while Wisp talks.
    private func talking(_ app: AppState, _ opening: String = "") async throws {
        (StubAPI.answer, StubAPI.pace) = ([opening + "First this. "] + Array(repeating: "Then that. ", count: 100), 0.3)
        app.ask("How does it work?")
        try await eventually("it talks") { self.heard.all.contains("First this.") && app.phase == .speaking }
    }

    private func write(_ app: AppState) async throws {
        let lines = (1 ... 30).map { "@text \"- Thing \($0)\"\n" }
        (StubAPI.answer, StubAPI.pace) = (["@board text \"Trip\"\n"] + lines + ["Thirty things."], 0.05)
        app.ask("Write me a packing list")
        try await eventually("it writes") { app.drawings.boards.first?.page?.lines.count ?? 0 > 5 }
    }

    private func hold(_ app: AppState) async throws {
        app.beginListening()
        try await Task.sleep(for: .milliseconds(700))
        app.finishListening()
    }

    private func goesOn(_ app: AppState, line: UInt = #line) async throws {
        let said = heard.all.count
        try await eventually("it goes on (line \(line))") { app.phase == .speaking && self.heard.all.count > said + 1 }
        XCTAssertEqual(app.diary.book.entries.count, 0, "and is not over", line: line)
    }

    // MARK: - The volume

    /// It is mostly said while Wisp talks. Nothing on the screen has moved, so what is marked stays right.
    func testTheVolumeIsTurnedBesideAnAnswer() async throws {
        let app = try await app(hearing: "A bit louder")
        try await talking(app, Self.mark)
        try await hold(app)
        try await eventually("it is louder") { self.device.level.volume == 0.56 }
        try await goesOn(app)
        XCTAssertEqual(marks(app), ["Share"])
        XCTAssertFalse(app.hasMovedPage)
        XCTAssertEqual(app.notice, "Volume 56%")
        app.ask("volume 40")
        try await eventually("it was typed") { self.device.level.volume == 0.4 }
        try await goesOn(app)
        XCTAssertEqual(marks(app), ["Share"])
        XCTAssertFalse(heard.all.contains { $0.hasPrefix("Volume") })
        XCTAssertEqual([StubAPI.questions.count, app.record.looks.count, hands.performed.count], [1, 1, 0])
        app.cancel()
        await app.shutdown()
    }

    /// Then nobody hears the rest, so it is written.
    func testAfterMuteTheRestOfTheAnswerIsWritten() async throws {
        let app = try await app(hearing: "Mute")
        try await talking(app)
        try await hold(app)
        try await eventually("the rest is written") { self.written.contains { $0.contains("Then that.") } }
        XCTAssertEqual(app.diary.book.entries.count, 0)
        app.cancel()
        await app.shutdown()
    }

    /// The words are for the sound only as long as nothing is written that could be softer.
    func testMakeItSofterIsAboutTheTextThatIsWritten() async throws {
        let app = try await app(hearing: "Make it softer")
        try await write(app)
        (StubAPI.answer, StubAPI.pace) = (["It is softer now."], 0)
        try await hold(app)
        try await eventually("Claude was asked") { StubAPI.questions.count == 2 }
        try await finish(app)
        XCTAssertEqual(device.level.volume, 0.5)
        await app.shutdown()
    }

    /// While the companion is hidden Wisp says what it would show. How loud it is they hear, in the middle of an answer.
    func testHiddenItIsSaidOnceAndNotInTheMiddleOfAnAnswer() async throws {
        let app = try await app()
        app.isHidden = true
        try await talking(app)
        app.ask("volume 40")
        try await eventually("it was turned") { self.device.level.volume == 0.4 }
        try await goesOn(app)
        XCTAssertFalse(heard.all.contains("Volume 40%"))
        app.cancel()
        app.ask("volume 30")
        try await eventually("it is said") { self.heard.all.last == "Volume 30%" }
        XCTAssertEqual(heard.all.filter { $0 == "Volume 30%" }.count, 1)
        app.cancel()
        await app.shutdown()
    }

    // MARK: - Copying

    /// Half of it is nothing that anybody wants, and there is no text on a board that "copy that" would wait for.
    func testCopyYourAnswerWaitsForAllOfIt() async throws {
        let app = try await app(hearing: "Copy your answer")
        (StubAPI.answer, StubAPI.pace) = (["It is ", "in the ", "File menu, ", "and also ", "at the top ", "of the ", "window, ", "on the right."], 0.25)
        app.ask("Where is Save?")
        try await eventually("it arrives") { app.draft != nil }
        try await hold(app)
        try await eventually("it says that it waits") { app.notice == AppState.wordsForLater }
        try await finish(app)
        XCTAssertEqual(copied, ["It is in the File menu, and also at the top of the window, on the right."])
        XCTAssertEqual(heard.all.last, "Copied.")
        XCTAssertEqual(app.lastReply, copied.first)
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Undo that", pointer: pointer)), "No key takes back a copy")
        await app.shutdown()
    }

    /// The panel still shows the answer before. Whoever clicks there now wants the one that they are waiting for.
    func testTheButtonInThePanelWaitsAsWell() async throws {
        let app = try await app()
        try await write(app)
        XCTAssertEqual(app.copyFromPanel(), AppState.wordsForLater)
        XCTAssertEqual(copied, [])
        try await finish(app)
        XCTAssertEqual(copied.map { $0.components(separatedBy: "\n").count }, [30])
        XCTAssertNil(app.copyFromPanel())
        XCTAssertEqual(copied.count, 2)
        await app.shutdown()
    }

    // MARK: - What ends it

    func testOpeningAndTypingEndTheAnswer() async throws {
        for (words, done) in [("open github.com", "\(HandCommand.open("https://github.com"))"), ("type see you at five", "\(HandCommand.type(text: "see you at five", into: nil))")] {
            let app = try await app(hearing: words)
            try await talking(app)
            try await hold(app)
            try await eventually("\(words) was done") { self.hands.performed.last == done && app.phase == .idle }
            XCTAssertEqual(app.diary.book.entries.last?.ending, .interrupted, words)
            await app.shutdown()
            StubAPI.reset()
        }
    }

    /// What is there of it goes to the cursor, and nobody has to find out later that it is only a part of the text.
    func testTypeItHereWhileItIsWrittenTellsThatTheRestIsMissing() async throws {
        let app = try await app(hearing: "Type it here")
        try await write(app)
        try await hold(app)
        try await eventually("it is told") { !self.heard.all.isEmpty && app.phase == .idle }
        XCTAssertEqual(hands.performed, ["\(HandCommand.key(KeyChord(parsing: "cmd+v")!))"])
        let lines = try XCTUnwrap(copied.first).components(separatedBy: "\n")
        XCTAssertEqual(lines, (1 ... lines.count).map { "- Thing \($0)" })
        XCTAssertLessThan(lines.count, 30)
        XCTAssertEqual(heard.all, ["\(InstantHands.copiedAsWell) The rest did not come."])
        await app.shutdown()
    }

    /// Wisp had only begun to talk about it, so all of the text is there.
    func testTypeItHereWhileWispTalksAboutItMissesNothing() async throws {
        let app = try await app(hearing: "Type it here")
        (StubAPI.answer, StubAPI.pace) = (["@board text \"To Anna\"\n", "@text \"Friday works.\"\n"] + Array(repeating: "And so on. ", count: 60), 0.3)
        app.ask("Write to Anna")
        try await eventually("it talks about it") { app.drawings.boards.first?.page?.lines.count == 1 && app.phase == .speaking }
        try await hold(app)
        try await eventually("it was typed") { self.hands.performed.count == 1 && app.phase == .idle }
        XCTAssertEqual(hands.performed, ["\(HandCommand.type(text: "Friday works.", into: nil))"])
        XCTAssertNil(app.notice)
        await app.shutdown()
    }

    /// The button does the same. Its answer is the one that was going on, and not the one before.
    func testTheOtherButtonEndsTheAnswerFirst() async throws {
        let app = try await app()
        answer("It is in the File menu.")
        try await ask(app, "Where is Save?")
        try await talking(app)
        app.insertLastAnswer()
        try await eventually("it was typed") { self.hands.performed.count == 1 }
        try await finish(app)
        XCTAssertTrue(try XCTUnwrap(hands.performed.first).contains("First this."), hands.performed.first ?? "")
        XCTAssertNil(app.notice)
        await app.shutdown()
    }
}

/// The same with a head start: what opens comes forward while the keys are still down.
@MainActor
final class OpenEarlyBesideTests: EarlyTestCase {
    /// The answer waits until the last word, because "open" could go on with anything, and Claude is not asked about it early.
    func testARunningAppComesForwardInTheMiddleOfAnAnswer() async throws {
        (mac.apps, mac.front) = ([AppName(name: "Notes", isRunning: true)], "Mail")
        let app = try app("open Notes")
        (StubAPI.answer, StubAPI.pace) = (["First this. "] + Array(repeating: "Then that. ", count: 100), 0.3)
        app.ask("How does it work?")
        try await eventually("it talks") { app.phase == .speaking }
        try await hold(app) {
            XCTAssertEqual(mac.opened, ["Notes"])
            XCTAssertNotNil(app.paused)
        }
        try await eventually("it was opened") { !self.hands.performed.isEmpty }
        XCTAssertEqual(hands.performed, ["\(HandCommand.open("Notes.app"))"])
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertNil(app.paused)
        XCTAssertNil(app.draft)
        await app.shutdown()
    }
}
