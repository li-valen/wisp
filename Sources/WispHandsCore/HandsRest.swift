import Foundation

/// Whether the hands of a task rest, because the person talks to Wisp or has it do something small in between. Then nothing is begun, and a text that is being
/// typed waits before its next letters. Whatever else is under way is finished: that takes a moment, and half a drag is worse than a whole one.
public final class HandsRest: @unchecked Sendable {  // everything mutable is guarded by `lock`
    private static let betweenLooks: Duration = .milliseconds(10)

    private let lock = NSLock()
    private var isResting = false, isBrokenOff = false
    /// How many steps are being carried out, and how many of them wait in the middle of a text.
    private var steps = 0, waiting = 0

    public init() {}

    public var isOn: Bool {
        get { lock.withLock { isResting } }
        set { lock.withLock { isResting = newValue } }
    }

    /// They have said something to the task. Whoever waits here does not go on then, and neither does a text that is being typed.
    public internal(set) var breaksOff: Bool {
        get { lock.withLock { isBrokenOff } }
        set { lock.withLock { isBrokenOff = newValue } }
    }

    /// Returns once no step uses the mouse, the keyboard or a window, so that something else can. An app that opens is in nobody's way.
    public func isAtRest() async throws {
        while lock.withLock({ steps > waiting }) { try await Task.sleep(for: Self.betweenLooks) }
    }

    /// Carries out a step. Nil if the hands rest or the step is not wanted any more, and then nothing of it was done.
    func unlessOn<Value>(for command: HandCommand, _ step: () async throws -> Value) async rethrows -> Value? {
        guard !breaksOff else { return nil }
        return try await unlessOn(countingAs: command.standsAlone ? 0 : 1, step)
    }

    /// The part of an `open` that takes their keys and gives another window the front for a moment. That is in the way as any other step is.
    func unlessOn<Value>(whileItHoldsKeys step: () async throws -> Value) async rethrows -> Value? { try await unlessOn(countingAs: 1, step) }

    private func unlessOn<Value>(countingAs count: Int, _ step: () async throws -> Value) async rethrows -> Value? {
        let isFree = lock.withLock {
            guard !isResting else { return false }
            steps += count
            return true
        }
        guard isFree else { return nil }
        defer { lock.withLock { steps -= count } }
        return try await step()
    }

    /// In the middle of a step.
    func waits(_ check: () throws -> Void) async throws {
        guard isOn || breaksOff else { return }
        lock.withLock { waiting += 1 }
        defer { lock.withLock { waiting -= 1 } }
        try await isOver(check)
    }

    /// Returns once they go on.
    /// - Parameter check: Throws after a stop.
    /// - Throws: `TheySpoke` if nothing goes on, because they have said something else.
    func isOver(_ check: () throws -> Void) async throws {
        while isOn {
            try check()
            try await Task.sleep(for: Self.betweenLooks)
        }
        try check()
        if breaksOff { throw TheySpoke() }
    }
}
