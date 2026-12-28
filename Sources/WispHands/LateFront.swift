import Foundation
import WispHandsCore

/// Waits for an app that was asked to come to the front and did not, and sends it back should it still come. It would take the person's keyboard in the
/// middle of a word, long after the step was given up.
final class LateFront: @unchecked Sendable {  // `watching` is guarded by `lock`
    private static let betweenLooks: Duration = .milliseconds(10)

    private let lock = NSLock()
    private var watching: Task<Void, Never>?

    /// - Parameters:
    ///   - isThere: Whether it is in front.
    ///   - sinceSwitch: How long ago the person did something that can change apps. If they have gone there themselves, it stays.
    func watch(
        for time: Duration, isThere: @escaping @Sendable () -> Bool, sinceSwitch: @escaping @Sendable () -> Duration,
        _ sendBack: @escaping @Sendable () async -> Void
    ) {
        let begin = ContinuousClock.now
        begins(Task {
            while begin.duration(to: .now) < time, sinceSwitch() > begin.duration(to: .now) {
                if isThere() { return await sendBack() }
                do { try await Task.sleep(for: Self.betweenLooks) } catch { return }
            }
        })
    }

    /// From now on it may be in front: another step borrows it, or it was opened to stay there.
    func isOver() { begins(nil) }

    private func begins(_ next: Task<Void, Never>?) {
        let old = lock.withLock {
            defer { watching = next }
            return watching
        }
        old?.cancel()
    }
}
