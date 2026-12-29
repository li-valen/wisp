import WispCore
import XCTest
@testable import Wisp

/// "Speak slower" and "say that again", which Claude could only claim to do.
@MainActor
final class PaceTests: TogetherTestCase {
    /// The voice of macOS was chosen, so nothing is fetched or loaded. It has the same slider.
    private func withVoice(at speed: Double = VoiceStyle.standardSpeed, hearing words: String? = nil) async throws -> (AppState, NaturalVoice) {
        let defaults = try settings()
        VoiceStyle(name: nil, speed: speed).save(to: defaults)
        let voice = NaturalVoice(defaults: defaults)
        return (try await wisp(hearing: words, natural: voice), voice)
    }

    func testThePaceChangesAndIsKept() async throws {
        let (app, voice) = try await withVoice()
        try await askWisp(app, "Speak slower")
        XCTAssertEqual(voice.style.speed, 1.05, accuracy: 0.001)
        XCTAssertEqual(heard.all.last, "Okay, a bit slower.")
        try await askWisp(app, "You can talk faster")
        try await askWisp(app, "Faster")
        XCTAssertEqual(voice.style.speed, 1.25, accuracy: 0.001)
        XCTAssertEqual(heard.all.last, "Okay, a bit faster.")
        XCTAssertEqual(VoiceStyle(from: app.defaults).speed, 1.25, accuracy: 0.001, "as with the slider")
        XCTAssertEqual(StubAPI.questions.count, 0)
        await app.shutdown()
    }

    func testItEndsWhereTheSliderEnds() async throws {
        let (app, voice) = try await withVoice(at: 0.85)
        try await askWisp(app, "Speak slower")
        XCTAssertEqual(voice.style.speed, 0.8, accuracy: 0.001)
        try await askWisp(app, "Speak slower")
        XCTAssertEqual(heard.all.last, "This is as slow as I can speak.")
        await app.shutdown()
    }

    /// The same words, and nothing on the screen changes. Claude is not asked again, who would say something else.
    func testItSaysTheSameOnceMoreAndLeavesTheScreenAlone() async throws {
        let app = try await wisp()
        answer(Self.ring + Self.text + "Send it before noon.")
        try await ask(app, "Write to Anna, and where is Share?")
        let before = heard.all, notice = app.notice
        XCTAssertEqual(before.count, 3)
        try await askWisp(app, "Say that again")
        XCTAssertEqual(heard.all.suffix(before.count), before[...])
        XCTAssertEqual(heard.all.count, 2 * before.count)
        XCTAssertEqual(marks(app), ["Share"])
        XCTAssertEqual(app.drawings.boards.count, 1)
        XCTAssertEqual([StubAPI.questions.count, app.conversation.exchanges.count], [1, 1])
        XCTAssertEqual(app.notice, notice, "All of it stands in the panel anyway")
        await app.shutdown()
    }

    func testWithNothingSaidYetClaudeIsAsked() async throws {
        let app = try await wisp()
        answer("Hello.")
        try await ask(app, "Say that again")
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    /// While a board moves, "slower" is about that.
    func testABoardThatMovesComesFirst() async throws {
        let (app, voice) = try await withVoice()
        app.drawings.motion.reducesMotion = { false }
        answer("@board plot \"Closing in\" -1..3 -1..7\n@put f x^2 \"x^2\"\n@put h 0.01 \"h\"\n@put l 1+(f(1+h)-f(1))/h*(x-1)\nTake two points.\n@move run h 1.5 slow\nNow one slides into the other.\n")
        try await ask(app, "What is a slope?")
        let speed = voice.style.speed
        app.ask("Slower")
        try await eventually("it is understood") { app.phase == .idle }
        XCTAssertEqual(voice.style.speed, speed)
        XCTAssertEqual(StubAPI.questions.count, 1)
        try await askWisp(app, "Speak slower")
        XCTAssertLessThan(voice.style.speed, speed)
        await app.shutdown()
    }

    // MARK: - In the middle of an answer

    private static let sentences = ["A slope says how steep a line is.", "Two points are enough to find it.", "Now one of them slides into the other.", "The line turns with it.", "It touches the curve in the end.",
        "How steep it is there is one number.", "Every point has one of its own.", "All of them make another curve.", "And that is the derivative."]

    private var before = 0
    /// What was said since the answer began.
    private var said: [String] { Array(heard.all.dropFirst(before)) }

    /// Returns once the second sentence is being said.
    private func explaining(at speed: Double = VoiceStyle.standardSpeed, hearing words: String? = nil, isAllHere: Bool = false, then reply: String = "") async throws -> (AppState, NaturalVoice) {
        StubAPI.reset()
        StubAPI.script([Self.sentences.map { $0 + "\n" }, [reply]])
        StubAPI.pace = isAllHere ? 0 : 0.25
        before = heard.all.count
        voice = patient(0.5, canPause: true)
        let (app, natural) = try await withVoice(at: speed, hearing: words)
        app.ask("What is a derivative?")
        try await eventually("it is in the middle") { self.said.count == 2 }
        XCTAssertEqual(app.draft == nil, isAllHere, "Claude still writes")
        return (app, natural)
    }

    private func holdTheKeys(_ app: AppState) async throws {
        app.beginListening()
        try await Task.sleep(for: .milliseconds(600))
        app.finishListening()
    }

    /// That is when one says it. The answer was over with it, and only "Okay, a bit slower." was heard.
    func testTheAnswerGoesOnInTheNewPace() async throws {
        for (words, isSaid, step) in [("Speak slower", true, -0.1), ("You talk too fast", false, -0.1), ("slow down", true, -0.1), ("Speak faster", false, 0.1)] {
            let (app, natural) = try await explaining(hearing: words, isAllHere: !isSaid)
            if isSaid { try await holdTheKeys(app) } else { app.ask(words) }
            try await eventually("the pace is another one") { abs(natural.style.speed - VoiceStyle.standardSpeed - step) < 0.001 }
            try await finish(app)
            XCTAssertEqual(said, [Self.sentences[0], Self.sentences[1]] + Self.sentences[1...], "\(words): what was too fast comes once more, and then the rest")
            XCTAssertEqual(app.notice, step < 0 ? "Okay, a bit slower." : "Okay, a bit faster.", words)
            XCTAssertEqual(app.lastReply.split(whereSeparator: \.isWhitespace).joined(separator: " "), Self.sentences.joined(separator: " "), words)
            XCTAssertEqual(StubAPI.questions.count, 1, words)
            await app.shutdown()
        }
    }

    /// The sentence begins once more, its mark stays there, and the next one comes with its own words.
    func testMarksStillComeWithTheirWords() async throws {
        voice = patient(1, canPause: true)
        let (app, _) = try await withVoice()
        let places = [100, 300, 500]
        StubAPI.script([zip(places, Self.sentences).map { "@circle \($0) 300 80 40 \"Point \($0)\"\n\($1)\n" }])
        app.ask("Where are they?")
        try await eventually("the second mark") { self.marks(app) == ["Point 300"] }
        app.ask("Speak slower")
        XCTAssertEqual(marks(app), ["Point 300"])
        try await eventually("the sentence comes once more") { self.heard.all.count == 3 }
        XCTAssertEqual(marks(app), ["Point 300"])
        try await eventually("the third mark") { self.marks(app) == ["Point 500"] }
        XCTAssertEqual(heard.all, [0, 1, 1, 2].map { Self.sentences[$0] })
        try await finish(app)
        XCTAssertEqual(companion.drawn, 3)
        await app.shutdown()
    }

    func testAtTheEndOfTheSliderItGoesOnAsBefore() async throws {
        let (app, _) = try await explaining(at: 0.8)
        app.ask("Speak slower")
        try await eventually("it says so") { app.notice == "This is as slow as I can speak." }
        try await finish(app)
        XCTAssertEqual(said, Self.sentences)
        await app.shutdown()
    }

    /// The words begin in the same way, so the answer waits a little longer, and is over then.
    func testAnotherQuestionEndsTheAnswerAsEver() async throws {
        for words in ["Speak about the other point", "Can you talk about circles?"] {
            let (app, natural) = try await explaining(hearing: words, then: "Gladly.")
            try await holdTheKeys(app)
            try await finish(app)
            XCTAssertFalse(said.contains(Self.sentences[5]), words)
            XCTAssertEqual(natural.style.speed, VoiceStyle.standardSpeed, words)
            XCTAssertEqual(said.last, "Gladly.", words)
            XCTAssertEqual(StubAPI.questions.count, 2, words)
            await app.shutdown()
        }
    }

    /// "Slower" is about the board that moves while Wisp talks about it, and about the voice again once Wisp explains something else beside it.
    func testSlowerAloneIsAboutWhatWasShownLast() async throws {
        voice = patient(0.6, canPause: true)
        let (app, natural) = try await withVoice()
        app.drawings.motion.reducesMotion = { false }
        answer("@board plot \"Closing in\" -1..3 -1..7\n@put f x^2 \"x^2\"\n@put h 0.01 \"h\"\n@put l 1+(f(1+h)-f(1))/h*(x-1)\nTake two points.\n@move run h 1.5 slow\nNow one slides into the other.\nAnd that is it.\nReally.\n")
        app.ask("What is a slope?")
        try await eventually("it moves") { app.drawings.hasMotion && app.drawings.shownMotion != nil && app.phase == .speaking }
        app.ask("Slower")
        try await finish(app)
        XCTAssertEqual(natural.style.speed, VoiceStyle.standardSpeed)
        StubAPI.script([Self.sentences.map { $0 + "\n" }])
        before = heard.all.count
        app.ask("What is a derivative?")
        try await eventually("it is in the middle") { self.said.count == 2 }
        XCTAssertTrue(app.drawings.hasMotion, "The board is still there")
        app.ask("Slower")
        try await finish(app)
        XCTAssertEqual(natural.style.speed, VoiceStyle.standardSpeed - 0.1, accuracy: 0.001)
        XCTAssertEqual(said.last, Self.sentences.last)
        XCTAssertEqual(StubAPI.questions.count, 2)
        await app.shutdown()
    }
}
