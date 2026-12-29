import WispHandsCore

/// Waits until the screen has reacted: by the events, as HANDS.md does, and then by the pictures for what sends no events.
/// A wait is also over once something new has come and its pictures stand still, because some pages report changes without an end.
/// Never longer than `HandsTiming` allows, and with the feed off no longer than the events. While something else is in front of the window that the
/// task works in, the pictures show what the person does, and only the events count.
public actor LiveSettler: ScreenSettling {
    let events: any ScreenSettling
    let changes: any ChangeWatching
    let clock: any WatchClock
    private let isInFront: @Sendable () async -> Bool
    /// When the last step was carried out.
    private(set) var step: ContinuousClock.Instant
    /// When the last one was that does something to the screen, so no wait.
    private var acted: ContinuousClock.Instant
    /// When the step that is being carried out began.
    private var began: ContinuousClock.Instant?
    /// When the last reply was over, so that Claude looked.
    private var looked: ContinuousClock.Instant

    /// - Parameter isInFront: Whether the window of the task is.
    public init(
        events: any ScreenSettling, changes: any ChangeWatching, clock: any WatchClock = SystemWatchClock(),
        isInFront: @escaping @Sendable () async -> Bool = { true }
    ) {
        self.isInFront = isInFront
        self.events = events
        self.changes = changes
        self.clock = clock
        (step, acted, looked) = (clock.now, clock.now, clock.now)
    }

    public func begin() async {
        let now = clock.now
        (step, acted, looked, began) = (now, now, now, nil)
        await events.begin()
    }

    /// Call it right before a step is carried out. An app that opens a dialog may not answer a press for a while, and what the
    /// step has set off is on the screen before it is over.
    public func stepBegins() { began = clock.now }

    public func settle(_ moment: SettleMoment) async throws {
        let begin = noted(moment)
        let (step, acted, looked) = (step, acted, looked)  // another call must not move them while this one waits
        defer { if moment.isEndOfReply { self.looked = clock.now } }
        if moment.isWait {
            let limit = step + HandsTiming.settle(moment).limit
            if try await hasArrived(moment, since: acted, newerThan: max(acted, looked), until: limit) { return }
        } else {
            try await events.settle(moment)
        }
        guard moment.looksAtPictures, await isInFront() else { return }
        if moment.needsFirstSign { try await waitForReaction(since: begin, until: step + WatchTiming.firstSign) }
        let times = HandsTiming.settle(moment.counted)
        let limit = step + times.limit
        let end = moment.mayTakeLong ? limit : min(limit, clock.now + WatchTiming.longestMotion)
        // A wheel that has turned since a click does not move by itself, however late Claude asks to wait for it.
        let since = moment == .after(.wait()) ? max(acted, clock.now - WatchTiming.memory) : step
        // Whether it got quiet or the time ran out, the task goes on.
        _ = try await changes.quiet(for: max(times.quiet, WatchTiming.still), since: since, until: end)
    }

    public func end() async {
        await events.end()
    }

    /// Waits for the events, or until the pictures show that there is nothing left to wait for, whichever is first.
    /// - Returns: Whether it was the pictures.
    private func hasArrived(
        _ moment: SettleMoment, since acted: ContinuousClock.Instant, newerThan seen: ContinuousClock.Instant, until end: ContinuousClock.Instant
    ) async throws -> Bool {
        try await withThrowingTaskGroup(of: Bool?.self) { [events, changes, isInFront] group in
            group.addTask {
                try await events.settle(moment)
                return false
            }
            group.addTask {
                guard await isInFront(), try await changes.arrival(since: acted, newerThan: seen, until: end), await isInFront() else { return nil }
                return true
            }
            defer { group.cancelAll() }
            while let answer = try await group.next() { if let answer { return answer } }
            return false
        }
    }

    /// When the pictures have shown a change of the task's window last.
    func lastSeen() async -> ContinuousClock.Instant? { await isInFront() ? await changes.lastChange(since: step) : nil }

    /// Returns when the step began.
    private func noted(_ moment: SettleMoment) -> ContinuousClock.Instant {
        guard case let .after(command) = moment else { return step }
        step = clock.now
        if case .wait = command {} else { acted = step }
        defer { began = nil }
        return began ?? step
    }

    /// What lights up under the mouse comes at once, long before a slow app does what was asked of it.
    private func waitForReaction(since begin: ContinuousClock.Instant, until end: ContinuousClock.Instant) async throws {
        var moment = begin
        while let change = try await changes.appearance(since: moment, until: end), !change.areas.isReaction { moment = change.lastAt }
    }
}

private extension SettleMoment {
    /// Text with a Return in it sets something off, as the key does, and gets the same time. HANDS.md sees it the same way.
    var counted: SettleMoment {
        guard case let .after(.type(text, _)) = self, text.contains(where: \.isNewline) else { return self }
        return .after(.key(KeyChord(.named(.enter))))
    }

    /// Other typing shows in the events, and the other two do nothing to the screen.
    var looksAtPictures: Bool {
        switch counted {
        case .after(.type), .after(.done), .after(.wait(.some)): return false
        default: return true
        }
    }

    /// Slow apps take a while to show anything after these, and until then the screen only looks quiet. `open` and `focus` wait
    /// for a window anyway.
    var needsFirstSign: Bool {
        switch counted {
        case .after(.click), .after(.menu), .after(.key), .after(.drag): return true
        default: return false
        }
    }

    /// Claude has asked to wait, and has not said how long.
    var isWait: Bool { self == .endOfWait || self == .after(.wait()) }

    var isEndOfReply: Bool { self == .endOfWait || self == .endOfTurn }

    /// Here Claude looks next or asked to wait, so a page that is still loading is worth the time.
    var mayTakeLong: Bool {
        switch self {
        case .endOfTurn, .endOfWait, .after(.wait(.none)): return true
        default: return false
        }
    }
}
