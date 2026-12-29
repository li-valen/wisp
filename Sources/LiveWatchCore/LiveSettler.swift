import WispHandsCore

/// Waits until the screen has reacted: by the events, as HANDS.md does, and then by the pictures for what sends no events.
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

    /// - Parameter isInFront: Whether the window of the task is.
    public init(
        events: any ScreenSettling, changes: any ChangeWatching, clock: any WatchClock = SystemWatchClock(),
        isInFront: @escaping @Sendable () async -> Bool = { true }
    ) {
        self.isInFront = isInFront
        self.events = events
        self.changes = changes
        self.clock = clock
        (step, acted) = (clock.now, clock.now)
    }

    public func begin() async {
        let now = clock.now
        (step, acted, began) = (now, now, nil)
        await events.begin()
    }

    /// Call it right before a step is carried out. An app that opens a dialog may not answer a press for a while, and what the
    /// step has set off is on the screen before it is over.
    public func stepBegins() { began = clock.now }

    public func settle(_ moment: SettleMoment) async throws {
        let begin = noted(moment)
        let (step, acted) = (step, acted)  // another call must not move them while this one waits
        try await events.settle(moment)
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
        while let change = try await changes.appearance(since: moment, until: end), !change.isReaction { moment = change.lastAt }
    }
}

private extension ScreenChange {
    /// The control under the mouse, the one it has left, the one with the focus and a cursor.
    private static let mostHighlights = 4

    /// Whether it is more than a few controls that light up or fade.
    var isReaction: Bool {
        areas.count > Self.mostHighlights || areas.contains {
            $0.width > WatchLimits.control.width || $0.height > WatchLimits.control.height
        }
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

    /// Here Claude looks next or asked to wait, so a page that is still loading is worth the time.
    var mayTakeLong: Bool {
        switch self {
        case .endOfTurn, .endOfWait, .after(.wait(.none)): return true
        default: return false
        }
    }
}
