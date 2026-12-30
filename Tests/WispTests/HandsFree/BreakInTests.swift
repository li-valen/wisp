import WispCore
import XCTest
@testable import Wisp

/// Talking over Wisp while it talks. Who is heard is made up here: how a voice is told from Wisp's own is in `OwnVoiceFilterTests`.
@MainActor
final class BreakInTests: HandsFreeTestCase {
    private static let long = "It is up here in the corner, right beside the other buttons."

    /// It is in the middle of an answer to the first question, with its natural voice.
    private func talking(then sentences: SpokenScript..., saying reply: String = long, more: String...) async throws -> (app: AppState, rig: VoiceRig) {
        let rig = try await VoiceRig.ready()
        addTeardownBlock { await rig.remove() }
        rig.output.played = PlayedSound(sampleRate: 24_000)
        answer(reply)
        for text in more { answer(text) }
        let app = try await wisp(hands, natural: rig.natural)
        ears.turns = [Self.says("where is the chart button")] + sentences
        app.handsFree.timing.secondThought = .zero
        app.connectShortcut()
        app.startHandsFree()
        try await eventually("it talks", within: 8) { app.speaker.isSpeaking && rig.output.waiting.count >= 1 && app.phase == .speaking }
        try await eventually("nothing is read meanwhile") { !app.dictation.isListening }
        return (app, rig)
    }

    private func somebodyTalks() { ears.ownVoice?.onOver?(.now - .milliseconds(200)) }
    private var openMicrophones: Int { ears.microphones.filter { $0.stoppedAt == nil }.count }

    private func end(_ app: AppState) async {
        app.endHandsFree()
        await app.shutdown()
        XCTAssertEqual(openMicrophones, 0)
    }

    func testTheMicrophoneStaysOnAndTheSlipSaysSo() async throws {
        let (app, rig) = try await talking()
        XCTAssertEqual(openMicrophones, 1)
        try await eventually("the slip says so") { app.handsFree.board.news == ListeningNews(stage: .talking(isHeard: true)) }
        XCTAssertFalse(app.handsFree.isEarOpen, "Nothing is read")
        try await eventually("it listens again") {
            rig.output.finishAll()  // the rest of the answer can come after the first part of it was heard
            return app.handsFree.isEarOpen && app.handsFree.board.news?.stage == .listening
        }
        XCTAssertEqual(ears.microphones.count, 1, "It was never closed in between")
        await end(app)
    }

    func testItFallsSilentAtOnceAndAsksWhatTheySay() async throws {
        let (app, rig) = try await talking(then: Self.says("no the other chart please"), more: "Ah, that one.")
        somebodyTalks()
        XCTAssertEqual(rig.output.log.last, "pause")
        XCTAssertTrue(app.handsFree.isEarOpen)
        XCTAssertEqual(StubAPI.questions.count, 1)
        try await eventually("it asks that", within: 8) { app.lastReply == "Ah, that one." }
        XCTAssertEqual(app.lastQuestion, "no the other chart please")
        XCTAssertFalse(rig.output.log.contains("resume"))
        XCTAssertEqual(ears.microphones.count, 1)
        await end(app)
    }

    func testStopEndsTheAnswerAndNotTheListening() async throws {
        for word in ["stop", "stop talking"] {
            let (app, _) = try await talking(then: Self.says(word))
            somebodyTalks()
            try await eventually("it is over", within: 6) { app.phase == .idle && !app.speaker.isSpeaking && app.press == nil && app.handsFree.isEarOpen }
            XCTAssertTrue(app.isHandsFree, word)
            XCTAssertEqual(StubAPI.questions.count, 1, word)
            await end(app)
            StubAPI.reset()
        }
    }

    /// A door, a cough, somebody in the next room.
    func testItTalksOnIfNobodyHasSaidAnything() async throws {
        let (app, rig) = try await talking(then: .silence, .silence, .silence)
        somebodyTalks()
        XCTAssertEqual(rig.output.log.last, "pause")
        try await eventually("it goes on", within: 4) { rig.output.log.last == "resume" }
        XCTAssertEqual(app.phase, .speaking)
        XCTAssertFalse(app.handsFree.isEarOpen)
        for _ in 0 ..< 2 {
            somebodyTalks()
            try await eventually("it goes on again", within: 4) { rig.output.log.last == "resume" }
        }
        try await eventually("three times are enough, and then the microphone is off") { self.openMicrophones == 0 }
        XCTAssertEqual(app.handsFree.board.news?.stage, .talking(isHeard: false))
        try await eventually("it listens again") {
            rig.output.finishAll()  // the rest of the answer can come after the first part of it was heard
            return app.handsFree.isEarOpen
        }
        XCTAssertEqual(StubAPI.questions.count, 1)
        await end(app)
    }

    /// The very last of its own voice was still in the room.
    func testItNeverAnswersItself() async throws {
        var echo = Self.says([("beside the other buttons", 0)])
        echo.timedWords = [.init("beside", 0 ... 30), .init("the", 30 ... 60), .init("other", 60 ... 80), .init("buttons", 80 ... 100)]
        let (app, rig) = try await talking(then: echo)
        somebodyTalks()
        try await eventually("it goes on", within: 4) { rig.output.log.last == "resume" }
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertEqual(app.lastQuestion, "where is the chart button")
        await end(app)
    }

    /// Nobody gets to know what that one plays.
    func testWithTheVoiceOfMacOSTheMicrophoneIsOff() async throws {
        voice = patient(1.5)
        answer("Es ist hier oben.")
        let app = try await listening(to: "where is the chart button")
        try await eventually("it talks", within: 6) { app.speaker.isSpeaking }
        try await eventually("it is off") { self.openMicrophones == 0 && app.handsFree.board.news?.stage == .talking(isHeard: false) }
        XCTAssertEqual(app.handsFree.board.news?.isMicrophoneOpen, false)
        try await eventually("it listens again") { app.handsFree.isEarOpen }
        await end(app)
    }

    func testATapWhileSomebodyBreaksInSilencesIt() async throws {
        let (app, rig) = try await talking(then: .silence)
        somebodyTalks()
        tap(app)
        XCTAssertFalse(app.speaker.isSpeaking)
        XCTAssertTrue(app.isHandsFree)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(rig.output.log.last, "stop")
        await end(app)
    }

    /// While it still thinks: whoever puts it right then is heard as well, and both go out as one.
    func testSomebodyWhoGoesOnWhileItThinksIsHeard() async throws {
        answer("One.", "Both.")
        StubAPI.pace = 2
        let app = try await ready([Self.says("where is the chart button"), Self.says([("I mean in the second window", 2_300)])])
        app.handsFree.timing.secondThought = .seconds(60)
        app.startHandsFree()
        try await eventually("it asks again with all of it", within: 20) { app.lastQuestion == "where is the chart button I mean in the second window" }
        XCTAssertEqual(ears.microphones.count, 1)
        await end(app)
    }
}
