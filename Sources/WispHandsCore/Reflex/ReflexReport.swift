/// How a reflex came to its end.
public enum ReflexEnd: Equatable, Sendable {
    /// The program was through. With a sentence the whole task is.
    case finished(say: String?)
    /// Nothing came any more, or nothing that it did changed anything.
    case quiet
    case timeIsUp
    /// The person has stopped it.
    case stopped
    /// The person has said something to the task, and Claude gets that now.
    case theySpoke
    case refused(ReflexRefusal)
    /// A mistake in the program. Only its kind: the text could hold words of the page.
    case broken(String)

    /// For the log, without any word of the program or the page.
    public var kind: String {
        switch self {
        case .finished: "finished"
        case .quiet: "nothing came any more"
        case .timeIsUp: "time is up"
        case .stopped: "stopped"
        case .theySpoke: "they said something"
        case let .refused(why): "refused, \(why.kind)"
        case let .broken(kind): "broken, \(kind)"
        }
    }
}

/// Why it did not begin, or had to end at once.
public enum ReflexRefusal: Error, Equatable, Sendable {
    /// The person's words did not ask for anything of the kind, or it is somebody else who asks.
    case notAsked
    case tooMany
    case notInFront
    /// Something came in front, or the window has moved.
    case covered, moved
    /// The window shows another site by now, as after a click on an ad.
    case otherSite
    case typingIsProtected
    /// It checks whether somebody is human.
    case human
    case pays, queue
    /// What it was about to press sends, deletes, pays, hands something in or signs in.
    case risky(Risk?)
    /// The live pictures do not come.
    case noPictures
    /// More clicks or letters than anything needs.
    case limit
    /// A live game against somebody else, where no program may help.
    case livePerson
    /// There is no solver that has passed, or the board could not be read for sure. What it was stands in `ReflexReport.finding`.
    case solver, board

    var kind: String {
        switch self {
        case .risky: "risky"
        default: String(describing: self)
        }
    }

    var words: String {
        switch self {
        case .notAsked: return "they did not ask for something that needs it: use ordinary steps"
        case .tooMany: return "there were enough of them for one task: use ordinary steps"
        case .notInFront: return "its window has to be in front"
        case .covered: return "something came in front"
        case .moved: return "the window moved"
        case .otherSite: return "another site came up in the window"
        case .typingIsProtected: return "macOS protects typing right now"
        case .human: return "this page checks that somebody is human: only they can do that"
        case .pays: return "this page asks for a payment"
        case .queue: return "this is a sale or a queue with others in it"
        case .risky(nil): return "it was about to press something that signs in, agrees, deletes or begins a purchase"
        case let .risky(risk?): return "it was about to press something that \(risk.rawValue)"
        case .noPictures: return "there are no live pictures"
        case .limit: return "it did more than anything needs"
        case .livePerson: return "this looks like a live game against another person: tell them in one short sentence that help would be unfair and that sites close accounts for it"
        case .solver: return "the solver did not pass"
        case .board: return "the board could not be read for sure"
        }
    }
}

public struct ReflexReport: Equatable, Sendable {
    public let end: ReflexEnd
    public let clicks: Int
    public let keys: Int
    public let seconds: Double
    /// What a solver has found or where it got stuck, for Claude. Wisp's own words, with nothing in them but the names, moves and numbers of a board.
    public let finding: String?

    public init(end: ReflexEnd, clicks: Int = 0, keys: Int = 0, seconds: Double = 0, finding: String? = nil) {
        (self.end, self.clicks, self.keys, self.seconds, self.finding) = (end, clicks, keys, seconds, finding.map { ElementListText.oneLine($0, limit: 900) })
    }

    /// The same is said whether it never began or was ended.
    var hasBegun: Bool { if case .refused = end { clicks + keys > 0 } else { true } }

    /// What Claude gets with the next pictures. Wisp's own words, with nothing in them from the screen.
    public var note: String { [ending, finding].compactMap { $0 }.joined(separator: " ") }

    private var ending: String {
        guard hasBegun, case let reason = reason else { return "The reflex did not begin: \(self.reason)." }
        let done = [clicks > 0 ? "\(clicks) clicks" : nil, keys > 0 ? "\(keys) keys" : nil].compactMap { $0 }
        return "The reflex ran \(tenths(seconds)) s: \(done.isEmpty ? "nothing was pressed" : done.joined(separator: " and ")). It ended because \(reason)."
    }

    private var reason: String {
        switch end {
        case .finished: return "it was through"
        case .quiet: return "nothing came any more"
        case .timeIsUp: return "its time was up"
        case .stopped: return "they stopped it"
        case .theySpoke: return "they said something"
        case let .refused(refusal): return refusal.words
        case let .broken(kind): return "of a mistake in the program (\(kind))"
        }
    }

    private func tenths(_ seconds: Double) -> String { "\((seconds * 10).rounded() / 10)" }
}
