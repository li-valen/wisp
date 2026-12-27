import WispCore
import XCTest

final class SpeechTrimTests: XCTestCase {
    private let rate = 1_000.0
    private let raw = [Float](repeating: 0.0005, count: 300) + [Float](repeating: 0.5, count: 500) + [Float](repeating: 0, count: 400)

    func testSilenceBeforeTheVoiceIsCutAndThePauseIsExact() {
        let trimmed = SpeechTrim.trimmed(raw, sampleRate: rate, pause: 0.1)
        XCTAssertEqual(trimmed.count, 20 + 500 + 100)
        XCTAssertGreaterThan(abs(trimmed[25]), 0.4)
    }

    func testAPauseThatIsLongerThanTheRecordingIsFilledUp() {
        XCTAssertEqual(SpeechTrim.trimmed(raw, sampleRate: rate, pause: 0.6).count, 20 + 500 + 600)
    }

    func testBothEndsAreZeroSoThatNothingClicks() {
        let loud = SpeechTrim.trimmed([Float](repeating: 0.9, count: 100), sampleRate: rate, pause: 0)
        XCTAssertEqual(loud.first, 0)
        XCTAssertEqual(loud.last, 0)
        XCTAssertEqual(loud[50], 0.9)
    }

    func testSilenceIsNothing() {
        XCTAssertEqual(SpeechTrim.trimmed([Float](repeating: 0.001, count: 100), sampleRate: rate, pause: 1), [])
        XCTAssertEqual(SpeechTrim.trimmed([], sampleRate: rate, pause: 1), [])
    }

    func testASentenceEndsWithALongerPauseThanAComma() {
        XCTAssertGreaterThan(SpeechTrim.pause(after: "It is done."), SpeechTrim.pause(after: "First,"))
        XCTAssertEqual(SpeechTrim.pause(after: "He said \u{201C}stop.\u{201D} "), SpeechTrim.pause(after: "Stop!"))
        XCTAssertGreaterThan(SpeechTrim.pause(after: "no mark"), 0)
    }
}
