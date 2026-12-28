import AVFoundation
import os
import XCTest
@testable import Wisp

/// Whether anybody could hear the voice, and what the speaker makes of that. Nothing here makes a sound or changes the Mac's.
@MainActor
final class HearingTests: XCTestCase {
    /// Notes what it is asked to say, and never finishes on its own.
    private final class Recorder: AVSpeechSynthesizer, @unchecked Sendable {
        var said: [String] = []
        override func write(_ utterance: AVSpeechUtterance, toBufferCallback callback: @escaping BufferCallback) {}
        override func speak(_ utterance: AVSpeechUtterance) { said += [utterance.speechString] }
        override func stopSpeaking(at boundary: AVSpeechBoundary) -> Bool { true }
    }

    private let isMuted = OSAllocatedUnfairLock(initialState: false)
    private var isWanted = true
    private var made: [Recorder] = []
    private var spoken: [String] { made.flatMap(\.said) }

    private func speaker(natural: NaturalVoice? = nil) -> Speaker {
        let speaker = Speaker(natural: natural) { [unowned self] in
            made += [Recorder()]
            return made[made.count - 1]
        }
        speaker.hearing = Hearing { [isMuted] in isMuted.withLock { $0 } }
        speaker.hearing.isVoiceWanted = { [unowned self] in isWanted }
        speaker.expectAnswer(to: "How do I export this file?")
        return speaker
    }

    private func mute(_ isOn: Bool = true) { isMuted.withLock { $0 = isOn } }
    private func shown(_ speaker: Speaker) -> String? { speaker.paper.slip?.text.lines.joined(separator: " ") }

    func testWithTheSoundOnNothingIsWritten() {
        let speaker = speaker()
        speaker.enqueue("Open the File menu.")
        XCTAssertEqual(spoken, ["Open the File menu."])
        XCTAssertNil(speaker.paper.slip)
    }

    func testMutedEverythingIsWrittenAndNothingSpoken() {
        mute()
        let speaker = speaker()
        speaker.enqueue("Open the File menu.")
        speaker.enqueue("Then choose Export.")
        XCTAssertEqual(spoken, [])
        XCTAssertEqual(shown(speaker), "Open the File menu.")
        XCTAssertTrue(speaker.isSpeaking, "Marks and the end of the answer wait for the reading")
        speaker.stop()
        XCTAssertFalse(speaker.isSpeaking)
        XCTAssertNil(speaker.paper.slip)
    }

    func testTheSwitchWinsOverTheSound() {
        isWanted = false
        let speaker = speaker()
        speaker.enqueue("Open the File menu.")
        XCTAssertEqual(spoken, [])
        XCTAssertEqual(shown(speaker), "Open the File menu.")
    }

    func testWhatIsReadCountsAsSaidUntilItsTimeIsOver() async throws {
        mute()
        let (speaker, clock) = (speaker(), ManualClock())
        speaker.paper.clock = clock
        speaker.enqueue("Up here.")
        try await until("it is being read") { clock.sleeping > 0 }
        XCTAssertTrue(speaker.isSpeaking)
        clock.advance(by: .milliseconds(1200))
        try await until("it was read") { !speaker.isSpeaking }
        XCTAssertNotNil(speaker.paper.slip)
    }

    func testTheNextAnswerIsSpokenAgain() {
        mute()
        let speaker = speaker()
        speaker.enqueue("Open the File menu.")
        speaker.stop()
        mute(false)
        speaker.expectAnswer(to: "And then?")
        speaker.enqueue("Pick a folder.")
        XCTAssertEqual(spoken, ["Pick a folder."])
        XCTAssertNil(speaker.paper.slip)
    }

    /// The natural voice is not even woken when the switch says that nobody wants it.
    func testTheNaturalVoiceMakesNothingThatNobodyHears() async throws {
        let rig = try await VoiceRig.ready()
        defer { rig.remove() }
        isWanted = false
        let speaker = speaker(natural: rig.natural)
        speaker.enqueue("Open the File menu.")
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(rig.voice.said, [])
        XCTAssertFalse(rig.output.log.contains("wake"))
        XCTAssertFalse(rig.output.log.contains("play"))
    }

    // MARK: Muting in the middle

    /// The very moment that it is made for: Wisp begins to talk in a lecture, and somebody presses mute.
    func testWhatWasNotHeardGoesOnPaperWhenTheMacIsMuted() async {
        let speaker = speaker()
        ["Open the File menu.", "Then choose Export.", "Pick PDF."].forEach(speaker.enqueue)
        await speaker.listenAgain()
        XCTAssertNil(speaker.paper.slip, "The sound is on")
        mute()
        await speaker.listenAgain()
        XCTAssertEqual(shown(speaker), "Open the File menu.", "The one that was being said comes once more, whole")
        XCTAssertTrue(speaker.isSpeaking)
        speaker.enqueue("That is all.")
        XCTAssertEqual(spoken.count, 3)
        XCTAssertTrue(speaker.paper.hasSaid("Pick PDF. That is all."))
        mute(false)
        speaker.enqueue("Really.")
        XCTAssertEqual(spoken.count, 3, "An answer changes once at most")
    }

    func testTheNaturalVoiceHandsOverWhatItWasSaying() async throws {
        let rig = try await VoiceRig.ready()
        defer { rig.remove() }
        let speaker = speaker(natural: rig.natural)
        let sentence = "The kernel is the set of all vectors that the map sends to zero so its dimension tells you how many directions are lost on the way."
        ["Open the File menu.", sentence, "Pick PDF."].forEach(speaker.enqueue)
        try await until("all is made") { rig.output.waiting.count >= 4 }
        rig.output.finishNext()
        mute()
        await speaker.listenAgain()
        XCTAssertTrue(speaker.paper.hasSaid(sentence + " Pick PDF."), "Without the commas that the voice breathes at")
        XCTAssertFalse(speaker.paper.hasSaid("Open the File menu."), "That was heard")
        XCTAssertEqual(rig.output.log.last, "stop")
        XCTAssertTrue(speaker.isSpeaking)
    }

    func testAPauseIsNotTheEndOfTheVoice() async {
        let speaker = speaker()
        speaker.enqueue("Open the File menu.")
        speaker.pause()
        mute()
        await speaker.listenAgain()
        XCTAssertNil(speaker.paper.slip)
        speaker.resume()
        await speaker.listenAgain()
        XCTAssertEqual(shown(speaker), "Open the File menu.")
    }

    // MARK: Looking

    /// The first look at the sound takes some 50 ms, so it is over before the first sentence is there.
    func testTheFirstSentenceDoesNotLookByItself() async throws {
        let looks = OSAllocatedUnfairLock(initialState: 0)
        let speaker = speaker()
        speaker.hearing = Hearing {
            XCTAssertFalse(Thread.isMainThread)
            looks.withLock { $0 += 1 }
            return false
        }
        speaker.expectAnswer(to: "And then?")
        try await until("it has looked") { looks.withLock { $0 } == 1 }
        try await Task.sleep(for: .milliseconds(20))
        speaker.enqueue("Open the File menu.")
        XCTAssertEqual(looks.withLock { $0 }, 1)
        XCTAssertEqual(spoken, ["Open the File menu."])
    }

    /// It goes on looking while Wisp talks. No sentence waits for that, however long a look takes.
    func testNoSentenceWaitsForALook() async throws {
        let speaker = speaker()
        let begun = OSAllocatedUnfairLock(initialState: 0), ended = OSAllocatedUnfairLock(initialState: 0), isStuck = OSAllocatedUnfairLock(initialState: false)
        speaker.hearing = Hearing {
            XCTAssertFalse(Thread.isMainThread)
            begun.withLock { $0 += 1 }
            while isStuck.withLock({ $0 }) { Thread.sleep(forTimeInterval: 0.005) }
            ended.withLock { $0 += 1 }
            return false
        }
        speaker.hearing.lookAhead(isNew: true)
        try await until("the look for this question is done") { ended.withLock { $0 } == 1 }
        try await Task.sleep(for: .milliseconds(20))
        isStuck.withLock { $0 = true }
        defer { isStuck.withLock { $0 = false } }
        speaker.enqueue("Open the File menu.")
        try await until("it looks by itself") { begun.withLock { $0 } == 2 }
        speaker.enqueue("Then choose Export.")
        XCTAssertEqual(spoken, ["Open the File menu.", "Then choose Export."])
        XCTAssertEqual(ended.withLock { $0 }, 1)
        isStuck.withLock { $0 = false }
        try await until("and once more") { ended.withLock { $0 } > 2 }
        speaker.stop()
        try await Task.sleep(for: .milliseconds(50))
        let last = begun.withLock { $0 }
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(begun.withLock { $0 }, last, "and never once it is silent")
    }

    /// Reads the sound of this Mac and leaves it as it is.
    func testTheRealSoundCanBeRead() {
        _ = SoundOutput.isSilent()  // the first look loads the sound system
        // The fastest one: another process can only make a look longer.
        let times = (0 ..< 20).map { _ in ContinuousClock().measure { _ = SoundOutput.isSilent() } }
        XCTAssertLessThan(times.min() ?? .seconds(1), .milliseconds(5))
        print("Looked at the sound in \(times.min() ?? .zero)")
    }

    func testMutedOrAtZeroIsSilentAndUnknownIsNot() {
        XCTAssertTrue(SoundOutput.isSilent(isMuted: true, volume: 0.5))
        XCTAssertTrue(SoundOutput.isSilent(isMuted: false, volume: 0))
        XCTAssertTrue(SoundOutput.isSilent(isMuted: nil, volume: 0))
        XCTAssertFalse(SoundOutput.isSilent(isMuted: false, volume: 0.06))
        XCTAssertFalse(SoundOutput.isSilent(isMuted: nil, volume: nil), "Some displays have no volume")
    }
}
