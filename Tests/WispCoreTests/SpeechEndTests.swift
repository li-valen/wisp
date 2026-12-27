import XCTest
@testable import WispCore

final class SpeechEndTests: XCTestCase {
    private let start = ContinuousClock.now
    private func at(_ milliseconds: Int) -> SpeechEnd.Instant { start + .milliseconds(milliseconds) }

    /// A voice every 50 ms until `end`, then a quiet room until `release`.
    private func heard(voiceUntil end: Int, release: Int, room: Double = 0.05) -> SpeechEnd {
        stride(from: 0, through: release, by: 50).reduce(SpeechEnd()) { result, time in
            result.hearing(time <= end ? 0.7 : room, at: at(time))
        }
    }

    func testTheMicrophoneClosesAtOnceAfterAPause() {
        XCTAssertEqual(heard(voiceUntil: 1000, release: 1300).tail(afterRelease: at(1300)), .zero)
    }

    func testTheMicrophoneStaysOpenForAWordThatIsStillBeingSaid() {
        XCTAssertEqual(heard(voiceUntil: 1000, release: 1000).tail(afterRelease: at(1000)), SpeechEnd.tail)
        XCTAssertEqual(heard(voiceUntil: 1000, release: 1250).tail(afterRelease: at(1250)), SpeechEnd.tail)
    }

    func testWithoutAnySoundNothingIsAssumed() {
        XCTAssertEqual(SpeechEnd().tail(afterRelease: at(5000)), SpeechEnd.tail)
        XCTAssertNil(SpeechEnd().settlesAt)
        XCTAssertNil(SpeechEnd().reading(at: at(0)).settlesAt)
        XCTAssertNil(heard(voiceUntil: 500, release: 900).settlesAt, "There is no text")
    }

    func testALoudRoomOrAQuietVoiceNeverCountsAsAPause() {
        XCTAssertEqual(heard(voiceUntil: 500, release: 2000, room: 0.3).tail(afterRelease: at(2000)), SpeechEnd.tail)
        let whisper = stride(from: 0, through: 2000, by: 50).reduce(SpeechEnd()) { $0.hearing($1 < 500 ? 0.4 : 0, at: at($1)) }
        XCTAssertEqual(whisper.tail(afterRelease: at(2000)), SpeechEnd.tail)
    }

    func testTextSettlesOnceTheLastSoundHadTimeToBecomeText() {
        let end = heard(voiceUntil: 1000, release: 1200).reading(at: at(1250))
        XCTAssertEqual(end.settlesAt, at(1600))
    }

    func testTextThatIsStillChangingDoesNotSettle() {
        let end = heard(voiceUntil: 1000, release: 1200).reading(at: at(1250)).reading(at: at(1550))
        XCTAssertEqual(end.settlesAt, at(1850))
    }

    func testASoundWithoutTextAfterItGetsMoreTime() {
        let end = heard(voiceUntil: 1000, release: 1200).reading(at: at(900))
        XCTAssertEqual(end.settlesAt, at(2000), "The last word may still be on its way")
    }

    func testMoreVoiceMovesTheEnd() {
        let end = heard(voiceUntil: 1000, release: 1200).reading(at: at(1250))
        XCTAssertEqual(end.hearing(0.7, at: at(1300)).settlesAt, at(2300))
        XCTAssertEqual(end.hearing(0.05, at: at(1300)).settlesAt, end.settlesAt)
    }
}
