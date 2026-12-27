import Dispatch
import WispHandsCore

/// Waits until the app in front has reacted, by the events it sends.
public actor ScreenSettler: ScreenSettling {
    private let events: any ScreenEvents
    private var step = ContinuousClock.now
    /// Asking for a window blocks until the app answers.
    private let queue = DispatchSerialQueue(label: "wisp.hands.settler", qos: .userInitiated)

    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    public init() {
        self.init(events: FrontAppEvents())
    }

    init(events: any ScreenEvents) {
        self.events = events
    }

    public func begin() {
        step = .now
        events.start()
    }

    /// At the end of a turn the time counts from the last step. If that was long enough ago, as it is when Claude went on
    /// writing after it, this returns at once.
    public func settle(_ moment: SettleMoment) async throws {
        if case .after = moment { step = .now }
        let since = step
        while true {
            try Task.checkCancellation()
            let rule = QuietRule(moment, canHear: events.canHear())
            let answer = rule.answer(step: since, lastEvent: events.last, now: .now, hasWindow: events.hasWindow)
            guard case .wait(let time) = answer else { return }
            try await Task.sleep(for: time, tolerance: .milliseconds(1))
        }
    }

    public func lastChange() async -> ContinuousClock.Instant? { events.canHear() ? events.last : .now }

    public func end() {
        events.stop()
    }
}
