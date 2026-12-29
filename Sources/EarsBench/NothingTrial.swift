import Foundation
import WispCore
import WispEars

/// Sound in which nobody speaks. Nothing at all should be written.
struct NothingTrial {
    struct Sound: Sendable { let name: String, samples: [Float] }

    func run() async throws {
        let sounds = Self.sounds
        for hearing in try await ErrorTrial.hearings() {
            var wrong = 0
            for sound in sounds {
                let text = (try? await hearing.hear(sound.samples, isPaced: false, expecting: RareWords.expected(with: Sentences.names)))?.final ?? ""
                guard !text.isEmpty else { continue }
                wrong += 1
                print("\(hearing.name), \(sound.name): \"\(text)\"")
            }
            print("\(hearing.name): words in \(wrong) of \(sounds.count) sounds without a voice")
        }
    }

    static let sounds: [Sound] = [1, 2, 3, 5, 10].flatMap { seconds -> [Sound] in
        let count = Int(Double(seconds) * Recording.sampleRate), seed = UInt64(seconds)
        let room = Mix.room(count, seed: seed)
        return [
            Sound(name: "digital silence \(seconds) s", samples: [Float](repeating: 0, count: count)),
            Sound(name: "very quiet room \(seconds) s", samples: Mix.scaled(room, to: 0.0005)),
            Sound(name: "room \(seconds) s", samples: Mix.scaled(room, to: 0.004)),
            Sound(name: "loud fan \(seconds) s", samples: Mix.scaled(room, to: 0.05)),
            Sound(name: "breath \(seconds) s", samples: breath(count, seed: seed)),
            Sound(name: "keys \(seconds) s", samples: keys(count, seed: seed)),
            Sound(name: "music \(seconds) s", samples: music(count)),
            Sound(name: "hum \(seconds) s", samples: (0..<count).map { 0.02 * sin(2 * .pi * 120 * Float($0) / 16_000) }),
        ]
    }

    /// Noise that swells and fades, 0.8 seconds in and 1.2 out.
    static func breath(_ count: Int, seed: UInt64) -> [Float] {
        var dice = Dice(seed: seed)
        var last = Float(0)
        return (0..<count).map { index in
            let time = Float(index) / 16_000, phase = time.truncatingRemainder(dividingBy: 2)
            let swell = phase < 0.8 ? sin(.pi * phase / 0.8) : sin(.pi * (phase - 0.8) / 1.2) * 0.7
            last = 0.6 * last + 0.4 * dice.next()
            return last * swell * 0.05 + dice.next() * 0.0005
        }
    }

    /// Short clicks a few times a second.
    static func keys(_ count: Int, seed: UInt64) -> [Float] {
        var dice = Dice(seed: seed)
        var sound = (0..<count).map { _ in dice.next() * 0.0008 }
        var start = 1600
        while start + 800 < count {
            for index in 0..<800 { sound[start + index] += dice.next() * 0.25 * exp(-Float(index) / 90) }
            start += 2200 + Int((dice.next() + 1) * 1800)
        }
        return sound
    }

    /// Chords and a melody with a beat.
    static func music(_ count: Int) -> [Float] {
        let melody: [Float] = [440, 494, 523, 587, 659, 587, 523, 494], chords: [[Float]] = [[220, 277, 330], [196, 247, 294]]
        return (0..<count).map { index in
            let time = Float(index) / 16_000, beat = Int(time * 4), inBeat = time * 4 - Float(beat)
            let tone = { (frequency: Float) in sin(2 * .pi * frequency * time) + 0.4 * sin(4 * .pi * frequency * time) }
            let chord = chords[beat / 8 % 2].reduce(Float(0)) { $0 + tone($1) }
            return 0.03 * chord + 0.08 * tone(melody[beat % 8]) * exp(-3 * inBeat)
        }
    }
}
