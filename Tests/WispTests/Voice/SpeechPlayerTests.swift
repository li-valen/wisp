import AVFoundation
import XCTest
@testable import Wisp

/// What comes out of the player, sample by sample. The engine renders into memory, so nothing is heard.
@MainActor
final class SpeechPlayerTests: XCTestCase {
    /// Hands out engines that render on request instead of using a device.
    private final class Studio: @unchecked Sendable {
        private let lock = NSLock()
        private var made: [AVAudioEngine] = []
        var engines: [AVAudioEngine] { lock.withLock { made } }
        /// The rate of a usual output device, so that conversion is part of the test.
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!

        func engine() -> AVAudioEngine {
            let engine = AVAudioEngine()
            do { try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4_096) } catch { XCTFail("\(error)") }
            lock.withLock { made += [engine] }
            return engine
        }

        func render(_ seconds: Double) throws -> [Float] {
            guard let engine = engines.last, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 480) else { return [] }
            var sound: [Float] = []
            for _ in 0..<Int((seconds * 100).rounded()) {
                guard try engine.renderOffline(480, to: buffer) == .success, let data = buffer.floatChannelData else { break }
                sound += UnsafeBufferPointer(start: data[0], count: Int(buffer.frameLength))
            }
            return sound
        }
    }

    private let studio = Studio()
    private var played: [Int] = []

    private func player() -> SpeechPlayer {
        let studio = studio
        let player = SpeechPlayer(sampleRate: 24_000) { studio.engine() }
        player.onPlayed = { [unowned self] in played += [$0] }
        return player
    }

    /// A tone with soft ends, like a trimmed sentence.
    private func sentence(_ seconds: Double) -> [Float] {
        let count = Int(seconds * 24_000)
        return (0..<count).map { index in
            let edge = min(1, Float(min(index, count - 1 - index)) / 120)
            return 0.5 * edge * sin(2 * .pi * 200 * Float(index) / 24_000)
        }
    }

    private func running(_ count: Int = 1) async throws {
        try await until("engine \(count) runs") { studio.engines.count == count && studio.engines.last?.isRunning == true }
    }

    private func largestStep(in sound: [Float]) -> Float { zip(sound, sound.dropFirst()).map { abs($1 - $0) }.max() ?? 0 }
    /// A 200 Hz tone at half volume moves this much between two samples at 48 kHz. A cut would move up to 0.5.
    private let toneStep: Float = 0.5 * 2 * .pi * 200 / 48_000

    func testSentencesFollowEachOtherWithoutAGapOrAClick() async throws {
        let player = player()
        player.play(sentence(0.2), id: 1)
        player.play(sentence(0.2), id: 2)
        try await running()
        let sound = try studio.render(0.6)
        XCTAssertLessThan(largestStep(in: sound), toneStep * 1.5)
        let loud = sound.indices.filter { abs(sound[$0]) > 0.4 }
        let (first, last) = (try XCTUnwrap(loud.first), try XCTUnwrap(loud.last))
        XCTAssertEqual(Double(last - first) / 48_000, 0.4, accuracy: 0.03)
        XCTAssertEqual(largestGap(in: loud), 0, accuracy: 0.012)
        try await until("both ends are reported") { played == [1, 2] }
    }

    private func largestGap(in loud: [Int]) -> Double { Double(zip(loud, loud.dropFirst()).map { $1 - $0 }.max() ?? 0) / 48_000 }

    func testStopIsSilentAtOnceAndDoesNotClick() async throws {
        let player = player()
        player.play(sentence(1), id: 1)
        try await running()
        let before = try studio.render(0.203)
        player.stop()
        let after = try studio.render(0.2)
        XCTAssertLessThan(largestStep(in: before + after), toneStep * 2.5)
        let quietFrom = after.lastIndex { abs($0) > 0.001 } ?? 0
        XCTAssertLessThan(Double(quietFrom) / 48_000, 0.015)
        XCTAssertEqual(played, [])
    }

    func testANewSentenceIsHeardRightAfterStop() async throws {
        let player = player()
        player.play(sentence(1), id: 1)
        try await running()
        _ = try studio.render(0.2)
        player.stop()
        player.play(sentence(0.1), id: 2)
        let sound = try studio.render(0.2)
        XCTAssertGreaterThan(sound.map(abs).max() ?? 0, 0.4)
        try await until("only the new one is reported") { played == [2] }
    }

    func testPauseKeepsThePlace() async throws {
        let player = player()
        player.play(sentence(0.5), id: 1)
        try await running()
        _ = try studio.render(0.2)
        player.pause()
        let paused = try studio.render(0.3)
        XCTAssertEqual(paused.suffix(48_000 / 4).map(abs).max() ?? 1, 0, accuracy: 0.0001)
        XCTAssertEqual(played, [])
        player.resume()
        let rest = try studio.render(0.5)
        let heard = Double(rest.lastIndex { abs($0) > 0.1 } ?? 0) / 48_000
        XCTAssertEqual(heard, 0.3, accuracy: 0.03)
        XCTAssertLessThan(largestStep(in: paused + rest), toneStep * 2.5)
        try await until("its end is reported") { played == [1] }
    }

    func testSpeechGoesOnWhenTheOutputDeviceChanges() async throws {
        let player = player()
        player.play(sentence(0.5), id: 1)
        try await running()
        _ = try studio.render(0.2)
        let old = try XCTUnwrap(studio.engines.last)
        old.stop()  // what macOS does when headphones are plugged in
        NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: old)
        try await running(2)
        let rest = try studio.render(0.5)
        XCTAssertEqual(Double(rest.lastIndex { abs($0) > 0.1 } ?? 0) / 48_000, 0.3, accuracy: 0.03)
        try await until("its end is reported") { played == [1] }
    }

    /// A running engine keeps the Mac awake.
    func testTheEngineRestsAfterAnAnswer() async throws {
        let player = player()
        player.play(sentence(0.1), id: 1)
        try await running()
        _ = try studio.render(0.3)
        try await until("its end is reported") { played == [1] }
        XCTAssertEqual(studio.engines.last?.isRunning, true)
        try await Task.sleep(for: .seconds(3.2))
        XCTAssertEqual(studio.engines.last?.isRunning, false)
        player.play(sentence(0.1), id: 2)
        try await running(2)
    }

    func testAFailureToStartIsReported() async throws {
        let player = SpeechPlayer(sampleRate: 24_000) { throw SpeechEngineError.noOutput }
        var isReported = false
        player.onFailure = { _ in isReported = true }
        player.wake()
        try await until("it is reported") { isReported }
    }
}
