import WispCore
import XCTest
@testable import Wisp

/// "Captions off" and "captions on" in whole questions, and the switch beside "Speak answers".
@MainActor
final class CaptionWishTests: WrittenTestCase {
    private func isOn(_ app: AppState) -> Bool { Switch.captions.isOn(in: app.defaults) }

    /// What Wisp answers by itself begins a moment after it was asked.
    private func ask(_ app: AppState, _ sentence: String) async throws {
        app.ask(sentence)
        try await eventually("it answers") { app.phase != .idle }
        try await finish(app)
    }

    func testTheyAreOnUntilSomebodyTurnsThemOff() throws {
        let app = try app()
        XCTAssertTrue(isOn(app))
        let order = Switch.allCases
        XCTAssertEqual(order.firstIndex(of: .captions), order.firstIndex(of: .speakAnswers).map { $0 + 1 }, "right below")
        XCTAssertEqual(Switch.captions.title, "Captions")
    }

    /// The pointer on the line in the panel says which words turn them off.
    func testTheTooltipNamesWordsThatWork() throws {
        let tip = try XCTUnwrap(Switch.captions.tip(in: try app().defaults))
        let sayings = tip.split(separator: "“").dropFirst().compactMap { $0.split(separator: "”").first.map(String.init) }
        XCTAssertEqual(sayings.map(CaptionWords.wish), [false, true])
    }

    func testCaptionsOffAndOnAgain() async throws {
        let app = try app(voice: patientVoice(0.3))
        try await ask(app, "Turn off the captions.")
        XCTAssertFalse(isOn(app))
        XCTAssertEqual(captioned, [])
        XCTAssertEqual(spoken.count, 1)
        try await ask(app, "What is this?")
        XCTAssertEqual(captioned, [])
        try await ask(app, "Captions on")
        XCTAssertTrue(isOn(app))
        XCTAssertEqual(captioned.count, 1, "and that is said with one")
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertEqual(written, [])
        await app.shutdown()
    }

    func testTheSwitchInThePanelCountsWhileWispTalks() async throws {
        let app = try app(voice: patientVoice(4))
        StubAPI.answer = ["It is open until nine."]
        app.ask("When does it close?")
        try await eventually("it stands there") { app.speaker.paper.slip != nil }
        app.defaults.set(false, forKey: Switch.captions.rawValue)
        try await eventually("it goes") { app.speaker.paper.slip == nil }
        XCTAssertTrue(app.speaker.isSpeaking)
        await app.shutdown()
    }

    /// The person wants to hear that nothing is lost: without sound, every sentence is still written.
    func testWithTheSoundOffItSaysThatItGoesOnWriting() async throws {
        let app = try app(isMuted: true)
        try await ask(app, "Captions off")
        XCTAssertFalse(isOn(app))
        XCTAssertEqual(written.count, 1)
        XCTAssertTrue(try XCTUnwrap(written.first).contains("once I talk again"))
        try await ask(app, "What is this?")
        XCTAssertEqual(written.count, 2)
        await app.shutdown()
    }

    /// With a video in front, "turn on the captions" is something to do as long as Wisp has its own on anyway.
    func testWhatWouldChangeNothingIsForClaude() async throws {
        let app = try app()
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Turn on the captions")))
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Turn off the captions", isAboutScreen: true)), "Those of the video were circled")
        XCTAssertTrue(isOn(app))
        XCTAssertNotNil(app.ownAnswer(to: Sentence(text: "Turn on your captions")), "These can only be Wisp's")
        XCTAssertNotNil(app.ownAnswer(to: Sentence(text: "Turn off your captions", isAboutScreen: true)))
        XCTAssertFalse(isOn(app))
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Turn the captions off")))
        await app.shutdown()
    }
}
