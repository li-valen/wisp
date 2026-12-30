import Foundation
import os

/// The last seconds of what the loudspeaker has played, and when. The thread of the loudspeaker writes, and that of the microphone reads: neither waits for
/// longer than it takes to copy a moment of sound.
public final class PlayedSound: Sendable {
    public typealias Instant = ContinuousClock.Instant

    private struct State {
        var samples: [Float]
        /// How many samples there have been in all, and when the last of them was heard.
        var count = 0, until: Instant?
        /// Up to here nothing but silence was written, so there is nothing to look for.
        var lastSound = -1
    }

    private static let memory = 4.0
    /// Clocks that differ by more than this belong to another start of the loudspeaker.
    private static let longestSlip = 0.03
    /// So much of a difference is made up for with each piece. More would let the sound tremble.
    private static let correction = 0.004
    /// On each side of a sample, for reading between two of them.
    private static let reach = 8

    public let sampleRate: Double
    private let state: OSAllocatedUnfairLock<State>

    public init(sampleRate: Double) {
        self.sampleRate = sampleRate
        state = OSAllocatedUnfairLock(initialState: State(samples: [Float](repeating: 0, count: Int(sampleRate * Self.memory))))
    }

    /// - Parameter start: When the first of them is heard.
    public func play(_ samples: UnsafeBufferPointer<Float>, at start: Instant) {
        guard !samples.isEmpty else { return }
        let length = Double(samples.count) / sampleRate
        state.withLockUnchecked { state in
            var gap = 0
            if let until = state.until {
                let slip = until.duration(to: start) / .seconds(1)
                // A small one is only the clock, and is made up for bit by bit.
                if abs(slip) > Self.longestSlip { gap = max(0, Int(min(slip, Self.memory) * sampleRate)) }
                state.until = gap > 0 || slip < -Self.longestSlip ? start + .seconds(length) : until + .seconds(length + slip * Self.correction)
            } else { state.until = start + .seconds(length) }
            for _ in 0..<gap { Self.write(0, to: &state) }
            for sample in samples { Self.write(sample, to: &state) }
        }
    }

    private static func write(_ sample: Float, to state: inout State) {
        state.samples[state.count % state.samples.count] = sample
        if sample != 0 { state.lastSound = state.count }
        state.count += 1
    }

    /// Whether anything but silence was played lately. If Wisp talks and this says no, nobody knows what is heard of it.
    var hasSound: Bool { state.withLock { $0.lastSound >= 0 && $0.lastSound > $0.count - $0.samples.count } }

    /// Where in all of the sound this moment is. Nil if nothing was played.
    func place(at time: Instant) -> Double? {
        state.withLock { state in state.until.map { Double(state.count) - time.duration(to: $0) / .seconds(1) * sampleRate } }
    }

    /// The sound from a place on, at another rate. What was not played, or is forgotten, is silence.
    func sound(from place: Double, count: Int, sampleRate rate: Double) -> [Float] {
        let step = sampleRate / rate, reach = Self.reach
        return state.withLock { state in
            let (first, last) = (Int(place) - reach, Int(place + Double(count) * step) + reach)
            guard last >= state.count - state.samples.count, first <= state.lastSound else { return [Float](repeating: 0, count: count) }
            return (0..<count).map { index in
                let at = place + Double(index) * step, middle = Int(at.rounded(.down))
                return (middle - reach + 1 ... middle + reach).reduce(Float(0)) { sum, near in
                    guard near >= 0, near < state.count, near >= state.count - state.samples.count else { return sum }
                    return sum + state.samples[near % state.samples.count] * Self.weight(at - Double(near), step: step)
                }
            }
        }
    }

    /// Lets nothing pass that the lower rate cannot hold.
    private static func weight(_ distance: Double, step: Double) -> Float {
        let cut = min(1, 0.95 / step), x = Double.pi * distance * cut, edge = distance / Double(reach)
        guard abs(edge) < 1 else { return 0 }
        return Float((abs(x) < 1e-9 ? 1 : sin(x) / x) * cut * (0.5 + 0.5 * cos(.pi * edge)))
    }
}
