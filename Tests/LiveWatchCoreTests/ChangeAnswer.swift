import Foundation
import LiveWatchCore
import LiveWatchFakes

/// Runs one question of a test by itself, and notes the answer and when it came.
///
/// Advance the clock to the expected moment and no further, or a slow Mac notes a later time than it was.
final class ChangeAnswer<Value: Sendable>: @unchecked Sendable {
    struct NoAnswer: Error {}

    private let lock = NSLock()
    private var answer: (result: Result<Value, Error>, at: ContinuousClock.Instant)?
    private var work: Task<Void, Never>?

    init(_ clock: VirtualClock, _ question: @escaping @Sendable () async throws -> Value) {
        work = Task { [weak self] in
            let result: Result<Value, Error>
            do { result = .success(try await question()) } catch { result = .failure(error) }
            self?.note(result, at: clock.now)
        }
    }

    /// Nil as long as there is no answer.
    var at: ContinuousClock.Instant? { lock.withLock { answer?.at } }

    func cancel() { work?.cancel() }

    /// Waits for it in real time, but not forever: a question that hangs has to fail its test.
    func value() async throws -> Value {
        let giveUp = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < giveUp {
            if let answer = lock.withLock({ answer }) { return try answer.result.get() }
            try await Task.sleep(for: .milliseconds(1))
        }
        throw NoAnswer()
    }

    private func note(_ result: Result<Value, Error>, at moment: ContinuousClock.Instant) {
        lock.withLock { answer = (result, moment) }
    }
}

extension ChangeWatch {
    /// For after a new picture: returns once that is taken in and `count` questions wait again.
    func waitForQuestions(_ count: Int, on clock: VirtualClock) async throws {
        _ = await change(on: 1, since: clock.now)
        try await clock.waitForSleepers(count)
    }
}
