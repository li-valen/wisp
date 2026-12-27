/// Posts a plan through the gate, with its pauses, and never leaves anything held down.
public struct InputRunner: Sendable {
    public typealias Sleep = @Sendable (Duration) async throws -> Void

    /// Without a tolerance macOS may double a pause of a few milliseconds, which adds up in a long text.
    public static let exactSleep: Sleep = { try await Task.sleep(for: $0, tolerance: .zero) }

    private let gate: InputGate
    private let sleep: Sleep

    public init(gate: InputGate, sleep: @escaping Sleep = InputRunner.exactSleep) {
        self.gate = gate
        self.sleep = sleep
    }

    /// Throws `HandsStopped`, `CancellationError` or what the poster throws. If the plan breaks off half way, what it
    /// holds down is let go, a drag back where it began: the task may go on with the gate still open.
    /// `beforeEach` runs right before each event, and `beforeLast` before the last step. Both may throw as well.
    public func run(
        _ steps: [InputStep], to target: EventTarget = .screen, beforeEach: () async throws -> Void = {},
        beforeLast: () async throws -> Void = {}
    ) async throws {
        var held = HeldInput()
        do {
            for (index, step) in steps.enumerated() {
                if index == steps.count - 1 { try await beforeLast() }
                switch step {
                case let .pause(time): try await sleep(time)
                case let .post(event):
                    try await beforeEach()
                    held = held.after(event, to: target)
                    try gate.post(event, to: target)
                }
            }
        } catch {
            try letGo(of: held)
            throw error
        }
    }

    /// A gate that was stopped has done this itself.
    private func letGo(of held: HeldInput) throws {
        for (event, target) in held.releases where gate.stopReason == nil { try gate.post(event, to: target) }
    }
}
