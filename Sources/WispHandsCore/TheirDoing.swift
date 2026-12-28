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
    /// Whether the cursor in the window of the task is where they have put it.
    private(set) var isCursorTheirs = false
    private(set) var clipboard: Clipboard
    private var hasBegun = false

    init(at moment: ContinuousClock.Instant, clipboard: Int) {
        (seenAt, askedAt, self.clipboard) = (moment, moment, Clipboard(count: clipboard, at: moment))
    }

    private func changed(_ change: (inout TheirDoing) -> Void) -> TheirDoing {
        var next = self
        change(&next)
        return next
    }

    /// Claude gets this look. The first one belongs to the question.
    func seen(at moment: ContinuousClock.Instant) -> TheirDoing {
        changed { if hasBegun { $0.seenAt = moment } else { ($0.seenAt, $0.askedAt, $0.hasBegun) = (moment, moment, true) } }
    }

    /// They said yes. That click is no sign that they do something else, unless they did before.
    func answered(at moment: ContinuousClock.Instant, hadGoneOn: Bool) -> TheirDoing {
        changed { if hadGoneOn { $0.seenAt = moment } else { ($0.seenAt, $0.askedAt) = (moment, moment) } }
    }

    func withCursor(isTheirs: Bool) -> TheirDoing { changed { $0.isCursorTheirs = isTheirs } }

    /// A step of Wisp's is over that may have copied something.
    func copied(_ count: Int, at moment: ContinuousClock.Instant) -> TheirDoing {
        let isTheirs = count == clipboard.count && clipboard.isTheirs
        return changed { $0.clipboard = Clipboard(count: count, at: moment, isTheirs: isTheirs) }
    }

    /// Before a step. An app may take its time to copy, so without a key or click of theirs since the last look it was Wisp.
    func found(_ count: Int, at moment: ContinuousClock.Instant, sinceInput: Duration) -> TheirDoing {
        let isTheirs = count == clipboard.count ? clipboard.isTheirs : sinceInput < clipboard.at.duration(to: moment)
        return changed { $0.clipboard = Clipboard(count: count, at: moment, isTheirs: isTheirs) }
    }
}
