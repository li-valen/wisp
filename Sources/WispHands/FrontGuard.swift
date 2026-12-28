import Foundation
import WispHandsCore

/// Keeps what the person goes back to as they have left it, as long as a task goes on.
/// - An app that comes to the front by itself in the middle of what they are typing goes back at once, whatever has brought it up: a link that takes three
///   seconds to start something, or a call.
/// - Before Wisp gives the keys of an app to the window that it works in, it is noted which window had them. That one has them again when the person comes back
///   to the app, and at the end at the latest, or cmd+tab would take them to Wisp's window and not to their essay.
final class FrontGuard: @unchecked Sendable {  // everything mutable is guarded by `lock`
    private struct Keys {
        let theirs: Int, own: Int
    }

    private static let betweenLooks: Duration = .milliseconds(10)

    private let fronts: FrontSwitch
    private let mac: LoanMac
    /// Whether the pointer is on a window of that app.
    private let isPointerOn: @Sendable (pid_t) -> Bool
    private let lock = NSLock()
    private var work: Task<Void, Never>?
    /// What the person has in front, as far as nobody has to find out how it got there.
    private var known: pid_t?
    private var keys: [pid_t: Keys] = [:]
    /// Whether Wisp itself has something else in front for a moment.
    private var isBorrowed = false

    init(_ fronts: FrontSwitch, _ mac: LoanMac, isPointerOn: @escaping @Sendable (pid_t) -> Bool) {
        (self.fronts, self.mac, self.isPointerOn) = (fronts, mac, isPointerOn)
    }

    // MARK: - The task

    /// - Parameter moment: What they typed until then was the question.
    func begins(at moment: ContinuousClock.Instant, onReturn: @escaping @Sendable (pid_t, ContinuousClock.Instant) -> Void) {
        let front = fronts.front()
        lock.withLock {
            work?.cancel()
            (known, isBorrowed) = (front, false)
            work = Task { [weak self] in
                var seen = ContinuousClock.now
                while !Task.isCancelled {
                    guard let self else { return }
                    seen = await look(since: seen, typedSince: moment, onReturn)
                    do { try await Task.sleep(for: Self.betweenLooks) } catch { return }
                }
            }
        }
    }

    func ends() async {
        let (work, left) = lock.withLock { (self.work, keys) }
        work?.cancel()
        await work?.value
        lock.withLock { (self.work, known, keys) = (nil, nil, [:]) }
        let front = fronts.front()
        for (app, keys) in left { returns(keys, to: app, isComing: app == front) }
    }

    /// Wisp brings this app forward, and there it belongs.
    func expects(_ app: pid_t?) { lock.withLock { if let app { known = app } } }

    /// Whatever is in front meanwhile is there because of Wisp, and is gone again afterwards.
    func borrows<Value>(_ work: () async throws -> Value) async rethrows -> Value {
        lock.withLock { isBorrowed = true }
        defer { lock.withLock { isBorrowed = false } }
        return try await work()
    }

    // MARK: - What comes to the front

    /// - Returns: When the known app was last seen in front.
    private func look(
        since seen: ContinuousClock.Instant, typedSince moment: ContinuousClock.Instant, _ onReturn: (pid_t, ContinuousClock.Instant) -> Void
    ) async -> ContinuousClock.Instant {
        let (known, isBorrowed) = lock.withLock { (self.known, self.isBorrowed) }
        guard !isBorrowed, let front = fronts.front() else { return seen }
        guard let known, front != known else {
            expects(front)
            return .now
        }
        let came = ContinuousClock.now
        if isTyping(since: moment), await hasComeByItself(since: seen - HandsTiming.before), isStill(front, not: known) {
            await fronts.give(to: known)
            onReturn(front, came)
            return .now
        }
        guard lock.withLock({ self.known == known && !self.isBorrowed }) else { return seen }
        expects(front)
        if let keys = lock.withLock({ keys.removeValue(forKey: front) }) { returns(keys, to: front, isComing: true) }
        return .now
    }

    private func isTyping(since moment: ContinuousClock.Instant) -> Bool {
        let time = mac.sinceTyping()
        return time < moment.duration(to: .now) && LoanMac.isWriting(sinceTyping: time, sinceSwitch: mac.sinceSwitch())
    }

    /// macOS tells of a swipe a moment later.
    private func hasComeByItself(since moment: ContinuousClock.Instant) async -> Bool {
        guard mac.sinceSwitch() > moment.duration(to: .now) else { return false }
        await DesktopNews.arrive(within: HandsTiming.desktop)
        return mac.sinceSwitch() > moment.duration(to: .now)
    }

    private func isStill(_ front: pid_t, not known: pid_t) -> Bool {
        fronts.front() == front && lock.withLock { self.known == known && !isBorrowed }
    }

    // MARK: - Whose keys

    /// Call it right before a window of an app gets its keys from Wisp. The first one that had them counts.
    /// - Returns: Whether another one has them.
    func notes(_ app: pid_t, giving own: Int?) -> Bool {
        guard let own, let theirs = fronts.named(app), theirs != own else { return false }
        lock.withLock { if work != nil, keys[app] == nil { keys[app] = Keys(theirs: theirs, own: own) } }
        return true
    }

    /// - Parameter isComing: Whether the person has just gone there. Whoever has clicked on Wisp's window wants that one.
    private func returns(_ keys: Keys, to app: pid_t, isComing: Bool) {
        guard fronts.named(app) == keys.own else { return }
        let hasClicked = mac.sinceClick() < min(HandsTiming.before, mac.sinceTyping())
        if isComing, hasClicked, isPointerOn(app) { return }
        do { try fronts.giveKeys(app, keys.theirs) } catch {
            // It has been closed, or the app does not answer. Then the keys stay where they are.
        }
    }
}
