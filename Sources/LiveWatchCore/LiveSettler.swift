import WispHandsCore

/// Waits until the screen has reacted: by the events, as HANDS.md does, and then by the pictures for what sends no events.
/// Never longer than `HandsTiming` allows, and with the feed off no longer than the events.
public actor LiveSettler: ScreenSettling {
    private let events: any ScreenSettling
    private let changes: any ChangeWatching
    private let clock: any WatchClock
    /// When the last step was carried out.
    private var step: ContinuousClock.Instant

    public init(events: any ScreenSettling, changes: any ChangeWatching, clock: any WatchClock = SystemWatchClock()) {
        self.events = events
        self.changes = changes
        self.clock = clock
        step = clock.now
    }

    public func begin() async {
        step = clock.now
        await events.begin()
    }

    public func settle(_ moment: SettleMoment) async throws {
        if case .after = moment { step = clock.now }
        let step = step  // another call must not move it while this one waits
        try await events.settle(moment)
        guard moment.looksAtPictures else { return }
        if moment.needsFirstSign {
            _ = try await changes.appearance(since: step, until: step + WatchTiming.firstSign)
        }
        let times = HandsTiming.settle(moment)
        let limit = step + times.limit
        let end = moment.mayTakeLong ? limit : min(limit, clock.now + WatchTiming.longestMotion)
        // Whether it got quiet or the time ran out, the task goes on.
        _ = try await changes.quiet(for: max(times.quiet, WatchTiming.still), since: step, until: end)
    }

    public func end() async {
        await events.end()
    }
}

private extension SettleMoment {
    /// Typing shows in the events, and the other two do nothing to the screen.
    var looksAtPictures: Bool {
        switch self {
        case .after(.type), .after(.done), .after(.wait(.some)): return false
        default: return true
        }
    }

    /// Slow apps take a while to show anything after these, and until then the screen only looks quiet.
    var needsFirstSign: Bool {
        switch self {
        case .after(.click), .after(.menu): return true
        default: return false
        }
    }

    /// Here Claude looks next or asked to wait, so a page that is still loading is worth the time.
    var mayTakeLong: Bool {
        switch self {
        case .endOfTurn, .after(.wait(.none)): return true
        default: return false
        }
    }
}
