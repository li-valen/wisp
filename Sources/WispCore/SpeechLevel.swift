/// Makes the natural voice about as loud as the voices of macOS. Kokoro speaks 10 dB more quietly, which is hard to hear next
/// to other sound, and would jump when the macOS voice takes over.
///
/// Every sentence is raised by the same amount, and only its peaks by less, smoothly, so that nothing is cut off.
public enum SpeechLevel {
    /// 9 dB.
    private static let gain: Float = 2.8
    /// 1 dB below the most that a device can play.
    private static let ceiling: Float = 0.89
    private static let blockLength = 0.005
    /// After a peak the gain comes back this much with each block.
    private static let recovery: Float = 1.06

    public static func raised(_ samples: [Float], sampleRate: Double) -> [Float] {
        let length = max(1, Int(blockLength * sampleRate))
        let allowed = stride(from: 0, to: samples.count, by: length).map { start -> Float in
            let peak = samples[start..<min(start + length, samples.count)].reduce(0) { max($0, abs($1)) }
            return peak * gain > ceiling ? ceiling / peak : gain
        }
        let edges = gainsAtEdges(of: allowed)
        return samples.enumerated().map { index, sample in
            let (block, offset) = index.quotientAndRemainder(dividingBy: length)
            let share = Float(offset) / Float(length)
            return sample * (edges[block] * (1 - share) + edges[block + 1] * share)
        }
    }

    /// Each edge allows what both blocks beside it do. So the gain is down before a peak starts, and never too high in between.
    private static func gainsAtEdges(of allowed: [Float]) -> [Float] {
        guard let first = allowed.first, let last = allowed.last else { return [] }
        let limits = zip([first] + allowed, allowed + [last]).map { min($0, $1) }
        return limits.reduce(into: []) { edges, limit in edges.append(min(limit, (edges.last ?? limit) * recovery)) }
    }
}
