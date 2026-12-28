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
        let (text, wait) = try await listen(ears, hold: .milliseconds(1700))
        XCTAssertEqual(text, Self.words)
        XCTAssertLessThan(wait, .milliseconds(250))
        XCTAssertNotNil(ears.microphones.first?.stoppedAt)
    }

    /// The words that come after the release belong to that question, and the pause is only told while the person talks.
    func testWhatIsHeardIsToldAsItComes() async throws {
        let ears = ScriptedEars(SpokenScript(voiceEnds: .milliseconds(500), finalLag: .milliseconds(100)))
        let dictation = Dictation(ears: ears)
        var texts: [(text: String, isReleased: Bool)] = [], voice: [Bool] = []
        dictation.onText = { texts += [($0, $1)] }
        dictation.onVoice = { voice += [$0 == nil] }
        try dictation.start()
        try await Task.sleep(for: .milliseconds(560))
        let before = texts.count
        let final = try await dictation.finish()
        XCTAssertGreaterThan(before, 0)
        XCTAssertGreaterThan(texts.count, before)
        XCTAssertFalse(texts[..<before].contains(where: \.isReleased))
        XCTAssertTrue(texts[before...].allSatisfy(\.isReleased))
        XCTAssertEqual(texts.last?.text, final)
        XCTAssertEqual(voice.first, true)
        let told = voice.count
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(voice.count, told)
    }

    /// A command that needs no more words is not kept waiting for some.
    func testACommandIsHeardSooner() async throws {
        let words = [SpokenScript.Word("Scroll", 0...300), .init("down", 300...600)]
        func wait(isWhole: @escaping (String) -> Bool) async throws -> Duration {
            let dictation = Dictation(ears: ScriptedEars(SpokenScript(finalLag: .seconds(5), timedWords: words)))
            try dictation.start()
            try await Task.sleep(for: .milliseconds(700))
            let released = ContinuousClock.now
            let text = try await dictation.finish(isWhole: isWhole)
            XCTAssertEqual(text, "Scroll down")
            return released.duration(to: .now)
        }
        let (soon, usual) = (try await wait { $0 == "Scroll down" }, try await wait { _ in false })
        print("A command after \(soon), a question after \(usual)")
        XCTAssertLessThan(soon, .milliseconds(600))
        XCTAssertGreaterThan(usual, .milliseconds(950))
    }

    /// A language that this Mac does not know goes to Apple and back. Then nobody can say when a word was still on its way, also not after a command.
    func testACommandThatIsHeardByAppleWaitsForItsLastWord() async throws {
        var script = SpokenScript(finalLag: .milliseconds(800), finalText: "Scroll down to the comments", timedWords: [.init("Scroll", 0...300), .init("down", 300...600)])
        script.isOnDevice = false
        let dictation = Dictation(ears: ScriptedEars(script))
        try dictation.start()
        try await Task.sleep(for: .milliseconds(700))
        let text = try await dictation.finish(isWhole: { $0 == "Scroll down" })
        XCTAssertEqual(text, "Scroll down to the comments")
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
            XCTAssertGreaterThanOrEqual(started.duration(to: closed), hold + .milliseconds(100), "The microphone closed too soon")
        }
    }

    /// Text of the earlier words comes in after the last word was said, which must not pass for the text of that word.
    func testASlowRecognizerDoesNotCostTheLastWord() async throws {
        let words = [SpokenScript.Word("Where", 0...200), .init("is", 200...350), .init("the", 350...500), .init("presentation", 500...1100)]
        for hold in [1100, 1400] {
            let script = SpokenScript(wordLag: .milliseconds(950), finalLag: .milliseconds(1300), timedWords: words)
            let (text, _) = try await listen(ScriptedEars(script), hold: .milliseconds(hold))
            XCTAssertTrue(text.hasPrefix("Where is the presentation"), "\(text), held \(hold) ms")
        }
    }

    /// Over the network the text can be quick at first and slow at the end, so only the final text counts.
    func testTextFromApplesServersIsNotCutOff() async throws {
        let ears = HandFedEars(isOnDevice: false)
        let dictation = Dictation(ears: ears)
        try dictation.start()
        try await Task.sleep(for: .milliseconds(400))
        ears.say()
        ears.onHeard?(Heard(text: "Where is the"))
        let answer = Task { try await dictation.finish() }
        try await Task.sleep(for: .milliseconds(1600))
        ears.onHeard?(Heard(text: "Where is the red button?", isFinal: true))
        let text = try await answer.value
        XCTAssertEqual(text, "Where is the red button?")
    }

    /// A short last word after a pause, still on its way from a wireless microphone when the keys go up.
    func testAWordFromALateMicrophoneIsNotLost() async throws {
        let words = [SpokenScript.Word("Where", 0...200), .init("is", 200...350), .init("the", 350...500), .init("Dock", 950...1170)]
        for delay in [20, 150, 350] {
            let ears = ScriptedEars(SpokenScript(timedWords: words, microphoneDelay: .milliseconds(delay)))
            let (text, wait) = try await listen(ears, hold: .milliseconds(1170))
            XCTAssertEqual(text, "Where is the Dock?", "\(delay) ms late")
            XCTAssertLessThan(wait, .milliseconds(1200), "\(delay) ms late")
        }
    }

    func testAMicrophoneThatFallsSilentForGoodIsNotWaitedForLong() async throws {
        let ears = ScriptedEars(SpokenScript(microphoneDelay: .milliseconds(1500)))
        let started = ContinuousClock.now
        do {
            _ = try await listen(ears, hold: .milliseconds(400))
            XCTFail("No sound had arrived")
        } catch {
            XCTAssertEqual(error as? DictationError, .microphoneStarting)
        }
        XCTAssertLessThan(started.duration(to: .now), .milliseconds(400 + 900))
    }

    /// The last word is said just after the keys go up, once the text of the earlier words is there, and its own text takes
    /// almost a second.
    func testAWordSaidAfterLettingGoIsWaitedFor() async throws {
        let ears = HandFedEars()
        let dictation = Dictation(ears: ears)
        try dictation.start()
        try await Task.sleep(for: .milliseconds(400))
        ears.say()
        let answer = Task { try await dictation.finish() }
        try await Task.sleep(for: .milliseconds(10))
        ears.onHeard?(Heard(text: "Where is the red"))
        ears.say()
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

    func testCancellingTheTaskEndsTheWait() async throws {
        let ears = ScriptedEars(SpokenScript(voiceEnds: .milliseconds(300), wordLag: .seconds(9), finalLag: .seconds(9)))
        let dictation = Dictation(ears: ears)
        try dictation.start()
        try await Task.sleep(for: .milliseconds(300))
        let waiting = Task { try await dictation.finish() }
        try await Task.sleep(for: .milliseconds(20))
        waiting.cancel()
        let result = await waiting.result
        XCTAssertThrowsError(try result.get()) { XCTAssertTrue($0 is CancellationError) }
        XCTAssertNotNil(ears.microphones.first?.stoppedAt)
    }

    func testListeningAgainDoesNotTouchTheQuestionBefore() async throws {
        let ears = ScriptedEars()
        let dictation = Dictation(ears: ears)
        try dictation.start()
        try await Task.sleep(for: .milliseconds(500))
        let first = Task { try await dictation.finish() }
        try await Task.sleep(for: .milliseconds(100))
        try dictation.start()
        try await Task.sleep(for: .milliseconds(60))
        dictation.cancel()
        let text = try await first.value
        XCTAssertEqual(text, Self.words + "?")
        XCTAssertEqual(ears.microphones.count, 2)
        XCTAssertTrue(ears.microphones.allSatisfy { $0.stoppedAt != nil })
    }

    // MARK: When sound was made

    func testSoundIsDatedByWhenItWasMadeAndNotByWhenItArrived() throws {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4800))
        buffer.frameLength = 4800
        func age(startedAgo: TimeInterval, latency: TimeInterval) -> Double {
            let time = AVAudioTime(hostTime: mach_absolute_time() - AVAudioTime.hostTime(forSeconds: startedAgo))
            return MicrophoneFeed.end(of: buffer, at: time, latency: latency).duration(to: .now) / .seconds(1)
        }
        XCTAssertEqual(age(startedAgo: 0.25, latency: 0), 0.15, accuracy: 0.02)
        XCTAssertEqual(age(startedAgo: 0.25, latency: 0.125), 0.275, accuracy: 0.02)
        XCTAssertEqual(age(startedAgo: 0, latency: 0), 0, accuracy: 0.02, "Never in the future")
        let undated = MicrophoneFeed.end(of: buffer, at: AVAudioTime(sampleTime: 0, atRate: 48_000), latency: 0.125)
        XCTAssertEqual(undated.duration(to: .now) / .seconds(1), 0.125, accuracy: 0.02)
    }
}

/// Ears that hear exactly what a test gives them, when it does.
@MainActor
private final class HandFedEars: Ears {
    private(set) var onHeard: (@MainActor (Heard) -> Void)?
    private var onSound: MicrophoneFeed.SoundHandler?
    private let isOnDevice: Bool

    init(isOnDevice: Bool = true) { self.isOnDevice = isOnDevice }

    func say() { onSound?(.init(level: 0.7, until: .now)) }

    func check() {}

    func recognize(_ onHeard: @escaping @MainActor (Heard) -> Void) -> any Recognition {
        self.onHeard = onHeard
        return Silence(isOnDevice: isOnDevice)
    }

    func microphone(
        format: AVAudioFormat, onAudio: @escaping MicrophoneFeed.AudioHandler,
        onSound: @escaping MicrophoneFeed.SoundHandler, onLive: @escaping MicrophoneFeed.LiveHandler
    ) -> any Microphone {
        self.onSound = onSound
        return Silence(isOnDevice: isOnDevice)
    }
}

/// Never says anything by itself.
private final class Silence: Recognition, Microphone {
    let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
    let isOnDevice: Bool

    init(isOnDevice: Bool) { self.isOnDevice = isOnDevice }

    func append(_ buffer: AVAudioPCMBuffer) {}
    func endAudio() {}
    func cancel() {}
    func start() {}

    func stop(completion: @escaping @MainActor @Sendable (MicrophoneFeed.Report) -> Void) {
        DispatchQueue.main.async { completion(MicrophoneFeed.Report(isStopped: true, hasAudio: true)) }
    }
}
