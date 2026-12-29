import HeadStartCore
import WispCore
import XCTest
@testable import Wisp

/// A silent room, out of which a recognizer writes whole sentences. Nobody is to get an answer to those, and nothing at all is to happen.
@MainActor
final class HandsFreeSilenceTests: HandsFreeTestCase {
    private static let guess = "En la señora se enfocó en la ciudad de la primera"

    /// Words without a voice, and as unsure as they really are.
    private static func guessed(_ words: String = guess, at: Int = 300, voice: Double = -90, certainty: Double? = 0.35) -> SpokenScript {
        var script = says([(words, at)], voice: voice)
        script.certainty = certainty
        return script
    }

    /// They come again each time that the microphone opens.
    private func isLeftAlone(_ script: SpokenScript, line: UInt = #line) async throws {
        let app = try await listening([script, script, script, script], silence: .seconds(4)), start = ContinuousClock.now
        try await eventually("words were there") { app.handsFree.turn.text != "" }
        try await eventually("it ends by itself", within: 12) { !app.isHandsFree }
        XCTAssertLessThan(start.duration(to: .now), .seconds(9), "Nothing of it sets the time back", line: line)
        isOver(app, line: line)
        XCTAssertEqual([StubAPI.questions.count, app.conversation.exchanges.count, heard.all.count], [0, 0, 0], line: line)
        XCTAssertEqual(app.phase, .idle, line: line)
        XCTAssertEqual(app.lastQuestion, "", line: line)
        await app.shutdown()
    }

    func testWordsOutOfNothingDoNothing() async throws { try await isLeftAlone(Self.guessed()) }
    func testSureWordsWithoutAVoiceDoNothing() async throws { try await isLeftAlone(Self.guessed("where is the chart button", certainty: 0.95)) }
    func testUnsureWordsInANoiseDoNothing() async throws { try await isLeftAlone(Self.guessed("where is the chart button", voice: -26)) }
    func testARecognizerThatDoesNotSayHowSureItIsNeedsAVoice() async throws { try await isLeftAlone(Self.guessed("where is the chart button", certainty: nil)) }
    func testNotEvenACommandComesOutOfNothing() async throws { try await isLeftAlone(Self.guessed("stop")) }
    func testAnotherLanguageNeedsMore() async throws { try await isLeftAlone(Self.guessed(Self.finnish, voice: -26, certainty: 0.7)) }

    /// The Mac beside the bed, and somebody who does not want to wake anybody.
    func testASoftVoiceInASilentRoomIsHeard() async throws {
        answer("Canberra.")
        var soft = Self.says([("what is the capital of Australia", 600)], voice: -52)
        soft.room = -68
        let app = try await listening([soft])
        try await eventually("it was answered", within: 8) { self.heard.all.last == "Canberra." }
        app.endHandsFree()
        await app.shutdown()
    }

    private static let finnish = "missä on kaavion painike tässä ikkunassa"

    private func isAnswered(certainty: Double, before: (AppState) -> Void = { _ in }) async throws {
        XCTAssertTrue(SpokenLanguage.isForeign(Self.finnish, to: [Locale(identifier: "en-US")]))
        answer("Tuossa.")
        let app = try await ready([Self.guessed(Self.finnish, voice: -26, certainty: certainty)])
        before(app)
        app.startHandsFree()
        try await eventually("it was answered", within: 8) { app.lastReply == "Tuossa." }
        app.endHandsFree()
        await app.shutdown()
    }

    func testAnotherLanguageIsHeardIfItIsPlain() async throws { try await isAnswered(certainty: 0.95) }
    func testALanguageThatTheyHaveTypedIsTheirs() async throws { try await isAnswered(certainty: 0.75) { $0.notesLanguage(of: "missä on kaavion painike") } }

    /// Whoever holds the keys means it, so no proof is asked for.
    private func languagesAfterAHold(certainty: Double) async throws -> Int {
        let app = try await ready([Self.guessed(Self.finnish, certainty: certainty)])
        app.beginListening()
        try await Task.sleep(for: .milliseconds(1_800))
        app.finishListening()
        try await eventually("it was asked") { app.lastQuestion == Self.finnish }
        await app.shutdown()
        return app.handsFree.languages.count
    }

    func testAHoldNeedsNoProofAndSaysWhichLanguageTheyTalk() async throws {
        let count = try await languagesAfterAHold(certainty: 0.95)
        XCTAssertEqual(count, 1)
    }

    func testAGuessInAHoldSaysNothingOfTheirLanguages() async throws {
        let count = try await languagesAfterAHold(certainty: 0.35)
        XCTAssertEqual(count, 0)
    }

    func testAGuessStopsNoTask() async throws {
        hands.slows = { if case .type = $0 { .milliseconds(150) } else { .zero } }
        answer("Sure.\n" + (1 ... 24).map { "@do type \"\($0)\"\n" }.joined() + "@do done \"There.\"")
        let app = try await ready([Self.guessed(), Self.guessed(), Self.guessed("stop")])
        app.ask("Write it down")
        try await eventually("it writes") { app.isActing && self.hands.performed.count >= 2 }
        app.startHandsFree()
        var rested = false
        let watching = app.$phase.sink { if $0 == .listening { rested = true } }
        try await eventually("it is done", within: 12) { !app.isActing && app.phase == .idle }
        XCTAssertEqual(hands.performed.count, 24)
        XCTAssertFalse(rested)
        XCTAssertNil(app.stoppedLog)
        watching.cancel()
        app.endHandsFree()
        await app.shutdown()
    }
}
