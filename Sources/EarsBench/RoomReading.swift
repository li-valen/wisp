import Foundation
import WispCore
import WispEars

/// Some sound, and what Parakeet wrote about ever longer beginnings of it, as it does while the microphone is open.
struct RoomReading: Codable {
    struct Piece: Codable { let t: String, s: Double, e: Double, c: Double }

    struct Read: Codable {
        let at: Double
        /// All words, and those that two readings in a row have.
        let text: String, told: String
        let settled: Bool
        let pieces: [Piece]

        var certainty: Double? { ReadSpeech(text: text, pieces: pieces.map { .init(text: $0.t, start: $0.s, end: $0.e, confidence: $0.c) }).certainty }
    }

    let kind: String, name: String, level: Double, reads: [Read]
    var key: String { [kind, name, "\(level)"].joined(separator: "|") }
}

/// One sound of the trial. It is always the same, so a reading can be kept.
struct RoomSample {
    /// Seconds of a room without anybody. Wisp opens the microphone anew after that time.
    static let stretch = 25.0
    /// How loud a voice is that talks at the Mac as usual, below full scale.
    private static let usual: Float = -26
    private static let before = 2.0, behind = 3.5

    let kind: String, name: String, level: Double, sound: [Float]
    /// What is said in it, if anything is.
    var sentence: Sentence?
    var key: String { [kind, name, "\(level)"].joined(separator: "|") }

    static let noises: [RoomSample] = RoomSounds.names.enumerated().flatMap { index, name in
        [-80.0, -75, -70, -66, -62, -54, -46, -38].map { level in
            RoomSample(kind: "noise", name: name, level: level, sound: RoomSounds.make(name, seconds: stretch, decibels: Float(level), seed: UInt64(index * 100 + Int(-level) + 7000)))
        }
    }

    /// Each sentence by one voice: as loud as usual, 15 and 25 dB softer, and in a louder room.
    static func voices(in folder: URL) throws -> [RoomSample] {
        try Recording.all(in: folder, sentences: Sentences.all).enumerated().filter { $0.offset % 2 == ($0.offset / 2) % 2 }.flatMap { index, recording in
            [(0.0, -62.0), (-15, -62), (-25, -62), (-15, -52)].map { less, room in
                let voice = Mix.loudness(Array(recording.sound[Mix.voice(in: recording.sound)]))
                let spoken = Mix.scaled(recording.sound, to: Mix.loudness(recording.sound) / voice * pow(10, (usual + Float(less)) / 20))
                let start = Int(before * Recording.sampleRate), count = spoken.count + Int((before + behind) * Recording.sampleRate)
                let air = RoomSounds.make("fan", seconds: Double(count) / Recording.sampleRate, decibels: Float(room), seed: UInt64(index))
                let sound = air.indices.map { air[$0] + (spoken.indices.contains($0 - start) ? spoken[$0 - start] : 0) }
                return RoomSample(kind: "voice \(Int(less)) \(Int(room))", name: recording.sentence.id + " " + recording.sentence.written, level: less, sound: sound, sentence: recording.sentence)
            }
        }
    }

    func read(by reader: any SpeechReading) async throws -> RoomReading {
        let expected = reader is SecondReader ? [] : RareWords.expected(with: []), step = Int((sentence == nil ? 0.2 : 0.4) * Recording.sampleRate)  // in a room as often as the app
        var live = LiveText(), reads: [RoomReading.Read] = [], hasHeard = false
        for end in stride(from: step, through: sound.count, by: step) {
            let speech = try await reader.speech(of: Array(sound[..<end]), in: "en", expecting: expected, hasHeard: hasHeard), at = Double(end) / Recording.sampleRate
            hasHeard = hasHeard || !speech.text.isEmpty
            live = live.reading(speech.text, after: at)
            reads.append(.init(at: at, text: speech.text, told: live.told, settled: live.isSettled, pieces: speech.pieces.map { .init(t: $0.text, s: $0.start, e: $0.end, c: $0.confidence) }))
        }
        return RoomReading(kind: kind, name: name, level: level, reads: reads)
    }
}
