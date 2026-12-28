import XCTest
@testable import WispCore

final class SpeechEndTests: XCTestCase {
    private static let buffer = 100
    private let start = ContinuousClock.now
    private func at(_ milliseconds: Int) -> SpeechEnd.Instant { start + .milliseconds(milliseconds) }

    /// Sound in pieces of 100 ms: a voice until `end`, then the room until `last`. Each piece arrives `delay` after it was
    /// said.
    private func heard(
        voiceUntil end: Int, upTo last: Int, voice: Double = 0.7, room: Double = 0.05, delay: Int = 0
    ) -> SpeechEnd {
        stride(from: Self.buffer, through: last, by: Self.buffer).reduce(SpeechEnd()) { result, time in
            result.hearing(.init(level: time <= end ? voice : room, until: at(time)), at: at(time + delay))
        }
    }

    // MARK: Only the room

    /// While it may be the voice, nothing is said about a pause.
    func testAPauseIsCountedFromTheEndOfTheVoice() {
        XCTAssertNil(SpeechEnd().quiet(at: at(0)))
        XCTAssertNil(heard(voiceUntil: 1000, upTo: 1000).quiet(at: at(1000)))
        XCTAssertEqual(heard(voiceUntil: 1000, upTo: 1500).quiet(at: at(1500)), .milliseconds(500))
        let again = heard(voiceUntil: 1000, upTo: 1500).hearing(.init(level: 0.7, until: at(1600)), at: at(1600))
        XCTAssertNil(again.quiet(at: at(1600)))
    }

    /// In a loud room or with a soft voice nobody can tell, and then the words alone decide.
    func testWithoutAClearDifferenceThereIsNoPause() {
        XCTAssertNil(heard(voiceUntil: 1000, upTo: 2000, voice: 0.4, room: 0.3).quiet(at: at(2000)))
    }

    // MARK: Closing the microphone

    func testAfterAPauseTheMicrophoneClosesOnceTheSoundUpToTheReleaseIsHere() {
        XCTAssertFalse(heard(voiceUntil: 1000, upTo: 1400).hasHeard(release: at(1450)))
        XCTAssertTrue(heard(voiceUntil: 1000, upTo: 1500).hasHeard(release: at(1450)))
        XCTAssertTrue(heard(voiceUntil: 1000, upTo: 1400).hasHeard(release: at(1400)))
    }

    func testAWordThatIsStillBeingSaidGetsATail() {
        for release in [1000, 1050, 1290] {
            XCTAssertFalse(heard(voiceUntil: 1000, upTo: release + 99).hasHeard(release: at(release)), "\(release)")
            XCTAssertTrue(heard(voiceUntil: 1000, upTo: release + 200).hasHeard(release: at(release)), "\(release)")
        }
    }

    /// What was said counts, not when it arrived: a word can still be on its way from a wireless microphone although it has
    /// been silent for a while.
    func testSoundThatArrivesLateIsWaitedFor() {
        let late = heard(voiceUntil: 800, upTo: 1200, delay: 200)
        XCTAssertFalse(late.hasHeard(release: at(1400)))
        let word = late.hearing(.init(level: 0.7, until: at(1400)), at: at(1600))
        XCTAssertFalse(word.hasHeard(release: at(1400)), "The word may go on")
        XCTAssertTrue(word.hearing(.init(level: 0.05, until: at(1500)), at: at(1700)).hasHeard(release: at(1400)))
    }

    func testWithoutAnySoundNothingIsAssumed() {
        XCTAssertFalse(SpeechEnd().hasHeard(release: at(5000)))
        XCTAssertNil(SpeechEnd().settlesAt)
        XCTAssertNil(SpeechEnd().reading(at: at(0)).settlesAt)
        XCTAssertNil(heard(voiceUntil: 500, upTo: 900).settlesAt, "There is no text")
    }

    // MARK: Telling voice from silence

    func testAPauseIsNoticedAfterASoftVoiceAndInALoudRoom() {
        for (voice, room) in [(0.4, 0.0), (0.7, 0.35), (1, 0.6)] {
            XCTAssertTrue(heard(voiceUntil: 1000, upTo: 1500, voice: voice, room: room).hasHeard(release: at(1500)), "\(voice)")
        }
    }

    func testAVoiceHardlyLouderThanTheRoomNeverCountsAsAPause() {
        let end = heard(voiceUntil: 1000, upTo: 2000, voice: 0.4, room: 0.2)
        XCTAssertFalse(end.hasHeard(release: at(2000)))
        XCTAssertTrue(end.hasHeard(release: at(1900)))
    }

    /// The shortcut's own keys can be louder than a soft voice.
    func testALoudClickDoesNotTurnASoftVoiceIntoSilence() {
        let clicks = [0.95, 0.95]
        let end = (1...10).reduce(SpeechEnd()) { result, number in
            let level = number <= clicks.count ? clicks[number - 1] : 0.4
            return result.hearing(.init(level: level, until: at(number * 100)), at: at(number * 100))
        }
        XCTAssertFalse(end.hasHeard(release: at(1000)))
    }

    func testAGapBetweenSyllablesIsNotAPause() {
        let end = [0.7, 0.6, 0.05, 0.7, 0.05, 0.05, 0.7].enumerated().reduce(SpeechEnd()) { result, sound in
            result.hearing(.init(level: sound.element, until: at((sound.offset + 1) * 100)), at: at((sound.offset + 1) * 100))
        }
        XCTAssertFalse(end.hasHeard(release: at(700)))
    }

    // MARK: Settled text

    func testTextSettlesOnceTheLastSoundHadTimeToBecomeText() {
        XCTAssertEqual(heard(voiceUntil: 1000, upTo: 1500).reading(at: at(900)).settlesAt, at(2200))
    }

    /// New text can belong to the words before the last one.
    func testTextAfterTheLastSoundDoesNotShortenTheWait() {
        XCTAssertEqual(heard(voiceUntil: 1000, upTo: 1500).reading(at: at(1250)).settlesAt, at(2200))
    }

    func testTextThatIsStillChangingDoesNotSettle() {
        let end = heard(voiceUntil: 1000, upTo: 1500).reading(at: at(1250)).reading(at: at(2100))
        XCTAssertEqual(end.settlesAt, at(2400))
    }

    func testARecognizerThatWasSlowBeforeGetsMoreTime() {
        XCTAssertEqual(heard(voiceUntil: 1000, upTo: 1500).reading(at: at(1700)).settlesAt, at(1000 + 1600))
    }

    func testTheWaitStartsWhenTheSoundArrivesNotWhenItWasSaid() {
        XCTAssertEqual(heard(voiceUntil: 1000, upTo: 1500, delay: 200).reading(at: at(900)).settlesAt, at(2400))
    }

    func testMoreVoiceMovesTheEnd() {
        let end = heard(voiceUntil: 1000, upTo: 1500).reading(at: at(1250))
        XCTAssertEqual(end.hearing(.init(level: 0.7, until: at(1600)), at: at(1600)).settlesAt, at(2800))
        XCTAssertEqual(end.hearing(.init(level: 0.05, until: at(1600)), at: at(1600)).settlesAt, end.settlesAt)
    }

    // MARK: A command that needs no more words

    /// "Scroll down" is all there is to say, so it does not get the time for a slow recognizer.
    func testACommandThatIsAllThereSettlesSooner() {
        let end = heard(voiceUntil: 1000, upTo: 1500).reading(at: at(900))
        XCTAssertEqual(end.settlesAt(isWhole: true), at(1400))
        XCTAssertEqual(end.settlesAt(isWhole: false), end.settlesAt)
        XCTAssertEqual(end.reading(at: at(1300)).settlesAt(isWhole: true), at(1600), "New text may still change")
        XCTAssertNil(heard(voiceUntil: 500, upTo: 900).settlesAt(isWhole: true), "There is no text")
    }
}
