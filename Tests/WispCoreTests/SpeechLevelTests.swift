import WispCore
import XCTest

final class SpeechLevelTests: XCTestCase {
    private let rate = 24_000.0
    private func tone(_ level: Float, seconds: Double) -> [Float] {
        (0..<Int(seconds * rate)).map { level * Float(sin(Double($0) * 2 * .pi * 200 / rate)) }
    }
    private func peak(_ samples: some Sequence<Float>) -> Float { samples.map(abs).max() ?? 0 }

    func testQuietSpeechIsRaisedByTheSameAmountEverywhere() {
        let raised = SpeechLevel.raised(tone(0.1, seconds: 0.5), sampleRate: rate)
        XCTAssertEqual(peak(raised), 0.28, accuracy: 0.001)
        XCTAssertEqual(peak(raised.prefix(2_400)), peak(raised.suffix(2_400)), accuracy: 0.001)
    }

    func testPeaksNeverGoOverAndNothingJumps() {
        let speech = tone(0.1, seconds: 0.2) + tone(0.9, seconds: 0.1) + tone(0.1, seconds: 0.3)
        let raised = SpeechLevel.raised(speech, sampleRate: rate)
        XCTAssertEqual(raised.count, speech.count)
        XCTAssertLessThanOrEqual(peak(raised), 0.8901)
        XCTAssertEqual(peak(raised.suffix(1_200)), 0.28, accuracy: 0.001, "The gain comes back")
        let steepest = zip(speech, speech.dropFirst()).map { abs($1 - $0) }.max() ?? 0
        let step = zip(raised, raised.dropFirst()).map { abs($1 - $0) }.max() ?? 0
        XCTAssertLessThan(step, steepest * 1.1)
    }

    func testSilenceStaysSilent() {
        XCTAssertEqual(SpeechLevel.raised([0, 0, 0], sampleRate: rate), [0, 0, 0])
        XCTAssertEqual(SpeechLevel.raised([], sampleRate: rate), [])
    }
}
