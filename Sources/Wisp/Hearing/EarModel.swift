import Combine
import Foundation
import WispEars

/// The model that Wisp hears with. Fetches it once, has it loaded before anybody talks, and lets go of it when nobody has talked for long. Until it is
/// ready, and for a language that it does not know, macOS does the hearing: `SystemEars` decides that for each hold.
@MainActor
final class EarModel: ObservableObject {
    enum Status: Equatable {
        /// Not asked for yet, or turned off.
        case off
        case unsupported(String)
        /// A share from 0 to 1.
        case downloading(Double)
        case preparing
        /// It has read something once. It may have been let go of since, and is back before a question is over.
        case ready
        case failed(String)
    }

    private enum Limit {
        static let progressStep = 0.01
        /// Then its memory is worth more to other programs than the third of a second that it takes to come back.
        static let idle: Duration = .seconds(30 * 60)
    }

    @Published private(set) var status: Status = .off
    private(set) var isWanted = false

    private let parts: EarModelParts
    private let idle: Duration
    /// One that only knows English, and reads along once it is here: see `SecondReader`. Nobody waits for it, and if it fails, this one goes on alone.
    let second: EarModel?
    private var hearsEnglish = false
    private var setup: Task<Void, Never>?
    /// The last setup, which may still be coming to its end after it was cancelled.
    private var lastSetup: Task<Void, Never>?
    private var reader: Task<any SpeechReading, Error>?
    private var leaving: Task<Void, Error>?

    init(parts: EarModelParts? = nil, second: EarModel? = nil, idle: Duration? = nil) {
        (self.parts, self.second, self.idle) = (parts ?? .standard(), second, idle ?? Limit.idle)
    }

    /// The two of them, as Wisp has them.
    static func standard() -> EarModel { EarModel(second: EarModel(parts: .standard(.english))) }

    // MARK: - Getting ready

    /// Whether the person wants Wisp to hear with it. Fetches nothing before `getReady()`.
    func want(_ isWanted: Bool) {
        guard isWanted != self.isWanted else { return }
        self.isWanted = isWanted
        second?.want(isWanted && hearsEnglish)
        if !isWanted { turnOff() }
    }

    /// Whether they speak English to Wisp. In any other language the second one is not even fetched.
    func listens(forEnglish isEnglish: Bool) {
        hearsEnglish = isEnglish
        second?.want(isWanted && isEnglish)
        if status == .ready { second?.getReady() }
    }

    /// Whether the second one reads along by now.
    var hasSecond: Bool { hearsEnglish && second?.canHear == true }

    /// Fetches and loads it if that is wanted, possible and not done yet. Everything goes on in the background.
    func getReady() {
        guard isWanted, setup == nil, status == .off else { return }
        prepare(isUserWaiting: false)
    }

    /// After a failure, when the person asks for it. Files are checked again, and only damaged ones are fetched again.
    func tryAgain() {
        guard case .failed = status, setup == nil else { return }
        do { try parts.loadGuard.loadingEnded() } catch { return status = .failed(EarProblem.message(for: error)) }
        prepare(isUserWaiting: true)
    }

    /// Stops a download or a load. Also for quitting, so that a load that is cut off then does not count as a crash.
    func turnOff() {
        second?.turnOff()
        setup?.cancel()
        leaving?.cancel()
        (setup, reader, leaving, status) = (nil, nil, nil, .off)
        do { try parts.loadGuard.loadingEnded() } catch { status = .failed(EarProblem.message(for: error)) }
    }

    private func prepare(isUserWaiting: Bool) {
        if let problem = parts.problem() { return status = .unsupported(problem) }
        guard parts.loadGuard.allowsLoading else { return status = .failed("Wisp quit twice while it was loading the model for hearing.") }
        status = .preparing
        let earlier = lastSetup
        let setup = Task {
            await earlier?.value  // both would write the same files
            do {
                try Task.checkCancellation()
                try await install(isUserWaiting: isUserWaiting)
                let reader = try await loadForTheFirstTime()
                try Task.checkCancellation()
                (self.reader, status) = (Task { reader }, .ready)
                leaveLater()
                second?.getReady()
            } catch {
                // Whoever cancelled this has set the status already.
                guard !Task.isCancelled else { return }
                status = .failed(EarProblem.message(for: error))
            }
            self.setup = nil
        }
        (self.setup, lastSetup) = (setup, setup)
    }

    private func install(isUserWaiting: Bool) async throws {
        guard await !parts.store.isComplete else { return }
        try Task.checkCancellation()  // whoever turned it off meanwhile has set the status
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

    private func loadForTheFirstTime() async throws -> any SpeechReading {
        try parts.loadGuard.loadingStarts()
        do {
            let reader = try await parts.load(parts.modelFolder)
            try parts.loadGuard.loadingEnded()
            return reader
        } catch {
            try parts.loadGuard.loadingEnded()
            if !Task.isCancelled { try await parts.store.distrust() }
            throw error
        }
    }

    // MARK: - Hearing

    /// Whether the next hold can be heard with it.
    var canHear: Bool { status == .ready }

    /// What reads, for one hold. If it was let go of, it is loaded again meanwhile, which takes less time than a question.
    func borrow() -> Task<any SpeechReading, Error> {
        let first = own()
        guard hasSecond, let second = second?.own() else { return first }
        return Task {
            let first = try await first.value
            do { return SecondReader(first, and: try await second.value) } catch { return first }
        }
    }

    private func own() -> Task<any SpeechReading, Error> {
        leaveLater()
        if let reader { return reader }
        let reader = Task { [parts] in try await parts.load(parts.modelFolder) }
        self.reader = reader
        return reader
    }

    /// It did not work, although it had been loaded. macOS goes on until the person tries again or Wisp starts anew.
    func gaveUp() {
        guard status == .ready else { return }
        leaving?.cancel()
        (reader, leaving, status) = (nil, nil, .failed("The model for hearing stopped working."))
    }

    var isLoaded: Bool { reader != nil }

    private func leaveLater() {
        leaving?.cancel()
        leaving = Task { [idle] in
            try await Task.sleep(for: idle)
            try Task.checkCancellation()
            reader = nil
        }
    }
}
