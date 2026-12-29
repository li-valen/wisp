import Foundation
import WispCore
import WispEars

/// Reads the beginning of each recording again and again, a little more of it each time. Nothing here depends on how busy the Mac is, so rules about
/// when a text can be trusted are found with this. `at` is how much of the sound was read.
struct PrefixTrial {
    static let step = 0.1
    /// People let go of the keys a while after the last word.
    static let silence = 1.0

    let folder: URL

    func run() async throws {
        let parakeet = try await Parakeet(folder: Places.parakeet)
        let expected = RareWords.expected(with: [])
        var lines: [Data] = []
        for (index, recording) in try Recording.all(in: folder, sentences: Sentences.all).enumerated() {
            let sound = recording.sound + Mix.scaled(Mix.room(Int(Self.silence * Recording.sampleRate), seed: UInt64(index)), to: 0.0005)
            let length = Double(sound.count) / Recording.sampleRate
            var texts: [LiveRun.Text] = []
            for time in stride(from: 0.3, through: length, by: Self.step) {
                let read = try await parakeet.read(Array(sound.prefix(Int(time * Recording.sampleRate))), in: "en", expecting: expected)
                texts.append(.init(at: time, text: read.text, lastEnd: LiveTrial.words(of: read).last?.end))
            }
            let final = try await parakeet.read(sound, in: "en", expecting: expected)
            lines.append(try JSONEncoder().encode(LiveRun(
                sentence: recording.sentence.id, voice: recording.voice, kind: recording.sentence.kind.rawValue, condition: "clean", hearing: "Parakeet",
                written: recording.sentence.written, length: length, texts: texts, final: final.text, wait: 0, said: LiveTrial.words(of: final)
            )))
        }
        try Data(lines.joined(separator: Data("\n".utf8))).write(to: folder.appending(path: "texts.jsonl"))
        print("\(lines.count) recordings in texts.jsonl")
    }
}
