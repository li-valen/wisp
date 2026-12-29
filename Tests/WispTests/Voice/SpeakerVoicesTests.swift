import AVFoundation
import XCTest
@testable import Wisp

/// Which of the two voices says a sentence, and in which order. Nothing here makes a sound.
@MainActor
final class SpeakerVoicesTests: XCTestCase {
    /// Notes what it is asked to say, and never finishes on its own.
    private final class Recorder: AVSpeechSynthesizer, @unchecked Sendable {
        var said: [AVSpeechUtterance] = []
        var isStopped = false
        override func write(_ utterance: AVSpeechUtterance, toBufferCallback callback: @escaping BufferCallback) {}
        override func speak(_ utterance: AVSpeechUtterance) { said += [utterance] }
        override func pauseSpeaking(at boundary: AVSpeechBoundary) -> Bool { true }
        override func continueSpeaking() -> Bool { true }
        override func stopSpeaking(at boundary: AVSpeechBoundary) -> Bool { isStopped = true; return true }
    }

    private var made: [Recorder] = []
    private var rig: VoiceRig!
    private var speaker: Speaker!
    private var macSaid: [String] { made.flatMap(\.said).map(\.speechString) }

    override func setUp() async throws {
        made = []
        rig = try await VoiceRig.ready()
        speaker = Speaker(natural: rig.natural) { [unowned self] in
            let recorder = Recorder()
            made += [recorder]
            return recorder
        }
        speaker.expectAnswer(to: "How do I export this file?")
    }

    override func tearDown() async throws { rig.remove() }

    func testAnEnglishAnswerIsSpokenByTheNaturalVoice() async throws {
        speaker.enqueue("Open the File menu.")
        speaker.enqueue("Then choose Export.")
        XCTAssertTrue(speaker.isSpeaking)
        try await until("both are made") { rig.output.waiting.count == 2 }
        XCTAssertEqual(macSaid, [])
        rig.output.finishAll()
        XCTAssertFalse(speaker.isSpeaking)
    }

    /// A sentence is made as a whole first, so this is later than when it was handed over.
    func testTheFirstSoundOfAnAnswerIsReportedOnce() async throws {
        var sounds = 0
        speaker.onFirstSound = { sounds += 1 }
        speaker.enqueue("Open the File menu.")
        XCTAssertEqual(sounds, 0)
        speaker.enqueue("Then choose Export.")
        try await until("both are made") { rig.output.waiting.count == 2 }
        XCTAssertEqual(sounds, 1)
        speaker.stop()
        speaker.expectAnswer(to: "And then?")
        speaker.enqueue("Pick a folder.")
        try await until("the next answer is made") { rig.output.waiting.count == 1 }
        XCTAssertEqual(sounds, 2)
    }

    func testTheSoundIsTurnedOnBeforeTheAnswer() {
        XCTAssertEqual(rig.output.log.last, "wake")
    }

    func testAnotherLanguageGoesToTheMacVoice() {
        speaker.stop()
        speaker.expectAnswer(to: "Come esporto questo file in PDF dal menu principale?")
        speaker.enqueue("Apri il menu File e poi scegli la voce Esporta dall'elenco.")
        XCTAssertEqual(macSaid.count, 1)
        XCTAssertEqual(rig.voice.said, [])
    }

    func testTheMacVoiceWaitsForWhatIsStillHeardAndThenFinishesTheAnswer() async throws {
        rig.voice.when("Then choose Export.", .fail)
        speaker.enqueue("Open the File menu.")
        speaker.enqueue("Then choose Export.")
        try await until("the second failed") { rig.voice.said.count == 2 && rig.output.waiting.count == 1 }
        try await Task.sleep(for: .milliseconds(50))
        speaker.enqueue("Pick a name.")
        XCTAssertEqual(macSaid, [], "Both voices at once")
        rig.output.finishAll()
        XCTAssertEqual(macSaid, ["Then choose Export.", "Pick a name."])
        XCTAssertTrue(speaker.isSpeaking)
        XCTAssertEqual(rig.voice.said, ["Open the File menu.", "Then choose Export."], "The voice changes once at most")
    }

    func testTheNextAnswerStartsWithTheNaturalVoiceAgain() async throws {
        rig.voice.when("No.", .fail)
        speaker.enqueue("No.")
        try await until("the macOS voice took over") { macSaid == ["No."] }
        speaker.stop()
        XCTAssertFalse(speaker.isSpeaking)
        speaker.expectAnswer(to: "And how do I save it?")
        speaker.enqueue("Press Command S.")
        try await until("it is made") { rig.output.waiting.count == 1 }
        XCTAssertEqual(macSaid, ["No."])
    }

    func testAVoiceThatBecomesReadyDoesNotBreakIntoAnAnswer() async throws {
        rig.natural.turnOff()
        speaker.enqueue("Open the File menu.")
        rig.natural.getReady()
        try await until("it is ready") { rig.natural.status == .ready }
        speaker.enqueue("Then choose Export.")
        XCTAssertEqual(macSaid, ["Open the File menu.", "Then choose Export."])
    }

    func testPauseHoldsBothVoices() async throws {
        rig.voice.when("Then choose Export.", .fail)
        speaker.enqueue("Open the File menu.")
        try await until("it is made") { rig.output.waiting.count == 1 }
        speaker.pause()
        XCTAssertEqual(rig.output.log.last, "pause")
        speaker.enqueue("Then choose Export.")
        try await until("it failed") { rig.voice.said.count == 2 }
        try await Task.sleep(for: .milliseconds(50))
        rig.output.finishAll()  // the last buffer can end right after the pause
        XCTAssertEqual(macSaid, [])
        XCTAssertTrue(speaker.isSpeaking)
        speaker.resume()
        XCTAssertEqual(rig.output.log.last, "resume")
        XCTAssertEqual(macSaid, ["Then choose Export."])
    }

    func testStopSilencesBothAtOnce() async throws {
        speaker.enqueue("Open the File menu.")
        try await until("it is made") { rig.output.waiting.count == 1 }
        speaker.stop()
        XCTAssertEqual(rig.output.log.last, "stop")
        XCTAssertFalse(speaker.isSpeaking)
        rig.output.finishAll()
        XCTAssertFalse(speaker.isSpeaking)
    }

    func testBothVoicesKeepTheChosenPace() async throws {
        rig.natural.use(VoiceStyle(name: nil, speed: 1.2))
        speaker.stop()
        speaker.enqueue("Open the File menu.")
        XCTAssertEqual(made.flatMap(\.said).first?.rate, VoiceStyle(speed: 1.2).macRate)
    }

    // MARK: - Another pace in the middle

    /// All of it was made long before it is heard, so it would go on as fast as before.
    func testWhatWasMadeAlreadyIsMadeAnewInTheNewPace() async throws {
        ["Open the File menu.", "Then choose Export.", "Pick a name."].forEach(speaker.enqueue)
        try await until("all are made") { rig.output.waiting.count == 3 }
        rig.output.finishNext()
        let place = speaker.place
        speaker.pause()
        rig.natural.use(VoiceStyle(speed: 0.9))
        speaker.changesPace()
        speaker.resume()
        XCTAssertEqual(speaker.place, place, "Marks and steps of a board do not go back")
        XCTAssertTrue(speaker.isSpeaking)
        try await until("the rest is made") { rig.output.waiting.count == 2 }
        XCTAssertEqual(rig.voice.said.suffix(2), ["Then choose Export.", "Pick a name."])
        XCTAssertEqual(rig.voice.speeds, [1.15, 1.15, 1.15, 0.9, 0.9])
        XCTAssertEqual(rig.output.log.filter { $0 != "wake" && $0 != "play" }, ["pause", "stop", "resume"])
        XCTAssertEqual(macSaid, [])
        rig.output.finishAll()
        XCTAssertFalse(speaker.isSpeaking)
    }

    func testTheMacVoiceTakesTheNewPaceAsWell() throws {
        rig.natural.use(VoiceStyle(name: nil, speed: 1.2))
        ["Open the File menu.", "Then choose Export."].forEach(speaker.enqueue)
        speaker.pause()
        rig.natural.use(VoiceStyle(name: nil, speed: 0.9))
        speaker.changesPace()
        XCTAssertEqual(macSaid.count, 2, "Not before it may go on")
        speaker.resume()
        XCTAssertEqual(macSaid.suffix(2), ["Open the File menu.", "Then choose Export."])
        XCTAssertEqual(made.flatMap(\.said).suffix(2).map(\.rate), Array(repeating: VoiceStyle(speed: 0.9).macRate, count: 2))
        XCTAssertTrue(try XCTUnwrap(made.first { !$0.said.isEmpty }).isStopped)
        XCTAssertTrue(speaker.isSpeaking)
    }

    /// The macOS voice has the rest already, so what the natural one made before is heard to its end.
    func testAfterAChangeOfVoiceTheOrderStays() async throws {
        rig.voice.when("Then choose Export.", .fail)
        ["Open the File menu.", "Then choose Export.", "Pick a name."].forEach(speaker.enqueue)
        try await until("the second failed") { rig.voice.said.count == 2 && rig.output.waiting.count == 1 && !rig.natural.unheard.contains("Pick a name.") }
        speaker.pause()
        rig.natural.use(VoiceStyle(speed: 0.9))
        speaker.changesPace()
        speaker.resume()
        XCTAssertEqual([rig.output.waiting.count, macSaid.count], [1, 0])
        rig.output.finishAll()
        XCTAssertEqual(macSaid, ["Then choose Export.", "Pick a name."])
        XCTAssertEqual(made.flatMap(\.said).map(\.rate), Array(repeating: VoiceStyle(speed: 0.9).macRate, count: 2))
    }

    func testANewPaceWithNothingToSayChangesNothing() {
        speaker.changesPace()
        XCTAssertFalse(speaker.isSpeaking)
        XCTAssertEqual(rig.output.log, ["wake"])
    }

    func testQuittingTurnsTheVoiceOff() {
        speaker.shutdown()
        XCTAssertEqual(rig.natural.status, .off)
        XCTAssertFalse(speaker.isSpeaking)
    }
}
