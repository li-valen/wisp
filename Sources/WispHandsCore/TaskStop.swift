import Foundation

/// What it takes to end one task, from any thread: its gate and its work.
final class TaskStop: @unchecked Sendable {
    let gate: InputGate
    /// Guards the two properties below.
    private let lock = NSLock()
    private var work: Task<HandsOutcome, Error>?
    private var failure: Error?

    init(gate: InputGate) {
        self.gate = gate
    }

    /// What went wrong when letting go of a key or button. Whoever stops a task cannot wait for this, so `run` throws it.
    var releaseError: Error? { lock.withLock { failure } }

    func cancels(_ work: Task<HandsOutcome, Error>) {
        lock.withLock { self.work = work }
    }

    /// Shuts the gate before it returns, then cancels the rest.
    func halt(_ reason: StopReason) {
        shut(reason)
        lock.withLock { work }?.cancel()
    }

    /// Only shuts the gate, once the work is over.
    func shut(_ reason: StopReason) {
        do {
            try gate.stop(reason)
        } catch {
            lock.withLock { failure = failure ?? error }
        }
    }
}
