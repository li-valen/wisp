import Foundation

/// A clock that only moves when a test says so.
final class ManualClock: Clock, @unchecked Sendable {
    struct Instant: InstantProtocol {
        var offset: Swift.Duration = .zero
        func advanced(by duration: Swift.Duration) -> Instant { Instant(offset: offset + duration) }
        func duration(to other: Instant) -> Swift.Duration { other.offset - offset }
        static func < (a: Instant, b: Instant) -> Bool { a.offset < b.offset }
    }

    private struct Sleeper {
        let id: UUID
        let deadline: Instant
        let wake: CheckedContinuation<Void, any Error>
    }

    let minimumResolution = Swift.Duration.zero
    private let lock = NSLock()
    private var time = Instant()
    private var sleepers: [Sleeper] = []

    var now: Instant { lock.withLock { time } }
    var sleeping: Int { lock.withLock { sleepers.count } }

    func sleep(until deadline: Instant, tolerance: Swift.Duration?) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { wake in
                lock.withLock { sleepers += [Sleeper(id: id, deadline: deadline, wake: wake)] }
                if Task.isCancelled { end { $0.id == id } }
            }
        } onCancel: {
            end { $0.id == id }
        }
    }

    func advance(by duration: Swift.Duration) {
        let due = lock.withLock {
            time = time.advanced(by: duration)
            let due = sleepers.filter { $0.deadline <= time }
            sleepers = sleepers.filter { $0.deadline > time }
            return due
        }
        due.forEach { $0.wake.resume() }
    }

    private func end(_ isMeant: (Sleeper) -> Bool) {
        let ended = lock.withLock {
            let ended = sleepers.filter(isMeant)
            sleepers = sleepers.filter { !isMeant($0) }
            return ended
        }
        ended.forEach { $0.wake.resume(throwing: CancellationError()) }
    }
}
