import Foundation

/// How loud a sound is where voices are. The mains, a ventilation and traffic behind a window are loud below that, go up and down, and say nothing.
public struct VoiceBand: Equatable, Sendable {
    /// Below the second tone of the deepest voice.
    private static let lowest = 200.0

    private struct Memory: Equatable { var (x1, x2, y1, y2) = (0.0, 0.0, 0.0, 0.0) }

    private let (b0, b1, a1, a2): (Double, Double, Double, Double)
    /// Of each channel.
    private var channels: [Memory] = []

    public init(sampleRate: Double) {
        // The usual filter of second order that lets high tones pass.
        let angle = 2 * Double.pi * min(Self.lowest, sampleRate / 4) / sampleRate, alpha = sin(angle) / 2.squareRoot(), scale = 1 + alpha
        (b0, b1, a1, a2) = ((1 + cos(angle)) / 2 / scale, -(1 + cos(angle)) / scale, -2 * cos(angle) / scale, (1 - alpha) / scale)
    }

    /// The loudest channel, in decibels below full scale. Goes on where the last piece ended.
    public mutating func decibels(of sound: [UnsafeBufferPointer<Float>]) -> Double {
        while channels.count < sound.count { channels.append(Memory()) }
        let loudness = sound.enumerated().map { index, samples in
            var (memory, sum) = (channels[index], 0.0)
            for sample in samples {
                let x = Double(sample), y = b0 * x + b1 * memory.x1 + b0 * memory.x2 - a1 * memory.y1 - a2 * memory.y2
                (memory.x2, memory.x1, memory.y2, memory.y1) = (memory.x1, x, memory.y1, y)
                sum += y * y
            }
            channels[index] = memory
            return samples.isEmpty ? 0 : (sum / Double(samples.count)).squareRoot()
        }
        return 20 * log10(max(loudness.max() ?? 0, .leastNormalMagnitude))
    }
}
