import AVFoundation
import WispCore
import XCTest
@testable import Wisp

/// `HandsTestCase` has another one.
private typealias HeardWords = Heard

/// One microphone for several questions. Nothing that is said between two of them, or before the first one begins to be read, is lost.
@MainActor
final class OpenMicrophoneTests: HandsFreeTestCase {
    private final class Pieces: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [Float] = []
        func add(_ buffer: AVAudioPCMBuffer) { lock.withLock { all += [buffer.floatChannelData?[0][0] ?? -1] } }
        var marks: [Float] { lock.withLock { all } }
    }

    /// Ears whose microphone hands over what the test gives it.
    private final class HandEars: Ears {
        var handlers: OpenMicrophone.Handlers?
        private(set) var isOn = false
        func check() throws {}
        func recognize(_ onHeard: @escaping @MainActor (HeardWords) -> Void) throws -> any Recognition { ScriptedRecognition(.silence, onHeard: onHeard) }
        func microphone(
            format: AVAudioFormat, onAudio: @escaping MicrophoneFeed.AudioHandler, onSound: @escaping MicrophoneFeed.SoundHandler, onLive: @escaping MicrophoneFeed.LiveHandler
        ) -> any Microphone {
            handlers = .init(onAudio: onAudio, onSound: onSound, onLive: onLive)
            return Switch(self)
        }
        final class Switch: Microphone {
            private let owner: HandEars
            init(_ owner: HandEars) { self.owner = owner }
            func start() { MainActor.assumeIsolated { owner.isOn = true } }
            func stop(completion: @escaping @MainActor @Sendable (MicrophoneFeed.Report) -> Void) { MainActor.assumeIsolated { owner.isOn = false } }
        }
        /// A piece of sound with a number in it.
        func give(_ mark: Float) {
            let buffer = AVAudioPCMBuffer(pcmFormat: OpenMicrophoneTests.format, frameCapacity: 1_600)!
            buffer.frameLength = 1_600
            buffer.floatChannelData?[0][0] = mark
            handlers?.onAudio(buffer)
            handlers?.onSound(.init(level: 0.5, until: .now))
        }
    }

    private static let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!

    private func handlers(_ pieces: Pieces) -> OpenMicrophone.Handlers { .init(onAudio: { pieces.add($0) }, onSound: { _ in }, onLive: { _ in }) }

    func testTheNextQuestionBeginsWhereTheLastOneEnded() async throws {
        let ears = HandEars(), open = OpenMicrophone(format: Self.format, from: ears), (first, second) = (Pieces(), Pieces())
        let one = open.lend(from: .now, to: handlers(first))
        one.start()
        ears.give(1)
        one.stop { _ in }
        let end = ContinuousClock.now
        ears.give(2)
        ears.give(3)
        let other = open.lend(from: end, to: handlers(second))
        other.start()
        ears.give(4)
        XCTAssertEqual(first.marks, [1])
        XCTAssertEqual(second.marks, [2, 3, 4])
        XCTAssertTrue(ears.isOn)
        open.letGo()
        XCTAssertTrue(ears.isOn, "The last words may still be on their way")
        other.stop { _ in }
        XCTAssertFalse(ears.isOn)
    }

    func testItKeepsTwoSecondsAndNoMore() async throws {
        let ears = HandEars(), open = OpenMicrophone(format: Self.format, from: ears), pieces = Pieces(), start = ContinuousClock.now
        ears.give(1)
        try await Task.sleep(for: OpenMicrophone.memory + .milliseconds(100))
        ears.give(2)
        open.lend(from: start - .seconds(9), to: handlers(pieces)).start()
        XCTAssertEqual(pieces.marks, [2])
        open.letGo()
    }

    /// With two keys the microphone is on as soon as the third tap is down, and it does not go off for a moment when that is over.
    func testTheThirdTapKeepsWhatItHasHeard() async throws {
        answer("In the toolbar.")
        let app = try await ready()
        ears.turns = [.silence, .silence, .silence, Self.says([("where is the chart button", 0)])]
        try await taps(2, app)
        let before = ears.microphones.count
        tap(app)
        XCTAssertTrue(app.isHandsFree)
        XCTAssertEqual(ears.microphones.count, before + 1)
        XCTAssertNil(ears.microphones.last?.stoppedAt)
        try await eventually("it was answered", within: 8) { app.lastReply == "In the toolbar." }
        XCTAssertEqual(ears.microphones.count, before + 1)
        app.endHandsFree()
        isOver(app)
        await app.shutdown()
    }

    func testTwoTapsAndAHoldLeaveNoMicrophoneOn() async throws {
        let app = try await ready([.silence, .silence, .silence, .silence])
        try await taps(2, app)
        keyboard.play([.hold([.control, .option])], on: app.gate.hotkey)
        try await Task.sleep(for: .milliseconds(200))
        keyboard.play([.type], on: app.gate.hotkey)
        app.gate.hotkey.checkHold()  // another app's shortcut
        XCTAssertFalse(app.isHeld)
        XCTAssertEqual(ears.microphones.filter { $0.stoppedAt == nil }.count, 0)
        XCTAssertFalse(app.isHandsFree)
        await app.shutdown()
    }
}
