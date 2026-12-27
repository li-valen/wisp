import AVFoundation
import XCTest
@testable import Wisp

/// When a question counts as heard. The ears are scripted, so only Wisp's own waiting is tested.
@MainActor
final class DictationTests: XCTestCase {
    private static let words = SpokenScript.words.joined(separator: " ")

    /// Speaks the script, lets go after `hold`, and returns the text and how long it took from there.
    private func listen(_ ears: ScriptedEars, hold: Duration) async throws -> (text: String, wait: Duration) {
        let dictation = Dictation(ears: ears)
        try dictation.start()
        try await Task.sleep(for: hold)
        let released = ContinuousClock.now
        let text = try await dictation.finish()
        return (text, released.duration(to: .now))
    }

    func testAfterAPauseTheSettledTextIsEnough() async throws {
        let ears = ScriptedEars(SpokenScript(voiceEnds: .milliseconds(300), finalLag: .seconds(5)))
        let (text, wait) = try await listen(ears, hold: .milliseconds(1100))
        XCTAssertEqual(text, Self.words)
        XCTAssertLessThan(wait, .milliseconds(100))
        XCTAssertNotNil(ears.microphones.first?.stoppedAt)
    }

    func testTheFinalTextWinsWhenItComesFirst() async throws {
        let script = SpokenScript(voiceEnds: .milliseconds(500), finalLag: .milliseconds(20), finalText: "The final text.")
        let (text, wait) = try await listen(ScriptedEars(script), hold: .milliseconds(480))
        XCTAssertEqual(text, "The final text.")
        XCTAssertLessThan(wait, .milliseconds(400))
    }

    /// The last word is still being said when the keys go up, and its text comes later still.
    func testAWordThatWasStillBeingSaidIsNotLost() async throws {
        for finalLag in [Duration.milliseconds(300), .seconds(5)] {
            let ears = ScriptedEars(SpokenScript(voiceEnds: .milliseconds(560), wordLag: .milliseconds(400), finalLag: finalLag))
            let hold = Duration.milliseconds(500)
            let started = ContinuousClock.now
            let (text, _) = try await listen(ears, hold: hold)
            XCTAssertTrue(text.hasPrefix(Self.words), text)
            let closed = try XCTUnwrap(ears.microphones.first?.stoppedAt)
            XCTAssertGreaterThanOrEqual(started.duration(to: closed), hold + .milliseconds(150), "The microphone closed too soon")
        }
    }

    /// The last word is said just after the keys go up, once the text of the earlier words is there, and its own text takes
    /// almost a second.
    func testAWordSaidAfterLettingGoIsWaitedFor() async throws {
        let ears = HandFedEars()
        let dictation = Dictation(ears: ears)
        try dictation.start()
        try await Task.sleep(for: .milliseconds(400))
        ears.onLevel?(0.7)
        let answer = Task { try await dictation.finish() }
        try await Task.sleep(for: .milliseconds(10))
        ears.onHeard?(Heard(text: "Where is the red"))
        ears.onLevel?(0.7)
        try await Task.sleep(for: .milliseconds(950))
        ears.onHeard?(Heard(text: "Where is the red button"))
        let text = try await answer.value
        XCTAssertEqual(text, "Where is the red button")
    }

    func testARecognizerWithoutAnyTextIsGivenUpInTime() async throws {
        let script = SpokenScript(voiceEnds: .milliseconds(300), wordLag: .seconds(9), finalLag: .seconds(9))
        let started = ContinuousClock.now
        do {
            _ = try await listen(ScriptedEars(script), hold: .milliseconds(400))
            XCTFail("There was no text")
        } catch {
            XCTAssertEqual(error as? DictationError, .timedOut)
        }
        XCTAssertLessThan(started.duration(to: .now), .milliseconds(400 + 2500))
    }

    func testAnErrorAfterTheTextDoesNotLoseTheQuestion() async throws {
        let script = SpokenScript(voiceEnds: .milliseconds(300), wordLag: .milliseconds(50), finalLag: .milliseconds(10), error: .timedOut)
        let (text, _) = try await listen(ScriptedEars(script), hold: .milliseconds(400))
        XCTAssertEqual(text, Self.words)
    }

    func testAQuickTapHearsNothing() async throws {
        let (text, _) = try await listen(ScriptedEars(), hold: .milliseconds(100))
        XCTAssertEqual(text, "")
    }

    func testCancellingEndsTheWait() async throws {
        let ears = ScriptedEars(SpokenScript(voiceEnds: .milliseconds(300), wordLag: .seconds(9), finalLag: .seconds(9)))
        let dictation = Dictation(ears: ears)
        try dictation.start()
        try await Task.sleep(for: .milliseconds(300))
        let waiting = Task { try await dictation.finish() }
        try await Task.sleep(for: .milliseconds(20))
        dictation.cancel()
        let result = await waiting.result
        XCTAssertThrowsError(try result.get()) { XCTAssertTrue($0 is CancellationError) }
    }
}

/// Ears that hear exactly what a test gives them, when it does.
@MainActor
private final class HandFedEars: Ears {
    private(set) var onHeard: (@MainActor (Heard) -> Void)?
    private(set) var onLevel: MicrophoneFeed.LevelHandler?

    func check() {}

    func recognize(_ onHeard: @escaping @MainActor (Heard) -> Void) -> any Recognition {
        self.onHeard = onHeard
        return Silence()
    }

    func microphone(
        format: AVAudioFormat, onAudio: @escaping MicrophoneFeed.AudioHandler,
        onLevel: @escaping MicrophoneFeed.LevelHandler, onLive: @escaping MicrophoneFeed.LiveHandler
    ) -> any Microphone {
        self.onLevel = onLevel
        return Silence()
    }
}

/// Never says anything by itself.
private final class Silence: Recognition, Microphone {
    let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
    func append(_ buffer: AVAudioPCMBuffer) {}
    func endAudio() {}
    func cancel() {}
    func start() {}

    func stop(completion: @escaping @MainActor @Sendable (MicrophoneFeed.Report) -> Void) {
        DispatchQueue.main.async { completion(MicrophoneFeed.Report(isStopped: true, hasAudio: true)) }
    }
}
