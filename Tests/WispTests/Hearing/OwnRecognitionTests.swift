import AVFoundation
import WispCore
import XCTest
@testable import Wisp

/// One hold that is heard with Wisp's own model, through `Dictation` as in the app. Only the microphone and the model are stand-ins.
@MainActor
final class OwnRecognitionTests: XCTestCase {
    /// The scripted microphone with the real way to recognize.
    private final class OwnEars: Ears {
        let model: EarModel?
        let script: ScriptedEars
        private(set) var mac: ScriptedEars?
        var hasMac = true

        init(_ model: EarModel, _ script: SpokenScript) { (self.model, self.script) = (model, ScriptedEars(script)) }

        func check() throws {}
        func recognize(_ onHeard: @escaping @MainActor (Heard) -> Void) throws -> any Recognition {
            guard let model else { throw DictationError.recognizerUnavailable }
            return OwnRecognition(model: model, language: "en", expecting: ["Wisp"], onHeard: onHeard) { [unowned self] in
                guard hasMac else { throw DictationError.speechNotAllowed }
                let mac = ScriptedEars(script.script)
                self.mac = mac
                return try mac.recognize(onHeard)
            }
        }
        func microphone(
            format: AVAudioFormat, onAudio: @escaping MicrophoneFeed.AudioHandler,
            onSound: @escaping MicrophoneFeed.SoundHandler, onLive: @escaping MicrophoneFeed.LiveHandler
        ) -> any Microphone { script.microphone(format: format, onAudio: onAudio, onSound: onSound, onLive: onLive) }
    }

    private var rig: EarRig?
    override func tearDown() async throws { rig?.remove() }

    private func makeRig(idle: Duration? = nil) async throws -> EarRig {
        let rig = try await EarRig.ready(idle: idle)
        self.rig = rig
        return rig
    }

    private func listen(_ ears: OwnEars, hold: Duration) async throws -> (text: String, wait: Duration) {
        let dictation = Dictation(ears: ears)
        try dictation.start()
        try await Task.sleep(for: hold)
        let released = ContinuousClock.now
        let text = try await dictation.finish()
        return (text, released.duration(to: .now))
    }

    func testTheTextIsThereRightAfterTheKeysGoUp() async throws {
        let rig = try await makeRig()
        let (text, wait) = try await listen(OwnEars(rig.model, SpokenScript(voiceEnds: .milliseconds(300))), hold: .milliseconds(700))
        XCTAssertEqual(text, "Open the settings.")
        XCTAssertLessThan(wait, .milliseconds(300))
        XCTAssertGreaterThan(rig.reader.lengths.last ?? 0, 6 * 1600, "all of it was read")
    }

    /// The text had rested for long, and still the reading of all of it is the one that counts.
    func testTheLastReadingCountsAlsoAfterAPause() async throws {
        let rig = try await makeRig()
        let ears = OwnEars(rig.model, SpokenScript(voiceEnds: .milliseconds(300)))
        let dictation = Dictation(ears: ears)
        rig.reader.say("Open the setting")
        try dictation.start()
        try await Task.sleep(for: .milliseconds(1800))
        rig.reader.say("Open the settings.")
        let text = try await dictation.finish { _ in true }
        XCTAssertEqual(text, "Open the settings.")
    }

    /// macOS starts over after a pause, and its stretches are put together. Here the last text is all of it, also if it is much shorter.
    func testAShorterTextTakesThePlaceOfALongOne() async throws {
        for last in ["Stop.", ""] {
            let rig = try await makeRig()
            let dictation = Dictation(ears: OwnEars(rig.model, SpokenScript(voiceEnds: .milliseconds(300))))
            rig.reader.say("Start up the whole thing again and then")
            try dictation.start()
            try await Task.sleep(for: .milliseconds(600))
            rig.reader.say(last)
            let text = try await dictation.finish()
            XCTAssertEqual(text, last)
            rig.remove()
        }
    }

    func testTheTextIsShownWhileTheyTalk() async throws {
        let rig = try await makeRig()
        let dictation = Dictation(ears: OwnEars(rig.model, SpokenScript(voiceEnds: .milliseconds(600))))
        var texts: [String] = []
        dictation.onText = { text, isReleased in if !isReleased { texts += [text] } }
        try dictation.start()
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(texts, ["Open the settings."])
        dictation.cancel()
    }

    func testNothingSaidIsNoText() async throws {
        let rig = try await makeRig()
        rig.reader.say("")
        let (text, _) = try await listen(OwnEars(rig.model, SpokenScript(voiceEnds: .zero, timedWords: [])), hold: .milliseconds(600))
        XCTAssertEqual(text, "")
    }

    /// It was let go of, and comes back while they talk.
    func testAModelThatIsStillLoadingMissesNothing() async throws {
        let rig = try await makeRig(idle: .milliseconds(20))
        try await until("it let go") { !rig.model.isLoaded }
        let (text, _) = try await listen(OwnEars(rig.model, SpokenScript(voiceEnds: .milliseconds(300))), hold: .milliseconds(500))
        XCTAssertEqual(text, "Open the settings.")
        XCTAssertEqual(rig.loadCount, 2)
    }

    /// Nobody has to say it twice.
    func testMacOSReadsTheSameSoundWhenTheModelFails() async throws {
        let rig = try await makeRig()
        rig.reader.breakDown()
        let ears = OwnEars(rig.model, SpokenScript(voiceEnds: .milliseconds(400), wordLag: .zero, finalLag: .milliseconds(20)))
        let (text, _) = try await listen(ears, hold: .milliseconds(700))
        XCTAssertEqual(text, SpokenScript.words.joined(separator: " ") + "?")
        XCTAssertFalse(rig.model.canHear)
    }

    /// It had told some words before it failed, and macOS begins with a short text.
    func testMacOSWordsAreNotPutBehindTheOnesFromBefore() async throws {
        let rig = try await makeRig()
        rig.reader.say("Where do I find the chart")
        let ears = OwnEars(rig.model, SpokenScript(voiceEnds: .milliseconds(400), wordLag: .zero, finalLag: .milliseconds(20)))
        let dictation = Dictation(ears: ears)
        var told: [String] = []
        dictation.onText = { text, _ in told += [text] }
        try dictation.start()
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(told, ["Where do I find the chart"])
        rig.reader.breakDown()
        let text = try await dictation.finish()
        XCTAssertEqual(text, SpokenScript.words.joined(separator: " ") + "?")
    }

    /// "Delete the drafts except the last one" must not go out as "Delete the drafts".
    func testHalfAQuestionIsNoQuestion() async throws {
        let rig = try await makeRig()
        rig.reader.say("Delete the drafts")
        let dictation = Dictation(ears: OwnEars(rig.model, SpokenScript(voiceEnds: .milliseconds(400))))
        try dictation.start()
        try await Task.sleep(for: .milliseconds(700))
        rig.reader.take(.seconds(30))
        do {
            let text = try await dictation.finish()
            XCTFail("It went out as \(text)")
        } catch {
            XCTAssertEqual(error as? DictationError, .timedOut)
        }
    }

    func testNothingOfTheSoundIsLeftInTheModel() async throws {
        let rig = try await makeRig()
        _ = try await listen(OwnEars(rig.model, SpokenScript(voiceEnds: .milliseconds(300))), hold: .milliseconds(500))
        try await until("it forgot") { rig.reader.forgotten == 1 }
        let dictation = Dictation(ears: OwnEars(rig.model, SpokenScript(voiceEnds: .milliseconds(300))))
        try dictation.start()
        dictation.cancel()
        try await until("it forgot again") { rig.reader.forgotten == 2 }
    }

    func testWithoutMacOSTheTroubleIsSaid() async throws {
        let rig = try await makeRig()
        rig.reader.breakDown()
        let ears = OwnEars(rig.model, SpokenScript(voiceEnds: .milliseconds(400)))
        ears.hasMac = false
        do {
            _ = try await listen(ears, hold: .milliseconds(700))
            XCTFail("There was no text")
        } catch {
            XCTAssertNotNil(error as? DictationError)
        }
    }
}
