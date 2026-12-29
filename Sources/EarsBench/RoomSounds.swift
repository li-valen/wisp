import Foundation

/// What a room sounds like when nobody talks to Wisp. Made up, and the same every time.
enum RoomSounds {
    static let names = ["white", "pink", "brown", "hum", "fan", "breathing", "cloth", "traffic", "keys", "night"]

    /// - Parameter decibels: How loud it is, below full scale. A quiet bedroom is at some -65 on the microphone of a MacBook, and an office at -45.
    static func make(_ name: String, seconds: Double, decibels: Float, seed: UInt64) -> [Float] {
        let count = Int(seconds * Recording.sampleRate)
        return Mix.scaled(raw(name, count, seed), to: pow(10, decibels / 20))
    }

    private static func raw(_ name: String, _ count: Int, _ seed: UInt64) -> [Float] {
        var dice = Dice(seed: seed)
        switch name {
        case "white": return (0..<count).map { _ in dice.next() }
        case "pink": return pink(count, seed)
        case "brown": return brown(count, seed)
        case "hum": return hum(count).map { $0 + 0.02 * dice.next() }
        case "breathing": return NothingTrial.breath(count, seed: seed)
        case "cloth": return cloth(count, seed)
        case "traffic": return traffic(count, seed)
        case "keys": return NothingTrial.keys(count, seed: seed)
        case "night": return night(count, seed)
        default: return Mix.room(count, seed: seed)
        }
    }

    private static func pink(_ count: Int, _ seed: UInt64) -> [Float] {
        var dice = Dice(seed: seed), rows = [Float](repeating: 0, count: 3)
        return (0..<count).map { _ in
            let white = dice.next()
            rows[0] = 0.99765 * rows[0] + white * 0.0990460
            rows[1] = 0.96300 * rows[1] + white * 0.2965164
            rows[2] = 0.57000 * rows[2] + white * 1.0526913
            return rows.reduce(0, +) + white * 0.1848
        }
    }

    private static func brown(_ count: Int, _ seed: UInt64) -> [Float] {
        var dice = Dice(seed: seed), last = Float(0)
        return (0..<count).map { _ in
            last = 0.998 * last + 0.02 * dice.next()
            return last
        }
    }

    /// The mains and what sounds along with it.
    private static func hum(_ count: Int) -> [Float] {
        (0..<count).map { index in
            let time = Float(index) / 16_000
            return [(Float(60), Float(1)), (120, 0.7), (180, 0.35), (240, 0.25), (360, 0.12), (600, 0.05)].reduce(Float(0)) { $0 + $1.1 * sin(2 * .pi * $1.0 * time) }
        }
    }

    /// Somebody turns over: rustling for half a second to two, and then nothing for a while.
    private static func cloth(_ count: Int, _ seed: UInt64) -> [Float] {
        var dice = Dice(seed: seed), sound = Mix.scaled(pink(count, seed &+ 1), to: 0.01), start = 8_000, before = Float(0)
        while start < count {
            let length = 8_000 + Int((dice.next() + 1) * 12_000)
            var level = Float(0), aim = Float(0)
            for index in 0..<min(length, count - start) {
                if index % 900 == 0 { aim = max(0, dice.next()) }
                level += (aim - level) * 0.004
                let white = dice.next(), high = white - before
                before = white
                sound[start + index] += high * level * sin(.pi * Float(index) / Float(length))
            }
            start += length + 16_000 + Int((dice.next() + 1) * 32_000)
        }
        return sound
    }

    /// Cars that come and go, behind a window.
    private static func traffic(_ count: Int, _ seed: UInt64) -> [Float] {
        let low = Mix.scaled(brown(count, seed), to: 1), hiss = Mix.scaled(pink(count, seed &+ 7), to: 0.15)
        return (0..<count).map { index in
            let time = Float(index) / 16_000, pass = pow(max(0, sin(2 * .pi * time / 9 + Float(seed % 7))), 3)
            return (low[index] + hiss[index]) * (0.25 + pass)
        }
    }

    /// A bedroom: the air, somebody who sleeps, a blanket, and now and then a creak.
    private static func night(_ count: Int, _ seed: UInt64) -> [Float] {
        var dice = Dice(seed: seed &+ 3)
        let air = Mix.scaled(pink(count, seed), to: 0.3), breath = Mix.scaled(NothingTrial.breath(count, seed: seed), to: 1), blanket = Mix.scaled(cloth(count, seed &+ 5), to: 0.7)
        var sound = (0..<count).map { air[$0] + breath[$0] + blanket[$0] }, start = 24_000
        while start + 6_000 < count {
            let pitch = 180 + 160 * (dice.next() + 1)
            for index in 0..<6_000 {
                let time = Float(index) / 16_000
                sound[start + index] += 3 * sin(2 * .pi * pitch * (1 + time) * time) * exp(-time * 14)
            }
            start += 40_000 + Int((dice.next() + 1) * 40_000)
        }
        return sound
    }
}
