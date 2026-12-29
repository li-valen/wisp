import Foundation
import HeadStartCore
import WispCore
import WispEars

/// How many words each recognizer gets wrong.
struct ErrorTrial {
    let folder: URL
    let conditions: [Condition]
    /// As if every name of all sentences stood on the screen.
    let hasNames: Bool
    /// So many recordings in one hold.
    var together = 1

    struct Line {
        let recording: Recording, hearing: String, condition: Condition, final: String, score: Score, wait: Double
    }

    func run() async throws {
        let recordings = Self.joined(try Recording.all(in: folder, sentences: Sentences.all), together)
        let hearings = try await Self.hearings()
        let expected = RareWords.expected(with: hasNames ? Sentences.names : [])
        var lines: [Line] = []
        for condition in conditions {
            for (index, recording) in recordings.enumerated() {
                let sound = condition.applied(to: recording.sound, seed: UInt64(index + 1), others: recordings.map(\.sound))
                for hearing in hearings {
                    let heard = try await hearing.hear(sound, isPaced: false, expecting: expected)
                    lines.append(Line(
                        recording: recording, hearing: hearing.name, condition: condition, final: heard.final,
                        score: Score(heard.final, against: recording.sentence.written, expecting: expected), wait: heard.wait
                    ))
                }
            }
        }
        Report.errors(lines, hearings: hearings.map(\.name), conditions: conditions)
    }

    /// One after the other, with short pauses.
    private static func joined(_ recordings: [Recording], _ count: Int) -> [Recording] {
        guard count > 1 else { return recordings }
        let pause = [Float](repeating: 0, count: Int(0.4 * Recording.sampleRate))
        return stride(from: 0, to: recordings.count, by: count).map { start in
            let some = recordings[start..<min(start + count, recordings.count)]
            let sentence = Sentence(id: "from \(some[start].sentence.id)", kind: .long, spoken: "", written: some.map(\.sentence.written).joined(separator: " "))
            return Recording(sentence: sentence, voice: "together", sound: Array(some.map(\.sound).joined(separator: pause)))
        }
    }

    static func hearings() async throws -> [any Hearing] {
        let parakeet = try await Parakeet(folder: Places.parakeet)
        var own: [any Hearing] = [
            ParakeetHearing(name: "Parakeet", parakeet: parakeet, usesWords: false), ParakeetHearing(name: "Parakeet+words", parakeet: parakeet),
        ]
        if let folder = Places.english {
            let english = try await Parakeet(folder: folder, kind: .english)
            own = [ParakeetHearing(name: "Parakeet+words", parakeet: parakeet), ParakeetHearing(name: "English", parakeet: english, usesWords: false)]
            for sure in [0.9, 0.97, 1.1] {
                own.append(ParakeetHearing(name: "Both \(sure)", parakeet: SecondReader(parakeet, and: english, sure: sure), usesWords: false))
                own.append(ParakeetHearing(name: "Both+words \(sure)", parakeet: SecondReader(parakeet, and: english, sure: sure)))
            }
            if ProcessInfo.processInfo.environment["WISP_EARS_OWN"] != nil { return own }
        }
        var apple: [any Hearing] = AppleHearing.isAllowed ? [AppleHearing()] : []
        if #available(macOS 26, *) {
            if await AnalyzerHearing.isInstalled(.dictation) { apple.append(AnalyzerHearing(model: .dictation, name: "Apple dictation")) }
            if await AnalyzerHearing.isInstalled(.new) { apple.append(AnalyzerHearing(model: .new, name: "Apple new")) }
        }
        return apple + own
    }
}
