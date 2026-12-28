import Foundation
import WispHandsCore

/// Sends an app back that comes to the front although nobody wants it there: one that was asked to and did not come in time, or one that was opened
/// behind and brings itself up once it has started. It would take the person's keyboard in the middle of a word.
final class LateFront: @unchecked Sendable {  // `watching` is guarded by `lock`
    private static let betweenLooks: Duration = .milliseconds(10)

    private let fronts: FrontSwitch
    /// How long ago the person did something that can change apps.
    private let sinceSwitch: @Sendable () -> Duration
    private let lock = NSLock()
    private var watching: Task<Void, Never>?

    init(_ fronts: FrontSwitch, sinceSwitch: @escaping @Sendable () -> Duration) { (self.fronts, self.sinceSwitch) = (fronts, sinceSwitch) }

    /// Opens something for somebody who has gone on with something else. It stays behind that, whatever it does once it has started.
    func staysBehind(_ open: () async throws -> HandsEffect) async throws -> HandsEffect {
        let theirs = fronts.front(), begin = ContinuousClock.now, effect = try await open()
        guard let theirs, let app = effect.app, app != theirs else { return effect }
        if fronts.front() == app {
            guard await hasComeByItself(since: begin, toldWithin: HandsTiming.desktop) else { return effect }
            await fronts.give(to: theirs)
        }
        watch(app, for: HandsTiming.launch, theirs: theirs, toldWithin: HandsTiming.desktop)
        return effect
    }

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

private extension HandsEffect {
    var app: pid_t? {
        switch self {
        case .done: return nil
        case let .opened(app, _): return app
        case let .notInSight(app, _): return app
        }
    }
}
