import AVFoundation
import WispEars
import XCTest
@testable import Wisp

/// The real model, where this Mac has it already. `WISP_REAL_EARS=1 swift test --filter RealEarsTests` runs them. They fetch nothing and play nothing.
@MainActor
final class RealEarsTests: XCTestCase {
    /// Nothing may be missing, so this is never asked.
    private struct NoSource: VoiceDownloading {
        func download(_ file: VoiceFile, to target: URL, onBytes: @escaping @Sendable (Int) -> Void) async throws { throw VoiceFileError.badReply(0) }
    }

    private func model() throws -> EarModel {
        guard ProcessInfo.processInfo.environment["WISP_REAL_EARS"] != nil else { throw XCTSkip("Needs the model: set WISP_REAL_EARS") }
        let parts = EarModelParts.standard()
        return EarModel(parts: EarModelParts(
            store: parts.store, loadGuard: parts.loadGuard, modelFolder: parts.modelFolder, problem: parts.problem, makeSource: { _ in NoSource() }, load: parts.load
        ))
    }

    /// Says it into memory with the voice of macOS.
    private func spoken(_ text: String) async throws -> [AVAudioPCMBuffer] {
        let synthesizer = AVSpeechSynthesizer()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        var buffers: [AVAudioPCMBuffer] = []
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            var isOver = false
            synthesizer.write(utterance) { buffer in
                guard let buffer = buffer as? AVAudioPCMBuffer, buffer.frameLength > 0 else {
                    if !isOver { (isOver, _) = (true, done.resume()) }
                    return
                }
                buffers.append(buffer)
            }
        }
        return buffers
    }

    func testTheFilesOnThisMacAreTheRightOnesAndItHears() async throws {
        let model = try model()
        model.want(true)
        model.getReady()
        for _ in 0..<600 where !model.canHear {
            if case .failed(let reason) = model.status { return XCTFail(reason) }
            try await Task.sleep(for: .milliseconds(200))
        }
        XCTAssertTrue(model.canHear)

        var texts: [Heard] = []
        let hold = OwnRecognition(model: model, language: "en", expecting: ["Wisp"], onHeard: { texts += [$0] }, makeMac: { nil })
        let feed = MicrophoneFeed(
            format: hold.format, pick: MicrophonePick(chosen: nil, microphones: EarParts.nothing.microphones), makeSource: { EngineSource() },
            onAudio: { _ in }, onSound: { _ in }, onLive: { _ in }
        )
        var converter: AVAudioConverter?
        for buffer in try await spoken("Hey Wisp, where do I change the font size?") { hold.append(try feed.convert(buffer, levels: [1], with: &converter)) }
        hold.endAudio()
        for _ in 0..<100 where texts.last?.isFinal != true { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(texts.last?.text, "Hey Wisp, where do I change the font size?")
        model.turnOff()
    }
}
