import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// A task goes on unless the person means to stop it: a tap of the keys, words that nobody understood and whatever can be done beside it leave it alone. While
/// they talk its hands rest, and afterwards they go on.
@MainActor
final class BesideTaskTests: DiaryTestCase {
    private static let count = 20, end = "It is all there."
    private var hands = NotedHands()
    private static let lines = (1...count).map { "Line \($0)." }

    /// Wisp writes one line after the other.
    /// - Parameters:
    ///   - words: What is heard when the keys are held.
    ///   - lines: What the answer before has drawn, and whether they have kept that.
    private func working(hearing words: String = "", isHeardLate: Bool = false, tellsSettled: Bool = false, after lines: String = "", isKept: Bool = false) async throws -> AppState {
        StubAPI.reset()
        hands = NotedHands()
        var heard = EarlyTestCase.script(isHeardLate ? "" : words)
        (heard.finalText, heard.tellsSettled) = (words, tellsSettled)
        let app = try await app(hands, keeps: true, hearing: heard)
        app.defaults.set(true, forKey: AppState.stopHintKey)
        app.defaults.set(true, forKey: Switch.speakAnswers.rawValue)
        app.instant.knob = SoundKnob(level: { SoundLevel(volume: 0.5, isMuted: false) }, turn: { _ in true })
        hands.slows = { if case .type = $0 { .milliseconds(120) } else { .zero } }
        script(lines + "The blue one.", "Sure.\n" + Self.lines.map { "@do type \"\($0)\"\n" }.joined() + "@do done \"\(Self.end)\"", "The red one.")
        try await ask(app, "Which one is it?")
        if isKept { try await ask(app, "Keep that there") }
        app.ask("Write it down")
        try await eventually("it writes") { self.written == 2 }
        XCTAssertTrue(app.isActing)
        return app
    }

    /// How many lines there are by now.
    private var written: Int { hands.performed.count { $0.contains("Line ") } }

    private func hold(_ app: AppState, for time: Duration = .milliseconds(700)) async throws {
        app.beginListening()
        try await Task.sleep(for: time)
        app.finishListening()
    }

    private func goesOnToItsEnd(_ app: AppState, _ what: String = "", line: UInt = #line) async throws {
        try await eventually("it is done \(what)", within: 15) { app.phase == .idle && !app.isActing }
        XCTAssertEqual(written, Self.count, what, line: line)
        XCTAssertEqual(app.lastReply, "Sure. \(Self.end)", what, line: line)
        XCTAssertNil(app.hands.log.note, "Claude hears of nothing that has ended it \(what)", line: line)
        XCTAssertEqual(StubAPI.questions.count, 2, what, line: line)
        XCTAssertEqual(app.diary.book.entries.last?.ending, .answered, what, line: line)
        await app.shutdown()
        try FileManager.default.removeItem(at: questionsFolder)
    }

    // MARK: - Nothing was said

    func testATapOfTheKeysLeavesItAlone() async throws {
        let app = try await working()
        for _ in 1...2 {
            try await hold(app, for: .milliseconds(80))
            XCTAssertTrue(app.isActing)
            XCTAssertNil(app.notice)
            try await Task.sleep(for: .milliseconds(200))
        }
        XCTAssertGreaterThan(written, 2, "Its hands go on")
        try await goesOnToItsEnd(app)
    }

    func testAnotherAppsShortcutLeavesItAlone() async throws {
        let app = try await working()
        for time in [Duration.milliseconds(80), .milliseconds(500)] {
            app.beginListening()
            try await Task.sleep(for: time)
            app.abandonListening()
            XCTAssertTrue(app.isActing)
            XCTAssertNil(app.notice)
        }
        try await goesOnToItsEnd(app)
    }

    func testItsHandsRestWhileTheKeysAreDown() async throws {
        let app = try await working()
        app.beginListening()
        try await Task.sleep(for: .milliseconds(200))  // what was under way is finished
        let before = written
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(written, before)
        XCTAssertEqual(app.phase, .listening)
        app.finishListening()
        try await goesOnToItsEnd(app)
    }

    func testWordsThatNobodyUnderstoodChangeNothing() async throws {
        for words in ["", "Um.", "Okay.", "Uh, go on.", "Thank you."] {
            let app = try await working(hearing: words)
            try await hold(app)
            try await goesOnToItsEnd(app, "“\(words)”")
        }
    }

    /// The recognizer breaks off. That is no reason to break off the task as well.
    func testAFailureOfTheRecognizerChangesNothing() async throws {
        let app = try await working()
        app.beginListening()
        try await Task.sleep(for: .milliseconds(700))
        app.dictation.cancel()
        app.finishListening()
        try await goesOnToItsEnd(app)
    }

    // MARK: - Done beside it

    func testWhatNeedsNeitherItsHandsNorClaudeIsDoneBesideIt() async throws {
        let told = [
            "Volume 40": "Volume 40%", "Mute": "Muted", "Copy your answer": "Copied.", "Remember that I use Arc": "Okay, you use Arc.",
            "Write your answers": "Okay, I'll write my answers.",
        ]
        for (words, news) in told {
            for isTyped in [false, true] {
                let app = try await working(hearing: words), before = copied.count
                if isTyped { app.ask(words) } else { try await hold(app) }
                try await eventually("“\(words)” was done, typed \(isTyped)") { app.notice?.hasPrefix(news.prefix(6)) == true }
                XCTAssertTrue(app.isActing, words)
                XCTAssertFalse(heard.all.contains { $0.hasPrefix(news.prefix(6)) }, "It is shown, and nobody speaks in the middle")
                if words == "Copy your answer" { XCTAssertEqual(copied.dropFirst(before), ["The blue one."], "The last one, and not half of this") }
                XCTAssertEqual(hands.doneForThem, words == "Copy your answer" ? [.copy] : [], "Only the clipboard is anybody's business")
                try await goesOnToItsEnd(app, words)
            }
        }
    }

    /// What is on the screen is theirs meanwhile.
    func testBoardsAreShownAndClosedBesideIt() async throws {
        let done: [(String, @MainActor (AppState, Int) -> Bool)] = [
            ("Show my boards", { $1 == 1 }), ("Close the board", { app, _ in app.drawings.boards.isEmpty }), ("Hide yourself", { app, _ in app.isHidden }),
        ]
        for (words, isDone) in done {
            let app = try await working(hearing: words, after: "@board flow \"Login\"\n@node a \"You sign in\" start\n")
            var searches = 0
            app.shelf.onShow = { _ in searches += 1 }
            XCTAssertEqual(app.drawings.boards.count, 1)
            try await hold(app)
            try await eventually("“\(words)” was done") { isDone(app, searches) }
            XCTAssertTrue(app.isActing, words)
            app.isHidden = false
            try await goesOnToItsEnd(app, words)
        }
    }

    /// The mark goes, and what is shown of the task stays.
    func testAKeptMarkIsClearedBesideIt() async throws {
        let app = try await working(after: "@circle 100 100 80 40 \"Share\"\n", isKept: true)
        XCTAssertEqual(app.drawings.keeper.kept.count, 1)
        app.ask("Clear the Share ring")
        try await eventually("it was cleared") { app.drawings.keeper.kept.allSatisfy(\.screen.shown.isEmpty) }
        XCTAssertNotEqual(app.phase, .idle)
        try await eventually("the task goes on") { app.paused == nil }
        XCTAssertNotEqual(app.phase, .idle, "The panel would say that nothing goes on")
        try await goesOnToItsEnd(app)
    }

    /// Whether to begin with a hint is a switch. The answers are Claude's to give, and that the switch is off is said once.
    func testHintsCanBeSwitchedBesideIt() async throws {
        let app = try await working()
        app.ask("Turn hints first on")
        try await eventually("that was done") { app.notice == "Hints first is on." && app.paused == nil }
        XCTAssertTrue(app.isActing && Switch.hintsFirst.isOn(in: app.defaults))
        app.ask("Just give me the answers")
        XCTAssertEqual(app.notice, "Hints first is off.")
        try await eventually("Claude was asked") { StubAPI.questions.count == 3 }
        try await finish(app)
        XCTAssertFalse(Switch.hintsFirst.isOn(in: app.defaults))
        XCTAssertTrue(heard.all.contains("Hints first is off."))
        await app.shutdown()
    }

    /// With hands of their own, so that those of the task know their window still, and Esc still stops it.
    func testWhatIsForTheAppInFrontIsDoneBesideItToo() async throws {
        saysYes = true
        for (words, step, deed) in [
            ("Scroll down", "scroll", Person.Deed.scroll), ("Press command T", "key", .shortcut), ("Click", "click", .click), ("Type hello there", "hello there", .letters),
            ("Open github.com", "github.com", .click), ("Type your answer here", "The blue one.", .letters),
        ] {
            for isTyped in [false, true] where !(isTyped && words == "Click") {
                let app = try await working(hearing: words)
                if isTyped { app.ask(words) } else { try await hold(app) }
                try await eventually("“\(words)” was done, typed \(isTyped)") { self.hands.performed.contains { $0.contains(step) } }
                try await eventually("the task goes on") { app.paused == nil }
                XCTAssertTrue(app.isActing, words)
                XCTAssertNotNil(hands.watcher.onStop, words)
                XCTAssertEqual(Set(hands.doneForThem), [deed], "The task has to know that they have done something there")
                hands.watcher.onStop?(.escape)
                try await eventually("it stopped") { app.phase == .idle && app.notice == "Stopped. Part of it is done." }
                await app.shutdown()
                try FileManager.default.removeItem(at: questionsFolder)
            }
        }
    }

    // MARK: - It ends

    func testStopEndsItWhileTheKeysAreStillDown() async throws {
        for words in ["Stop", "Cancel that", "Never mind"] {
            let app = try await working(hearing: words)
            app.beginListening()
            try await eventually("“\(words)” was heard") { !app.isActing }
            XCTAssertEqual(app.phase, .listening)
            app.finishListening()
            try await eventually("it says so") { app.phase == .idle && app.notice == "Stopped. Part of it is done." }
            let before = written
            try await Task.sleep(for: .milliseconds(300))
            XCTAssertEqual(written, before)
            XCTAssertEqual(StubAPI.questions.count, 2)
            await app.shutdown()
            try FileManager.default.removeItem(at: questionsFolder)
        }
    }

    /// The word only comes once the keys are up.
    func testStopThatIsHeardLateSaysHowFarItGot() async throws {
        let app = try await working(hearing: "Stop.", isHeardLate: true)
        app.beginListening()
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertTrue(app.isActing)
        app.finishListening()
        try await eventually("it says so") { app.phase == .idle && app.notice == "Stopped. Part of it is done." }
        XCTAssertFalse(app.isActing)
        await app.shutdown()
    }

    /// On a busy Mac the timer that has the task wait comes later than the release.
    func testAHoldCountsAlsoIfItsTimerIsLate() async throws {
        let app = try await working(hearing: "Volume 40")
        app.beginListening()
        app.press?.takeover?.cancel()
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertNil(app.paused)
        app.finishListening()
        try await eventually("that was done") { app.notice == "Volume 40%" }
        try await goesOnToItsEnd(app)
    }

    /// Two hands on one keyboard would mix what they type.
    func testACommandWaitsForTheStepThatIsUnderWay() async throws {
        let app = try await working(), hands = hands
        hands.slows = { if case .type = $0 { .milliseconds(900) } else { .zero } }
        let before = written
        try await eventually("the next line is being written") { self.written > before }
        let begin = ContinuousClock.now
        app.ask("Press command T")
        try await eventually("it was pressed") { hands.performed.contains { $0.hasPrefix("key") } }
        XCTAssertGreaterThan(begin.duration(to: .now), .milliseconds(600))
        app.cancel()
        await app.shutdown()
    }

    /// The recognizer changes its mind while more is heard.
    func testAWordThatOnlyBeginsLikeStopEndsNothing() async throws {
        let app = try await working(hearing: "")
        app.beginListening()
        try await eventually("it listens") { app.phase == .listening }
        app.hear("Stop", isReleased: false)
        try await Task.sleep(for: .milliseconds(80))
        app.hear("Stock", isReleased: false)
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertTrue(app.isActing)
        app.finishListening()
        try await goesOnToItsEnd(app)
    }

    /// A recognizer that reads everything anew tells "stop showing the labels" two readings later, and "stop" stands there meanwhile.
    func testStopWaitsForARecognizerThatSaysWhenItIsAll() async throws {
        let app = try await working(tellsSettled: true)
        app.beginListening()
        try await eventually("it listens") { app.phase == .listening }
        app.hear("Stop", isReleased: false)
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertTrue(app.isActing, "more may be on its way")
        app.settled(on: "Stop")
        try await eventually("it is over") { !app.isActing }
        app.abandonListening()
        XCTAssertEqual(app.notice, "Stopped. Part of it is done.")
        await app.shutdown()
    }

    /// The word is there before the hold is long enough for a question.
    func testStopInTheFirstMomentOfAHold() async throws {
        let app = try await working(hearing: "")
        app.beginListening()
        app.press?.takeover?.cancel()
        app.hear("Stop", isReleased: false)
        try await eventually("it is over") { !app.isActing }
        XCTAssertNil(app.paused)
        XCTAssertEqual(app.phase, .listening)
        app.abandonListening()
        XCTAssertEqual(app.phase, .idle)
        XCTAssertEqual(app.notice, "Stopped. Part of it is done.")
        await app.shutdown()
    }

    /// "Stop, and which one is it?" is one sentence, and nothing of it is lost.
    func testWhatComesAfterStopIsHeard() async throws {
        let app = try await working(hearing: "Stop and say which one it is")
        try await hold(app, for: .milliseconds(900))
        try await eventually("Claude was asked") { StubAPI.questions.count == 3 }
        try await finish(app)
        try assertPrompt(has: "It was not finished: they stopped it.")
        try assertPrompt(has: "Stop and say which one it is")
        XCTAssertEqual(app.lastReply, "The red one.")
        await app.shutdown()
    }

    /// In the first moment of a hold, when nothing waits yet, and later.
    func testEscapeAndTheButtonEndItDuringAHold() async throws {
        for time in [Duration.milliseconds(60), .milliseconds(600)] {
            for isButton in [false, true] {
                let app = try await working()
                app.beginListening()
                try await Task.sleep(for: time)
                let before = written
                if isButton { app.cancel() } else { hands.watcher.onStop?(.escape) }
                try await eventually("it is over") { !app.isActing }
                XCTAssertLessThanOrEqual(written, before + 1)
                XCTAssertEqual(app.isHeld, !isButton, "They may be saying what they want instead")
                app.abandonListening()
                XCTAssertEqual(app.phase, .idle)
                if !isButton { XCTAssertEqual(app.notice, "Stopped. Part of it is done.") }
                await app.shutdown()
                try FileManager.default.removeItem(at: questionsFolder)
            }
        }
    }

    /// Claude does one thing at a time.
    func testAQuestionAndAnotherTaskEndIt() async throws {
        for isTyped in [false, true] {
            let words = "Which one is new"
            let app = try await working(hearing: words)
            if isTyped { app.ask(words) } else {
                app.beginListening()
                try await Task.sleep(for: .milliseconds(1_200))
                XCTAssertTrue(app.isActing, "Nobody knows yet that this is all of it")
                XCTAssertEqual(StubAPI.questions.count, 2, "and nothing goes out early")
                app.finishListening()
            }
            try await eventually("Claude was asked") { StubAPI.questions.count == 3 }
            XCTAssertFalse(app.isActing)
            try await finish(app)
            try assertPrompt(has: "It was not finished: they stopped it.")
            XCTAssertEqual(app.lastReply, "The red one.")
            await app.shutdown()
            try FileManager.default.removeItem(at: questionsFolder)
        }
    }
}
