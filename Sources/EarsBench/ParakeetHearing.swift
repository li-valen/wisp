import Foundation
import WispEars

/// Parakeet as Wisp uses it: over all of the sound so far, again and again, and over all of it at the end.
struct ParakeetHearing: Hearing {
    let name: String
    let parakeet: any SpeechReading
    var pace = LiveReader.Pace.standard
    /// Whether it is told what may well be said.
    var usesWords = true

    func hear(_ sound: [Float], isPaced: Bool, expecting words: [String]) async throws -> Heard {
        let words = usesWords ? words : []
        guard isPaced else {
            let watch = Stopwatch()
            let text = try await parakeet.text(of: sound, in: "en", expecting: words, hasHeard: false)
            return Heard(soFar: [], final: text, wait: watch.seconds)
        }
        return try await live(sound, expecting: words)
    }

    @MainActor
    private func live(_ sound: [Float], expecting words: [String]) async throws -> Heard {
        let (news, feed) = AsyncThrowingStream<(at: Double, LiveReader.News), Error>.makeStream()
        let watch = Stopwatch()
        let reader = LiveReader(in: "en", expecting: words, pace: pace, with: { parakeet }, onNews: { result in
            switch result {
            case .success(let one):
                feed.yield((watch.seconds, one))
                if one.isFinal { feed.finish() }
            case .failure(let error): feed.finish(throwing: error)
            }
        })
        var time = 0.0
        for piece in sound.microphonePieces {
            time += Double(piece.count) / Recording.sampleRate
            try await watch.wait(until: time)
            reader.sound.append(Array(piece))
        }
        reader.end()
        var texts: [Heard.Text] = [], final = Heard.Text(at: time, text: "")
        for try await (at, one) in news { if one.isFinal { final = .init(at: at, text: one.text) } else { texts.append(.init(at: at, text: one.text, isSettled: one.isSettled)) } }
        return Heard(soFar: texts, final: final.text, wait: final.at - time)
    }
}
