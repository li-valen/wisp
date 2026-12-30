import Combine
import Foundation
import WispCore

/// Speaks sentences with Kokoro, in the order they arrive. `Speaker` decides which sentences it gets, and says the ones
/// that this voice hands back.
@MainActor
final class NaturalVoice: ObservableObject {
    enum Status: Equatable {
        /// Not asked for yet, or turned off.
        case off
        case unsupported(String)
        /// A share from 0 to 1.
        case downloading(Double)
        case preparing
        case ready
        case failed(String)
    }

    @Published private(set) var status: Status = .off
    @Published private(set) var style: VoiceStyle

    /// Called with everything that this voice will not say after all. What it made before is still heard.
    var onHandedBack: (([String]) -> Void)?
    /// Called when everything was heard.
    var onQuiet: (() -> Void)?
    /// Called with every piece that starts to be played, or waits behind one that is.
    var onPlay: (() -> Void)?
    /// Called when one piece was heard and the next one, which waited behind it, begins.
    var onTurn: (() -> Void)?

    private enum Limit {
        /// Speech is made many times faster than it is spoken. The slowest seen took 2.8 seconds, when Core ML had to load a
        /// part that is hardly ever needed.
        static let making: Duration = .seconds(4)
        /// The same while nothing is heard. After that the macOS voice is the better choice.
        static let makingInSilence: Duration = .milliseconds(1500)
        static let failuresInARow = 3
        /// A Mac that is hot or busy is too slow for a while, and the voice is not broken. After so many slow answers in a row the
        /// macOS voice has the next ones, without a wait, until this time is over.
        static let slowInARow = 3
        static let rest: Duration = .seconds(10 * 60)
        static let progressStep = 0.01
    }

    private struct Piece {
        let number: Int
        let text: String
    }

    private let parts: VoiceParts
    private let defaults: UserDefaults
    private let output: any SpeechOutput
    private let makingLimit: Duration?
    private var voice: (any SentenceVoice)?
    private var setup: Task<Void, Never>?
    /// The last setup, which may still be coming to its end after it was cancelled.
    private var lastSetup: Task<Void, Never>?
    private var maker: Task<Void, Never>?
    private var watchdog: Task<Void, Error>?
    /// Pieces that are not sound yet, and pieces that are but were not heard to their end.
    private var waiting: [Piece] = []
    private var playing: [Piece] = []
    private var lastNumber = 0
    /// They have heard the beginning of this one, and it is made anew.
    private var begunBefore: Int?
    private var failures = 0, slowAnswers = 0
    private var restsUntil: ContinuousClock.Instant?
    private let now: () -> ContinuousClock.Instant

    init(
        parts: VoiceParts? = nil, defaults: UserDefaults = .standard, makingLimit: Duration? = nil,
        now: @escaping () -> ContinuousClock.Instant = { .now }
    ) {
        let parts = parts ?? .standard()
        self.parts = parts
        self.defaults = defaults
        self.makingLimit = makingLimit
        self.now = now
        style = VoiceStyle(from: defaults)
        output = parts.makeOutput()
        output.onPlayed = { [weak self] in self?.played($0) }
        output.onFailure = { [weak self] _ in self?.cannotBeHeard() }
    }

    // MARK: - Getting ready

    /// Fetches and loads the voice if that is wanted, possible and not done yet. Everything goes on in the background.
    func getReady() {
        guard style.name != nil, setup == nil, status == .off else { return }
        prepare(isUserWaiting: false)
    }

    /// After a failure, when the person asks for it. Files are checked again, and only damaged ones are fetched again.
    func tryAgain() {
        guard case .failed = status, setup == nil else { return }
        do { try parts.loadGuard.loadingEnded() } catch { return status = .failed(VoiceProblem.message(for: error)) }
        prepare(isUserWaiting: true)
    }

    func use(_ style: VoiceStyle) {
        guard style != self.style else { return }
        self.style = style
        style.save(to: defaults)
        if style.name == nil { turnOff() } else { getReady() }
    }

    /// Stops a download or a load. Also for quitting, so that a load that is cut off then does not count as a crash.
    func turnOff() {
        setup?.cancel()
        setup = nil
        voice = nil
        status = .off
        handBack(waiting)
        do { try parts.loadGuard.loadingEnded() } catch { status = .failed(VoiceProblem.message(for: error)) }
    }

    private func prepare(isUserWaiting: Bool) {
        if let problem = parts.problem() { return status = .unsupported(problem) }
        guard parts.loadGuard.allowsLoading else {
            return status = .failed("Wisp quit twice while it was loading the natural voice.")
        }
        status = .preparing
        let earlier = lastSetup
        let setup = Task {
            await earlier?.value  // both would write the same files
            do {
                try Task.checkCancellation()
                try await install(isUserWaiting: isUserWaiting)
                let voice = try await load()
                try Task.checkCancellation()
                (self.voice, failures, slowAnswers, restsUntil, status) = (voice, 0, 0, nil, .ready)
            } catch {
                // Whoever cancelled this has set the status already.
                guard !Task.isCancelled else { return }
                status = .failed(VoiceProblem.message(for: error))
            }
            self.setup = nil
        }
        (self.setup, lastSetup) = (setup, setup)
    }

    private func install(isUserWaiting: Bool) async throws {
        guard await !parts.store.isComplete else { return }
        status = .downloading(0)
        try await parts.store.complete(from: parts.makeSource(isUserWaiting)) { [weak self] share in
            Task { @MainActor in self?.show(progress: share) }
        }
        try Task.checkCancellation()
        status = .preparing
    }

    private func show(progress: Double) {
        guard case .downloading(let shown) = status, abs(progress - shown) >= Limit.progressStep else { return }
        status = .downloading(progress)
    }

    private func load() async throws -> any SentenceVoice {
        let voice = parts.makeVoice(parts.store.folder)
        try parts.loadGuard.loadingStarts()
        do {
            try await voice.load()
        } catch {
            try parts.loadGuard.loadingEnded()
            if !Task.isCancelled { try await parts.store.distrust() }
            throw error
        }
        try parts.loadGuard.loadingEnded()
        try await parts.store.tidy()
        return voice
    }

    // MARK: - Speaking

    /// See `OwnVoice`.
    var played: PlayedSound? { output.played }

    /// Whether there is anything left to be heard.
    var isSpeaking: Bool { !waiting.isEmpty || !playing.isEmpty }
    /// What was not heard to its end, in its order, and whether the first of it can be heard now.
    var unheard: [String] { (playing + waiting).map(\.text) }
    var isPlaying: Bool { !playing.isEmpty || waiting.first.map { $0.number == begunBefore } ?? false }

    private var isResting: Bool { restsUntil.map { now() < $0 } ?? false }

    /// English only, and no words in letters that it would leave out without a word.
    func canSpeak(_ text: String, in language: Locale) -> Bool {
        status == .ready && !isResting && language.language.languageCode == .english && !text.unicodeScalars.contains { scalar in
            scalar.properties.isAlphabetic && Self.unknownLetters.contains { $0.contains(scalar.value) }
        }
    }

    /// From Cyrillic to Georgian, and from Chinese to the end.
    private static let unknownLetters: [ClosedRange<UInt32>] = [0x0400...0x1CFF, 0x2E80...0x1FFFF, 0x20000...0x3FFFF]

    /// Turns the sound on, because an answer is on its way.
    func expectSpeech() {
        if status == .ready, !isResting { output.wake() }
    }

    /// How much it says in one breath. Slower speech needs more time for the same words.
    var breath: Int { Int(Double(BreathGroups.longest) * min(1, style.speed)) }

    func speak(_ sentence: String) {
        waiting += BreathGroups.split(sentence, longest: breath).map(numbered)
        makeNext()
    }

    private func numbered(_ text: String) -> Piece {
        lastNumber += 1
        return Piece(number: lastNumber, text: text)
    }

    /// Makes the sound of a sentence and plays nothing. Nil while the voice is not ready.
    var speaking: (sampleRate: Double, speak: @Sendable (String) async throws -> [Float])? {
        guard status == .ready, let voice, let name = style.name else { return nil }
        let speed = style.speed
        return (type(of: voice).sampleRate, { try await Self.make($0, with: voice, name: name, speed: speed).get() })
    }

    func pause() { output.pause() }
    func resume() { output.resume() }

    /// All of an answer is made long before it is heard, so what is left of it would be as fast as before. The piece that is being heard comes once more.
    func makeAnew() {
        guard isSpeaking else { return }
        let hasBegun = isPlaying
        stopMaking()
        (waiting, playing) = (unheard.map(numbered), [])
        begunBefore = hasBegun ? waiting.first?.number : nil
        output.stop()
        makeNext()
    }

    /// Silent at once. Everything is forgotten.
    func stop() {
        stopMaking()
        (waiting, playing) = ([], [])
        output.stop()
    }

    private func makeNext() {
        guard maker == nil, let next = waiting.first else { return }
        guard let voice, let name = style.name else { return handBack(waiting) }
        let speed = style.speed
        limitMaking()
        maker = Task {
            let made = await Self.make(next.text, with: voice, name: name, speed: speed)
            guard !Task.isCancelled else { return }
            stopMaking()
            finish(next, with: made)
        }
    }

    /// Counts from now on, also when the last sentence was heard to its end while the next one is not here.
    private func limitMaking() {
        watchdog?.cancel()
        let limit = makingLimit ?? (playing.isEmpty ? Limit.makingInSilence : Limit.making)
        watchdog = Task {
            try await Task.sleep(for: limit)
            try Task.checkCancellation()
            wasTooSlow()
        }
    }

    private nonisolated static func make(
        _ text: String, with voice: any SentenceVoice, name: VoiceName, speed: Double
    ) async -> Result<[Float], Error> {
        do {
            let raw = try await voice.samples(for: text, name: name, speed: speed)
            let rate = type(of: voice).sampleRate
            let sentence = SpeechTrim.trimmed(raw, sampleRate: rate, pause: SpeechTrim.pause(after: text) / speed)
            return .success(SpeechLevel.raised(sentence, sampleRate: rate))
        } catch {
            return .failure(error)
        }
    }

    private func finish(_ piece: Piece, with made: Result<[Float], Error>) {
        guard case .success(let samples) = made, !samples.isEmpty else { return makingFailed() }
        (failures, slowAnswers, restsUntil) = (0, 0, nil)
        waiting.removeFirst()
        playing += [piece]
        output.play(samples, id: piece.number)
        onPlay?()
        makeNext()
    }

    private func played(_ number: Int) {
        guard playing.contains(where: { $0.number == number }) else { return }  // stopped since
        playing = playing.filter { $0.number != number }
        if !playing.isEmpty { onTurn?() } else if !isSpeaking { onQuiet?() } else if maker != nil { limitMaking() }
    }

    // MARK: - Failing

    private func stopMaking() {
        maker?.cancel()
        watchdog?.cancel()
        (maker, watchdog) = (nil, nil)
    }

    /// The macOS voice finishes this answer. A voice that keeps failing is left alone until the person tries again or Wisp
    /// starts anew.
    private func makingFailed() {
        failures += 1
        if failures >= Limit.failuresInARow {
            voice = nil
            status = .failed("The natural voice kept failing.")
        }
        handBack(waiting)
    }

    /// The macOS voice finishes this answer, too. After a rest one more slow answer is enough for the next rest, so that the wait for this
    /// voice comes once in a long while and not with every answer.
    private func wasTooSlow() {
        slowAnswers += 1
        if slowAnswers >= Limit.slowInARow { restsUntil = now() + Limit.rest }
        handBack(waiting)
    }

    /// Not even what was made already can be heard. The next answer tries again: headphones may just have been connecting.
    private func cannotBeHeard() {
        let unheard = playing + waiting
        playing = []
        output.stop()
        handBack(unheard)
    }

    private func handBack(_ pieces: [Piece]) {
        stopMaking()
        waiting = []
        if !pieces.isEmpty { onHandedBack?(pieces.map(\.text)) }
    }
}
