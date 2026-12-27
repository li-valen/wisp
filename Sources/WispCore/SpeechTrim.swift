/// Cuts the silence off a spoken sentence and ends it with a pause of a chosen length, so that sentences that were made one
/// by one sound like one person talking. Both ends fade to zero, which is why they never click.
public enum SpeechTrim {
    /// Quieter than this is silence (-54 dBFS). Soft first sounds such as "f" and "h" are louder.
    private static let silence: Float = 0.002
    /// Kept around the voice, so that no soft start or end is lost. The one before it delays the first sound.
    private static let marginBefore = 0.008
    private static let marginAfter = 0.02
    private static let fade = 0.005

    /// How long to wait after a piece of text before the next one starts, in seconds.
    public static func pause(after text: String) -> Double {
        let closers: Set<Character> = ["\"", "'", ")", "\u{201D}", "\u{2019}"]
        switch text.reversed().first(where: { !$0.isWhitespace && !closers.contains($0) }) {
        case ".", "!", "?", "\u{2026}": return 0.38
        case ",", ";", ":", "\u{2014}", "\u{2013}": return 0.16
        default: return 0.12
        }
    }

    /// Returns nothing when there is no voice in `samples`.
    public static func trimmed(_ samples: [Float], sampleRate: Double, pause: Double) -> [Float] {
        guard let first = samples.firstIndex(where: { abs($0) > silence }),
              let last = samples.lastIndex(where: { abs($0) > silence }) else { return [] }
        let start = max(0, first - Int(marginBefore * sampleRate))
        let end = min(samples.count, last + 1 + Int(max(marginAfter, pause) * sampleRate))
        let voice = faded(Array(samples[start..<end]), over: Int(fade * sampleRate))
        let missing = max(0, last + 1 + Int(pause * sampleRate) - end)
        return voice + [Float](repeating: 0, count: missing)
    }

    private static func faded(_ samples: [Float], over length: Int) -> [Float] {
        let length = min(length, samples.count / 2)
        guard length > 0 else { return samples }
        return samples.enumerated().map { index, sample in
            sample * min(1, Float(min(index, samples.count - 1 - index)) / Float(length))
        }
    }
}
