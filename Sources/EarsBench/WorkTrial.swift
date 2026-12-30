import Foundation
import WispCore
import WispEars

/// What Wisp makes of a room while it works: how often a real "stop" is missed, and how often something is done that nobody has said to it.
struct WorkTrial {
    private static let rate = Recording.sampleRate, step = 0.2, before = 3.0, behind = 2.5
    private static let person: Float = -26, certain = 0.75

    private enum Event: Equatable { case stop, words(String) }

    let folder: URL

    /// - Parameter part: "stops" or "others" for only one half of it.
    func run(only part: String?) async throws {
        let reader = try await Places.reader(), all = try Recording.all(in: folder, sentences: Sentences.all)
        if part != "others" { try await missed(in: all, reader) }
        if part != "stops" { try await madeUp(in: all, reader) }
    }

    /// How often a real "stop" is not noticed.
    private func missed(in all: [Recording], _ reader: any SpeechReading) async throws {
        let talk = all.filter { !$0.sentence.isCommand }.map(\.sound), stops = try Self.stops(in: folder)
        for ground in ["room", "talk", "music", "game"] {
            for louder in ground == "room" ? [36.0] : [20, 10, 5] {
                var (delays, missed) = ([Double](), [String]())
                for (index, stop) in stops.enumerated() {
                    let count = Int((Self.before + Self.behind) * Self.rate) + stop.sound.count, start = Int(Self.before * Self.rate)
                    let around = Self.ground(ground, count, talk, seed: index), scaled = Mix.scaled(around, to: pow(10, (Self.person - Float(louder)) / 20))
                    let voice = Mix.voice(in: stop.sound), said = Mix.scaled(stop.sound, to: pow(10, Self.person / 20) * Mix.loudness(stop.sound) / Mix.loudness(Array(stop.sound[voice])))
                    let sound = scaled.indices.map { scaled[$0] + (said.indices.contains($0 - start) ? said[$0 - start] : 0) }
                    let events = try await Self.events(in: sound, reader, onlyLoudWords: ground != "room")
                    if let first = events.first(where: { $0.event == .stop }) { delays.append(first.at - Self.before - Double(voice.upperBound) / Self.rate) } else { missed.append(stop.name) }
                }
                let sorted = delays.sorted(), at = { (share: Double) in sorted.isEmpty ? 0 : sorted[min(Int(Double(sorted.count) * share), sorted.count - 1)] * 1000 }
                print(String(format: "%@, %.0f dB softer: %d of %d \"stop\" missed, %.0f ms after the word in the median, %.0f for nine of ten", ground, louder, missed.count, stops.count, at(0.5), at(0.9)))
                if !missed.isEmpty { print("  " + missed.joined(separator: ", ")) }
            }
        }
    }

    /// How often something is done that nobody has said to Wisp.
    private func madeUp(in all: [Recording], _ reader: any SpeechReading) async throws {
        let talk = all.filter { !$0.sentence.isCommand }.map(\.sound)
        for ground in ["talk", "music", "game"] {
            for loud in [-26.0, -40] {
                let sound = Mix.scaled(Self.ground(ground, Int(150 * Self.rate), talk, seed: 77), to: pow(10, Float(loud) / 20))
                Self.tell("\(ground) at \(Int(loud)) dB, 2.5 min", try await Self.events(in: sound, reader, step: 0.6))
            }
        }
        var others: [(at: Double, event: Event)] = []
        for recording in all where recording.voice != "samantha" || !recording.sentence.isCommand {
            let air = [Float](repeating: 0, count: Int(Self.rate)), sound = zip(air + recording.sound + air + air, RoomSounds.make("fan", seconds: Double(recording.sound.count) / Self.rate + 3.1, decibels: -62, seed: 5)).map(+)
            others += try await Self.events(in: sound, reader)
        }
        Self.tell("\(all.count) sentences of the bench, said close by", others)
    }

    private static func tell(_ name: String, _ events: [(at: Double, event: Event)]) {
        let words = events.compactMap { if case let .words(words) = $0.event { words } else { nil } }
        print("\(name): \(events.count - words.count) made-up \"stop\", \(words.count) sentences for Wisp")
        words.forEach { print("  \($0)") }
    }

    // MARK: - By the rules of the app

    private static func events(in sound: [Float], _ reader: any SpeechReading, onlyLoudWords: Bool = false, step: Double = Self.step) async throws -> [(at: Double, event: Event)] {
        let start = ContinuousClock.now, at = { (seconds: Double) in start + .seconds(seconds) }
        var band = VoiceBand(sampleRate: rate), room = RoomLevel(), voice = SpeechEnd(), turn = SpokenTurn(), live = LiveText(), opened = 0, heard = 0, hasHeard = false
        var events: [(at: Double, event: Event)] = [], word = LoudWord()
        let pieces = sound.microphonePieces.map { Array($0) }
        func anew(_ now: Double) { (voice, turn, live, opened, hasHeard) = (SpeechEnd(), SpokenTurn(), LiveText(), Int(now * rate), false) }
        for now in stride(from: step, through: Double(sound.count) / rate, by: step) {
            while heard < pieces.count, Double(heard + 1) * 0.1 <= now + 0.001 {
                let until = at(Double(heard + 1) * 0.1), piece = pieces[heard], all = 20 * log10(max(Double(Mix.loudness(piece)), 1e-9))
                let decibels = piece.withUnsafeBufferPointer { band.decibels(of: [$0]) }
                room = room.hearing(decibels, until: until)
                voice = voice.hearing(.init(level: min(max((all + 50) / 38, 0), 1), decibels: decibels, until: until), at: until)
                turn = turn.voice(quietFor: voice.quiet(at: until), at: until)
                heard += 1
                word = word.hearing(decibels, until: until)
                guard let range = word.found else { continue }
                let (first, last) = (max(0, Int(start.duration(to: range.lowerBound) / .seconds(1) * rate)), min(sound.count, Int(start.duration(to: range.upperBound) / .seconds(1) * rate)))
                let air = [Float](repeating: 0, count: 3_200), speech = try await reader.speech(of: air + sound[first ..< max(first, last)] + air, in: "en", expecting: [], hasHeard: false)
                if ProcessInfo.processInfo.environment["WISP_EARS_LINES"] != nil { print(String(format: "    %.1f s: \"%@\" %.2f", Double(heard) * 0.1, speech.text, speech.certainty ?? 0)) }
                if isStop(speech.text), speech.certainty ?? 0 >= certain {
                    events.append((Double(heard) * 0.1 + 0.05, .stop))
                    anew(now)
                }
            }
            let end = min(Int(now * rate), sound.count)
            guard end - opened > 4_000, !onlyLoudWords else { continue }
            let speech = try await reader.speech(of: Array(sound[opened ..< end]), in: "en", expecting: [], hasHeard: hasHeard)
            hasHeard = hasHeard || !speech.text.isEmpty
            live = live.reading(speech.text, after: Double(end - opened) / rate)
            turn = turn.hearing(live.told, at: at(now))
            if live.isSettled { turn = turn.settling() }
            let proof = SpokenProof(voice: room.voice(since: at(Double(opened) / rate)), certainty: speech.certainty)
            if live.isSettled, isStop(live.told), proof.isClear(for: live.told) {
                events.append((now, .stop))
                anew(now)
            } else if turn.isOver(at: at(now), .init(tellsSettled: true)) {
                let words = speech.text
                if TaskTalk.isForWisp(words), HandsFreeWords.agree(live.told, words), proof.isClear(for: words), !isStop(words) { events.append((now, .words(words))) }
                anew(now)
            } else if now - Double(opened) / rate > 25 { anew(now) }
        }
        return events
    }

    private static func isStop(_ text: String) -> Bool {
        let words = text.lowercased().split { !$0.isLetter }.map(String.init).filter { !["wisp", "wiz", "whisp", "please", "hey", "ok", "okay", "now"].contains($0) }
        return [["stop"], ["stop", "it"], ["stop", "that"]].contains(words)
    }

    // MARK: - Sounds

    private static func stops(in folder: URL) throws -> [(name: String, sound: [Float])] {
        let made = folder.appending(path: "stops", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: made, withIntermediateDirectories: true)
        return try RecordingMaker.macVoices.flatMap { voice in
            try ["Stop.", "Stop!", "Wisp, stop.", "Stop it."].enumerated().map { index, words in
                let file = made.appending(path: "\(voice.prefix { $0 != " " }.lowercased())-\(index).wav")
                if !FileManager.default.fileExists(atPath: file.path) { try RecordingMaker.say(words, voice: voice, to: file) }
                return ("\(voice.prefix { $0 != " " }) \(words)", try Recording.samples(of: file))
            }
        }
    }

    private static func ground(_ name: String, _ count: Int, _ talk: [[Float]], seed: Int) -> [Float] {
        switch name {
        case "talk":
            var sound: [Float] = [], next = seed * 7
            while sound.count < count + 16_000 {
                sound += Mix.scaled(talk[next % talk.count], to: 0.1) + [Float](repeating: 0, count: 3_000 + next % 5 * 2_000)
                next += 1
            }
            return Array(sound[16_000 ..< 16_000 + count])
        case "music": return music(count, seed: seed)
        case "game": return game(count, seed: seed)
        default: return RoomSounds.make("fan", seconds: Double(count) / rate, decibels: -40, seed: UInt64(seed + 3))
        }
    }

    /// Chords, a bass and a drum, 110 beats a minute.
    private static func music(_ count: Int, seed: Int) -> [Float] {
        var dice = Dice(seed: UInt64(seed + 11))
        let chords: [[Float]] = [[261.6, 329.6, 392], [220, 261.6, 329.6], [174.6, 220, 261.6], [196, 246.9, 293.7]], beat = Int(60 / 110.0 * rate)
        return (0 ..< count).map { index in
            let chord = chords[(index / beat / 4 + seed) % 4], time = Float(index) / Float(rate), inBeat = Float(index % beat) / Float(beat)
            let keys = chord.reduce(Float(0)) { sum, tone in (1 ... 4).reduce(sum) { $0 + sin(2 * .pi * tone * Float($1) * time) / Float($1 * $1) } } * exp(-inBeat * 2)
            let drum = dice.next() * exp(-inBeat * 25) * 2 + sin(2 * .pi * 60 * time) * exp(-inBeat * 12) * 3
            return keys + sin(2 * .pi * chord[0] / 2 * time) + drum
        }
    }

    /// Clicks, jingles and bangs at uneven times.
    private static func game(_ count: Int, seed: Int) -> [Float] {
        var dice = Dice(seed: UInt64(seed + 29)), sound = [Float](repeating: 0, count: count), start = 2_000
        while start < count {
            let kind = Int((dice.next() + 1) * 1.5), length = [1_600, 9_600, 8_000][min(kind, 2)], tone = 400 + 500 * (dice.next() + 1)
            for index in 0 ..< min(length, count - start) {
                let time = Float(index) / Float(rate), fade = exp(-6 * Float(index) / Float(length))
                let step = Float(1 + index / 2_400) * 0.25 + 1
                sound[start + index] += (kind == 0 ? sin(2 * .pi * tone * 2 * time) : kind == 1 ? sin(2 * .pi * tone * step * time) : dice.next() * 1.5) * fade
            }
            start += 3_000 + Int((dice.next() + 1) * 9_000)
        }
        return sound
    }
}
