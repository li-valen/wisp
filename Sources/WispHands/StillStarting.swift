import Foundation
import WispHandsCore

/// An app that the person has asked for and that is still starting when they say the next thing: "open Word", and then "volume 40". The step is over then, but
/// macOS starts the app all the same, and they still want to see it. So whatever is left to do goes on by itself.
final class StillStarting: @unchecked Sendable {  // everything mutable is guarded by `lock`
    private static let betweenLooks: Duration = .milliseconds(20)

    private let lock = NSLock()
    /// Counts what they have asked to be opened, or have stopped.
    private var turn = 0
    /// How many steps are being carried out. Meanwhile nothing else may come to the front, or what they type would land there.
    private var steps = 0
    private var late: LateFront?

    /// Whatever comes up although nobody wants it any more is sent back by the same watch as everything else.
    func isWatched(by late: LateFront) { lock.withLock { self.late = late } }

    /// - Parameters:
    ///   - isWanted: Whether it may still come to the front. Otherwise it only has to stay behind.
    ///   - sinceUse: How long ago they pressed, clicked or scrolled something.
    ///   - open: Returns once it is there. Gets whether they have not asked for anything else since.
    func goesOn(
        isWanted: Bool, sinceUse: @escaping @Sendable () -> Duration, _ open: @escaping @Sendable (_ isCurrent: @escaping @Sendable () -> Bool) async throws -> HandsEffect
    ) {
        let (now, late) = lock.withLock { (turn, self.late) }
        let isCurrent = { @Sendable [self] in isWanted && lock.withLock { turn == now } }
        Task {
            do {
                guard let late else { _ = try await open(isCurrent); return }
                _ = try await late.comesForward(sinceUse: { isCurrent() ? sinceUse() : .zero }) { try await open(isCurrent) }
            } catch {
                // Nobody waits for it any more, and it lies behind what they do.
            }
        }
    }

    /// They have asked for something else to be opened, or have stopped it.
    func isOver() { lock.withLock { turn += 1 } }

    func during<Value>(_ step: () async throws -> Value) async rethrows -> Value {
        lock.withLock { steps += 1 }
        defer { lock.withLock { steps -= 1 } }
        return try await step()
    }

    /// Returns once no step is being carried out.
    func waitsForSteps() async throws {
        while lock.withLock({ steps > 0 }) { try await Task.sleep(for: Self.betweenLooks) }
    }
}
