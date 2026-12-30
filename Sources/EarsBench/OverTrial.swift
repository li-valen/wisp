import Foundation
import WispCore
import WispEars

/// Talking over Wisp, without a loudspeaker or a microphone: its voice goes through a made-up room into the sound of a person. How often Wisp falls silent although
/// nobody talks, how soon it does if somebody does, and what is understood of them then.
struct OverTrial {
    /// A room, and how loud Wisp is at the microphone against a person.
    struct Setting {
        let name: String, echo: Double, seconds: Float, delay: Double, drift: Double
        var bends: Float = 0

        static let all = [
            Setting(name: "headphones", echo: -45, seconds: 0.05, delay: 0.02, drift: 0),
            Setting(name: "speakers, soft", echo: -10, seconds: 0.25, delay: 0.02, drift: 20e-6),
            Setting(name: "speakers, usual", echo: 0, seconds: 0.25, delay: 0.03, drift: 20e-6, bends: 0.3),
            Setting(name: "speakers, usual, bare room", echo: 0, seconds: 0.6, delay: 0.03, drift: 50e-6, bends: 0.3),
            Setting(name: "speakers, loud", echo: 10, seconds: 0.3, delay: 0.03, drift: 50e-6, bends: 0.8),
            Setting(name: "wireless speaker", echo: 0, seconds: 0.25, delay: 0.35, drift: 100e-6, bends: 0.3),
        ]
    }

    private static let person: Float = -26, room: Float = -58, rate = Recording.sampleRate, piece = 1_600
    /// From the word to fall silent until nothing more comes out of the loudspeaker.
    private static let silent = 0.06, kept = 0.9

    let folder: URL

    func run(reads: Bool, only: String? = nil) async throws {
        let all = try Recording.all(in: folder, sentences: Sentences.all)
        let wisp = all.filter { RecordingMaker.kokoroVoices.contains($0.voice) }, people = all.filter { !RecordingMaker.kokoroVoices.contains($0.voice) && !$0.sentence.isCommand || $0.voice == "samantha" }
        let reader = reads ? try await Places.reader() : nil
        for setting in Setting.all where only.map(setting.name.contains) ?? true {
            print(Self.alone(wisp, setting))
            if ProcessInfo.processInfo.environment["WISP_EARS_ALONE"] == nil { print(try await Self.together(wisp, people, setting, reader)) }
        }
    }

    // MARK: - Nobody talks

    private static func alone(_ wisp: [Recording], _ setting: Setting) -> String {
        var (mistakes, minutes, left) = (0, 0.0, [Double]())
        for first in stride(from: 0, to: wisp.count, by: 6) {
            let speech = answer(wisp[first ..< min(first + 6, wisp.count)].map(\.sound), seed: first), scene = Scene(speech, setting, seed: first), filter = OwnVoiceFilter(scene.played)
            var before = Float(0), after = Float(0)
            for index in 0 ..< speech.count / piece {
                let sound = scene.piece(index), heard = filter.hear(sound, until: scene.time(index + 1))
                if index > speech.count / piece / 2 { (before, after) = (before + sound.reduce(0) { $0 + $1 * $1 }, after + heard.samples.reduce(0) { $0 + $1 * $1 }) }
                if heard.begunBefore != nil {
                    mistakes += 1
                    filter.wasMistaken()
                }
            }
            minutes += Double(speech.count) / rate / 60
            left.append(10 * log10(Double(before / max(after, 1e-12))))
        }
        return String(format: "%@: nobody talks, %.1f min: silent %d times. Echo %.0f dB softer in the median, %.0f at least", setting.name, minutes, mistakes, left.sorted()[left.count / 2], left.min() ?? 0)
    }

    // MARK: - Somebody does

    private static func together(_ wisp: [Recording], _ people: [Recording], _ setting: Setting, _ reader: (any SpeechReading)?) async throws -> String {
        var (delays, lost, words, wrong, own, lines) = ([Double](), 0, 0, 0, 0, [String]())
        for (index, person) in people.enumerated() {
            let speech = answer((0 ..< 5).map { wisp[(index * 5 + $0) % wisp.count].sound }, seed: index), start = Int((5 + Double(index % 7) * 0.4) * rate)
            let voiced = Mix.voice(in: person.sound), voice = Mix.scaled(person.sound, to: pow(10, Self.person / 20) * Mix.loudness(person.sound) / Mix.loudness(Array(person.sound[voiced])))
            let scene = Scene(speech, setting, seed: index, person: voice, from: start), filter = OwnVoiceFilter(scene.played)
            let end = min((start + voice.count) / piece + 12, speech.count / piece)
            var cleaned: [Float] = [], begin: Int?
            for number in 0 ..< end {
                let heard = filter.hear(scene.piece(number), until: scene.time(number + 1))
                cleaned += heard.samples
                guard begin == nil, let ago = heard.begunBefore else { continue }
                guard number * piece > start else { filter.wasMistaken(); continue }
                begin = max(0, cleaned.count - Int((ago / .seconds(1) + kept) * rate))
                scene.silence(after: Double((number + 1) * piece) / rate + silent)
                delays.append(Double((number + 1) * piece - start - voiced.lowerBound) / rate)
                if delays.last ?? 0 > 0.7 { lines.append("  late: \(person.sentence.written) \(delays.last ?? 0)") }
            }
            guard let begin else { lost += 1; lines.append("  not heard: \(person.sentence.written), \(start / piece) to \(end) of \(speech.count / piece)"); continue }
            guard let reader else { continue }
            let text = try await reader.read(Array(cleaned[begin...]), in: "en", expecting: []).text
            let (right, heard) = (Self.words(person.sentence.written), Self.words(text))
            words += right.count
            let errors = Self.distance(right, heard)
            wrong += errors
            own += heard.count > right.count + 1 ? 1 : 0
            if errors > 0 { lines.append("  \(person.sentence.written) -> \(text)") }
        }
        let sorted = delays.sorted(), share = { (part: Double) in sorted.isEmpty ? 0 : sorted[min(Int(Double(sorted.count) * part), sorted.count - 1)] * 1000 }
        return String(format: "%@: %d talk over it: %d not noticed, silent after %.0f ms in the median, %.0f for nine of ten. %d of %d words wrong, %d with more words than were said\n", setting.name, people.count, lost, share(0.5), share(0.9), wrong, words, own)
            + (ProcessInfo.processInfo.environment["WISP_EARS_LINES"] == nil ? "" : lines.joined(separator: "\n") + "\n")
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map { $0.filter { $0 != "'" } }
    }

    /// Sentences with the breaths between them that Wisp takes.
    private static func answer(_ sentences: [[Float]], seed: Int) -> [Float] {
        sentences.enumerated().flatMap { index, sound in Mix.scaled(sound, to: 0.08) + [Float](repeating: 0, count: Int((0.15 + Double((index + seed) % 3) * 0.15) * rate)) }
    }

    private static func distance(_ one: [String], _ other: [String]) -> Int {
        var row = Array(0...other.count)
        for (i, a) in one.enumerated() {
            var last = row[0]
            row[0] = i + 1
            for (j, b) in other.enumerated() { (last, row[j + 1]) = (row[j + 1], min(row[j + 1] + 1, row[j] + 1, last + (a == b ? 0 : 1))) }
        }
        return row[other.count]
    }

    /// What the microphone hears. The loudspeaker falls silent when it is told to.
    private final class Scene {
        let played = PlayedSound(sampleRate: 24_000)
        private let start = ContinuousClock.now, setting: Setting, air: [Float], person: [Float], from: Int
        private var speech: [Float], echo: [Float], given = 0
        private let seed: UInt64

        init(_ speech: [Float], _ setting: Setting, seed: Int, person: [Float] = [], from: Int = 0) {
            (self.setting, self.person, self.from, self.speech) = (setting, person, from, speech)
            self.seed = UInt64(seed + 99)
            air = RoomSounds.make("fan", seconds: Double(speech.count) / OverTrial.rate, decibels: OverTrial.room, seed: UInt64(seed + 1))
            echo = Self.echo(of: speech, setting, seed: UInt64(seed + 99))
        }

        func time(_ piece: Int) -> ContinuousClock.Instant { start + .seconds(Double(piece * OverTrial.piece) / OverTrial.rate) }

        /// The loudspeaker is told what comes a moment before it is heard.
        func piece(_ index: Int) -> [Float] {
            let range = index * OverTrial.piece ..< min((index + 1) * OverTrial.piece, speech.count)
            play(until: min(range.upperBound + 800, speech.count))
            return range.map { at in
                let said = at - from
                return max(-1, min(1, echo[at] + air[at] + (person.indices.contains(said) ? person[said] : 0)))
            }
        }

        private func play(until end: Int) {
            while given + 512 <= end {
                let samples = (0 ..< 768).map { fine(given + $0 / 3 * 2 + ($0 % 3 == 2 ? 1 : 0), phase: $0 % 3) }
                samples.withUnsafeBufferPointer { played.play($0, at: start + .seconds(Double(given) / OverTrial.rate * (1 + setting.drift))) }
                given += 512
            }
        }

        /// One of three samples for two. They lie on the first one, two thirds behind it, and a third behind the second.
        private func fine(_ first: Int, phase: Int) -> Float {
            phase == 0 ? speech[first] : Self.weights[phase - 1].enumerated().reduce(Float(0)) { sum, next in
                let at = first - 15 + next.offset
                return speech.indices.contains(at) ? sum + speech[at] * next.element : sum
            }
        }

        private static let weights = [2.0 / 3, 1.0 / 3].map { late in
            (0 ..< 32).map { index -> Float in
                let x = Double.pi * (Double(index - 15) - late)
                return Float(sin(x) / x * (0.5 + 0.5 * cos(x / 17)))
            }
        }

        func silence(after time: Double) {
            let first = min(Int(time * OverTrial.rate), speech.count), before = speech
            for index in first ..< speech.count { speech[index] = 0 }
            if first < before.count { echo = Self.echo(of: speech, setting, seed: seed, against: before) }
        }

        /// Through a loudspeaker that bends loud sounds, and into a room: the straight way, some walls, and what fades away.
        private static func echo(of speech: [Float], _ setting: Setting, seed: UInt64, against whole: [Float]? = nil) -> [Float] {
            var dice = Dice(seed: seed)
            let tail = Int(Double(setting.seconds) * OverTrial.rate), start = Int(setting.delay * OverTrial.rate)
            var ways: [(Int, Float)] = [(0, 1), (23, 0.5), (61, -0.4), (140, 0.3)]
            for at in stride(from: 160, to: tail, by: 11) { ways.append((at, dice.next() * 0.5 * exp(-6.9 * Float(at) / Float(tail)))) }
            let bent = { (sound: [Float]) in setting.bends == 0 ? sound : sound.map { tanh($0 * (1 + 4 * setting.bends)) / (1 + 4 * setting.bends) } }
            func heard(_ sound: [Float]) -> [Float] {
                let sound = bent(sound)
                var sum = [Float](repeating: 0, count: sound.count)
                for (late, share) in ways {
                    for index in max(0, start + late) ..< sound.count {
                        // The clocks go apart: a sample more or less now and then.
                        let slip = Int(Double(index) * setting.drift), from = index - start - late - slip
                        if from >= 0 { sum[index] += share * sound[from] }
                    }
                }
                return sum
            }
            let all = heard(whole ?? speech), scale = pow(10, (OverTrial.person + Float(setting.echo)) / 20) / max(Mix.loudness(all), 1e-9)
            return (whole == nil ? all : heard(speech)).map { $0 * scale }
        }
    }
}
