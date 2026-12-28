import Dispatch
import Foundation
import LiveWatchCore

/// A clock that only moves when a test says so.
///
///     let work = Task { try await watch.quiet(for: ..., since: ..., until: ...) }
///     try await clock.waitForSleepers(1)      // the work has got to where it waits
///     await clock.advance(by: .milliseconds(60))
///     let isQuiet = try await work.value
public final class VirtualClock: WatchClock, @unchecked Sendable {
    /// Fewer tasks went to sleep than the test expected.
    public struct NobodySleeps: Error {
        public let sleeping: Int
    }

    private struct Sleeper {
        let id: Int
        let end: ContinuousClock.Instant
        let continuation: CheckedContinuation<Void, Error>
    }

    /// Guards everything below.
    private let lock = NSLock()
    private var time: ContinuousClock.Instant
    private var sleepers: [Sleeper] = []
    private var cancelledEarly: Set<Int> = []
    private var lastID = 0

    public let start: ContinuousClock.Instant

    public init() {
        start = .now
        time = start
    }

    public var now: ContinuousClock.Instant { lock.withLock { time } }

    /// That long after the start.
    public func at(_ offset: Duration) -> ContinuousClock.Instant { start + offset }

    /// Moves on, waking everyone whose time comes in order, each at its own moment. Between two of them, the ones that woke
    /// get a chance to go to sleep again.
    public func advance(by duration: Duration) async {
        let target = now + duration
        await letOthersRun()
        while let sleeper = nextSleeper(until: target) {
            sleeper.continuation.resume()
            await letOthersRun()
        }
        lock.withLock { time = target }
        await letOthersRun()
    }

    /// Waits, in real time but briefly, until that many tasks are asleep.
    public func waitForSleepers(_ count: Int) async throws {
        let giveUp = ContinuousClock.now + .seconds(5)
        while lock.withLock({ sleepers.count }) < count {
            guard ContinuousClock.now < giveUp else { throw NobodySleeps(sleeping: lock.withLock { sleepers.count }) }
            await letOthersRun()
        }
    }

    public func sleep(until moment: ContinuousClock.Instant) async throws {
        try Task.checkCancellation()
        let id = lock.withLock {
            lastID += 1
            return lastID
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { add(Sleeper(id: id, end: moment, continuation: $0)) }
        } onCancel: {
            cancel(id)
        }
    }

    private func add(_ sleeper: Sleeper) {
        let answer: Result<Void, Error>? = lock.withLock {
            if cancelledEarly.remove(sleeper.id) != nil { return .failure(CancellationError()) }
            if sleeper.end <= time { return .success(()) }
            sleepers.append(sleeper)
            return nil
        }
        if let answer { sleeper.continuation.resume(with: answer) }
    }

    private func cancel(_ id: Int) {
        let sleeper: Sleeper? = lock.withLock {
            guard let index = sleepers.firstIndex(where: { $0.id == id }) else {
                cancelledEarly.insert(id)
                return nil
            }
            return sleepers.remove(at: index)
        }
        sleeper?.continuation.resume(throwing: CancellationError())
    }

    /// Takes out the one that wakes first, and moves the time to its moment.
    private func nextSleeper(until target: ContinuousClock.Instant) -> Sleeper? {
        lock.withLock {
            guard let next = sleepers.min(by: { ($0.end, $0.id) < ($1.end, $1.id) }), next.end <= target else { return nil }
            sleepers.removeAll { $0.id == next.id }
            time = max(time, next.end)
            return next
        }
    }

    /// Returns once nobody in this process computes any more, after a real millisecond at least: the others may be on another thread, where
    /// yielding does not wait for them. On a busy Mac a fixed time is not enough even to get a core, and time that goes on meanwhile makes a
    /// slow Mac look like a slow Wisp.
    private func letOthersRun() async {
        let giveUp = ContinuousClock.now + .seconds(2)
        repeat {
            for _ in 0..<5 { await Task.yield() }
            await withCheckedContinuation { continuation in
                DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(1)) { continuation.resume() }
            }
        } while OwnThreads.areComputing && ContinuousClock.now < giveUp
    }
}
