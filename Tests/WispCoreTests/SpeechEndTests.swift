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

    /// The shortcut's own keys can be louder than a soft voice.
    func testALoudClickDoesNotTurnASoftVoiceIntoSilence() {
        let clicks = [0.95, 0.95]
        let end = stride(from: 0, through: 1000, by: 50).enumerated().reduce(SpeechEnd()) { result, sound in
            result.hearing(sound.offset < clicks.count ? clicks[sound.offset] : 0.4, at: at(sound.element))
        }
        XCTAssertEqual(end.tail(afterRelease: at(1000)), SpeechEnd.tail)
        XCTAssertEqual(end.reading(at: at(1010)).settlesAt, at(1800))
    }

    func testTextSettlesOnceTheLastSoundHadTimeToBecomeText() {
        let end = heard(voiceUntil: 1000, release: 1200).reading(at: at(1250))
        XCTAssertEqual(end.settlesAt, at(1800))
    }

    func testTextThatIsStillChangingDoesNotSettle() {
        let end = heard(voiceUntil: 1000, release: 1200).reading(at: at(1250)).reading(at: at(1700))
        XCTAssertEqual(end.settlesAt, at(2000))
    }

    func testASoundWithoutTextAfterItGetsMoreTime() {
        let end = heard(voiceUntil: 1000, release: 1200).reading(at: at(900))
        XCTAssertEqual(end.settlesAt, at(2200), "The last word may still be on its way")
    }

    func testMoreVoiceMovesTheEnd() {
        let end = heard(voiceUntil: 1000, release: 1200).reading(at: at(1250))
        XCTAssertEqual(end.hearing(0.7, at: at(1300)).settlesAt, at(2500))
        XCTAssertEqual(end.hearing(0.05, at: at(1300)).settlesAt, end.settlesAt)
    }
}
