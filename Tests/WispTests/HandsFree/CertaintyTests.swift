import AVFoundation
import WispCore
import XCTest
@testable import Wisp

/// Hears a silent room, and writes what a test says.
@MainActor
private final class ToldEars: Ears {
    private let room = ScriptedEars(.silence)
    private(set) var tell: (Heard) -> Void = { _ in }

    func check() throws {}
    func recognize(_ onHeard: @escaping @MainActor (Heard) -> Void) throws -> any Recognition {
        tell = onHeard
        return try room.recognize { _ in }
    }

    func microphone(
        format: AVAudioFormat, onAudio: @escaping MicrophoneFeed.AudioHandler,
        onSound: @escaping MicrophoneFeed.SoundHandler, onLive: @escaping MicrophoneFeed.LiveHandler
    ) -> any Microphone { room.microphone(format: format, onAudio: onAudio, onSound: onSound, onLive: onLive) }
}

/// The recognizer grows more or less sure of the same words.
@MainActor
final class CertaintyTests: XCTestCase {
    func testTheSameWordsSettleOnceHoweverSureItIs() throws {
        let ears = ToldEars(), dictation = Dictation(ears: ears)
        var told: [String] = [], settled: [String] = []
        dictation.onText = { text, _ in told += [text] }
        dictation.onSettled = { settled += [$0] }
        try dictation.start()
        XCTAssertNil(dictation.certainty)
        for (isSettled, certainty) in [(false, 0.5), (true, 0.6), (true, 0.8), (false, 0.7), (true, 0.9)] {
            ears.tell(Heard(text: "scroll down", isAll: true, isSettled: isSettled, certainty: certainty))
            XCTAssertEqual(dictation.certainty, certainty)
        }
        XCTAssertEqual(told, ["scroll down"])
        XCTAssertEqual(settled, ["scroll down", "scroll down"], "Once each time that it has settled")
        dictation.cancel()
    }
}
