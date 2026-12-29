import Foundation

/// The app that has come up last in the middle of what they were typing. It is behind again, but a step may have brought it up.
final class SentBack: @unchecked Sendable {  // `last` is guarded by `lock`
    private let lock = NSLock()
    private var last: (app: Int32, at: ContinuousClock.Instant)?

    func note(_ app: Int32, at moment: ContinuousClock.Instant) { lock.withLock { last = (app, moment) } }

    func app(since moment: ContinuousClock.Instant) -> FrontApp? {
        lock.withLock { last.flatMap { $0.at >= moment ? FrontApp(name: "", bundleID: "", pid: $0.app, since: $0.at) : nil } }
    }
}

/// What the person at the Mac has done while a task runs, as far as its steps have to know it: only when, and never what.
struct TheirDoing {
    /// How often the clipboard had changed at that moment, and whether that was their doing. What is on it, nobody reads.
    struct Clipboard: Equatable {
        let count: Int
        let at: ContinuousClock.Instant
        var isTheirs = false
    }

    /// What they do from then on is news for Claude: since its last picture, or since they said yes to a question.
    private(set) var seenAt: ContinuousClock.Instant
    /// Since then they have gone on with something else if they touched anything: since the question, or their yes.
    private(set) var askedAt: ContinuousClock.Instant
    /// What they pressed before that was meant for Wisp: the question, or the last yes.
    private(set) var spokeAt: ContinuousClock.Instant
    /// Whether the cursor in the window of the task is where they have put it.
    private(set) var isCursorTheirs = false
    private(set) var clipboard: Clipboard
    private var hasBegun = false

    init(at moment: ContinuousClock.Instant, clipboard: Int) {
        (seenAt, askedAt, spokeAt, self.clipboard) = (moment, moment, moment, Clipboard(count: clipboard, at: moment))
    }

    private func changed(_ change: (inout TheirDoing) -> Void) -> TheirDoing {
        var next = self
        change(&next)
        return next
    }

    /// Claude gets this look. The first one belongs to the question.
    func seen(at moment: ContinuousClock.Instant) -> TheirDoing {
        changed {
            if hasBegun { return $0.seenAt = moment }
            ($0.seenAt, $0.askedAt, $0.spokeAt, $0.hasBegun) = (moment, moment, moment, true)
        }
    }

    /// They said yes. That click is no sign that they do something else, unless they did before.
    func answered(at moment: ContinuousClock.Instant, hadGoneOn: Bool) -> TheirDoing {
        changed {
            ($0.seenAt, $0.spokeAt) = (moment, moment)
            if !hadGoneOn { $0.askedAt = moment }
        }
    }

    /// They have said something to the task, and the keys for that were meant for Wisp.
    /// - Parameter asksToSee: Whether they want something shown. What they did until then is no sign any more that they are busy.
    func spoke(at moment: ContinuousClock.Instant, asksToSee: Bool) -> TheirDoing {
        changed {
            $0.spokeAt = moment
            if asksToSee { $0.askedAt = moment }
        }
    }

    func withCursor(isTheirs: Bool) -> TheirDoing { changed { $0.isCursorTheirs = isTheirs } }

    /// Before a step, right after it, and once the screen has settled. Whoever has pressed or clicked something since the last time may have copied it,
    /// also while a step of Wisp's was on its way. If nobody has, it was Wisp: an app may take its time to copy.
    func found(_ count: Int, at moment: ContinuousClock.Instant, sinceInput: Duration) -> TheirDoing {
        let isTheirs = count == clipboard.count ? clipboard.isTheirs : sinceInput < clipboard.at.duration(to: moment)
        return changed { $0.clipboard = Clipboard(count: count, at: moment, isTheirs: isTheirs) }
    }
}
