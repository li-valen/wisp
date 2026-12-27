import HeadStartCore

/// Stands in for the screen between two turns of a task.
@MainActor
public final class ScriptedTurn {
    public struct Lost: Error { public init() {} }

    /// When the screen last changed, as the app in front reported it.
    public var lastChange: Moment?
    /// When the screen counts as quiet after the last step.
    public var settlesAt: Moment = .zero
    public var lookTime: Duration = .milliseconds(150)
    public var failure: Lost?
    /// When each look began.
    public private(set) var looks: [Moment] = []
    /// The looks that were handed over, by number.
    public private(set) var adopted: [Int] = []
    public private(set) var connections = 0
    private let clock: VirtualClock

    public init(clock: VirtualClock) { self.clock = clock }

    public func overlap(isOn: Bool) -> TurnOverlap<Int> {
        TurnOverlap(
            isOn: isOn, clock: clock,
            settle: { [self] in try await clock.sleep(until: settlesAt) },
            lastChange: { [self] in lastChange },
            look: { [self] in
                looks += [clock.now]
                let number = looks.count
                try await clock.sleep(until: clock.now + lookTime)
                if let failure { throw failure }
                return number
            },
            adopt: { [self] in adopted += [$0] },
            openConnection: { [self] in connections += 1 }
        )
    }
}
