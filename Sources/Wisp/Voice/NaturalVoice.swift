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

    private enum Limit {
        /// Speech is made many times faster than it is spoken. This long means that Core ML hangs.
        static let making: Duration = .seconds(3)
        static let failuresInARow = 3
        static let progressStep = 0.01
    }

    private struct Piece {
        let number: Int
        let text: String
    }

    private let parts: VoiceParts
    private let defaults: UserDefaults
    private let output: any SpeechOutput
    private let makingLimit: Duration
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
    private var failures = 0

    init(parts: VoiceParts? = nil, defaults: UserDefaults = .standard, makingLimit: Duration? = nil) {
        let parts = parts ?? .standard()
        self.parts = parts
        self.defaults = defaults
        self.makingLimit = makingLimit ?? Limit.making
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
            return status = .failed("Wisp quit twice while it was loading the natural voice, so it uses the macOS voice.")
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
                (self.voice, failures, status) = (voice, 0, .ready)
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
        try await parts.store.dropPackages()
        return voice
    }

    // MARK: - Speaking

    /// Whether there is anything left to be heard.
    var isSpeaking: Bool { !waiting.isEmpty || !playing.isEmpty }

    func canSpeak(_ language: Locale) -> Bool {
        status == .ready && language.language.languageCode == .english
    }

    /// Turns the sound on, because an answer is on its way.
    func expectSpeech() {
        if status == .ready { output.wake() }
    }

    func speak(_ sentence: String) {
        // Slower speech needs more time for the same words.
        let longest = Int(Double(BreathGroups.longest) * min(1, style.speed))
        waiting += BreathGroups.split(sentence, longest: longest).map { text in
            lastNumber += 1
            return Piece(number: lastNumber, text: text)
        }
        makeNext()
    }

    func pause() { output.pause() }
    func resume() { output.resume() }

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
        watchdog = Task {
            try await Task.sleep(for: makingLimit)
            try Task.checkCancellation()
            giveUp("The natural voice stopped answering, so Wisp uses the macOS voice.")
        }
        maker = Task {
            let made = await Self.make(next.text, with: voice, name: name, speed: speed)
            guard !Task.isCancelled else { return }
            stopMaking()
            finish(next, with: made)
        }
    }

    private nonisolated static func make(
        _ text: String, with voice: any SentenceVoice, name: VoiceName, speed: Double
    ) async -> Result<[Float], Error> {
        do {
            let raw = try await voice.samples(for: text, name: name, speed: speed)
            let pause = SpeechTrim.pause(after: text) / speed
            return .success(SpeechTrim.trimmed(raw, sampleRate: type(of: voice).sampleRate, pause: pause))
        } catch {
            return .failure(error)
        }
    }

    private func finish(_ piece: Piece, with made: Result<[Float], Error>) {
        guard case .success(let samples) = made, !samples.isEmpty else {
            failures += 1
            guard failures < Limit.failuresInARow else {
                return giveUp("The natural voice kept failing, so Wisp uses the macOS voice.")
            }
            return handBack(waiting)
        }
        failures = 0
        waiting.removeFirst()
        playing += [piece]
        output.play(samples, id: piece.number)
        makeNext()
    }

    private func played(_ number: Int) {
        guard playing.contains(where: { $0.number == number }) else { return }  // stopped since
        playing = playing.filter { $0.number != number }
        if !isSpeaking { onQuiet?() }
    }

    // MARK: - Failing

    private func stopMaking() {
        maker?.cancel()
        watchdog?.cancel()
        (maker, watchdog) = (nil, nil)
    }

    /// Leaves this voice alone until the person tries again or Wisp starts anew.
    private func giveUp(_ message: String) {
        voice = nil
        status = .failed(message)
        handBack(waiting)
    }

    /// Not even what was made already can be heard.
    private func cannotBeHeard() {
        let unheard = playing + waiting
        playing = []
        output.stop()
        voice = nil
        status = .failed("The natural voice found no way to play sound, so Wisp uses the macOS voice.")
        handBack(unheard)
    }

    private func handBack(_ pieces: [Piece]) {
        stopMaking()
        waiting = []
        if !pieces.isEmpty { onHandedBack?(pieces.map(\.text)) }
    }
}
