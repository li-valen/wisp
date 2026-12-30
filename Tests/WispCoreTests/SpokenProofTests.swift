import XCTest
@testable import WispCore

/// Whether somebody has said it, by the sound and by the recognizer. On a clock that is made up.
final class SpokenProofTests: XCTestCase {
    private let start = ContinuousClock.now
    private func at(_ seconds: Double) -> ContinuousClock.Instant { start + .seconds(seconds) }

    /// Pieces of a tenth of a second, as a microphone hands them over.
    private func room(_ levels: [Double]) -> RoomLevel { levels.enumerated().reduce(RoomLevel()) { $0.hearing($1.element, until: at(Double($1.offset + 1) / 10)) } }
    private func level(_ base: Double, _ count: Int, swinging: Double = 0) -> [Double] { (0 ..< count).map { base + swinging * [0, 1, -1, 0.5][$0 % 4] } }
    /// Syllables.
    private func voice(_ base: Double, _ count: Int) -> [Double] { level(base, count, swinging: 4) }

    func testAVoiceStandsOutOfEveryRoom() {
        for floor in [-90.0, -65, -45, -32] {
            let some = room(level(floor, 30, swinging: 0.5) + voice(max(floor, -75) + 14, 12)).voice(since: start)
            XCTAssertEqual(some.length / .seconds(1), 1.2, accuracy: 0.15, "\(floor)")
            XCTAssertGreaterThan(some.swing, 1.5)
        }
    }

    func testARoomIsNoVoice() {
        for floor in [-90.0, -65, -45] { XCTAssertEqual(room(level(floor, 100, swinging: 2)).voice(since: start), .none) }
        let hum = room(level(-60, 20) + level(-40, 40)).voice(since: start)
        XCTAssertGreaterThan(hum.length, .seconds(1), "It is loud")
        XCTAssertLessThan(hum.swing, 0.1, "and does not talk")
        XCTAssertEqual(room(level(-60, 20) + level(-40, 120)).voice(since: at(12)), .none, "and it is the room after a while")
    }

    /// Whoever begins at once, before the room was heard.
    func testTheFirstPauseShowsWhatTheRoomIs() {
        let talk = voice(-40, 10)
        XCTAssertLessThan(room(talk).voice(since: start).length, .milliseconds(600))
        XCTAssertGreaterThan(room(talk + level(-60, 3)).voice(since: start).length, .milliseconds(900))
    }

    /// Half a minute without a pause that is worth the name, and then all of it still counts.
    func testALongQuestionIsHeardAsAWhole() {
        let phrase = voice(-40, 27) + level(-60, 3)
        let some = room((0 ..< 10).flatMap { _ in phrase }).voice(since: start)
        XCTAssertGreaterThan(some.length, .seconds(25))
        XCTAssertTrue(SpokenProof(voice: some, certainty: 0.9).isEnough(for: Array(repeating: "word", count: 90).joined(separator: " ")))
    }

    func testOnlyWhatCameSinceCounts() {
        let some = room(level(-60, 20) + voice(-40, 10) + level(-60, 20))
        XCTAssertGreaterThan(some.voice(since: start).length, .milliseconds(800))
        XCTAssertEqual(some.voice(since: at(3.2)), .none)
        XCTAssertTrue(some.isLoud(at: at(3.5), within: .seconds(1)))
        XCTAssertFalse(some.isLoud(at: at(5), within: .seconds(1)))
    }

    private func proof(_ seconds: Double, swing: Double = 3, _ certainty: Double?) -> SpokenProof { SpokenProof(voice: .init(length: .seconds(seconds), swing: swing), certainty: certainty) }

    func testASentenceNeedsAsMuchVoiceAsItHasWords() {
        let eight = "what is the capital of Australia right now"
        XCTAssertFalse(proof(0.3, 0.95).isEnough(for: eight))
        XCTAssertTrue(proof(1.2, 0.95).isEnough(for: eight))
        XCTAssertFalse(proof(5, swing: 0.2, 0.95).isEnough(for: eight), "a hum")
        XCTAssertTrue(proof(0.3, 0.95).isEnough(for: "stop"))
        XCTAssertFalse(proof(0, 0.95).isEnough(for: "stop"))
    }

    /// What Parakeet has really written out of ten seconds of soft noise, with how sure it was.
    func testWhatIsGuessedIsNotSaid() {
        XCTAssertFalse(proof(9, 0.39).isEnough(for: "En la señora se enfocó en la ciudad de la adjustment."))
        XCTAssertTrue(proof(1, 0.87).isEnough(for: "Where is the chart button?"))
    }

    func testAnotherLanguageOrASilentRecognizerNeedsMore() {
        XCTAssertFalse(proof(0.5, 0.95).isEnough(for: "qué hora es ahora", isKnownLanguage: false))
        XCTAssertFalse(proof(2, 0.7).isEnough(for: "qué hora es ahora", isKnownLanguage: false))
        XCTAssertTrue(proof(1, 0.95).isEnough(for: "qué hora es ahora", isKnownLanguage: false))
        XCTAssertFalse(proof(0.5, nil).isEnough(for: "where is the button"))
        XCTAssertTrue(proof(1, nil).isEnough(for: "where is the button"))
    }

    func testWhichLanguageItIs() {
        let english = [Locale(identifier: "en-US")]
        for text in ["anterior si se dio en la siguiente", "La lengua persa ha tenido un poquito en su antigua", "Wo ist denn der Knopf für das Diagramm"] { XCTAssertTrue(SpokenLanguage.isForeign(text, to: english), text) }
        for text in ["Where is the chart button", "Open Overleaf and compile my thesis", "Scroll down", "Hola", "Play La Vida by Coldplay", ""] { XCTAssertFalse(SpokenLanguage.isForeign(text, to: english), text) }
        XCTAssertFalse(SpokenLanguage.isForeign("Wo ist denn der Knopf für das Diagramm", to: english + [Locale(identifier: "de-DE")]))
    }

    /// The log shows why something was left alone, and never what was said.
    func testTheLogHasNumbersOnly() {
        let voice = RoomLevel.Voice(length: .milliseconds(1800), swing: 1.52)
        XCTAssertEqual(SpokenProof(voice: voice, certainty: 0.987).numbers(for: "Call Sam at noon"), "4 words, 1.80 s of voice, swing 1.5 dB, 20 dB above the room, certainty 0.99")
        XCTAssertEqual(SpokenProof(voice: .none, certainty: nil).numbers(for: ""), "0 words, 0.00 s of voice, swing 0.0 dB, 0 dB above the room, certainty unknown")
    }

    /// Measured in a real room, whose echo fills the gaps between the syllables. What hums is never that sure.
    func testWhoeverIsHeardForSureNeedNotGoUpAndDownThatMuch() {
        let evenly = RoomLevel.Voice(length: .milliseconds(1100), swing: 0.95)
        XCTAssertTrue(SpokenProof(voice: evenly, certainty: 0.99).isEnough(for: "Who painted the Mona Lisa?"))
        XCTAssertFalse(SpokenProof(voice: evenly, certainty: 0.82).isEnough(for: "Who painted the Mona Lisa?"), "a hum of the mains")
        XCTAssertFalse(SpokenProof(voice: RoomLevel.Voice(length: .seconds(3), swing: 0.95), certainty: 0.99).isEnough(for: "Quien ha pintado el cuadro", isKnownLanguage: false))
        XCTAssertFalse(SpokenProof(voice: evenly, certainty: nil).isEnough(for: "Who painted it?"))
    }
}
