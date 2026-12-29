import Foundation

/// What a recording can suffer from. Always the same for the same recording, so that two runs can be compared.
enum Condition: String, CaseIterable, Sendable {
    case clean, noise, babble, quiet, whisper, begun, cutOff, pauses

    private static let cut = 0.15

    /// - Parameter others: Other people who talk at the same time.
    func applied(to sound: [Float], seed: UInt64, others: [[Float]]) -> [Float] {
        switch self {
        case .clean: return sound
        case .noise: return Mix.adding(Mix.room(sound.count, seed: seed), to: sound, decibelsBelow: 10)
        case .babble:
            let voices = (0..<3).map { others[(Int(seed) &* 7 &+ $0 &* 13) % others.count] }
            let crowd = sound.indices.map { index in voices.reduce(Float(0)) { $0 + $1[index % $1.count] } }
            return Mix.adding(crowd, to: sound, decibelsBelow: 10)
        // A voice from across the room, with the noise of the microphone itself.
        case .quiet: return Mix.adding(Mix.room(sound.count, seed: seed), to: Mix.scaled(sound, to: 0.003), decibelsBelow: 15)
        // The keys went down or up in the middle of a word.
        case .begun: return Array(sound.dropFirst(Mix.voice(in: sound).lowerBound + Int(Self.cut * Recording.sampleRate)))
        case .cutOff: return Array(sound.prefix(Mix.voice(in: sound).upperBound - Int(Self.cut * Recording.sampleRate)))
        // They think first, and hold the keys for a while after the last word.
        case .pauses:
            let room = Mix.scaled(Mix.room(Int(4.5 * Recording.sampleRate), seed: seed), to: 0.001), before = Int(1.5 * Recording.sampleRate)
            return room.prefix(before) + sound + room.dropFirst(before)
        case .whisper: return Mix.adding(Mix.room(sound.count, seed: seed), to: Mix.whispered(sound, seed: seed), decibelsBelow: 20)
        }
    }
}

/// Plain sums over sound.
enum Mix {
    static func loudness(_ sound: [Float]) -> Float { sound.isEmpty ? 0 : (sound.reduce(0) { $0 + $1 * $1 } / Float(sound.count)).squareRoot() }

    /// From the first loud sample to the last one.
    static func voice(in sound: [Float]) -> Range<Int> {
        let threshold = (sound.map(abs).max() ?? 0) * 0.05
        guard let first = sound.firstIndex(where: { abs($0) > threshold }), let last = sound.lastIndex(where: { abs($0) > threshold }) else { return 0..<sound.count }
        return first..<last + 1
    }

    static func scaled(_ sound: [Float], to loudness: Float) -> [Float] {
        let now = Self.loudness(sound)
        return now > 0 ? sound.map { $0 * loudness / now } : sound
    }

    static func adding(_ noise: [Float], to sound: [Float], decibelsBelow: Float) -> [Float] {
        let fitting = scaled(noise, to: loudness(sound) * pow(10, -decibelsBelow / 20))
        return zip(sound, fitting).map { max(-1, min(1, $0 + $1)) }
    }

    /// Like a fan: more low tones than high ones.
    static func room(_ count: Int, seed: UInt64) -> [Float] {
        var dice = Dice(seed: seed)
        var (low, lower) = (Float(0), Float(0))
        return (0..<count).map { _ in
            let white = dice.next()
            low = 0.95 * low + 0.05 * white
            lower = 0.99 * lower + 0.01 * white
            return white * 0.1 + low + lower * 2
        }
    }

    /// The voice without its tone: noise that is as loud as the voice is in each of a few bands. Rough, but like a whisper it has no pitch.
    static func whispered(_ sound: [Float], seed: UInt64) -> [Float] {
        var dice = Dice(seed: seed)
        let noise = (0..<sound.count).map { _ in dice.next() }
        let edges: [Float] = [200, 400, 650, 950, 1300, 1700, 2200, 2800, 3500, 4400, 5600, 7200]
        return edges.dropLast().indices.reduce([Float](repeating: 0, count: sound.count)) { sum, band in
            let voice = passing(sound, from: edges[band], to: edges[band + 1]), breath = passing(noise, from: edges[band], to: edges[band + 1])
            var (level, floor) = (Float(0), Float(1e-6))
            return sum.indices.map { index in
                level += (abs(voice[index]) - level) * 0.01
                floor += (abs(breath[index]) - floor) * 0.01
                // A whisper has little below 500 Hz.
                return sum[index] + breath[index] * level / max(floor, 1e-6) * (edges[band] < 600 ? 0.2 : 1)
            }
        }
    }

    private static func passing(_ sound: [Float], from low: Float, to high: Float) -> [Float] {
        let center = (low * high).squareRoot(), width = center / (high - low)
        let angle = 2 * Float.pi * center / Float(Recording.sampleRate), alpha = sin(angle) / (2 * width)
        let scale = 1 + alpha
        let (b0, a1, a2) = (alpha / scale, -2 * cos(angle) / scale, (1 - alpha) / scale)
        var (x1, x2, y1, y2) = (Float(0), Float(0), Float(0), Float(0))
        return sound.map { x in
            let y = b0 * (x - x2) - a1 * y1 - a2 * y2
            (x2, x1, y2, y1) = (x1, x, y1, y)
            return y
        }
    }
}

/// Numbers that look random and are the same every time.
struct Dice {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 | 1 }

    /// From -1 to 1.
    mutating func next() -> Float {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return Float(Int64(bitPattern: state) >> 40) / Float(1 << 23)
    }
}
