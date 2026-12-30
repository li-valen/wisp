import Foundation
import WispHandsCore

/// Sends an app back that comes to the front although nobody wants it there: one that was asked to and did not come in time, or one that was opened
/// behind and brings itself up once it has started. It would take the person's keyboard in the middle of a word.
final class LateFront: @unchecked Sendable {  // everything mutable is guarded by `lock`
    private static let betweenLooks: Duration = .milliseconds(10), betweenLateLooks: Duration = .milliseconds(50)

    private struct Watch {
        let number: Int
        let task: Task<Void, Never>
    }

    private let fronts: FrontSwitch
    /// How long ago the person did something that can change apps.
    private let sinceSwitch: @Sendable () -> Duration, sinceTyping: @Sendable () -> Duration
    private let lock = NSLock()
    private var watches: [pid_t: Watch] = [:]
    private var count = 0
    private var returned = 0

    /// How often an app went back so far. It has come and gone before anybody else could look.
    var returns: Int { lock.withLock { returned } }

    init(_ fronts: FrontSwitch, sinceSwitch: @escaping @Sendable () -> Duration, sinceTyping: @escaping @Sendable () -> Duration) {
        (self.fronts, self.sinceSwitch, self.sinceTyping) = (fronts, sinceSwitch, sinceTyping)
    }

    /// Opens something for somebody who has gone on with something else. It stays behind that, whatever it does once it has started.
    func staysBehind(_ open: () async throws -> HandsEffect) async throws -> HandsEffect {
        let theirs = fronts.front(), begin = ContinuousClock.now, effect = try await open()
        guard let theirs, let app = effect.opener, app != theirs else { return effect }
        if fronts.front() == app {
            guard await hasComeByItself(since: begin, toldWithin: HandsTiming.desktop) else { return effect }
            await fronts.give(to: theirs)
        }
        watch(app, for: HandsTiming.launch, orUntilItCame: HandsTiming.start, since: begin, theirs: theirs, toldWithin: HandsTiming.desktop)
        return effect
    }

    /// The same for somebody who waits for it. If they have gone on with something else before it is there, it stays behind that, although it was called to the
    /// front until then: one that starts slowly may only get round to it seconds later.
    /// - Parameter sinceUse: How long ago they pressed, clicked or scrolled something.
    func comesForward(sinceUse: @escaping @Sendable () -> Duration, _ open: () async throws -> HandsEffect) async throws -> HandsEffect {
        let begin = ContinuousClock.now, effect = try await open()
        guard let app = effect.opener, let theirs = fronts.front(), app != theirs else { return effect }
        watch(app, for: HandsTiming.launch, orUntilItCame: HandsTiming.start, since: begin, theirs: theirs, toldWithin: HandsTiming.desktop, isWanted: { sinceUse() >= begin.duration(to: .now) })
        return effect
    }

    /// - Parameters:
    ///   - most: How long an app that has not come up yet may still do it. Once `limit` is over, only somebody who is typing gets their front back.
    ///   - moment: Whatever they had pressed by then has brought up what it could.
    ///   - theirs: What the person has in front, until something else is seen there.
    ///   - time: How long macOS may take to tell that they have gone to another desktop, if the app can be on one.
    ///   - isWanted: Whether they still wait for it.
    ///   - after: What else has to go back then.
    func watch(
        _ app: pid_t, for limit: Duration, orUntilItCame most: Duration = .zero, since moment: ContinuousClock.Instant, theirs: pid_t, toldWithin time: Duration = .zero,
        isWanted: @escaping @Sendable () -> Bool = { false }, after: @escaping @Sendable () -> Void = {}
    ) {
        let begin = ContinuousClock.now
        begins(app) { [self] in
            // When something else was in front last, and until when whatever they pressed has brought that up.
            var (theirs, seen, used, hasCome) = (theirs, begin, moment, false)
            while begin.duration(to: .now) < (hasCome ? limit : max(limit, most)) {
                let now = fronts.front(), isLate = begin.duration(to: .now) >= limit
                if now != app {
                    if let now, now != theirs { (theirs, used) = (now, .now) }
                    seen = .now
                } else {
                    // Whoever has gone there themselves stays there.
                    guard !isWanted(), !isLate || LoanMac.isWriting(sinceTyping: sinceTyping(), sinceSwitch: sinceSwitch()), await hasComeByItself(since: max(seen - HandsTiming.before, used), toldWithin: time), !Task.isCancelled else { return }
                    lock.withLock { returned += 1 }
                    await fronts.give(to: theirs)
                    after()
                    hasCome = true
                }
                do { try await Task.sleep(for: isLate ? Self.betweenLateLooks : Self.betweenLooks) } catch { return }
            }
        }
    }

    /// Call it before anything goes by what is in front. An app that may have come by itself is gone again when this returns, or stays because the person
    /// wants it there.
    /// - Returns: Whether there was one.
    @discardableResult
    func decides() async -> Bool {
        var hasWaited = false
        while lock.withLock({ !watches.isEmpty }), let front = fronts.front(), lock.withLock({ watches[front] != nil }) {
            hasWaited = true
            do { try await Task.sleep(for: Self.betweenLooks) } catch { break }  // the task was stopped, and does nothing more
        }
        return hasWaited
    }

    /// From now on that app may be in front, or without one any: a step borrows the front for it, or they want to see it.
    func isOver(_ app: pid_t? = nil) {
        lock.withLock {
            for (watched, watch) in watches where app == nil || app == watched {
                watch.task.cancel()
                watches[watched] = nil
            }
        }
    }

    /// Whether they have done nothing since then that can change apps.
    private func hasComeByItself(since moment: ContinuousClock.Instant, toldWithin time: Duration) async -> Bool {
        if time > .zero { await DesktopNews.arrive(within: time) }
        return sinceSwitch() > moment.duration(to: .now)
    }

    private func begins(_ app: pid_t, _ work: @escaping @Sendable () async -> Void) {
        lock.withLock {
            watches[app]?.task.cancel()
            count += 1
            watches[app] = Watch(number: count, task: Task { [self, count] in
                await work()
                lock.withLock { if watches[app]?.number == count { watches[app] = nil } }
            })
        }
    }
}
