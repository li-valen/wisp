import AVFoundation
import WispEars

/// One hold, heard with Wisp's own model. The sound stays in memory, and is gone as soon as the final text is there.
final class OwnRecognition: Recognition, @unchecked Sendable {
    /// The next text comes after 0.2 seconds and a reading. macOS tells every word as it comes, and who listens for a last word gives it 0.2.
    static let step: Duration = .milliseconds(100)

    let format: AVAudioFormat
    var isOnDevice: Bool { true }
    var isQuickInTheEnd: Bool { true }

    private let live: LiveReader
    private let sound: SoundSoFar

    /// - Parameter makeMac: What macOS hears with, in case the model fails. It gets the same sound then, so that nobody has to say it twice.
    @MainActor
    init(
        model: EarModel, language: String, expecting words: [String], onHeard: @escaping @MainActor (Heard) -> Void,
        makeMac: @escaping @MainActor () throws -> (any Recognition)?
    ) {
        format = Self.format
        let loading = model.borrow()
        let rescue = Rescue()
        live = LiveReader(in: language, expecting: words, with: { try await loading.value }, onNews: { [weak model] result in
            switch result {
            case .success(let news): onHeard(Heard(text: news.text, isFinal: news.isFinal, isAll: true, isSettled: news.isSettled))
            case .failure(let error):
                model?.gaveUp()
                do { try rescue.begin(with: makeMac) } catch let other { onHeard(Heard(error: other is DictationError ? other : error)) }
            }
        })
        sound = live.sound
        rescue.sound = sound
        self.rescue = rescue
    }

    private let rescue: Rescue

    /// From the audio thread.
    func append(_ buffer: AVAudioPCMBuffer) { sound.append(buffer) }

    /// `Dictation` calls both on the main thread.
    func endAudio() { MainActor.assumeIsolated { live.end() } }
    func cancel() {
        MainActor.assumeIsolated {
            live.cancel()
            rescue.cancel()
        }
    }

    private static let format: AVAudioFormat = {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: Parakeet.sampleRate, channels: 1) else { preconditionFailure("16 kHz is a format") }
        return format
    }()
}

/// Hands a finished recording to macOS.
@MainActor
private final class Rescue {
    struct Nobody: Error {}

    var sound: SoundSoFar?
    private var mac: (any Recognition)?

    nonisolated init() {}

    func begin(with makeMac: @MainActor () throws -> (any Recognition)?) throws {
        guard let sound, let mac = try makeMac(), let recording = Self.buffer(of: sound.samples, for: mac.format) else { throw Nobody() }
        self.mac = mac
        mac.append(recording)
        mac.endAudio()
    }

    func cancel() { mac?.cancel() }

    private static func buffer(of samples: [Float], for format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard let own = AVAudioFormat(standardFormatWithSampleRate: Parakeet.sampleRate, channels: 1),
              let recording = AVAudioPCMBuffer(pcmFormat: own, frameCapacity: AVAudioFrameCount(max(samples.count, 1))) else { return nil }
        recording.frameLength = AVAudioFrameCount(samples.count)
        for (index, sample) in samples.enumerated() { recording.floatChannelData?[0][index] = sample }
        guard own != format else { return recording }
        let frames = Double(samples.count) * format.sampleRate / own.sampleRate + 64
        guard let converter = AVAudioConverter(from: own, to: format), let converted = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: .init(frames)) else {
            return nil
        }
        var isConsumed = false
        converter.convert(to: converted, error: nil) { _, status in
            status.pointee = isConsumed ? .endOfStream : .haveData
            defer { isConsumed = true }
            return isConsumed ? nil : recording
        }
        return converted
    }
}
