/// Which of two ways to read is used: the picture, or the page and the list of controls. Both read the first board. After that the quicker one of those that
/// are right goes on alone. It is left as soon as it comes too late, finds nothing, does not fit the picture or a click has done nothing, and it comes back once
/// it is right and quicker again. Nobody is asked and nobody is told.
struct SourceChoice: Equatable {
    enum Source: Equatable { case picture, other }
    enum Verdict: Equatable {
        case same, onlyPicture, onlyOther
        /// There was nothing to read, for either of them.
        case nothing
    }

    private(set) var current = Source.picture
    /// Whether both have read the same board.
    private(set) var isDecided = false
    /// What each took when it was last right.
    private(set) var seconds: [Source: Double] = [:]
    /// How often in a row the one that is not used was right and quicker.
    private var better = 0
    /// The other one cannot say anything about this window, until this moment.
    private var silentUntil = -Double.infinity

    /// Changing back and forth for a board or two is worth nothing.
    private static let enough = 2
    private static let silence = 5.0
    /// The one in use is left for one that is this much quicker.
    private static let margin = 0.8

    /// Whether the other one is worth asking.
    func asksOther(at now: Double) -> Bool { now >= silentUntil }

    /// How long to wait for the one that is not the picture. Four times what it takes, because nothing is lost as long as it comes.
    var patience: Double { isDecided ? min(max((seconds[.other] ?? 0) * 4, 0.03), 0.15) : 0.15 }

    /// Both have read the same moment.
    mutating func compared(_ verdict: Verdict, picture: Double?, other: Double?) {
        guard verdict != .nothing else { return }
        if verdict != .onlyOther, let picture { seconds[.picture] = picture }
        if verdict != .onlyPicture, let other { seconds[.other] = other }
        switch verdict {
        case .onlyPicture: (current, better) = (.picture, 0)
        case .onlyOther: (current, better) = (.other, 0)
        case .same: weigh()
        case .nothing: break
        }
        isDecided = true
    }

    private mutating func weigh() {
        guard let picture = seconds[.picture], let other = seconds[.other] else { return }
        let (mine, theirs, next) = current == .picture ? (picture, other, Source.other) : (other, picture, .picture)
        guard isDecided else {
            if theirs < mine { current = next }
            return
        }
        better = theirs < mine * Self.margin ? better + 1 : 0
        if better >= Self.enough { (current, better) = (next, 0) }
    }

    /// The one that is not the picture did not come in time for the first board. From now on nobody waits for it.
    mutating func wasLate() { isDecided = true }

    /// It was used alone and was right.
    mutating func read(in time: Double) {
        seconds[current] = time
        weigh()
    }

    /// It was late, empty or wrong, or a click where it said has done nothing.
    mutating func failed(_ source: Source) {
        guard source == current else { return }
        (current, better) = (source == .picture ? .other : .picture, 0)
    }

    /// The other one cannot say anything: the switch in the browser is off, or it is a canvas.
    mutating func isSilent(at now: Double) { (current, better, isDecided, silentUntil) = (.picture, 0, true, now + Self.silence) }
}
