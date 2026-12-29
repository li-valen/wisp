/// Stops a task that takes too long. It can stand still, for as long as the user is asked something.
@MainActor
final class TaskClock {
    private(set) var isOver = false
    private let stop: TaskStop
    private let limit: Duration
    private var left: Duration
    private var lap: (start: ContinuousClock.Instant, alarm: Task<Void, Error>)?

    init(limit: Duration, stop: TaskStop) {
        (left, self.limit) = (limit, limit)
        self.stop = stop
    }

    func start() {
        guard lap == nil else { return }
        let left = left
        let alarm = Task {
            try await Task.sleep(for: left)
            // It may have been paused between waking up and getting here.
            try Task.checkCancellation()
            end()
        }
        lap = (.now, alarm)
    }

    func pause() {
        guard let lap else { return }
        lap.alarm.cancel()
        left -= lap.start.duration(to: .now)
        self.lap = nil
    }

    /// All of the time is there again.
    func startAnew() {
        let isRunning = lap != nil
        pause()
        left = limit
        if isRunning { start() }
    }

    private func end() {
        // A stop that came first is the real reason.
        guard stop.gate.stopReason == nil else { return }
        isOver = true
        stop.halt(.app)
    }
}

/// The result of the work, or nil when it takes longer than the limit or this task is cancelled. The work is cancelled
/// then, but not waited for.
@MainActor
@discardableResult
func outcome<Value: Sendable>(within limit: Duration, of work: @escaping @MainActor () async -> Value) async -> Value? {
    let (results, report) = AsyncStream.makeStream(of: Value.self)
    let job = Task {
        report.yield(await work())
        report.finish()
    }
    let alarm = Task {
        try await Task.sleep(for: limit)
        report.finish()
    }
    defer {
        job.cancel()
        alarm.cancel()
    }
    for await result in results { return result }
    return nil
}
