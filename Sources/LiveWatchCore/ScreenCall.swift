import Foundation

/// Asks macOS for something about the screen. Being cancelled does not end such a call, and nobody promises that an answer ever comes. The next task waits until
/// the one before is over, so without this a single lost answer would keep Wisp from doing anything until it is started anew.
public enum ScreenCall {
    /// macOS may show the person a question of its own first.
    public static let patience: Duration = .seconds(20)

    public struct Unanswered: LocalizedError {
        public init() {}
        public var errorDescription: String? { "macOS did not answer. Try it once more." }
    }

    /// Returns once there is an answer, at the limit, or as soon as whoever waits is cancelled.
    /// - Parameter late: Gets an answer that nobody waits for any more, to put it away.
    public static func answer<Value>(
        within limit: Duration = patience, late: @escaping @Sendable (Value) async -> Void = { _ in }, _ work: @escaping @Sendable () async throws -> Value
    ) async throws -> Value {
        try Task.checkCancellation()
        let first = First<Value>()
        let asking = Task {
            let answer: Result<Value, any Error>
            do { answer = .success(try await work()) } catch { answer = .failure(error) }
            if !first.give(answer), case let .success(value) = answer { await late(value) }
        }
        let waiting = Task {
            do { try await Task.sleep(for: limit) } catch { return }
            first.give(.failure(Unanswered()))
        }
        defer { waiting.cancel() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { first.wait($0) }
        } onCancel: {
            first.give(.failure(CancellationError()))
            asking.cancel()
        }
    }

    /// Hands on the first answer, also if it was there before anybody waited.
    private final class First<Value>: @unchecked Sendable {  // everything mutable is guarded by `lock`
        private let lock = NSLock()
        private var done: CheckedContinuation<Value, any Error>?
        private var answer: Result<Value, any Error>?

        func wait(_ done: CheckedContinuation<Value, any Error>) {
            let known = lock.withLock {
                if answer == nil { self.done = done }
                return answer
            }
            if let known { done.resume(with: known) }
        }

        /// False if there was one already.
        @discardableResult
        func give(_ next: Result<Value, any Error>) -> Bool {
            let (isFirst, waiting) = lock.withLock {
                guard answer == nil else { return (false, nil as CheckedContinuation<Value, any Error>?) }
                answer = next
                defer { done = nil }
                return (true, done)
            }
            waiting?.resume(with: next)
            return isFirst
        }
    }
}
