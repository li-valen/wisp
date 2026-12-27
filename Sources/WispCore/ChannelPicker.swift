/// Chooses which input of an audio interface carries the voice, because the microphone may be plugged into any of them.
public enum ChannelPicker {
    /// About -50 decibels. Below this, a channel is only noise and says nothing about where the microphone is.
    private static let audible: Float = 0.003
    /// About 12 decibels. Switching takes a clear difference, so two similar microphones do not take turns.
    private static let clearlyLouder: Float = 4

    /// `levels` holds the loudness of each channel as a root mean square. Returns the current channel unless another one is
    /// clearly louder.
    public static func pick(from levels: [Float], current: Int) -> Int {
        guard levels.indices.contains(current) else { return 0 }
        guard let loudest = levels.indices.max(by: { levels[$0] < levels[$1] }), levels[loudest] > audible,
              levels[loudest] > levels[current] * clearlyLouder else { return current }
        return loudest
    }
}
