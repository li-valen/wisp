import AVFoundation
import XCTest
@testable import Wisp

/// Getting the voice ready must never swallow a sentence or be heard. Nothing here makes a sound.
@MainActor
final class SpeakerTests: XCTestCase {
    /// Notes what it is asked to do, and never finishes a sentence.
    private final class Recorder: AVSpeechSynthesizer, @unchecked Sendable {
        var log: [String] = []

        override func write(_ utterance: AVSpeechUtterance, toBufferCallback callback: @escaping BufferCallback) {
            log += ["silent"]
        }

        override func speak(_ utterance: AVSpeechUtterance) { log += [utterance.speechString] }

        override func pauseSpeaking(at boundary: AVSpeechBoundary) -> Bool { log += ["pause"]; return true }
        override func continueSpeaking() -> Bool { log += ["continue"]; return true }
        override func stopSpeaking(at boundary: AVSpeechBoundary) -> Bool { log += ["stop"]; return true }
    }

    private var made: [Recorder] = []

    private func speaker() -> Speaker {
        Speaker { [unowned self] in
            let recorder = Recorder()
            self.made += [recorder]
            return recorder
        }
    }

    func testTheSynthesizerThatWasMadeReadyIsTheOneThatSpeaks() {
        let speaker = speaker()
        speaker.prepare()
        XCTAssertFalse(speaker.isSpeaking)
        speaker.enqueue("Click Save.")
        XCTAssertEqual(made.map(\.log), [["silent", "Click Save."]])
    }

    func testTheReplacementAfterAnInterruptionIsReadyToo() {
        let speaker = speaker()
        speaker.enqueue("Click Save.")
        speaker.stop()
        XCTAssertFalse(speaker.isSpeaking)
        speaker.enqueue("Then wait.")
        XCTAssertEqual(made.map(\.log), [["Click Save.", "stop"], ["silent", "Then wait."]])
    }

    func testNothingIsPreparedDuringAnAnswer() {
        let speaker = speaker()
        speaker.enqueue("Click Save.")
        speaker.prepare()
        XCTAssertEqual(made.map(\.log), [["Click Save."]])
    }

    func testPausingBeforeTheFirstSentenceDoesNotPauseTheSilentWord() {
        let speaker = speaker()
        speaker.prepare()
        speaker.pause()
        speaker.enqueue("Click Save.")
        speaker.stop()
        speaker.prepare()
        speaker.pause()
        speaker.stop()
        speaker.enqueue("Then wait.")
        XCTAssertFalse(made.flatMap(\.log).contains("pause"))
        XCTAssertEqual(made.last?.log.last, "Then wait.")
    }
}
