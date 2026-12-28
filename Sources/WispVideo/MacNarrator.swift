import AVFoundation
import os
import WispVisuals

/// Reads an answer with a voice of macOS, into memory. Nothing can be heard.
public enum MacNarrator {
    /// The macOS voice hardly pauses between two utterances.
    private static let pause = 0.3
    /// A synthesizer can fall silent without saying so.
    private static let longestWait: Duration = .seconds(30)

    /// `voice` is an identifier of an `AVSpeechSynthesisVoice`. Nil is the voice of the system.
    public static func reading(_ sentences: [String], voice: String? = nil, rate: Float = AVSpeechUtteranceDefaultSpeechRate) -> Narration.Source {
        {
            var (read, sampleRate): ([Narration.Sentence], Double) = ([], 0)
            for text in sentences where VoicePlace.start.after(text) > .start {
                try Task.checkCancellation()
                let spoken = try await spoken(text, voice: voice, rate: rate)
                guard sampleRate == 0 || sampleRate == spoken.sampleRate else { throw SaveProblem.noVoice("It changed its sample rate.") }
                sampleRate = spoken.sampleRate
                let silence = [Float](repeating: 0, count: Int(pause * sampleRate))
                read.append(try Narration.Sentence(text, samples: spoken.samples + silence, sampleRate: sampleRate))
            }
            return Narration(sampleRate: max(sampleRate, 1), read)
        }
    }

    private static func spoken(_ text: String, voice: String?, rate: Float) async throws -> SpokenSound {
        try await withThrowingTaskGroup(of: SpokenSound.self) { group in
            group.addTask { try await SpeechRecorder().record(text, voice: voice, rate: rate) }
            group.addTask {
                try await Task.sleep(for: longestWait)
                throw SaveProblem.noVoice("It did not answer.")
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw SaveProblem.noVoice("It did not answer.") }
            return first
        }
    }
}

/// What a synthesizer said, so far.
private struct SpokenSound: Sendable {
    var sampleRate: Double = 0
    var samples: [Float] = []
}

/// One sentence of one synthesizer, which has to live until the last sample is there.
private final class SpeechRecorder: @unchecked Sendable {
    private struct State {
        var sound = SpokenSound()
        var waiting: CheckedContinuation<SpokenSound, Error>?
    }

    private let synthesizer = AVSpeechSynthesizer()
    private let state = OSAllocatedUnfairLock(initialState: State())

    func record(_ text: String, voice: String?, rate: Float) async throws -> SpokenSound {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                state.withLock { $0.waiting = continuation }
                guard !Task.isCancelled else { return end(with: .failure(CancellationError())) }
                let utterance = AVSpeechUtterance(string: text)
                utterance.voice = voice.flatMap(AVSpeechSynthesisVoice.init(identifier:))
                utterance.rate = rate
                synthesizer.write(utterance) { [self] in take($0) }
            }
        } onCancel: {
            end(with: .failure(CancellationError()))
            synthesizer.stopSpeaking(at: .immediate)
        }
    }

    private func take(_ buffer: AVAudioBuffer) {
        guard let buffer = buffer as? AVAudioPCMBuffer, buffer.frameLength > 0 else {
            return end(with: state.withLock { $0.sound.samples.isEmpty ? .failure(SaveProblem.noVoice("It said nothing.")) : .success($0.sound) })
        }
        guard let samples = Self.samples(of: buffer) else { return end(with: .failure(SaveProblem.noVoice("Its sound cannot be read."))) }
        let rate = buffer.format.sampleRate
        state.withLock { state in
            state.sound.sampleRate = rate
            state.sound.samples += samples
        }
    }

    /// Only the first end counts.
    private func end(with result: Result<SpokenSound, Error>) {
        let waiting = state.withLock { state in
            defer { state.waiting = nil }
            return state.waiting
        }
        waiting?.resume(with: result)
    }

    /// The first channel as plain numbers, whatever the voice writes.
    private static func samples(of buffer: AVAudioPCMBuffer) -> [Float]? {
        let count = AVAudioFrameCount(buffer.frameLength)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: buffer.format.sampleRate, channels: 1),
              let converter = AVAudioConverter(from: buffer.format, to: format), let plain = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count),
              (try? converter.convert(to: plain, from: buffer)) != nil, let data = plain.floatChannelData?[0] else { return nil }
        return Array(UnsafeBufferPointer(start: data, count: Int(plain.frameLength)))
    }
}
