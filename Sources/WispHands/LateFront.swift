import Foundation
import WispHandsCore

/// Waits for an app that was asked to come to the front and did not, and sends it back should it still come. It would take the person's keyboard in the
/// middle of a word, long after the step was given up.
final class LateFront: @unchecked Sendable {  // `watching` is guarded by `lock`
    private static let betweenLooks: Duration = .milliseconds(10)

    private let fronts: FrontSwitch
    /// How long ago the person did something that can change apps.
    private let sinceSwitch: @Sendable () -> Duration
    private let lock = NSLock()
    private var watching: Task<Void, Never>?

    init(_ fronts: FrontSwitch, sinceSwitch: @escaping @Sendable () -> Duration) { (self.fronts, self.sinceSwitch) = (fronts, sinceSwitch) }

    /// - Parameters:
    ///   - theirs: What the person has in front, until something else is seen there.
    ///   - time: How long macOS may take to tell that they have gone to another desktop, if the app can be on one.
    ///   - after: What else has to go back then.
    func watch(_ app: pid_t, for limit: Duration, theirs: pid_t, toldWithin time: Duration = .zero, after: @escaping @Sendable () -> Void = {}) {
        let begin = ContinuousClock.now
        begins(Task {
            var (theirs, seen) = (theirs, begin)
            while begin.duration(to: .now) < limit {
                let now = fronts.front()
                if now != app { (theirs, seen) = (now ?? theirs, .now) } else {
                    // Whoever has gone there themselves stays there.
                    guard await hasComeByItself(since: seen - HandsTiming.before, toldWithin: time) else { return }
                    await fronts.give(to: theirs)
                    after()
                }
                do { try await Task.sleep(for: Self.betweenLooks) } catch { return }
            }
        })
    }

    /// From now on it may be in front: another step borrows it, or it was opened to stay there.
    func isOver() { begins(nil) }

    /// Whether they have done nothing since then that can change apps.
    private func hasComeByItself(since moment: ContinuousClock.Instant, toldWithin time: Duration) async -> Bool {
        do { if time > .zero { try await Task.sleep(for: time) } } catch {
            // The task was stopped. They get their app back all the same.
        }
        return sinceSwitch() > moment.duration(to: .now)
    }

    private func begins(_ next: Task<Void, Never>?) {
        let old = lock.withLock {
            defer { watching = next }
            return watching
        }
        old?.cancel()
    }
}
