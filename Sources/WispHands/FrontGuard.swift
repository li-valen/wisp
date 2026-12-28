import Foundation
import WispHandsCore

/// Keeps what the person goes back to as they have left it, as long as a task goes on.
/// - An app that Wisp has brought to the front in the middle of what they are typing goes back at once, such as a link that takes three seconds to start
///   something. Everything else stays there: it may be a call, a reminder or something that they have started themselves. See `FrontCauses`.
/// - Before Wisp gives the keys of an app to the window that it works in, it is noted which window had them. That one has them again when the person comes back
///   to the app, and at the end at the latest, or cmd+tab would take them to Wisp's window and not to their essay.
final class FrontGuard: @unchecked Sendable {  // everything mutable is guarded by `lock`
    private struct Keys {
        let theirs: Int, own: Int
    }

    /// In microseconds. A thread waits here, and no task of Swift's: waking up so often takes that four times as much of the processor.
    private static let betweenLooks: useconds_t = 7_000

    private let fronts: FrontSwitch
    private let mac: LoanMac
    /// Whether the pointer is on a window of that app.
    private let isPointerOn: @Sendable (pid_t) -> Bool
    private let lock = NSLock()
    private var work: Task<Void, Never>?
    /// Counts the tasks, so that the thread of the last one ends.
    private var turn = 0
    /// What the person has in front, as far as nobody has to find out how it got there, and when it was last seen there.
    private var known: pid_t?, seen = ContinuousClock.now
    private var keys: [pid_t: Keys] = [:]
    /// Whether Wisp itself has something else in front for a moment.
    private var isBorrowed = false
    private var causes = FrontCauses()

    init(_ fronts: FrontSwitch, _ mac: LoanMac, isPointerOn: @escaping @Sendable (pid_t) -> Bool) {
        (self.fronts, self.mac, self.isPointerOn) = (fronts, mac, isPointerOn)
    }

    // MARK: - The task

    /// - Parameter moment: What they typed until then was the question.
    func begins(at moment: ContinuousClock.Instant, onReturn: @escaping @Sendable (pid_t, ContinuousClock.Instant) -> Void) {
        let front = fronts.front(), (news, watching) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let number = lock.withLock {
            work?.cancel()
            turn += 1
            (known, seen, isBorrowed, causes) = (front, .now, false, FrontCauses())
            work = Task { [weak self] in for await _ in news { await self?.look(typedSince: moment, onReturn) } }
            return turn
        }
        let thread = Thread { [weak self] in
            while let self, let isNews = isNews(in: number) {
                if isNews { watching.yield() }
                usleep(Self.betweenLooks)
            }
            watching.finish()
        }
        thread.qualityOfService = .userInitiated
        thread.start()
    }

    func ends() async {
        let (work, left) = lock.withLock {
            turn += 1
            return (self.work, keys)
        }
        work?.cancel()
        await work?.value
        lock.withLock { (self.work, known, keys) = (nil, nil, [:]) }
        let front = fronts.front()
        for (app, keys) in left { returns(keys, to: app, isComing: app == front) }
    }

    /// Wisp brings this app forward, and there it belongs.
    func expects(_ app: pid_t?) { lock.withLock { if let app { known = app } } }

    /// They have just asked for something to come forward, also if it is the very app that the task works in.
    func letsStay() { lock.withLock { causes = causes.welcoming(until: .now + HandsTiming.launch) } }

    /// Whatever is in front meanwhile is there because of Wisp, and is gone again afterwards.
    func borrows<Value>(_ work: () async throws -> Value) async rethrows -> Value {
        lock.withLock { isBorrowed = true }
        defer { lock.withLock { isBorrowed = false } }
        return try await work()
    }

    /// A step of the task. What comes up while it is done, or a moment later, comes from it.
    func during<Value>(_ command: HandCommand, at aim: Aim, _ step: () async throws -> Value) async rethrows -> Value {
        let app = aim.context.app?.pid
        lock.withLock { causes = causes.working(in: app).beginning(command, isLink: command.opensSomething || aim.context.kind == .link) }
        defer { lock.withLock { causes = causes.ending() } }
        return try await step()
    }

    /// The task has opened this and goes on there.
    func opened(_ app: pid_t?) { lock.withLock { causes = causes.working(in: app) } }

    // MARK: - What comes to the front

    /// Whether something is in front that somebody has to find out about. Nil once that task is over.
    private func isNews(in number: Int) -> Bool? {
        let (known, isBorrowed, isOver) = lock.withLock { (self.known, self.isBorrowed, turn != number) }
        if isOver { return nil }
        guard !isBorrowed, let front = fronts.front() else { return false }
        if known != nil, front != known { return true }
        lock.withLock { if turn == number, self.known == known { (self.known, seen) = (front, .now) } }
        return false
    }

    private func look(typedSince moment: ContinuousClock.Instant, _ onReturn: (pid_t, ContinuousClock.Instant) -> Void) async {
        let (known, seen, isBorrowed) = lock.withLock { (self.known, self.seen, self.isBorrowed) }
        guard !isBorrowed, let known, let front = fronts.front(), front != known else { return }
        let came = ContinuousClock.now
        if isTyping(since: moment), isCausedByWisp(front, at: came), await hasComeByItself(since: seen - HandsTiming.before), isStill(front, not: known) {
            await fronts.give(to: known)
            return onReturn(front, came)
        }
        guard lock.withLock({ self.known == known && !self.isBorrowed }) else { return }
        expects(front)
        if let keys = lock.withLock({ keys.removeValue(forKey: front) }) { returns(keys, to: front, isComing: true) }
    }

    private func isCausedByWisp(_ app: pid_t, at moment: ContinuousClock.Instant) -> Bool {
        lock.withLock { causes }.include(app, fronts.running(app), at: moment, sinceSwitch: mac.sinceSwitch())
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
