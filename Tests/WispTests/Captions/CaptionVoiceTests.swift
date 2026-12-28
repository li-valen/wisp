import AVFoundation
import os
import WispCore
import XCTest
@testable import Wisp

/// The two voices, and whether each word is on the slip while it is heard. Nothing here makes a sound.
@MainActor
final class CaptionVoiceTests: XCTestCase {
    private let isMuted = OSAllocatedUnfairLock(initialState: false)
    private let voice = PatientSynthesizer()
    private var seen: [String] = []
    private var watch: Any?

    private func speaker(natural: NaturalVoice? = nil) -> Speaker {
        let speaker = Speaker(natural: natural) { [voice] in voice }
        speaker.hearing = Hearing { [isMuted] in isMuted.withLock { $0 } }
        speaker.captions.isWanted = { true }
        watch = speaker.paper.$slip.dropFirst().sink { [weak self] in self?.seen += [$0?.text.lines.joined(separator: " ") ?? ""] }
        speaker.expectAnswer(to: "How do I export this file?")
        return speaker
    }

    private func shown(_ speaker: Speaker) -> String { speaker.paper.slip?.text.lines.joined(separator: " ") ?? "" }

    // MARK: The natural voice

    /// A sentence is made as a whole first, which takes a while, and its words come with its sound.
    func testNothingStandsThereBeforeItIsHeard() async throws {
        let rig = try await VoiceRig.ready()
        defer { rig.remove() }
        rig.voice.take(.milliseconds(5))
        let speaker = speaker(natural: rig.natural)
        speaker.enqueue("Open the File menu.")
        speaker.enqueue("Then choose Export.")
        XCTAssertEqual(shown(speaker), "")
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(rig.output.waiting.count, 0)
        XCTAssertEqual(shown(speaker), "")
        try await until("it is heard") { !rig.output.waiting.isEmpty }
        XCTAssertEqual(shown(speaker), "Open the File menu.")
        try await until("the second one waits behind it") { rig.output.waiting.count == 2 }
        XCTAssertEqual(shown(speaker), "Open the File menu.")
        rig.output.finishNext()
        XCTAssertEqual(shown(speaker), "Then choose Export.")
        rig.output.finishNext()
        XCTAssertFalse(speaker.isSpeaking)
        XCTAssertEqual(seen, ["Open the File menu.", "Then choose Export."])
    }

    func testEveryBreathOfALongSentenceIsOnTheSlipThatStandsThere() async throws {
        for speed in [1.15, 0.8] {
            let rig = try VoiceRig(style: VoiceStyle(name: .heart, speed: speed))
            defer { rig.remove() }
            rig.natural.getReady()
            try await until("the voice is ready") { rig.natural.status == .ready }
            let speaker = speaker(natural: rig.natural)
            let sentences = ["First of all.", SlipTextTests.long + ".", "And that is all."]
            sentences.forEach(speaker.enqueue)
            try await until("all is made") { rig.output.waiting.count >= 5 && rig.natural.unheard.count == rig.output.waiting.count }
            while let piece = rig.natural.unheard.first {
                let words = shown(speaker).replacing(" …", with: ""), breath = piece.split(separator: " ").dropLast().joined(separator: " ")
                XCTAssertTrue(words.hasWords(of: breath), "\(speed): \(breath) is not on \(words)")
                rig.output.finishNext()
            }
            speaker.stop()
        }
    }

    /// The macOS voice goes on where the natural one gave up, and so do the words.
    func testTheWordsGoOnWithTheOtherVoice() async throws {
        let rig = try await VoiceRig.ready()
        defer { rig.remove() }
        rig.voice.when("Then choose Export.", .fail)
        let speaker = speaker(natural: rig.natural)
        ["Open the File menu.", "Then choose Export.", "Pick PDF."].forEach(speaker.enqueue)
        try await until("the first is heard") { rig.output.waiting.count == 1 && rig.voice.said.count == 2 }
        XCTAssertEqual(shown(speaker), "Open the File menu.")
        rig.output.finishNext()
        try await until("all was said") { !speaker.isSpeaking }
        XCTAssertEqual(seen, ["Open the File menu.", "Then choose Export.", "Pick PDF."])
    }

    // MARK: The macOS voice

    func testTheMacVoiceTurnsThemWithEachSentence() async throws {
        voice.length = 0.05
        let speaker = speaker()
        ["Apri il menu File.", "Scegli Esporta."].forEach(speaker.enqueue)
        XCTAssertEqual(shown(speaker), "", "It has not begun yet")
        try await until("all was said") { !speaker.isSpeaking }
        XCTAssertEqual(seen, ["Apri il menu File.", "Scegli Esporta."])
    }

    /// It says a long sentence as a whole, and tells each word.
    func testTheMacVoiceTurnsALongSentenceWithItsWords() async throws {
        (voice.length, voice.tellsWords) = (0.2, true)
        let speaker = speaker()
        speaker.enqueue(SlipTextTests.long + ".")
        try await until("all was said") { !speaker.isSpeaking }
        let slips = SlipText.captions(of: SlipTextTests.long + ".", breath: BreathGroups.longest).map { $0.lines.joined(separator: " ") }
        XCTAssertGreaterThan(slips.count, 1)
        XCTAssertEqual(seen, slips)
    }

    // MARK: Muted in the middle

    /// From there on it is a written answer. The sentence that stands there stays, and nothing flickers.
    func testMutingInTheMiddleKeepsTheSlipAndGoesOnInWriting() async throws {
        voice.length = 60
        let speaker = speaker()
        ["Open the File menu.", "Then choose Export."].forEach(speaker.enqueue)
        try await until("the first is heard") { self.shown(speaker) == "Open the File menu." }
        let id = speaker.paper.slip?.id
        isMuted.withLock { $0 = true }
        await speaker.listenAgain()
        XCTAssertEqual(speaker.paper.slip?.id, id)
        XCTAssertEqual(speaker.paper.slip?.isCaption, false)
        XCTAssertTrue(speaker.paper.isReading)
        try await until("it is read") { self.shown(speaker) == "Then choose Export." }
        speaker.stop()
        XCTAssertEqual(shown(speaker), "")
    }

    /// Whoever turns the sound off begins to read just then.
    func testTheSlipStaysAlsoWithSeveralPartsOnIt() async throws {
        for last in ["Dana", "according"] {
            let (speaker, clock) = (speaker(), ManualClock())
            speaker.paper.clock = clock
            (voice.length, seen) = (0.1, [])
            voice.onSpeak = { [voice] in if $0.hasPrefix(last) { voice.length = 60 } }
            ["Dana Whitlock wrote it,", "according to the byline under the headline.", "She is a biologist."].forEach(speaker.enqueue)
            try await until("it is heard") { self.voice.length == 60 }
            try await Task.sleep(for: .milliseconds(30))
            isMuted.withLock { $0 = true }
            await speaker.listenAgain()
            XCTAssertTrue(speaker.paper.isReading)
            XCTAssertFalse(speaker.captions.has("She is a biologist."), "Now it is a written answer")
            XCTAssertEqual(seen.last, "Dana Whitlock wrote it, according to the byline under the headline.")
            try await until("it can be read") { clock.sleeping > 0 }
            clock.advance(by: .seconds(5))
            try await until("it was read") { self.shown(speaker) == "She is a biologist." }
            XCTAssertEqual(Set(seen).count, 2)
            speaker.stop()
            isMuted.withLock { $0 = false }
        }
    }

    func testAWrittenAnswerHasNoCaptions() async throws {
        isMuted.withLock { $0 = true }
        let speaker = speaker()
        speaker.enqueue("Open the File menu.")
        XCTAssertEqual(speaker.paper.slip?.isCaption, false)
        XCTAssertTrue(speaker.shows("Open the File menu."))
        XCTAssertFalse(speaker.captions.has("Open the File menu."))
        speaker.stop()
    }

    // MARK: Stopping

    func testPausingHoldsItAndStoppingTakesItAway() async throws {
        voice.length = 60
        let speaker = speaker()
        speaker.enqueue("Open the File menu.")
        try await until("it is heard") { !self.shown(speaker).isEmpty }
        speaker.pause()
        XCTAssertEqual(shown(speaker), "Open the File menu.")
        speaker.resume()
        XCTAssertEqual(seen.count, 1)
        speaker.stop()
        XCTAssertEqual(shown(speaker), "")
        XCTAssertFalse(speaker.shows("Open the File menu."))
    }

    /// It is no answer, and whoever chose the voice looks at the panel.
    func testASampleOfTheVoiceHasNone() async throws {
        voice.length = 0.05
        let speaker = speaker()
        speaker.sample("This is how I sound now.")
        try await until("it was said") { !speaker.isSpeaking }
        XCTAssertEqual(seen.filter { !$0.isEmpty }, [])
    }
}
