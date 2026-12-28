import AVFoundation

/// The voice of a film, from its first frame to its last, handed to the encoder piece by piece.
final class FilmSound {
    private static let sampleRate = 48_000
    private static let bitRate = 128_000
    /// Seconds in one piece.
    private static let piece = 0.25

    let input: AVAssetWriterInput
    var isDone: Bool { passed >= samples.count }

    private let samples: [Float]
    private let sampleRate: Double
    private let format: CMAudioFormatDescription
    private var passed = 0

    /// Silence comes before and after the voice, so that the sound is as long as the film.
    init(_ narration: Narration, lead: Double, seconds: Double) throws {
        sampleRate = narration.sampleRate
        let before = [Float](repeating: 0, count: Int(lead * sampleRate))
        let after = max(0, Int(seconds * sampleRate) - before.count - narration.samples.count)
        samples = before + narration.samples + [Float](repeating: 0, count: after)
        input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: Self.sampleRate, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: Self.bitRate,
        ])
        input.expectsMediaDataInRealTime = false
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: true) else {
            throw SaveProblem.noVoice("Its sound cannot be read.")
        }
        self.format = format.formatDescription
    }

    /// Hands over one more piece if the encoder takes it, and ends the track after the last one. False when there is nothing to do.
    func feed() throws -> Bool {
        guard !isDone, input.isReadyForMoreMediaData else { return false }
        let part = samples[passed ..< min(samples.count, passed + max(1, Int(Self.piece * sampleRate)))]
        let block = try CMBlockBuffer(length: part.count * MemoryLayout<Float>.size)
        try part.withUnsafeBytes { try block.replaceDataBytes(with: $0) }
        let time = CMTime(value: CMTimeValue(passed), timescale: CMTimeScale(sampleRate))
        let buffer = try CMSampleBuffer(dataBuffer: block, formatDescription: format, numSamples: part.count, presentationTimeStamp: time, packetDescriptions: [])
        guard input.append(buffer) else { throw SaveProblem.noVoice("It could not be written.") }
        passed += part.count
        // Or the encoder would wait for more of it and take no more pictures.
        if isDone { input.markAsFinished() }
        return true
    }
}
