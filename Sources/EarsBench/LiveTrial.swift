import Foundation
import HeadStartCore
import WispCore
import WispEars

/// What stood there while the sound went on. Kept as a file, so that rules can be tried on it without hearing everything again.
struct LiveRun: Codable, Sendable {
    struct Text: Codable, Sendable {
        let at: Double
        let text: String
        /// When the last word of it was over, if that is known.
        var lastEnd: Double?
        /// The recognizer took it for all that would come.
        var isSettled: Bool?
    }
    struct Word: Codable, Sendable {
        let word: String
        /// When its last sound was over.
        let end: Double
    }

    let sentence: String, voice: String, kind: String, condition: String, hearing: String, written: String
    let length: Double
    let texts: [Text]
    let final: String
    let wait: Double
    /// When each word was said, as Parakeet hears it in the whole recording.
    let said: [Word]
}

/// Plays every recording to every recognizer at the speed of a voice, without a sound.
struct LiveTrial {
    /// People hold the keys for a while after the last word, and the texts go on meanwhile.
    static let silence = 1.2

    let folder: URL
    let conditions: [Condition]
    let pace: LiveReader.Pace

    func run() async throws {
        let recordings = try Recording.all(in: folder, sentences: Sentences.all)
        let parakeet = try await Parakeet(folder: Places.parakeet)
        let hearings = try await ErrorTrial.hearings().filter { !($0 is ParakeetHearing) }
            + [ParakeetHearing(name: "Parakeet", parakeet: parakeet, pace: pace)]
        let expected = RareWords.expected(with: [])
        let file = folder.appending(path: "live.jsonl")
        var lines: [Data] = []
        for condition in conditions {
            for (index, recording) in recordings.enumerated() {
                let sound = condition.applied(to: recording.sound, seed: UInt64(index + 1), others: recordings.map(\.sound))
                    + Mix.scaled(Mix.room(Int(Self.silence * Recording.sampleRate), seed: UInt64(index)), to: 0.0005)
                let said = Self.words(of: try await parakeet.read(sound, in: "en", expecting: []))
                for hearing in hearings {
                    let heard = try await hearing.hear(sound, isPaced: true, expecting: expected)
                    lines.append(try JSONEncoder().encode(LiveRun(
                        sentence: recording.sentence.id, voice: recording.voice, kind: recording.sentence.kind.rawValue, condition: condition.rawValue,
                        hearing: hearing.name, written: recording.sentence.written, length: Double(sound.count) / Recording.sampleRate,
                        texts: heard.soFar.map { .init(at: $0.at, text: $0.text, isSettled: $0.isSettled) }, final: heard.final, wait: heard.wait, said: said
                    )))
                }
            }
            try Data(lines.joined(separator: Data("\n".utf8))).write(to: file)
        }
        print("\(lines.count) runs in \(file.path)")
    }

    /// Puts the pieces of words together. A new word begins with a space.
    static func words(of read: ReadSpeech) -> [LiveRun.Word] {
        read.pieces.reduce(into: [LiveRun.Word]()) { words, piece in
            let text = piece.text.trimmingCharacters(in: .whitespaces)
            if let last = words.last, !piece.text.hasPrefix(" ") {
                let isMark = text.allSatisfy(\.isPunctuation)
                words[words.count - 1] = LiveRun.Word(word: last.word + text, end: isMark ? last.end : piece.end)
            } else {
                words.append(LiveRun.Word(word: text, end: piece.end))
            }
        }
    }
}
