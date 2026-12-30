import Foundation

/// Hears one hold: reads all of the sound so far again and again while it goes on, and all of it once more at the end. The last text is the one that
/// counts, and the ones before only show where it is going.
@MainActor
public final class LiveReader {
    public struct News: Equatable, Sendable {
        public let text: String
        public let isFinal: Bool
        /// This may well be all that they want to say: see `LiveText`. Always false for the final text, where nobody has to guess.
        public let isSettled: Bool
        /// How sure the model was of what it read last, see `ReadSpeech.certainty`.
        public let certainty: Double?

        public init(text: String, isFinal: Bool, isSettled: Bool = false, certainty: Double? = nil) {
            (self.text, self.isFinal, self.isSettled, self.certainty) = (text, isFinal, isSettled, certainty)
        }
    }

    public struct Pace: Equatable, Sendable {
        /// From the start of one reading to the start of the next. A slow reading makes it longer, so that they never pile up.
        public var every: Duration
        /// So much of the time at most is spent reading. The rest belongs to the other programs.
        public var share: Double

        public init(every: Duration, share: Double) { (self.every, self.share) = (every, share) }
        public static let standard = Pace(every: .milliseconds(200), share: 0.5)
    }

    /// On a Mac that is busy a reading takes seconds, and a word needs two of them. Resting for as long after each one would double that.
    private static let longestRest: Duration = .milliseconds(400)

    public nonisolated let sound = SoundSoFar()
    private let language: String?
    private let words: [String]
    private let pace: Pace
    private let find: @Sendable () async throws -> any SpeechReading
    private let onNews: @MainActor (Result<News, Error>) -> Void
    private var reading: Task<Void, Never>?
    private var isOver = false, hasHeard = false, hasForgotten = false

    /// - Parameters:
    ///   - find: Hands over what reads. It may still have to be loaded, and the sound is kept until then.
    ///   - onNews: Gets every new text, and hears once more of one that has settled, and in the end exactly one that is final, or an error. Nothing after `cancel()`.
    public init(
        in language: String?, expecting words: [String], pace: Pace = .standard, with find: @escaping @Sendable () async throws -> any SpeechReading,
        onNews: @escaping @MainActor (Result<News, Error>) -> Void
    ) {
        (self.language, self.words, self.pace, self.find, self.onNews) = (language, words, pace, find, onNews)
        reading = Task { [weak self] in await self?.follow() }
    }

    /// No more sound will come.
    public func end() {
        guard !isOver else { return }
        isOver = true
        let live = reading
        live?.cancel()
        reading = Task {
            await live?.value  // only one reads at a time, and the one that was cut off ends at once
            await finish()
        }
    }

    /// Nobody wants to know any more.
    public func cancel() {
        isOver = true
        let last = reading
        last?.cancel()
        reading = nil
        sound.forget()
        Task {
            await last?.value  // it still has the sound in its hands
            await forget()
        }
    }

    private func follow() async {
        var (last, live, readUpTo) = (News(text: "", isFinal: false), LiveText(), 0)
        do {
            let reader = try await find()
            while !Task.isCancelled {
                let started = ContinuousClock.now, samples = sound.samples
                if samples.count > readUpTo {
                    let speech = try await read(samples, with: reader)
                    try Task.checkCancellation()
                    live = live.reading(speech.text, after: Double(samples.count) / Parakeet.sampleRate)
                    let news = News(text: live.told, isFinal: false, isSettled: live.isSettled, certainty: speech.certainty)
                    if news != last { onNews(.success(news)) }
                    (last, readUpTo) = (news, samples.count)
                }
                let took = started.duration(to: .now)
                try await Task.sleep(for: min(max(pace.every, took / pace.share) - took, Self.longestRest))
            }
        } catch {
            // The end of the hold cuts off a reading. Any other trouble comes up again when all of it is read, and is told then.
        }
    }

    private func finish() async {
        do {
            let speech = try await read(sound.samples, with: try await find())
            if !Task.isCancelled { onNews(.success(News(text: speech.text, isFinal: true, certainty: speech.certainty))) }
        } catch {
            if !Task.isCancelled { onNews(.failure(error)) }
        }
        await forget()
    }

    private func read(_ samples: [Float], with reader: any SpeechReading) async throws -> ReadSpeech {
        let speech = try await reader.speech(of: samples, in: language, expecting: words, hasHeard: hasHeard)
        hasHeard = hasHeard || !speech.text.isEmpty
        return speech
    }

    private func forget() async {
        sound.forget()
        guard !hasForgotten else { return }
        hasForgotten = true
        await (try? find())?.forget()  // without a reader nothing was read
    }
}
