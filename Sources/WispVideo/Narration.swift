import Foundation
import WispVisuals

/// A spoken answer as sound, and where the voice is in it at any moment. A pure value.
public struct Narration: Sendable {
    /// Makes one when a film needs it. Speaking takes a moment, so it is not done before.
    public typealias Source = @Sendable () async throws -> Narration

    public struct Sentence: Sendable {
        /// Quieter than this is silence (-54 dBFS), as in Wisp's `SpeechTrim`.
        private static let silence: Float = 0.002

        let letters: Int
        let samples: [Float]
        /// From the first sound to the last one, in seconds.
        let sound: ClosedRange<Double>

        /// - Parameters:
        ///   - text: The words as they are in the answer, because the steps of a stage count their letters.
        ///   - samples: One channel, with the pause that comes after it.
        public init(_ text: String, samples: [Float], sampleRate: Double) throws {
            guard sampleRate > 0, samples.allSatisfy(\.isFinite) else { throw SaveProblem.noVoice("Its sound is broken.") }
            let first = samples.firstIndex { abs($0) > Self.silence } ?? 0
            let last = samples.lastIndex { abs($0) > Self.silence } ?? first
            letters = VoicePlace.start.after(text).letters
            self.samples = samples
            sound = Double(first) / sampleRate ... Double(last + 1) / sampleRate
        }

        /// How many of its letters are said after so many seconds. No voice tells it, so they are spread evenly over the sound.
        func letters(at time: Double) -> Int {
            let part = (time - sound.lowerBound) / (sound.upperBound - sound.lowerBound)
            return Int((Double(letters) * max(0, min(1, part)) + 1e-6).rounded(.down))
        }
    }

    public let sampleRate: Double
    public let samples: [Float]
    /// In seconds.
    public var length: Double { Double(samples.count) / sampleRate }

    private struct Seat: Sendable {
        let sentence: Sentence
        let start: Double
        let lettersBefore: Int
    }

    private let seats: [Seat]

    public init(sampleRate: Double, _ sentences: [Sentence]) {
        self.sampleRate = sampleRate
        samples = sentences.flatMap(\.samples)
        var (passed, letters) = (0, 0)
        seats = sentences.map { sentence in
            defer { (passed, letters) = (passed + sentence.samples.count, letters + sentence.letters) }
            return Seat(sentence: sentence, start: Double(passed) / sampleRate, lettersBefore: letters)
        }
    }

    public func place(at time: Double) -> VoicePlace {
        guard time < length else { return .end }
        guard let seat = seats.last(where: { $0.start <= time }) else { return .start }
        return VoicePlace(letters: seat.lettersBefore + seat.sentence.letters(at: time - seat.start))
    }

    /// Reads an answer with any voice that gives samples, such as Wisp's natural one:
    ///
    ///     Narration.reading(sentences, sampleRate: 24_000) { try await voice.samples(for: $0, name: name, speed: speed) }
    public static func reading(
        _ sentences: [String], sampleRate: Double, _ speak: @escaping @Sendable (String) async throws -> [Float]
    ) -> Source {
        {
            var read: [Sentence] = []
            for text in sentences where VoicePlace.start.after(text) > .start {
                try Task.checkCancellation()
                read.append(try Sentence(text, samples: try await speak(text), sampleRate: sampleRate))
            }
            return Narration(sampleRate: sampleRate, read)
        }
    }
}
