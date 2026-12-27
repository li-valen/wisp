import HeadStartCore

/// Time that only moves when a test says so. Everything here and in `HeadStart` runs on the main actor, which works off its
/// jobs in the order they came, so a run is the same every time.
@MainActor
public final class VirtualClock: HeadStartClock {
    private struct Sleeper {
        let number: Int
        let until: Moment
        let waiter: CheckedContinuation<Void, Error>
    }

    /// More than any chain of tasks in here is long.
    private static let jobsInARow = 60

    public private(set) var now: Moment = .zero
    private var sleepers: [Sleeper] = []
    private var lastNumber = 0

    public init() {}

    public func sleep(until moment: Moment) async throws {
        try Task.checkCancellation()
        guard moment > now else { return }
        lastNumber += 1
        let number = lastNumber
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { waiter in
                sleepers += [Sleeper(number: number, until: moment, waiter: waiter)]
            }
        } onCancel: {
            Task { @MainActor in self.wake(number, with: .failure(CancellationError())) }
        }
    }

    /// Lets the time pass, stopping wherever somebody wakes up.
    public func run(until moment: Moment) async {
        await settle()
        while let next = sleepers.min(by: { ($0.until, $0.number) < ($1.until, $1.number) }), next.until <= moment {
            now = max(now, next.until)
            wake(next.number, with: .success(()))
            await settle()
        }
        now = max(now, moment)
    }

    /// Lets everything run that does not wait for time to pass.
    public func settle() async {
        for _ in 0..<Self.jobsInARow { await Task.yield() }
    }

    private func wake(_ number: Int, with result: Result<Void, Error>) {
        guard let sleeper = sleepers.first(where: { $0.number == number }) else { return }
        sleepers = sleepers.filter { $0.number != number }
        sleeper.waiter.resume(with: result)
    }
}
